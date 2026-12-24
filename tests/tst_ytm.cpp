#include "app/Listens.h"
#include "app/Lyrics.h"
#include "app/YtMusic.h"
#include "core/Database.h"
#include "core/Http.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtTest>

using namespace sc;

namespace {

QJsonObject parse(const char *json) {
    return QJsonDocument::fromJson(json).object();
}

Response answer(const QJsonObject &o) {
    Response r;
    r.status = 200;
    r.body = QJsonDocument(o).toJson(QJsonDocument::Compact);
    return r;
}

} // namespace

#ifndef Q_MOC_RUN
#include "ytm_fixtures.h"
#endif

// YouTube Music: what its answers become, and which stream plays.
class YtmTest : public QObject {
    Q_OBJECT

    QTemporaryDir m_dir;

private slots:
    void initTestCase() {
        QVERIFY(m_dir.isValid());
        Database::open(m_dir.filePath(QStringLiteral("library.db")));
    }

    void cleanup() {
        Http::setTestHandler({});
        ytm::setSession({});
    }

    void signsRequests() {
        QCOMPARE(ytm::signature("A=1; SAPISID=abc/def; B=2", 1700000000), QByteArray("SAPISIDHASH 1700000000_523b01f033dd8ed738175261f406736fe239c73d"));
        // Every id the cookies hold signs; the third-party one stands in for the plain one.
        QCOMPARE(ytm::signature("__Secure-1PAPISID=one/1; __Secure-3PAPISID=abc/def", 1700000000),
                 QByteArray("SAPISIDHASH 1700000000_523b01f033dd8ed738175261f406736fe239c73d SAPISID1PHASH 1700000000_a1a4c69037a133943a06b5d679b5d9e21fa25bb1 SAPISID3PHASH 1700000000_523b01f033dd8ed738175261f406736fe239c73d"));
        QVERIFY(ytm::signature("NOTSAPISID=x; SID=y", 1700000000).isEmpty());
        QVERIFY(!ytm::holdsAccount("NOTSAPISID=x; SID=y"));
        QVERIFY(ytm::holdsAccount("SID=y; SAPISID=x"));
    }

    void readsThePage() {
        // Signed out, or before the ids are there: nothing yet.
        QVERIFY(!ytm::pageSession({}));
        QVERIFY(!ytm::pageSession(QString::fromUtf8(kPageOut)));
        QVERIFY(!ytm::pageSession(QString::fromUtf8(kPageEarly)));
        const auto own = ytm::pageSession(QString::fromUtf8(kPageOwn));
        QVERIFY(own);
        QCOMPARE(own->visitor, QStringLiteral("Cg=="));
        QVERIFY(own->channel.isEmpty());
        // A brand channel, and the text wrapped as an engine may do it.
        const auto brand = ytm::pageSession(QString::fromUtf8(kPageBrand));
        QVERIFY(brand);
        QCOMPARE(brand->channel, QStringLiteral("77"));
        QCOMPARE(brand->user, QStringLiteral("2"));
    }

    // Google's own cookies never go along, only those youtube.com set.
    void picksTheCookies() {
        const auto cookie = [](const char *name, const char *value, const char *domain, const char *path = "/") {
            QNetworkCookie c(name, value);
            c.setDomain(QString::fromLatin1(domain));
            c.setPath(QString::fromLatin1(path));
            return c;
        };
        QCOMPARE(ytm::cookieHeader({cookie("SAPISID", "a", ".youtube.com"), cookie("SID", "g", ".google.com"), cookie("X", "x", "music.youtube.com"),
                                    cookie("Y", "y", "accounts.youtube.com"), cookie("Z", "z", ".notyoutube.com"), cookie("P", "p", ".youtube.com", "/pair"),
                                    cookie("E", "", ".youtube.com")}),
                 QByteArray("SAPISID=a; X=x"));
    }

    // Global first, then the countries that have charts by their names.
    void chartsOfACountry() {
        QByteArray asked;
        Http::setTestHandler([&](const Request &r) -> std::optional<Response> {
            asked = r.body;
            return answer(parse(kCharts));
        });
        const auto page = ytm::open({{"browseId", "FEmusic_charts"}, {"kind", "page"}, {"country", "jp"}}, {});
        QVERIFY(asked.contains("\"JP\""));
        QCOMPARE(page.value("title").toString(), QStringLiteral("Charts"));
        QCOMPARE(page.value("place").toString(), QStringLiteral("JP"));
        QStringList places;
        for (const auto &v : page.value("places").toList())
            places.append(v.toMap().value("value").toString());
        QCOMPARE(places, QStringList({"ZZ", "IN", "JP"}));
        ytm::open({{"browseId", "FEmusic_charts"}, {"kind", "page"}}, {});
        QVERIFY(asked.contains("\"ZZ\""));
    }

    void findsTheVideo() {
        const auto clip = [](const char *id, const char *title, const char *by, bool official) {
            QVariantMap m{{"title", QString::fromUtf8(title)}, {"artists", QStringList{QString::fromUtf8(by)}}, {"raw", QVariantMap{{"videoId", id}}}};
            if (official)
                m.insert("official", true);
            return m;
        };
        const QVariantMap numb{{"title", "Numb"}, {"artists", QStringList{"Linkin Park"}}};
        QCOMPARE(ytm::videoAmong({clip("a", "Numb (Lyrics)", "Linkin Park", false), clip("b", "Linkin Park - Numb", "Somebody", false),
                                  clip("c", "Numb (Official Music Video)", "Linkin Park", true)}, numb), QStringLiteral("c"));
        QCOMPARE(ytm::videoAmong({clip("a", "Faint", "Linkin Park", true), clip("b", "Linkin Park - Numb [HD]", "Somebody", false)}, numb), QStringLiteral("b"));
        // Another song, another artist's, or a live one: none.
        QCOMPARE(ytm::videoAmong({clip("a", "Numb", "Marshmello", true), clip("b", "Numb / Encore", "Linkin Park", true),
                                  clip("c", "Numb (Live in Texas)", "Linkin Park", true)}, numb), QString());
        const QVariantMap guest{{"title", QString::fromUtf8("Bes\u00e1me (feat. Ana)")}, {"artists", QStringList{QString::fromUtf8("Caf\u00e9 Uno")}}};
        QCOMPARE(ytm::videoAmong({clip("a", "BESAME", "cafe uno", true)}, guest), QStringLiteral("a"));
    }

    void wordsHaveTheirTimes() {
        // LRC, its lines as ever and with times inside one.
        auto lines = lyrics::fromLrc("[00:12.50][01:00.00]Again\n[00:10.00]<00:10.00>Hello <00:10.60>there<00:11.20>\n[ar:Ann]\n");
        QCOMPARE(lines.size(), 3);
        auto line = lines.first().toMap();
        QCOMPARE(line.value("text").toString(), QStringLiteral("Hello there"));
        QCOMPARE(line.value("words").toList().size(), 2);
        QCOMPARE(line.value("words").toList().at(1).toMap().value("at").toDouble(), 10.6);
        QCOMPARE(line.value("words").toList().at(1).toMap().value("end").toDouble(), 11.2);
        QVERIFY(!lines.at(1).toMap().contains("words"));
        QCOMPARE(lines.at(2).toMap().value("time").toDouble(), 60.0);

        lines = lyrics::fromTtml(QString::fromUtf8(kTtml));
        QCOMPARE(lines.size(), 2);
        line = lines.first().toMap();
        QCOMPARE(line.value("text").toString(), QStringLiteral("Hold on (oh yeah)"));
        QCOMPARE(line.value("time").toDouble(), 21.5);
        QCOMPARE(line.value("latin").toString(), QStringLiteral("horudo on"));
        QString all;
        for (const auto &w : line.value("words").toList())
            all += w.toMap().value("text").toString();
        QCOMPARE(all, line.value("text").toString());
        QCOMPARE(line.value("words").toList().size(), 4);
        QCOMPARE(lines.last().toMap().value("time").toDouble(), 62.25);
        QCOMPARE(lines.last().toMap().value("text").toString(), QStringLiteral("One line, no words"));
        QVERIFY(lyrics::fromTtml("<tt><body>").isEmpty());

        // Packed as it comes, and the lines on who wrote it left out.
        const auto text = QString::fromUtf8(kKrc);
        auto body = qCompress(text.toUtf8()).mid(4);
        static constexpr uchar mask[]{64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105};
        for (qsizetype i = 0; i < body.size(); ++i)
            body[i] = static_cast<char>(static_cast<uchar>(body.at(i)) ^ mask[i % 16]);
        QCOMPARE(lyrics::unpackKrc("krc1" + body), text);
        QVERIFY(lyrics::unpackKrc("nothing").isEmpty());
        QString about;
        lines = lyrics::fromKrc(text, &about);
        QCOMPARE(about, QString::fromUtf8("\u541b\u306e\u6b4c"));
        QCOMPARE(lines.size(), 2);
        line = lines.first().toMap();
        QCOMPARE(line.value("text").toString(), QString::fromUtf8("\u541b\u306f \u6b4c\u3046"));
        QCOMPARE(line.value("time").toDouble(), 5.0);
        QCOMPARE(line.value("words").toList().size(), 4);
        // (Where the system can spell it.)
        if (line.contains("latin"))
            QCOMPARE(line.value("latin").toString(), QStringLiteral("kimiwa utau"));
    }

    void spellsOtherScripts() {
        const auto say = [](const char *text) { return lyrics::spellKorean(QString::fromUtf8(text)); };
        QCOMPARE(say("\uc0ac\ub791\ud574\uc694"), QStringLiteral("saranghaeyo"));
        QCOMPARE(say("\uc548\ub155\ud558\uc138\uc694"), QStringLiteral("annyeonghaseyo"));
        QCOMPARE(say("\uc88b\uc544\ud574"), QStringLiteral("joahae"));
        QCOMPARE(say("\uc88b\uace0"), QStringLiteral("joko"));
        QCOMPARE(say("\uac19\uc774"), QStringLiteral("gachi"));
        QCOMPARE(say("\ud55c\uad6d\ub9d0"), QStringLiteral("hangungmal"));
        QCOMPARE(say("\uc2e0\ub77c"), QStringLiteral("silla"));
        QCOMPARE(say("\ub208\ubb3c\uc774 oh"), QStringLiteral("nunmuri oh"));
        QVariantList lines{QVariantMap{{"text", "Hello"}}, QVariantMap{{"text", QString::fromUtf8("\uc0ac\ub791")}}};
        lyrics::spell(lines);
        QVERIFY(!lines.first().toMap().contains("latin"));
        QCOMPARE(lines.last().toMap().value("latin").toString(), QStringLiteral("sarang"));
        // Kanji whose readings nobody gave stay as they are.
        lines = {QVariantMap{{"text", QString::fromUtf8("\u541b\u306e\u6b4c")}}};
        lyrics::spell(lines);
        QVERIFY(!lines.first().toMap().contains("latin"));
    }

    void looksForWordsFirst() {
        QStringList asked;
        Http::setTestHandler([&](const Request &r) -> std::optional<Response> {
            const auto host = r.url.host();
            asked.append(host);
            if (host == QLatin1String("lyrics-api.boidu.dev"))
                return answer({{"ttml", QString::fromUtf8(kTtml)}});
            return answer({});
        });
        auto found = lyrics::wordByWord("Hold On (Official Video)", "Ann", 187);
        QCOMPARE(found.value("lines").toList().size(), 2);
        QCOMPARE(asked, QStringList{"lyrics-api.boidu.dev"});
        // Another cut of it, minutes longer, is not the song.
        found = lyrics::wordByWord("Hold On", "Ann", 260);
        QVERIFY(found.isEmpty());
        QVERIFY(asked.contains("lyrics.kugou.com"));
        Http::setTestHandler([](const Request &) -> std::optional<Response> { return answer({}); });
        QVERIFY(lyrics::wordByWord("", "Ann", 187).isEmpty());
    }

    void tellsWhatWasPlayed() {
        const QVariantMap song{{"title", "Ann Example - A Song (Official Video)"}, {"artists", QStringList{"Ann Example", "Bo"}}, {"isVideo", true}, {"duration", 200.4}};
        const auto line = listens::lineOf(song, 0);
        QCOMPARE(line.value("title").toString(), QStringLiteral("A Song"));
        QCOMPARE(line.value("artist").toString(), QStringLiteral("Ann Example"));
        QCOMPARE(line.value("length").toInt(), 200);
        QVERIFY(listens::lineOf({{"title", "Alone"}}, 100).isEmpty());
        auto told = line;
        told.insert("at", 1700000000);
        const auto body = QJsonDocument::fromJson(listens::listenBrainzBody("single", {told})).object();
        QCOMPARE(body.value("listen_type").toString(), QStringLiteral("single"));
        const auto listen = body.value("payload").toArray().at(0).toObject();
        QCOMPARE(listen.value("listened_at").toInteger(), 1700000000);
        QCOMPARE(listen.value("track_metadata").toObject().value("artist_name").toString(), QStringLiteral("Ann Example, Bo"));
        QVERIFY(!QJsonDocument::fromJson(listens::listenBrainzBody("playing_now", {told})).object().value("payload").toArray().at(0).toObject().contains("listened_at"));
        // The example of Last.fm's own pages: fields by name, then the secret.
        const auto form = listens::signedForm({{"token", "xxxxxxx"}, {"method", "auth.getSession"}, {"api_key", "xxxxxxxxxx"}}, "mysecret");
        QCOMPARE(form.last().first, QStringLiteral("api_sig"));
        QCOMPARE(form.last().second, QString::fromLatin1(QCryptographicHash::hash("api_keyxxxxxxxxxxmethodauth.getSessiontokenxxxxxxxmysecret", QCryptographicHash::Md5).toHex()));
    }

    void namesTheAccount() {
        Http::setTestHandler([](const Request &) -> std::optional<Response> {
            return answer(parse(kAccountMenu));
        });
        const auto who = ytm::account();
        QCOMPARE(who.value("name").toString(), QStringLiteral("Ann Example"));
        QCOMPARE(who.value("handle").toString(), QStringLiteral("@ann"));
        QCOMPARE(who.value("picture").toString(), QStringLiteral("https://yt3.ggpht.com/l"));
        // Signed out, the menu has nobody in it.
        Http::setTestHandler([](const Request &) -> std::optional<Response> { return answer({}); });
        QVERIFY_THROWS_EXCEPTION(Error, ytm::account());
    }

    void songRows() {
        // A search row: "Song • Artist & Artist • Album • 3:24".
        const auto row = parse(kFixture0);
        const auto song = ytm::itemOf(row);
        QCOMPARE(song.value("kind").toString(), QStringLiteral("song"));
        QCOMPARE(song.value("id").toString(), QStringLiteral(":ytm|7wtfhZwyrcc"));
        QCOMPARE(song.value("artists").toStringList(), (QStringList{QStringLiteral("Imagine Dragons"), QStringLiteral("Lil Wayne")}));
        QCOMPARE(song.value("artistLinks").toList().first().toMap().value("id").toString(), QStringLiteral("UC0aXrjVxG5pZr99v77wZdPQ"));
        QCOMPARE(song.value("album").toString(), QStringLiteral("Evolve"));
        QCOMPARE(song.value("albumId").toString(), QStringLiteral("MPREb_q16Gzaa1WK8"));
        QCOMPARE(song.value("duration").toDouble(), 204.0);
        QCOMPARE(song.value("isVideo").toBool(), false);
        // Covers are asked for big enough to fill a tile.
        QVERIFY(song.value("cover").toString().endsWith(QStringLiteral("=w544-h544-l90-rj")));
        QCOMPARE(song.value("source").toString(), ytm::Key);
    }

    void albumTracksBorrowTheAlbum() {
        // An album's track: no artist or cover of its own.
        const auto row = parse(kFixture1);
        const QVariantMap fallback{{"cover", "https://example.test/cover.jpg"},
                                   {"artistLinks", QVariantList{QVariantMap{{"name", "Eminem"}, {"id", "UCedvOgsKFzcK3hA5taf3KoQ"}}}},
                                   {"album", "Revival"},
                                   {"albumId", "MPREb_4pL8gzRtw1p"}};
        const auto song = ytm::itemOf(row, fallback);
        QCOMPARE(song.value("title").toString(), QStringLiteral("River"));
        QCOMPARE(song.value("artists").toStringList(), QStringList{QStringLiteral("Eminem")});
        QCOMPARE(song.value("cover").toString(), QStringLiteral("https://example.test/cover.jpg"));
        QCOMPARE(song.value("duration").toDouble(), 3665.0);
        QCOMPARE(song.value("track").toInt(), 3);
    }

    void cardsAndShelves() {
        const auto shelf = ytm::shelfOf(parse(kFixture2));
        QCOMPARE(shelf.value("title").toString(), QStringLiteral("Albums"));
        QCOMPARE(shelf.value("kind").toString(), QStringLiteral("items"));
        const auto items = shelf.value("items").toList();
        // Podcasts stay out.
        QCOMPARE(items.size(), 2);
        QCOMPARE(items[0].toMap().value("kind").toString(), QStringLiteral("album"));
        QCOMPARE(items[0].toMap().value("subtitle").toString(), QStringLiteral("2017"));
        QCOMPARE(items[1].toMap().value("kind").toString(), QStringLiteral("artist"));
        QVERIFY(items[1].toMap().value("round").toBool());
        QCOMPARE(shelf.value("more").toMap().value("raw").toMap().value("browseId").toString(), QStringLiteral("MPADUC0aXrjVxG5pZr99v77wZdPQ"));
        // A mood's coloured stripe.
        const auto mood = ytm::itemOf(parse(kFixture3));
        QCOMPARE(mood.value("kind").toString(), QStringLiteral("mood"));
        QCOMPARE(mood.value("color").toString(), QStringLiteral("#ff9800"));
    }

    void cleansTitles() {
        QCOMPARE(ytm::cleanTitle(QStringLiteral("Believer (Official Music Video)")), QStringLiteral("Believer"));
        QCOMPARE(ytm::cleanTitle(QStringLiteral("Numb [HD] - Official Lyric Video")), QStringLiteral("Numb"));
        QCOMPARE(ytm::cleanTitle(QStringLiteral("Hymn for the Weekend (feat. Beyoncé)")), QStringLiteral("Hymn for the Weekend (feat. Beyoncé)"));
    }

    void playsAnAudioStreamThatNeedsNoSolving() {
        int players = 0, visitors = 0, links = 0;
        Http::setTestHandler([&](const Request &req) -> std::optional<Response> {
            const auto path = req.url.path();
            if (path.endsWith(QLatin1String("/visitor_id"))) {
                ++visitors;
                return answer(QJsonObject{{"responseContext", QJsonObject{{"visitorData", QStringLiteral("visitor%1").arg(visitors)}}}});
            }
            // The second visitor's links are refused.
            if (path.endsWith(QLatin1String("/videoplayback"))) {
                Response r;
                r.status = ++links == 1 ? 403 : 206;
                [&] { QVERIFY(req.addressBound && req.headers.contains({"Range", "bytes=2998-2999"})); }();
                return r;
            }
            if (!path.endsWith(QLatin1String("/player")))
                return std::nullopt;
            ++players;
            const auto body = QJsonDocument::fromJson(req.body).object();
            [&] { QCOMPARE(body.value("context").toObject().value("client").toObject().value("clientName").toString(), QStringLiteral("VISIONOS")); }();
            // The first answer is a bot check: a fresh visitor id fixes it.
            if (players == 1)
                return answer(parse(kFixture4));
            return answer(parse(kFixture5));
        });
        const auto s = ytm::stream(QStringLiteral("7wtfhZwyrcc"));
        QCOMPARE(players, 3);
        QCOMPARE(visitors, 3);
        QCOMPARE(links, 2);
        QCOMPARE(Database::pref(QStringLiteral("ytm.playbackVisitor")).toString(), QStringLiteral("visitor3"));
        // The opus one needs its "n" solved, so the AAC one plays.
        QVERIFY(s.value("url").toString().contains(QLatin1String("itag=140")));
        QVERIFY(s.value("headers").toMap().contains("User-Agent"));
        // Asked again, it comes from what was kept.
        ytm::stream(QStringLiteral("7wtfhZwyrcc"));
        QCOMPARE(players, 3);
        // The next song's links are taken at their word.
        ytm::stream(QStringLiteral("7wtfhZwyrcd"));
        QCOMPARE(links, 2);
        // One that did not play is looked at again.
        ytm::stream(QStringLiteral("7wtfhZwyrcd"), true);
        QCOMPARE(links, 3);
        QCOMPARE(visitors, 3);
        QVERIFY_THROWS_EXCEPTION(Error, ytm::stream(QStringLiteral("not an id")));
    }

    // (After the one above: it counts the visitors asked for from the first on.)
    // The account goes to music.youtube.com and nowhere else: playback asks
    // without it, and nothing takes or leaves cookies in the shared jar.
    void accountStaysWithTheLists() {
        const auto header = [](const Request &req, const char *name) {
            for (const auto &[n, v] : req.headers)
                if (n.compare(name, Qt::CaseInsensitive) == 0)
                    return v;
            return QByteArray();
        };
        int lists = 0, plays = 0;
        bool in = true;
        QString channel;
        Http::setTestHandler([&](const Request &req) -> std::optional<Response> {
            [&] { QVERIFY(req.ownCookies); }();
            const auto context = QJsonDocument::fromJson(req.body).object().value("context").toObject();
            const auto client = context.value("client").toObject();
            if (client.value("clientName").toString() == QLatin1String("WEB_REMIX")) {
                ++lists;
                [&] {
                    QCOMPARE(req.url.host(), QStringLiteral("music.youtube.com"));
                    QCOMPARE(header(req, "Cookie"), in ? QByteArray("SID=s; SAPISID=abc") : QByteArray());
                    QCOMPARE(header(req, "Authorization").startsWith("SAPISIDHASH "), in);
                    QCOMPARE(header(req, "X-Goog-AuthUser"), in ? QByteArray("1") : QByteArray());
                    QCOMPARE(context.value("user").toObject().value("onBehalfOfUser").toString(), channel);
                }();
                return answer(QJsonObject{{"responseContext", QJsonObject{{"visitorData", "v"}}}});
            }
            ++plays;
            [&] {
                QVERIFY(header(req, "Cookie").isEmpty());
                QVERIFY(header(req, "Authorization").isEmpty());
            }();
            if (req.url.path().endsWith(QLatin1String("/visitor_id")))
                return answer(QJsonObject{{"responseContext", QJsonObject{{"visitorData", "anon"}}}});
            return answer(parse(kFixture5));
        });
        ytm::setSession({"SID=s; SAPISID=abc", QStringLiteral("page"), {}, QStringLiteral("1")});
        QVERIFY(ytm::signedIn());
        ytm::home({}, {});
        channel = QStringLiteral("brand");
        ytm::setSession({"SID=s; SAPISID=abc", QStringLiteral("page"), channel, QStringLiteral("1")});
        ytm::home({}, {});
        ytm::stream(QStringLiteral("aaaaaaaaaaa"));
        QVERIFY(plays > 0);
        // Cookies without an account in them are no sign-in.
        ytm::setSession({"SID=s", {}, {}, {}});
        QVERIFY(!ytm::signedIn());
        in = false;
        channel.clear();
        ytm::home({}, {});
        QCOMPARE(lists, 3);
    }

    void readsTheLibrary() {
        ytm::setSession({"SAPISID=abc", QStringLiteral("page"), {}, {}});
        Http::setTestHandler([](const Request &req) -> std::optional<Response> {
            const auto body = QJsonDocument::fromJson(req.body).object();
            const auto id = body.value("browseId").toString();
            if (body.value("continuation").toString() == QLatin1String("more"))
                return answer(parse(kLikedMore));
            return answer(id == QLatin1String("VLLM") ? parse(kLiked) : id == QLatin1String("FEmusic_liked_playlists") ? parse(kLists)
                          : id == QLatin1String("FEmusic_liked_albums") ? parse(kAlbums) : QJsonObject());
        });
        const auto all = ytm::library();
        const auto songs = all.value("songs").toList(), items = all.value("items").toList();
        QCOMPARE(songs.size(), 2);
        QCOMPARE(songs[1].toMap().value("title").toString(), QStringLiteral("Two"));
        // Its "Liked music" is the songs, not a list of its own.
        QCOMPARE(items.size(), 2);
        QCOMPARE(items[0].toMap().value("title").toString(), QStringLiteral("Road"));
        QCOMPARE(items[1].toMap().value("kind").toString(), QStringLiteral("album"));
    }

    void tellsTheAccount() {
        QStringList asked;
        Http::setTestHandler([&](const Request &req) -> std::optional<Response> {
            const auto body = QJsonDocument::fromJson(req.body).object();
            asked.append(req.url.path().section(QStringLiteral("/v1/"), 1) + QLatin1Char(' ')
                         + QString::fromUtf8(QJsonDocument(body.contains("target") ? body.value("target").toObject()
                                                                                   : QJsonObject{{"channels", body.value("channelIds")}}).toJson(QJsonDocument::Compact)));
            return answer({});
        });
        // Signed out, nothing is told.
        ytm::like(QStringLiteral("vid00000001"), true);
        QVERIFY(asked.isEmpty());
        ytm::setSession({"SAPISID=abc", {}, {}, {}});
        ytm::like(QStringLiteral("vid00000001"), true);
        ytm::like(QStringLiteral("vid00000001"), false);
        ytm::keep({{"browseId", "VLPL1"}, {"kind", "playlist"}}, true);
        ytm::keep({{"browseId", "UCann"}, {"kind", "artist"}}, false);
        QCOMPARE(asked, (QStringList{QStringLiteral("like/like {\"videoId\":\"vid00000001\"}"), QStringLiteral("like/removelike {\"videoId\":\"vid00000001\"}"),
                                     QStringLiteral("like/like {\"playlistId\":\"PL1\"}"), QStringLiteral("subscription/unsubscribe {\"channels\":[\"UCann\"]}")}));
    }
};

QTEST_GUILESS_MAIN(YtmTest)
#include "tst_ytm.moc"
