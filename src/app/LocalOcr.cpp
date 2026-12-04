#include "LocalOcr.h"

#include "core/translation/Onnx.h"
#include "core/Http.h"

#include <QFile>
#include <QPainter>
#include <QRegularExpression>
#include <QTransform>

#include <algorithm>
#include <cmath>

namespace sc::translation {

namespace {

// PaddleOCR's own settings (inference.yml, DBPostProcess).
constexpr float kThresh = 0.3f;
constexpr float kBoxThresh = 0.6f;
constexpr double kUnclip = 1.5;
constexpr int kLineHeight = 48;
// Pages are found at this width at most; tall strips keep their scale, so
// their text stays as big as a phone shows it.
constexpr int kDetWidth = 1280;

int round32(double v) { return std::max(32, int(std::lround(v / 32.0)) * 32); }

// The picture as the models want it: BGR planes, each channel normalised.
std::vector<float> planes(const QImage &image, const float mean[3], const float scale[3]) {
    const auto rgb = image.convertToFormat(QImage::Format_RGB888);
    const int w = rgb.width(), h = rgb.height();
    std::vector<float> out(size_t(3) * w * h);
    for (int y = 0; y < h; ++y) {
        const uchar *row = rgb.constScanLine(y);
        for (int x = 0; x < w; ++x) {
            const float bgr[3] = {row[3 * x + 2] / 255.f, row[3 * x + 1] / 255.f, row[3 * x] / 255.f};
            for (int c = 0; c < 3; ++c)
                out[size_t(c) * w * h + size_t(y) * w + x] = (bgr[c] - mean[c]) * scale[c];
        }
    }
    return out;
}

} // namespace

QStringList charactersFromYaml(const QByteArray &yaml) {
    QStringList out;
    bool inside = false;
    for (const auto &raw : yaml.split('\n')) {
        const auto line = QString::fromUtf8(raw);
        if (!inside) {
            inside = line.trimmed() == QLatin1String("character_dict:");
            continue;
        }
        if (!line.startsWith(QLatin1String("  - ")))
            break;
        auto value = line.mid(4);
        if (value.size() >= 2 && value.startsWith(QLatin1Char('\'')) && value.endsWith(QLatin1Char('\''))) {
            value = value.mid(1, value.size() - 2).replace(QLatin1String("''"), QLatin1String("'"));
        } else if (value.size() >= 2 && value.startsWith(QLatin1Char('"')) && value.endsWith(QLatin1Char('"'))) {
            const auto inner = value.mid(1, value.size() - 2);
            QString decoded;
            for (int i = 0; i < inner.size(); ++i) {
                if (inner[i] != QLatin1Char('\\') || i + 1 >= inner.size()) {
                    decoded += inner[i];
                    continue;
                }
                const auto e = inner[++i];
                if (e == QLatin1Char('u') && i + 4 < inner.size()) {
                    decoded += QChar(char16_t(inner.mid(i + 1, 4).toUShort(nullptr, 16)));
                    i += 4;
                } else if (e == QLatin1Char('t')) {
                    decoded += QLatin1Char('\t');
                } else {
                    decoded += e;
                }
            }
            value = decoded;
        }
        out.append(value);
    }
    return out;
}

LocalOcr::LocalOcr(const QString &detector, const QString &recognizer, const QString &characters) {
    QFile file(characters);
    if (!file.open(QIODevice::ReadOnly))
        throw Error(QStringLiteral("The text-reading model is missing a file. Download it again."));
    // One character a line; a line may be a space.
    for (const auto &line : file.readAll().split('\n'))
        if (!line.isEmpty())
            m_characters.append(QString::fromUtf8(line));
    m_detector = std::make_unique<onnx::Session>(detector);
    m_recognizer = std::make_unique<onnx::Session>(recognizer);
}

LocalOcr::~LocalOcr() = default;

namespace {

// A line the finder took as one that is really several side by side
// (captions in a row, close enough that their text seemed to run on): cut
// where the picture is blank for more than most of a line's height, much
// more than the space between words.
QList<QRect> splitAtGaps(const QImage &image, const QRect &box) {
    if (box.width() < box.height() * 3)
        return {box};
    const auto gray = image.copy(box).convertToFormat(QImage::Format_Grayscale8);
    const int w = gray.width(), h = gray.height();
    int counts[256] = {};
    for (int x = 0; x < w; ++x)
        ++counts[gray.constScanLine(0)[x]], ++counts[gray.constScanLine(h - 1)[x]];
    const int back = int(std::max_element(counts, counts + 256) - counts);
    QList<bool> blank(w);
    for (int x = 0; x < w; ++x) {
        int n = 0;
        // The middle of the box: it is grown around the text, into the
        // lines above and below.
        for (int y = h / 4; y < h - h / 4; ++y)
            n += std::abs(int(gray.constScanLine(y)[x]) - back) > 80;
        blank[x] = n == 0;
    }
    // About the text's own height (the box is grown to some twice it).
    const int gap = std::max(4, int(h * 0.45));
    QList<QRect> out;
    int start = 0;
    while (start < w && blank[start])
        ++start;
    for (int x = start; x < w;) {
        if (!blank[x]) {
            ++x;
            continue;
        }
        int end = x;
        while (end < w && blank[end])
            ++end;
        if (end < w && end - x >= gap) {
            out.append(QRect(box.left() + start, box.top(), x - start, h));
            start = end;
        }
        x = end;
    }
    if (out.isEmpty())
        return {box};
    out.append(QRect(box.left() + start, box.top(), w - start, h));
    return out;
}

} // namespace

QList<QRect> LocalOcr::find(const QImage &image) const {
    if (image.isNull())
        return {};
    const double scale = std::min(1.0, double(kDetWidth) / image.width());
    const int w = round32(image.width() * scale), h = round32(image.height() * scale);
    const auto small = image.scaled(w, h, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    static const float mean[3] = {0.485f, 0.456f, 0.406f};
    static const float scaleBy[3] = {1 / 0.229f, 1 / 0.224f, 1 / 0.225f};
    const auto map = m_detector->run({{m_detector->inputs().at(0), onnx::Tensor::ofFloats({1, 3, h, w}, planes(small, mean, scaleBy))}}).at(0);
    if (map.shape.size() != 4 || map.shape[2] != h || map.shape[3] != w)
        throw Error(QStringLiteral("The text-finding model answered in an unexpected shape."));
    const float *p = map.floats.data();

    // Regions of likely text (8-connected), each scored by its mean and
    // grown by PaddleOCR's unclip distance (area x ratio / perimeter).
    std::vector<int> label(size_t(w) * h, 0);
    std::vector<int> stack;
    QList<QRect> out;
    int next = 0;
    const double back = 1.0 / scale;
    for (int start = 0; start < w * h; ++start) {
        if (label[start] || p[start] <= kThresh)
            continue;
        ++next;
        int x0 = w, y0 = h, x1 = -1, y1 = -1;
        double sum = 0;
        int count = 0;
        stack.assign(1, start);
        label[start] = next;
        while (!stack.empty()) {
            const int at = stack.back();
            stack.pop_back();
            const int x = at % w, y = at / w;
            x0 = std::min(x0, x), x1 = std::max(x1, x), y0 = std::min(y0, y), y1 = std::max(y1, y);
            sum += p[at];
            ++count;
            for (int dy = -1; dy <= 1; ++dy)
                for (int dx = -1; dx <= 1; ++dx) {
                    const int nx = x + dx, ny = y + dy;
                    if ((dx || dy) && nx >= 0 && ny >= 0 && nx < w && ny < h) {
                        const int n = ny * w + nx;
                        if (!label[n] && p[n] > kThresh) {
                            label[n] = next;
                            stack.push_back(n);
                        }
                    }
                }
        }
        const int bw = x1 - x0 + 1, bh = y1 - y0 + 1;
        if (std::min(bw, bh) < 3 || sum / count < kBoxThresh)
            continue;
        const double grow = double(bw) * bh * kUnclip / (2.0 * (bw + bh));
        QRectF box(x0 - grow, y0 - grow, bw + 2 * grow, bh + 2 * grow);
        box = QRectF(box.x() * back, box.y() * back, box.width() * back, box.height() * back);
        const auto found = box.toAlignedRect().intersected(image.rect());
        for (const auto &part : splitAtGaps(image, found))
            out.append(part);
    }
    return out;
}

namespace {

// A column of vertical writing (Japanese, Chinese) as a row of upright
// characters: the column cut where it is blank between characters, each
// piece set in a square cell, the cells side by side. Small kana and
// punctuation keep their own cells; a long run with no gap is cut in
// squares.
QImage stacked(const QImage &column) {
    const auto gray = column.convertToFormat(QImage::Format_Grayscale8);
    const int w = gray.width(), h = gray.height();
    // The background is the column's edges' commonest shade.
    int counts[256] = {};
    for (int y = 0; y < h; ++y) {
        const uchar *row = gray.constScanLine(y);
        ++counts[row[0]], ++counts[row[w - 1]];
    }
    const int back = int(std::max_element(counts, counts + 256) - counts);
    QList<int> ink(h);
    for (int y = 0; y < h; ++y) {
        const uchar *row = gray.constScanLine(y);
        int n = 0;
        for (int x = 0; x < w; ++x)
            n += std::abs(int(row[x]) - back) > 80;
        ink[y] = n;
    }
    // Pieces: runs of rows with ink.
    QList<std::pair<int, int>> pieces;
    for (int y = 0; y < h;) {
        while (y < h && ink[y] == 0)
            ++y;
        const int start = y;
        while (y < h && ink[y] > 0)
            ++y;
        if (y > start)
            pieces.append({start, y});
    }
    // Over-long runs (characters touching) cut into squares.
    QList<std::pair<int, int>> cells;
    for (const auto &[a, b] : std::as_const(pieces)) {
        const int n = std::max(1, int(std::lround(double(b - a) / w)));
        for (int i = 0; i < n; ++i)
            cells.append({a + (b - a) * i / n, a + (b - a) * (i + 1) / n});
    }
    if (cells.isEmpty())
        return {};
    QImage out(w * int(cells.size()), w, QImage::Format_RGB32);
    out.fill(qRgb(back, back, back));
    QPainter painter(&out);
    for (int i = 0; i < cells.size(); ++i) {
        const auto [a, b] = cells[i];
        const int height = std::min(w, b - a);
        // Centred in its cell: a small kana stays small.
        painter.drawImage(QPoint(i * w, (w - height) / 2), column, QRect(0, a + (b - a - height) / 2, w, height));
    }
    return out;
}

} // namespace

QString LocalOcr::read(const QImage &line, double *score) const {
    if (score)
        *score = 0;
    if (line.isNull() || line.height() < 2)
        return {};
    if (line.height() < line.width() * 1.5)
        return readLying(line, score);
    // A column: turned to lie down, as PaddleOCR does, and its characters
    // set upright in a row; what the reader is surer of. Turned, small kana
    // and the long-vowel mark are often lost; upright, the mark stands as
    // a bar.
    double turnedScore = 0, uprightScore = 0;
    const auto turned = readLying(line.transformed(QTransform().rotate(-90)), &turnedScore);
    const auto row = stacked(line);
    auto upright = row.isNull() ? QString() : readLying(row, &uprightScore);
    upright.replace(QRegularExpression(QStringLiteral("[|｜丨l1I](?=\\S)|(?<=\\S)[|｜丨l1I]")), QStringLiteral("ー"));
    const bool useUpright = !upright.isEmpty() && uprightScore > turnedScore;
    if (score)
        *score = useUpright ? uprightScore : turnedScore;
    return useUpright ? upright : turned;
}

QString LocalOcr::readLying(const QImage &line, double *score) const {
    if (score)
        *score = 0;
    if (line.isNull() || line.height() < 2)
        return {};
    auto crop = line;
    const int width = std::clamp(int(std::ceil(double(kLineHeight) * crop.width() / crop.height())), 8, 3200);
    crop = crop.scaled(width, kLineHeight, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    static const float mean[3] = {0.5f, 0.5f, 0.5f};
    static const float scaleBy[3] = {2.f, 2.f, 2.f};
    const auto scores = m_recognizer->run({{m_recognizer->inputs().at(0), onnx::Tensor::ofFloats({1, 3, kLineHeight, width}, planes(crop, mean, scaleBy))}}).at(0);
    if (scores.shape.size() != 3)
        throw Error(QStringLiteral("The text-reading model answered in an unexpected shape."));
    // CTC: the best class at each step; 0 is "nothing", repeats are one.
    const auto steps = scores.shape[1], classes = scores.shape[2];
    QString text;
    int64_t last = 0;
    double sum = 0;
    int count = 0;
    for (int64_t t = 0; t < steps; ++t) {
        const float *row = scores.floats.data() + t * classes;
        const auto best = int64_t(std::max_element(row, row + classes) - row);
        if (best != 0 && best != last) {
            // After the dictionary comes the space.
            text += best - 1 < m_characters.size() ? m_characters[best - 1] : QStringLiteral(" ");
            sum += row[best];
            ++count;
        }
        last = best;
    }
    if (score && count)
        *score = sum / count;
    return text.simplified();
}

QList<TextLine> LocalOcr::lines(const QImage &image) const {
    QList<TextLine> out;
    for (const auto &box : find(image)) {
        double score = 0;
        const auto text = read(image.copy(box), &score);
        if (!text.isEmpty())
            out.append({QRectF(box), text, score});
    }
    return out;
}

} // namespace sc::translation
