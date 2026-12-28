#include "core/LiveLines.h"
#include "core/SubtitleSync.h"

#include <QtTest>

#include <cmath>
#include <random>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

using namespace sc;

class SubtitleSyncTest : public QObject {
    Q_OBJECT

private slots:
    // Lines read ahead of the picture: when each is on, what is asked for,
    // and that nothing is asked twice.
    void linesReadAhead() {
        LiveLines lines;
        // [2, 4] A, [3, 6] B over it, [9, 10] A again, looked at every quarter.
        for (double t = 0; t < 12; t += 0.25) {
            const bool a = t >= 2 && t < 4, b = t >= 3 && t < 6, again = t >= 9.1 && t < 10;
            const QStringList on = QStringList{} << (a || again ? QStringList{"Wait!", "Wait!"} : QStringList()) << (b ? QStringList{"No."} : QStringList());
            lines.heard(t, 0.25, on.join('\n'), a ? 2 : b ? 3 : again ? 9.1 : -1, b ? 6 : a ? 4 : again ? 10 : -1);
        }
        lines.covered(0, 12);
        QCOMPARE(lines.knownUntil(5), 12.0);
        QCOMPARE(lines.knownUntil(20), 20.0);
        QCOMPARE(lines.at(1), QString());
        QCOMPARE(lines.at(2.1), QStringLiteral("Wait!"));
        QCOMPARE(lines.at(3.5), QStringLiteral("Wait!\nNo."));
        QCOMPARE(lines.at(5.5), QStringLiteral("No."));
        QCOMPARE(lines.at(7), QString());
        QCOMPARE(lines.at(9.15), QStringLiteral("Wait!"));
        QCOMPARE(lines.at(10), QString());
        // Far off and few of them: not yet.
        LiveLines later;
        later.heard(30, 0.25, "Later.", 30, 32);
        QVERIFY(later.ask(5).isEmpty());
        QCOMPARE(later.ask(25), QStringList{"Later."});
        const auto asked = lines.ask(0);
        QCOMPARE(asked, (QStringList{"Wait!", "Wait!\nNo.", "No."}));
        QVERIFY(lines.ask(0).isEmpty());
        lines.told(asked, {"Halt!", "Halt!\nNein.", ""});
        QCOMPARE(lines.at(3.5), QStringLiteral("Halt!\nNein."));
        QCOMPARE(lines.at(9.5), QStringLiteral("Halt!"));
        // (Without an answer as it is.)
        QCOMPARE(lines.at(5.5), QStringLiteral("No."));
        QCOMPARE(LiveLines::escaped("{\\b1}a\nb"), QStringLiteral("\\{\\\u2060b1}a\\Nb"));
    }

    void parsesEveryFormat() {
        const auto srt = subsync::parseCues("1\r\n00:00:01,500 --> 00:00:03,000\r\nHello\r\n\r\n2\r\n01:00:00,000 --> 01:00:02,250\r\nBye\r\n");
        QCOMPARE(srt.size(), 2);
        QCOMPARE(srt[0].first, 1.5);
        QCOMPARE(srt[1].second, 3602.25);
        const auto vtt = subsync::parseCues("WEBVTT\n\n00:05.000 --> 00:06.500 line:90%\nHi\n");
        QCOMPARE(vtt.size(), 1);
        QCOMPARE(vtt[0].second, 6.5);
        const auto ass = subsync::parseCues("[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
                                            "Dialogue: 0,0:00:10.50,0:00:12.00,Default,,0,0,0,,Hello, there\n");
        QCOMPARE(ass.size(), 1);
        QCOMPARE(ass[0].first, 10.5);
    }

    // Speech heard 1.73 s after its subtitle: the subtitles go 1.73 s later.
    void findsTheDelay() {
        const int rate = 16000;
        const double start = 600, length = 180, shift = 1.73;
        std::mt19937 random(7);
        std::normal_distribution<double> noise(0, 1);
        std::uniform_real_distribution<double> gap(0.8, 4), line(0.8, 3.5);
        QList<std::pair<double, double>> cues;
        for (double t = start - 30; t < start + length + 30;) {
            const double a = t + gap(random), b = a + line(random);
            cues.append({a, b});
            t = b;
        }
        std::vector<int16_t> samples(size_t(length * rate));
        for (size_t i = 0; i < samples.size(); ++i) {
            const double time = start + double(i) / rate;
            bool talking = false;
            for (const auto &[a, b] : cues)
                talking = talking || (time >= a + shift && time < b + shift);
            // Syllables: speech swells about four times a second.
            const double level = talking ? 6000 * (0.15 + std::abs(std::sin(2 * M_PI * 4 * time))) : 300;
            samples[i] = int16_t(std::clamp(noise(random) * level, -32000.0, 32000.0));
        }
        const auto match = subsync::alignSpeech(samples.data(), samples.size(), rate, start, cues);
        QVERIFY(match.has_value());
        QCOMPARE(match->speed, 1.0);
        QVERIFY2(std::abs(match->delay - shift) < 0.03, qPrintable(QString::number(match->delay)));
    }

    // Noise with no speech in it: no fit stands out.
    void refusesNoise() {
        std::mt19937 random(3);
        std::normal_distribution<double> noise(0, 2000);
        std::vector<int16_t> samples(16000 * 120);
        for (auto &s : samples)
            s = int16_t(noise(random));
                QList<std::pair<double, double>> cues;
        for (double t = 0; t < 120; t += 5)
            cues.append({t, t + 2});
        QVERIFY(!subsync::alignSpeech(samples.data(), samples.size(), 16000, 0, cues).has_value());
    }
};

QTEST_GUILESS_MAIN(SubtitleSyncTest)
#include "tst_subsync.moc"
