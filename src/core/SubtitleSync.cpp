#include "SubtitleSync.h"

#include <QRegularExpression>
#include <QString>
#include <QStringList>

#include <algorithm>
#include <cmath>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

namespace sc::subsync {

namespace {

constexpr double kFrame = 0.01; // seconds

// "01:02:03,456", "02:03.456", "1:02:03.45" (ASS) in seconds; -1 if not.
double timeOf(const QString &text) {
    static const QRegularExpression pattern(QStringLiteral(R"(^(?:(\d+):)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})$)"));
    const auto m = pattern.match(text.trimmed());
    if (!m.hasMatch())
        return -1;
    const auto fraction = m.captured(4);
    return m.captured(1).toInt() * 3600.0 + m.captured(2).toInt() * 60.0 + m.captured(3).toInt() +
           fraction.toInt() / std::pow(10.0, fraction.size());
}

} // namespace

QList<std::pair<double, double>> parseCues(const QByteArray &text) {
    QList<std::pair<double, double>> out;
    const auto lines = QString::fromUtf8(text).split(QLatin1Char('\n'));
    // ASS: the fields its Format line names, Start and End among them.
    int startField = 1, endField = 2, fields = 10;
    for (const auto &raw : lines) {
        const auto line = raw.trimmed();
        if (line.startsWith(QLatin1String("Format:"), Qt::CaseInsensitive)) {
            const auto names = line.mid(7).split(QLatin1Char(','));
            for (int i = 0; i < names.size(); ++i) {
                const auto name = names[i].trimmed().toLower();
                if (name == QLatin1String("start"))
                    startField = i;
                else if (name == QLatin1String("end"))
                    endField = i;
            }
            fields = int(names.size());
        } else if (line.startsWith(QLatin1String("Dialogue:"), Qt::CaseInsensitive)) {
            const auto parts = line.mid(9).split(QLatin1Char(','));
            if (parts.size() < fields)
                continue;
            const double start = timeOf(parts[startField]), end = timeOf(parts[endField]);
            if (start >= 0 && end > start)
                out.append({start, end});
        } else if (const int arrow = int(line.indexOf(QLatin1String("-->"))); arrow > 0) {
            // SRT and WebVTT; VTT puts settings after the end time.
            const double start = timeOf(line.left(arrow));
            const double end = timeOf(line.mid(arrow + 3).trimmed().section(QLatin1Char(' '), 0, 0));
            if (start >= 0 && end > start)
                out.append({start, end});
        }
    }
    std::sort(out.begin(), out.end());
    return out;
}

namespace {

// Speech-band (300 Hz to 3 kHz) loudness in dB for each 10 ms.
std::vector<double> bandEnergy(const int16_t *samples, size_t count, int rate) {
    struct Biquad {
        double b0, b1, b2, a1, a2, x1 = 0, x2 = 0, y1 = 0, y2 = 0;
        Biquad(bool high, double f0, int rate) {
            const double w = 2 * M_PI * f0 / rate, a = std::sin(w) / (2 * 0.7071), c = std::cos(w), a0 = 1 + a;
            b0 = (high ? (1 + c) / 2 : (1 - c) / 2) / a0;
            b1 = (high ? -(1 + c) : 1 - c) / a0;
            b2 = b0;
            a1 = -2 * c / a0;
            a2 = (1 - a) / a0;
        }
        double operator()(double x) {
            const double y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
            x2 = x1, x1 = x, y2 = y1, y1 = y;
            return y;
        }
    };
    Biquad high1(true, 300, rate), high2(true, 300, rate), low(false, 3000, rate);
    const size_t step = std::max(1, int(rate * kFrame));
    std::vector<double> out(count / step);
    for (size_t f = 0; f < out.size(); ++f) {
        double sum = 0;
        for (size_t i = 0; i < step; ++i) {
            const double v = low(high2(high1(samples[f * step + i] / 32768.0)));
            sum += v * v;
        }
        out[f] = 10 * std::log10(sum / double(step) + 1e-10);
    }
    return out;
}

// The loudest `share` of the frames are speech, with pauses inside a
// sentence (under 0.3 s) filled in.
std::vector<int8_t> loudest(const std::vector<double> &value, double share) {
    std::vector<int8_t> out(value.size(), -1);
    if (value.size() < 100)
        return out;
    auto sorted = value;
    std::sort(sorted.begin(), sorted.end());
    const double threshold = sorted[size_t(double(sorted.size()) * (1 - share))];
    for (size_t f = 0; f < value.size(); ++f)
        out[f] = value[f] > threshold ? 1 : -1;
    size_t last = SIZE_MAX;
    for (size_t f = 0; f < out.size(); ++f) {
        if (out[f] != 1)
            continue;
        if (last != SIZE_MAX && f - last > 1 && f - last <= 30)
            std::fill(out.begin() + long(last) + 1, out.begin() + long(f), int8_t(1));
        last = f;
    }
    return out;
}

// Averages over `half` frames either side.
std::vector<double> around(const std::vector<double> &value, int half) {
    std::vector<double> prefix(value.size() + 1, 0);
    for (size_t i = 0; i < value.size(); ++i)
        prefix[i + 1] = prefix[i] + value[i];
    std::vector<double> out(value.size());
    for (size_t i = 0; i < value.size(); ++i) {
        const size_t a = i > size_t(half) ? i - size_t(half) : 0, b = std::min(value.size(), i + size_t(half) + 1);
        out[i] = (prefix[b] - prefix[a]) / double(b - a);
    }
    return out;
}

} // namespace

std::vector<int8_t> speechFrames(const int16_t *samples, size_t count, int rate) {
    // Above the music and room tone of the last few seconds.
    const auto band = bandEnergy(samples, count, rate);
    const auto bed = around(band, 250);
    std::vector<double> lifted(band.size());
    for (size_t i = 0; i < band.size(); ++i)
        lifted[i] = band[i] - bed[i];
    return loudest(lifted, 0.25);
}

std::vector<int8_t> syllableFrames(const int16_t *samples, size_t count, int rate) {
    // Speech rises and falls with its syllables (about 4 a second); held
    // notes and steady noise do not.
    const auto band = bandEnergy(samples, count, rate);
    std::vector<double> squares(band.size());
    for (size_t i = 0; i < band.size(); ++i)
        squares[i] = band[i] * band[i];
    const auto mean = around(band, 12), meanSquare = around(squares, 12);
    std::vector<double> variance(band.size());
    for (size_t i = 0; i < band.size(); ++i)
        variance[i] = meanSquare[i] - mean[i] * mean[i];
    return loudest(variance, 0.3);
}

std::optional<Match> alignSpeech(const int16_t *samples, size_t count, int rate, double windowStart,
                                 const QList<std::pair<double, double>> &cues, double maxShift) {
    const auto byLoudness = align(speechFrames(samples, count, rate), windowStart, cues, maxShift, 2.5);
    const auto bySyllables = align(syllableFrames(samples, count, rate), windowStart, cues, maxShift, 2.5);
    // Two ways of hearing speech that agree, or one beyond doubt.
    if (byLoudness && bySyllables && byLoudness->speed == bySyllables->speed &&
        std::abs(byLoudness->delay - bySyllables->delay) <= 0.3 && std::max(byLoudness->confidence, bySyllables->confidence) >= 3)
        return byLoudness;
    for (const auto &one : {byLoudness, bySyllables})
        if (one && one->confidence >= 5)
            return one;
    return std::nullopt;
}

std::optional<Match> align(const std::vector<int8_t> &speech, double windowStart,
                           const QList<std::pair<double, double>> &cues, double maxShift, double minConfidence) {
    const int n = int(speech.size());
    const int shift = int(std::lround(maxShift / kFrame));
    if (n < 1000 || cues.isEmpty())
        return std::nullopt;
    std::optional<Match> best;
    double bestScore = -1e18;
    for (const double speed : {1.0, 25.0 / 23.976, 23.976 / 25.0}) {
        // The cues as they would show, on a timeline padded by the shift on
        // both sides of the window: index i is windowStart - maxShift + i.
        const int length = n + 2 * shift;
        std::vector<int8_t> shown(size_t(length), -1);
        int covered = 0;
        for (const auto &[start, end] : cues) {
            const int a = int(std::lround((start * speed - windowStart + maxShift) / kFrame));
            const int b = int(std::lround((end * speed - windowStart + maxShift) / kFrame));
            for (int i = std::max(0, a); i < std::min(length, b); ++i)
                shown[size_t(i)] = 1, ++covered;
        }
        if (covered < 300)
            continue;
        // Sub-delay d shows cue i at i + d: speech frame t meets
        // shown[t + shift - d].
        std::vector<double> scores;
        scores.reserve(size_t(2 * shift + 1));
        for (int d = -shift; d <= shift; ++d) {
            long sum = 0;
            const int8_t *s = shown.data() + shift - d;
            for (int t = 0; t < n; ++t)
                sum += speech[size_t(t)] * s[t];
            scores.push_back(double(sum));
        }
        double mean = 0;
        for (const double s : scores)
            mean += s;
        mean /= double(scores.size());
        double variance = 0;
        for (const double s : scores)
            variance += (s - mean) * (s - mean);
        const double deviation = std::sqrt(variance / double(scores.size())) + 1e-9;
        const auto top = std::max_element(scores.begin(), scores.end());
        const double z = (*top - mean) / deviation;
        // Another speed wins only by a clear margin.
        const double score = z * (speed == 1.0 ? 1.15 : 1.0);
        if (score > bestScore) {
            bestScore = score;
            best = Match{double(top - scores.begin() - shift) * kFrame, speed, z};
        }
    }
    if (!best || best->confidence < minConfidence)
        return std::nullopt;
    return best;
}

} // namespace sc::subsync
