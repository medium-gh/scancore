// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
#include "core/ChapterMerge.h"
#include "core/DiscordActivity.h"
#include "app/SourceFilter.h"
#include "app/TrackerRules.h"
#include "core/SubtitleConvert.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QTest>

using namespace sc;

class FeatureTests : public QObject {
    Q_OBJECT

    static QJsonValue inside(const QJsonObject &o, const char *part, const char *key) { return o.value(QLatin1String(part)).toObject().value(QLatin1String(key)); }
private slots:
    void discordShowsTheSong() {
        const QVariantMap song{{"media", "music"}, {"title", "Idol"}, {"unit", "YOASOBI"}, {"album", "Idol (Single)"},
                               {"cover", "https://lh3.googleusercontent.com/abc=w120-h120-l90-rj"}, {"link", "https://music.youtube.com/watch?v=ZRtdQ81jPUQ"},
                               {"start", 1000000LL}, {"end", 1213000LL}};
        const auto a = sc::discord::activity(song, false);
        QCOMPARE(a["type"].toInt(), 2);
        QCOMPARE(a["details"].toString(), "Idol");
        QCOMPARE(a["state"].toString(), "YOASOBI");
        QCOMPARE(a["status_display_type"].toInt(), 2);
        QCOMPARE(inside(a, "timestamps", "start").toInteger(), 1000000);
        QCOMPARE(inside(a, "timestamps", "end").toInteger(), 1213000);
        QCOMPARE(inside(a, "assets", "large_image").toString(), "https://lh3.googleusercontent.com/abc=w512-h512-l90-rj");
        QCOMPARE(inside(a, "assets", "large_text").toString(), "Idol (Single)");
        QCOMPARE(inside(a, "assets", "small_image").toString(), "logo");
        QCOMPARE(a["buttons"].toArray().size(), 2);
        QCOMPARE(a["buttons"].toArray()[0].toObject()["url"].toString(), "https://music.youtube.com/watch?v=ZRtdQ81jPUQ");
        // Kept private: nothing of it is left, the cover and links neither.
        const auto hidden = QJsonDocument(sc::discord::activity(song, true)).toJson();
        for (const auto *word : {"Idol", "YOASOBI", "googleusercontent", "youtube"})
            QVERIFY2(!hidden.contains(word), word);
        QVERIFY(hidden.contains("Listening to music"));
    }
    void discordShowsVideosAndBooks() {
        QVariantMap show{{"media", "anime"}, {"title", "Frieren"}, {"unit", "Episode 5"}, {"start", 5000LL}, {"end", 9000LL}, {"paused", true}};
        auto a = sc::discord::activity(show, false);
        QCOMPARE(a["type"].toInt(), 3);
        QCOMPARE(a["state"].toString(), QString::fromUtf8("Episode 5 · Paused"));
        QVERIFY(!a.contains("timestamps"));
        show["paused"] = false;
        QCOMPARE(inside(sc::discord::activity(show, false), "timestamps", "end").toInteger(), 9000);
        // A source's own cover stays on the device; a book has no end.
        const QVariantMap book{{"media", "novel"}, {"title", "X"}, {"cover", "https://some.site/cover.jpg"}, {"start", 5000LL}};
        a = sc::discord::activity(book, false);
        QCOMPARE(a["type"].toInt(), 0);
        QVERIFY(a["details"].toString().size() >= 2);
        QVERIFY(!a.contains("state"));
        QCOMPARE(inside(a, "assets", "large_image").toString(), "logo");
        QVERIFY(!a["timestamps"].toObject().contains("end"));
        QVERIFY(sc::discord::activity({{"title", QString(300, 'a')}}, false)["details"].toString().size() <= 128);
        for (const auto *no : {"http://s4.anilist.co/a.jpg", "https://evilanilist.co/a.jpg", "https://anilist.co.evil.com/a.jpg", "file:///c:/a.jpg", ""})
            QVERIFY2(sc::discord::publicCover(no).isEmpty(), no);
        QCOMPARE(sc::discord::publicCover("https://s4.anilist.co/a.jpg"), "https://s4.anilist.co/a.jpg");
    }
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

    // Lists as the services answer (the shapes their public lists have).
    void trackersBringProgressBack() {
        const auto json = [](const char *text) { return QJsonDocument::fromJson(text); };
        tracking::Standings ani, mal, kitsu, shiki, bangumi;
        tracking::anilistStandings(json(R"({"Page":{"media":[{"id":30013,"mediaListEntry":{"progress":1100,"updatedAt":1700000000}},{"id":5,"mediaListEntry":null}]}})").object(), ani);
        QCOMPARE(ani.size(), 1);
        QCOMPARE(ani.value("30013").progress, 1100);
        QCOMPARE(ani.value("30013").at, 1700000000);
        tracking::malStandings(json(R"({"data":[{"node":{"id":68},"list_status":{"num_chapters_read":14,"updated_at":"2008-10-13T06:44:37+00:00"}},)"
                                    R"({"node":{"id":48},"list_status":{"num_episodes_watched":26,"updated_at":"2007-03-07T17:49:39+00:00"}}]})").object(), mal);
        QCOMPARE(mal.value("68").progress, 14);
        QCOMPARE(mal.value("48").progress, 26);
        QCOMPARE(mal.value("68").at, 1223880277);
        tracking::kitsuStandings(json(R"({"data":[{"attributes":{"progress":144,"updatedAt":"2023-08-22T02:49:35.031Z","progressedAt":"2018-10-09T06:49:09.810Z"},)"
                                      R"("relationships":{"manga":{"data":{"type":"manga","id":"7176"}}}}]})").object(), "manga", kitsu);
        QCOMPARE(kitsu.value("7176").progress, 144);
        QCOMPARE(kitsu.value("7176").at, 1539067749);
        tracking::shikimoriStandings(json(R"([{"target_id":202,"target_type":"Anime","episodes":4,"chapters":0,"updated_at":"2010-11-17T20:53:09.000+03:00"}])").array(), shiki);
        QCOMPARE(shiki.value("202").progress, 4);
        tracking::bangumiStandings(json(R"([{"subject_id":557818,"ep_status":3,"updated_at":"2026-10-31T21:38:53+08:00"}])").array(), bangumi);
        QCOMPARE(bangumi.value("557818").progress, 3);

        // Up to there and no further, without what is finished already, what
        // the source took away and what has no number.
        const auto unit = [](const char *key, const char *number, bool removed = false) {
            return QVariant(QVariantMap{{"key", key}, {"number", number}, {"removed", removed}});
        };
        const QVariantList units{unit("a", "1"), unit("b", "2"), unit("c", "2.5"), unit("d", "3"), unit("e", "3.5"), unit("f", ""), unit("g", "2", true)};
        QStringList keys;
        for (const auto &u : tracking::unitsUpTo(units, {"a"}, 3))
            keys.append(u.toMap().value("key").toString());
        QCOMPARE(keys, (QStringList{"b", "c", "d"}));
        QVERIFY(tracking::unitsUpTo(units, {}, 0).isEmpty());
    }

    // Caught up with a series still coming out stays "reading" there.
    void trackersKeepOngoingSeriesOpen() {
        const QJsonObject ongoing{{"status", "releasing"}, {"total_chapters", "1202"}};
        const QJsonObject ended{{"status", "completed"}, {"total_chapters", "75"}};
        QCOMPARE(tracking::mangabakaChange({}, ongoing, 1202), (QJsonObject{{"progress_chapter", 1202}, {"state", "reading"}}));
        QCOMPARE(tracking::mangabakaChange({}, ended, 75), (QJsonObject{{"progress_chapter", 75}, {"state", "completed"}}));
        QCOMPARE(tracking::mangabakaChange({}, ended, 74), (QJsonObject{{"progress_chapter", 74}, {"state", "reading"}}));
        // Never back, and a state the reader chose stays.
        QVERIFY(tracking::mangabakaChange({{"progress_chapter", 80}, {"state", "reading"}}, ongoing, 80).isEmpty());
        QCOMPARE(tracking::mangabakaChange({{"progress_chapter", 3}, {"state", "paused"}}, ongoing, 4), (QJsonObject{{"progress_chapter", 4}}));
        QCOMPARE(tracking::mangabakaChange({{"progress_chapter", QJsonValue()}, {"state", "plan_to_read"}}, ongoing, 1),
                 (QJsonObject{{"progress_chapter", 1}, {"state", "reading"}}));
        QCOMPARE(tracking::novelListStatus(QString(), {{"status", "ONGOING"}, {"chapter_count", 3125}}, 3125), QStringLiteral("IN_PROGRESS"));
        QCOMPARE(tracking::novelListStatus(QString(), {{"status", "COMPLETED"}, {"chapter_count", 100}}, 100), QStringLiteral("COMPLETED"));
        QCOMPARE(tracking::novelListStatus(QStringLiteral("COMPLETED"), {}, 5), QStringLiteral("COMPLETED"));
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
