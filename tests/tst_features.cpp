// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
#include "core/ChapterMerge.h"
#include "core/DiscordActivity.h"
#include "core/NovelUpdates.h"
#include "core/Task.h"
#include "app/SourceFilter.h"
#include "app/TrackerRules.h"
#include "core/SubtitleConvert.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QTest>
#include <QUrlQuery>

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
        // A single: its title is not said a second time.
        for (const auto *album : {"", "idol"}) {
            auto single = song;
            single["album"] = album;
            const auto card = sc::discord::activity(single, false)["assets"].toObject();
            QVERIFY(!card.contains("large_text"));
            QVERIFY(card.contains("large_image"));
        }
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
    void discordOnAndroidGetsNameAndLogo() {
        const QString logo = QStringLiteral("https://scancore.onl/apple-touch-icon.png"), cover = QStringLiteral("https://s4.anilist.co/a.jpg");
        QVariantMap book{{"media", "comic"}, {"title", "Lookism"}, {"unit", "Chapter 7"}, {"cover", cover}};
        const auto computer = sc::discord::activity(book, false);
        QVERIFY(!computer.contains("name"));
        auto phone = sc::discord::forAndroid(computer);
        QCOMPARE(phone["name"].toString(), "SCANCORE");
        QCOMPARE(phone["details"], computer["details"]);
        QCOMPARE(inside(phone, "assets", "large_image").toString(), cover);
        QCOMPARE(inside(phone, "assets", "small_image").toString(), logo);
        // Kept private: the logo is the large picture.
        phone = sc::discord::forAndroid(sc::discord::activity(book, true));
        QCOMPARE(inside(phone, "assets", "large_image").toString(), logo);
        QVERIFY(!phone["assets"].toObject().contains("small_image"));
        // Nothing to show stays nothing.
        QVERIFY(sc::discord::forAndroid({}).isEmpty());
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

    // Novel Updates names releases, and keeps the one read last.
    void novelUpdatesNames() {
        using novelupdates::placeOf;
        const auto is = [](const char *name, int volume, double from, double to, int part = 0) {
            const auto place = placeOf(QString::fromUtf8(name));
            return place.volume == volume && place.from == from && place.to == to && place.part == part;
        };
        QVERIFY(is("c12", 0, 12, 12));
        QVERIFY(is("v2c5", 2, 5, 5));
        QVERIFY(is("v2 c5.5", 2, 5.5, 5.5));
        QVERIFY(is("c100-101", 0, 100, 101));
        QVERIFY(is("c100-c104", 0, 100, 104));
        QVERIFY(is("c12 part2", 0, 12, 12, 2));
        QVERIFY(is("Volume 3 Chapter 7", 3, 7, 7));
        for (const char *name : {"prologue", "v3 afterword", "SS2", "arc 3", ""})
            QVERIFY2(!placeOf(QString::fromUtf8(name)).valid(), name);
    }
    void novelUpdatesReleases() {
        const auto html = [](const QStringList &names) {
            QString out = QStringLiteral("<ol class='sp_chp'>");
            // Newest first, each with the chapter's page and the release.
            for (int i = int(names.size()); i > 0; --i)
                out += QStringLiteral("<li class='sp_li_chp'><a href='//www.novelupdates.com/series/x/'><i></i></a>"
                                      "<a href='//www.novelupdates.com/extnu/%1/' data-id='%1'><span title='%2'>%2</span></a></li>").arg(1000 + i).arg(names[i - 1]);
            return (out + QStringLiteral("</ol>")).toUtf8();
        };
        const auto at = [](const QList<novelupdates::Release> &all, int progress) {
            const auto found = novelupdates::releaseFor(all, progress);
            return found ? found->name : QString();
        };
        const auto plain = novelupdates::releasesIn(html({"prologue", "c1", "c2", "c3 part1", "c3 part2", "c4-5", "c6"}));
        QCOMPARE(plain.size(), 7);
        QCOMPARE(plain[0].id, 1007);
        QCOMPARE(at(plain, 0), QString());
        QCOMPARE(at(plain, 2), QStringLiteral("c2"));
        QCOMPARE(at(plain, 3), QStringLiteral("c3 part2"));
        // (The second half of a double chapter is not read yet.)
        QCOMPARE(at(plain, 4), QStringLiteral("c3 part2"));
        QCOMPARE(at(plain, 5), QStringLiteral("c4-5"));
        QCOMPARE(at(plain, 90), QStringLiteral("c6"));
        // Volumes whose chapters run on, and ones that start anew.
        const auto on = novelupdates::releasesIn(html({"v1c1", "v1c2", "v2c3", "v2c4"}));
        QVERIFY(!novelupdates::restarts(on));
        QCOMPARE(at(on, 3), QStringLiteral("v2c3"));
        const auto anew = novelupdates::releasesIn(html({"v1c1", "v1c2", "v1c3", "v2c1", "v2c2", "v3c1"}));
        QVERIFY(novelupdates::restarts(anew));
        QCOMPARE(at(anew, 3), QStringLiteral("v1c3"));
        QCOMPARE(at(anew, 5), QStringLiteral("v2c2"));
        QCOMPARE(at(anew, 9), QStringLiteral("v3c1"));
        // The site is behind the reader's source: nothing to tick.
        QCOMPARE(at(novelupdates::releasesIn(html({"c500", "c501"})), 12), QString());
        QVERIFY(novelupdates::releasesIn("0").isEmpty());
    }
    void novelUpdatesReadingList() {
        // The site in small: its lists, and what was asked of it.
        struct Site {
            QMap<int, QMap<int, QString>> lists{{0, {{11, "c3"}}}, {1, {}}, {2, {{22, ""}}}, {5, {{55, "v2c4"}}}};
            QMap<int, QString> names{{0, "Reading"}, {1, "Completed"}, {2, "Plan to Read"}, {5, "On Hold"}};
            QStringList asked;
            bool signedIn = true, deaf = false;
            QByteArray answer(const QString &path, const novelupdates::Account::Form &form) {
                const auto number = [&path](const char *key) {
                    return QUrlQuery(QUrl(path).query()).queryItemValue(QLatin1String(key)).toInt();
                };
                asked.append(path.section('?', 0, 0) + (form.isEmpty() ? QString() : QStringLiteral(":") + form.last().second));
                if (path.startsWith("/reading-list/")) {
                    if (!signedIn)
                        return "<p>You must be logged in to use this feature.</p>";
                    QString out = QStringLiteral("<div id='cssmenu'><ul>");
                    for (auto it = names.cbegin(); it != names.cend(); ++it)
                        out += QStringLiteral("<li><a href='https://www.novelupdates.com/reading-list/?list=%1'>%2</a></li>").arg(it.key()).arg(it.value());
                    out += QStringLiteral("</ul></div><table>");
                    const auto rows = lists.value(number("list"));
                    for (auto it = rows.cbegin(); it != rows.cend(); ++it)
                        out += QStringLiteral("<tr class='rl_links' data-sid='%1'><td><input type='checkbox'></td><td><a href='/series/n%1/'>Novel %1</a></td>"
                                              "<td><a href='/extnu/9/'>%2</a></td><td><a href='/extnu/10/'>c9</a></td></tr>").arg(it.key()).arg(it.value());
                    return (out + QStringLiteral("</table>")).toUtf8();
                }
                if (path.startsWith("/wp-admin/")) {
                    if (!signedIn)
                        return "0";
                    QString out;
                    for (int i = 9; i > 0; --i)
                        out += QStringLiteral("<li class='sp_li_chp'><a href='#'></a><a href='//www.novelupdates.com/extnu/%1/'>c%1</a></li>").arg(i);
                    return out.toUtf8();
                }
                if (deaf)
                    return {};
                const int sid = number("sid");
                if (path.startsWith("/updatelist.php")) {
                    QString was;
                    for (auto &rows : lists)
                        was += rows.take(sid);
                    lists[number("lid")].insert(sid, was);
                } else if (path.startsWith("/readinglist_update.php")) {
                    for (auto &rows : lists)
                        if (rows.contains(sid))
                            rows[sid] = QStringLiteral("c%1").arg(number("rid"));
                    // It may send on to a page that is not for apps.
                    throw Error(QStringLiteral("403"), 403);
                }
                return {};
            }
        } site;
        novelupdates::Account account([&site](const QString &path, const novelupdates::Account::Form &form) { return site.answer(path, form); });
        QVERIFY(account.signedIn());
        // Further on: ticked where it is.
        account.read(11, 5);
        QCOMPARE(site.lists[0][11], QStringLiteral("c5"));
        // Not back, and nothing is asked twice within a few minutes.
        site.asked.clear();
        account.read(11, 4);
        QCOMPARE(site.lists[0][11], QStringLiteral("c5"));
        QCOMPARE(site.asked, QStringList());
        // Planned, or on no list: being read now. On hold stays there.
        account.read(22, 1);
        QVERIFY(!site.lists[2].contains(22));
        QCOMPARE(site.lists[0][22], QStringLiteral("c1"));
        account.read(33, 7);
        QCOMPARE(site.lists[0][33], QStringLiteral("c7"));
        account.read(55, 9);
        QCOMPARE(site.lists[5][55], QStringLiteral("c9"));
        const auto standings = account.standings({11, 22, 33, 55, 66});
        QCOMPARE(standings, (QHash<qint64, int>{{11, 5}, {22, 1}, {33, 7}, {55, 9}}));
        // It says so when the site did not take it.
        site.deaf = true;
        QVERIFY_THROWS_EXCEPTION(Error, account.read(11, 8));
        // Signed out.
        site.signedIn = false;
        novelupdates::Account other([&site](const QString &path, const novelupdates::Account::Form &form) { return site.answer(path, form); });
        try {
            other.read(11, 9);
            QFAIL("read though signed out");
        } catch (const Error &e) {
            QCOMPARE(e.status(), 401);
        }
        QCOMPARE(novelupdates::nameIn("Some%20Reader%7C1790000000%7Ctoken%7Chash"), QStringLiteral("Some Reader"));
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
