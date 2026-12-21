// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
#include "core/ChapterMerge.h"
#include "app/SourceFilter.h"
#include "core/SubtitleConvert.h"

#include <QTest>

using namespace sc;

class FeatureTests : public QObject {
    Q_OBJECT

private slots:
    void convertsVttAndAssToSrt() {
        const QByteArray vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:02.500\nHello\n";
        const auto srt = subs::toSrt(vtt);
        QVERIFY(srt.contains("00:00:01,000 --> 00:00:02,500"));
        QVERIFY(srt.contains("Hello"));
        QVERIFY(subs::toSrt(vtt, 3).isEmpty());
        QVERIFY(subs::toSrt(vtt, 1.5).contains("00:00:00,000 --> 00:00:01,000"));
        QCOMPARE(subs::toSrt(vtt + "\n" + vtt).count("Hello"), 1);
        const QByteArray ass = "[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
                               "Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\i1}Hi\\Nthere\n";
        const auto fromAss = subs::toSrt(ass);
        QVERIFY(fromAss.contains("00:00:01,000 --> 00:00:02,000"));
        QVERIFY(fromAss.contains("Hi"));
        QVERIFY(fromAss.contains("there"));
        QVERIFY(!fromAss.contains("{\\i1}"));
    }

    void mergesChapterGaps() {
        const QVariantList lists{
            QVariantMap{{"source", "a"},
                        {"chapters", QVariantList{QVariantMap{{"number", "1"}, {"url", "a1"}, {"title", "One"}},
                                                  QVariantMap{{"number", "3"}, {"url", "a3"}, {"title", "Three"}}}}},
            QVariantMap{{"source", "b"},
                        {"chapters", QVariantList{QVariantMap{{"number", "2"}, {"url", "b2"}, {"title", "Two"}},
                                                  QVariantMap{{"number", "3"}, {"url", "b3"}, {"title", "Three b"}}}}}};
        const auto merged = chapters::merge(lists);
        QCOMPARE(merged.size(), 3);
        QCOMPARE(merged[0].toMap().value("number").toString(), QStringLiteral("1"));
        QCOMPARE(merged[1].toMap().value("url").toString(), QStringLiteral("b2"));
        QCOMPARE(merged[2].toMap().value("alternates").toList().size(), 1);
        const auto next = merged[2].toMap().value("alternates").toList().first().toMap();
        QCOMPARE(next.value("url").toString(), QStringLiteral("b3"));
        QCOMPARE(merged[2].toMap().value("url").toString(), QStringLiteral("a3"));
    }

    void exactTitlesOnly() {
        const QVariantMap title{{"title", "One Piece"}, {"author", "Oda"}};
        const QVariantMap original{{"title", "One Piece"}, {"url", "CzcseUMi"}};
        const QVariantMap other{{"title", "One Piece"}, {"url", "KZivrszU"}};
        const QVariantMap color{{"title", "One Piece (Official Colored)"}, {"url", "zR0mNTfC"}};
        const QVariantMap side{{"title", "One Piece Party"}, {"url", "1Tt0YopQ"}};
        QVERIFY(chapters::uniqueMatch(title, {color, side}).isEmpty());
        QVERIFY(chapters::uniqueMatch(title, {original, color, other}).isEmpty());
        QCOMPARE(chapters::uniqueMatch(title, {side, color, original, original}), QStringLiteral("CzcseUMi"));
        auto conflict = original;
        conflict.insert("author", "Someone else");
        QVERIFY(chapters::uniqueMatch(title, {conflict}).isEmpty());
    }

    void onlyCompatibleCopies() {
        auto row = [](QString n, QString url, QString title = {}) {
            return QVariantMap{{"number", n}, {"url", url}, {"key", url}, {"title", title}};
        };
        const QVariantList original{row("1", "a1"), row("1.5", "a15"), row("3", "a3"), row("3", "a3b")};
        auto combine = [](QVariantList a, QVariantList b) {
            return chapters::merge({QVariantMap{{"chapters", a}}, QVariantMap{{"chapters", b}}});
        };
        QCOMPARE(combine(original, {row("1", "b1", "Volume 2 Chapter 1"), row("2", "b2")}), original);
        QCOMPARE(combine(original, {row("1", "b1", "Extra 1"), row("2", "b2")}), original);
        QCOMPARE(combine(original, {row("1", "b1"), row("2", "b2"), row("1", "x")}), original);
        const auto merged = combine(original, {row("01.50", "b15"), row("2", "b2"), row("3a", "b3"), row("4", "b4")});
        QCOMPARE(merged.size(), 5);
        QCOMPARE(merged[1].toMap().value("key").toString(), QStringLiteral("a15"));
        QCOMPARE(merged[1].toMap().value("alternates").toList().size(), 1);
        QCOMPARE(merged[2].toMap().value("key").toString(), QStringLiteral("b2"));
        QCOMPARE(merged[3], original[2]);
        QCOMPARE(merged[4], original[3]);
    }

    void sourceVisibility() {
        const SourceFilter only{{{"x", "Hidden"}}, true, false};
        QVERIFY(!only.allows("x", "en"));
        QVERIFY(only.allows("y", "en-US"));
        QVERIFY(only.allows("y", "EN_gb"));
        QVERIFY(!only.allows("y", "ja"));
        QVERIFY(!only.allows("y", "*"));
        QVERIFY(only.allows("local", "*"));
        QVERIFY(!only.allows("y", "en", true));
        auto enabled = only;
        enabled.adult = true;
        QVERIFY(enabled.allows("y", "en", true));
        const auto key = only.searchKey("test", "all", "en", "", 0, 0);
        QVERIFY(key != enabled.searchKey("test", "all", "en", "", 0, 0));
        QVERIFY(key != only.searchKey("test", "all", "en", "", 0, 1));
        QVERIFY(key != only.searchKey("test", "all", "en", "", 1, 0));
    }

    void shortVttAndMalformedAss() {
        const auto srt = subs::toSrt("WEBVTT\n\n01:03.250 --> 01:05.000 align:start\nA, B\n");
        QVERIFY(srt.contains("00:01:03,250 --> 00:01:05,000"));
        QVERIFY(srt.contains("A, B"));
        QVERIFY(subs::toSrt("[Events]\nFormat: Start\nDialogue: 1\n").isEmpty());
    }
};

QTEST_GUILESS_MAIN(FeatureTests)
#include "tst_features.moc"
