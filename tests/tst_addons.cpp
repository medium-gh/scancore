// HTTP add-ons as an anime source: which streams are kept, that they show
// without waiting for the subtitle add-ons, that those are asked at the same
// time and about the file that was picked, and what happens when one of them
// is slow, broken or answers nonsense. The add-ons are mocks on *.test
// (Http's test handler).

#include "core/Database.h"
#include "core/Profiles.h"
#include "sources/addons/Debrid.h"
#include "core/Http.h"
#include "extensions/AnimeSource.h"
#include "extensions/Host.h"
#include "sources/SourceTest.h"
#include "sources/addons/Addon.h"
#include "sources/anime/OnlineSubtitles.h"
#include "sources/anime/Playback.h"
#include "sources/anime/Registry.h"
#include "sources/servers/Servers.h"

#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QTest>
#include <QThread>

using namespace sc;

namespace {

servers::Server addon(const QString &id, const QString &host, bool events = false) {
    servers::Server s;
    s.id = id;
    s.kind = QStringLiteral("addon");
    s.label = host.section(QLatin1Char('.'), 0, 0);
    s.url = QStringLiteral("https://%1/manifest.json").arg(host);
    s.events = events;
    return s;
}

QJsonObject stream(const QString &url, const QString &name, const QJsonObject &hints = {}) {
    return {{"url", url}, {"name", name}, {"behaviorHints", hints}};
}

QStringList urls(const QJsonArray &subtitles) {
    QStringList out;
    for (const auto &t : subtitles)
        out.append(t.toObject().value("url").toString());
    return out;
}

} // namespace

class Addons : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QMutex m_mutex;
    QStringList m_asked;
    // How long each host takes for its subtitles.
    QHash<QString, int> m_wait;
    QHash<QString, QJsonArray> m_subtitles;
    QSet<QString> m_broken;
    QString m_query;
    QString m_download;
    int m_calls = 0;
    int m_polls = 0;

    QStringList asked(const QString &part = {}) {
        QMutexLocker lock(&m_mutex);
        return part.isEmpty() ? m_asked : m_asked.filter(part);
    }

    std::shared_ptr<ext::AnimeSource> source(const QString &id) { return anime::Registry::byKey(QStringLiteral("aniyomi:server-") + id); }

    std::optional<Response> answer(const Request &request) {
        const auto host = request.url.host();
        if (host == QLatin1String("api.torbox.app")) {
            ++m_calls;
            Response r;
            r.status = 401;
            if (!request.ownCookies || !request.guard || request.guard(QUrl("https://other.test")).isEmpty())
                return r;
            const auto path = request.url.path();
            const QUrlQuery q(request.url);
            QJsonValue data;
            if (path.endsWith("/device/start") && q.queryItemValue("app") == "SCANCORE" && request.headers.isEmpty()) {
                data = QJsonObject{{"code", "012345"}, {"device_code", "private-device-code"}, {"interval", 1}, {"expires_in", 10}};
            } else if (path.endsWith("/device/token") && request.method == "POST"
                       && request.headers.contains(qMakePair(QByteArray("Content-Type"), QByteArray("application/json")))
                       && QJsonDocument::fromJson(request.body).object().value("device_code").toString() == "private-device-code") {
                if (++m_polls == 1) {
                    r.status = 400;
                    r.body = R"({"success":false,"error":"DEVICE_CODE_NOT_USED"})";
                    return r;
                }
                data = QJsonObject{{"access_token", "test-key"}, {"token_type", "Bearer"}};
            } else if (path.endsWith("/requestdl")) {
                if (q.queryItemValue("token") != "test-key" || q.queryItemValue("torrent_id") != "123"
                    || q.queryItemValue("redirect") != "false")
                    return r;
                data = m_download.isEmpty() ? "https://cdn.test/" + q.queryItemValue("file_id") : m_download;
            } else if (!request.headers.contains(qMakePair(QByteArray("Authorization"), QByteArray("Bearer test-key")))) {
                return r;
            } else if (path.endsWith("/user/me")) {
                data = QJsonObject{{"id", 1}};
            } else if (path.endsWith("/createtorrent") && request.method == "POST"
                       && request.body.contains("magnet:?xt=urn:btih:") && request.body.contains("seed\"\r\n\r\n3")) {
                data = QJsonObject{{"torrent_id", 123}};
            } else if (path.endsWith("/myitem") && q.queryItemValue("id") == "123") {
                data = QJsonObject{{"files", QJsonArray{QJsonObject{{"id", 0}, {"name", "folder/one.mp4"}, {"size", 100}},
                                                       QJsonObject{{"id", 1}, {"name", "two.mkv"}, {"size", 200}},
                                                       QJsonObject{{"id", 2}, {"name", "other.exe"}, {"size", 500}}}}};
            } else return r;
            r.status = 200;
            r.body = QJsonDocument(QJsonObject{{"success", true}, {"data", data}}).toJson();
            return r;
        }
        if (!host.endsWith(QLatin1String(".test")))
            return std::nullopt;
        const auto path = request.url.path(QUrl::FullyDecoded);
        Response r;
        r.finalUrl = request.url;
        r.status = 200;
        r.contentType = "application/json";
        const auto json = [&](const QJsonObject &o) { r.body = QJsonDocument(o).toJson(); };
        if (host == QLatin1String("subs.test")) {
            QByteArray key;
            for (const auto &[name, value] : request.headers)
                if (QByteArray(name).toLower() == "api-key")
                    key = value;
            if (key != "good") {
                r.status = key == "spent" ? 406 : 401;
                return r;
            }
            if (path == QLatin1String("/api/v1/download")) {
                json({{"link", QStringLiteral("https://subs.test/file/%1.srt").arg(QJsonDocument::fromJson(request.body).object().value("file_id").toInt())}});
                return r;
            }
            m_query = request.url.query(QUrl::FullyDecoded);
            const auto attributes = [](const QJsonArray &files) {
                return QJsonObject{{"attributes", QJsonObject{{"language", "en"}, {"release", "Show.S01E02.1080p.WEB-DL-GRP"}, {"hearing_impaired", true},
                                                              {"moviehash_match", true}, {"files", files}}}};
            };
            json({{"data", QJsonArray{attributes({QJsonObject{{"file_id", 77}}}), attributes({QJsonObject{{"file_id", 78}}, QJsonObject{{"file_id", 79}}})}}});
            return r;
        }
        int wait = 0;
        {
            QMutexLocker lock(&m_mutex);
            m_asked.append(host + QString::fromUtf8(request.url.path(QUrl::FullyEncoded).toUtf8()));
            if (path.contains(QLatin1String("/subtitles/")))
                wait = m_wait.value(host);
        }
        if (path == QLatin1String("/manifest.json")) {
            QJsonObject m{{"id", host}, {"name", host}, {"types", QJsonArray{"movie", "series"}}, {"idPrefixes", QJsonArray{"tt"}}};
            if (host == QLatin1String("streams.test"))
                m.insert("resources", QJsonArray{"stream", "player"});
            else if (host == QLatin1String("peers.test"))
                m.insert("resources", QJsonArray{"stream"}), m.insert("behaviorHints", QJsonObject{{"p2p", true}});
            else if (host == QLatin1String("lists.test")) {
                m.insert("resources", QJsonArray{"catalog", "meta", "stream"});
                m.insert("version", "1.2.3");
                m.insert("logo", "/logo.png");
                const auto extra = [](const char *name, bool needed = false) { return QJsonObject{{"name", name}, {"isRequired", needed}}; };
                m.insert("catalogs", QJsonArray{QJsonObject{{"type", "movie"}, {"id", "top"}, {"name", "Top films"}, {"extra", QJsonArray{extra("search")}}},
                                                QJsonObject{{"type", "series"}, {"id", "new"}, {"name", "New shows"}},
                                                QJsonObject{{"type", "series"}, {"id", "found"}, {"name", "Found"}, {"extra", QJsonArray{extra("search", true)}}},
                                                QJsonObject{{"type", "movie"}, {"id", "odd"}, {"name", "Odd"}, {"extra", QJsonArray{extra("lastVideosIds", true)}}}});
            } else if (host == QLatin1String("setup.test"))
                m.insert("resources", QJsonArray{"stream"}), m.insert("behaviorHints", QJsonObject{{"configurationRequired", true}});
            else if (host == QLatin1String("films.test"))
                m.insert("resources", QJsonArray{QJsonObject{{"name", "subtitles"}, {"types", QJsonArray{"movie"}}}});
            else
                m.insert("resources", QJsonArray{"subtitles"});
            json(m);
            return r;
        }
        if (path.startsWith(QLatin1String("/catalog/"))) {
            const auto id = path.section(QLatin1Char('/'), 3, 3).section(QLatin1Char('.'), 0, 0);
            json({{"metas", QJsonArray{QJsonObject{{"id", "tt" + QString::number(id.size())}, {"type", path.section(QLatin1Char('/'), 2, 2)}, {"name", id}}}}});
            return r;
        }
        if (path.startsWith(QLatin1String("/meta/"))) {
            json({{"meta", QJsonObject{{"id", path.section(QLatin1Char('/'), 3).section(QLatin1String(".json"), 0, 0)}, {"type", "movie"}, {"name", "A film"}}}});
            return r;
        }
        if (path.startsWith(QLatin1String("/stream/"))) {
            if (host == QLatin1String("peers.test")) {
                json({{"streams", QJsonArray{QJsonObject{{"infoHash", QString(40, 'a')}, {"fileIdx", 0}},
                                             stream("https://cdn.test/a.torrent#fragment", "Torrent"),
                                             stream("magnet:?xt=urn:btih:BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB&tr=tracker", "Magnet")}}});
                return r;
            }
            json({{"streams",
                   QJsonArray{
                       QJsonObject{{"infoHash", "aa"}, {"name", "Peers"}},
                       QJsonObject{{"ytId", "bb"}, {"name", "YouTube"}},
                       stream("https://cdn.test/all.zip", "Archive"),
                       stream("https://cdn.test/one.mkv", "Small 720p",
                              {{"filename", "Show S01E02 720p.mkv"}, {"videoSize", 700000000.0}, {"videoHash", "1111aaaa"}, {"bingeGroup", "small"}}),
                       QJsonObject{{"url", "https://cdn.test/two.mkv"},
                                   {"name", "Big 4K"},
                                   {"behaviorHints", QJsonObject{{"filename", "Show S01E02 2160p & more.mkv"},
                                                                 {"videoSize", 9000000000.0},
                                                                 {"videoHash", "2222bbbb"},
                                                                 {"proxyHeaders", QJsonObject{{"request", QJsonObject{{"Referer", "https://site.test/"}}}}}}},
                                   {"subtitles", QJsonArray{QJsonObject{{"id", "1"}, {"url", "https://cdn.test/own.srt"}, {"lang", "eng"}}}}}}}});
            return r;
        }
        if (path.startsWith(QLatin1String("/subtitles/"))) {
            // A request that was given up stops waiting, as a real one does.
            // (By the clock: a busy Mac stretches a nap of 20 ms to 110.)
            QElapsedTimer clock;
            for (clock.start(); clock.elapsed() < wait;) {
                if (const auto flag = CancelScope::current(); flag && flag->load())
                    throw Error(QStringLiteral("Cancelled"), 499);
                QThread::msleep(20);
            }
            QMutexLocker lock(&m_mutex);
            if (m_broken.contains(host)) {
                r.status = 500;
                return r;
            }
            if (host == QLatin1String("nonsense.test")) {
                r.body = "<html>not json";
                return r;
            }
            json({{"subtitles", m_subtitles.value(host)}});
            return r;
        }
        json({});
        return r;
    }

    // An episode as the source gives it.
    static QString episode(const QString &id = QStringLiteral("s")) {
        return ext::wrapUrl(QStringLiteral("aniyomi:server-") + id, QStringLiteral("ep/series/tt1%3A1%3A2"));
    }
    static QVariantMap videoOf(const QJsonArray &hosters, int index) {
        return anime::videoList(hosters.first().toObject().value("videos").toArray()).value(index).toMap();
    }

private slots:
    void initTestCase() {
        QStandardPaths::setTestModeEnabled(true);
        QVERIFY(m_dir.isValid());
        profiles::load(m_dir.path());
        Database::open(m_dir.filePath(QStringLiteral("library.db")));
        Http::setTestHandler([this](const Request &request) { return answer(request); });
    }

    void init() {
        Database::exec(QStringLiteral("DELETE FROM cache"));
        QMutexLocker lock(&m_mutex);
        m_asked.clear();
        m_wait.clear();
        m_broken.clear();
        m_subtitles = {{"one.test", {QJsonObject{{"id", "a"}, {"url", "https://one.test/a.srt"}, {"lang", "eng"}}}},
                       {"two.test", {QJsonObject{{"id", "b"}, {"url", "https://two.test/b.srt"}, {"lang", "ger"}}}},
                       {"three.test", {QJsonObject{{"id", "c"}, {"url", "https://three.test/c.srt"}, {"lang", "fre"}}}}};
    }

    void use(const QList<servers::Server> &list) {
        servers::save(list);
        anime::Registry::rebuild();
    }

    void cleanupTestCase() { Http::setTestHandler({}); }

    // Malformed hashes, YouTube and archive streams are left out; the rest keep
    // what later picks need.
    void streams() {
        use({addon("s", "streams.test")});
        const auto hosters = source("s")->hosters(episode());
        QCOMPARE(hosters.size(), 1);
        const auto videos = hosters.first().toObject().value("videos").toArray();
        QCOMPARE(videos.size(), 2);
        const auto small = videoOf(hosters, 0), big = videoOf(hosters, 1);
        QCOMPARE(small.value("url").toString(), QStringLiteral("https://cdn.test/one.mkv"));
        QCOMPARE(small.value("filename").toString(), QStringLiteral("Show S01E02 720p.mkv"));
        QCOMPARE(small.value("videoHash").toString(), QStringLiteral("1111aaaa"));
        QCOMPARE(small.value("size").toDouble(), 700000000.0);
        QCOMPARE(big.value("headers").toMap().value("Referer").toString(), QStringLiteral("https://site.test/"));
        QCOMPARE(big.value("subtitles").toList().size(), 1);
    }

    // What the Add-ons page says of each.
    void about() {
        const auto of = [](const servers::Server &s) { return addons::about(s, addons::manifest(s, true)); };
        const auto lists = of(addon("l", "lists.test"));
        QCOMPARE(lists.value("version").toString(), QStringLiteral("1.2.3"));
        QCOMPARE(lists.value("logo").toString(), QStringLiteral("https://lists.test/logo.png"));
        QVERIFY(lists.value("streams").toBool() && lists.value("details").toBool() && !lists.value("subtitles").toBool() && lists.value("usable").toBool());
        QStringList keys;
        for (const auto &c : lists.value("catalogues").toList())
            keys << c.toMap().value("key").toString();
        // (One that needs what SCANCORE cannot give is not offered.)
        QCOMPARE(keys, (QStringList{"movie/top", "series/new", "series/found"}));
        const auto peers = of(addon("p", "peers.test"));
        QVERIFY(peers.value("peerToPeer").toBool() && peers.value("streams").toBool() && peers.value("usable").toBool());
        const auto setup = of(addon("c", "setup.test"));
        QVERIFY(setup.value("needsSetup").toBool() && !setup.value("usable").toBool());
        QCOMPARE(setup.value("setup").toString(), QStringLiteral("https://setup.test/configure"));
        QVERIFY(of(addon("1", "one.test")).value("subtitles").toBool());
        // Nothing heard of it yet.
        QVERIFY(!addons::about(addon("x", "never.test"), addons::keptManifest(addon("x", "never.test"))).value("known").toBool());
    }

    // A catalogue left out is not listed, searched or offered as a filter.
    void catalogues() {
        auto server = addon("l", "lists.test");
        const auto titles = [&](const char *listing, const QString &query = {}) {
            QStringList out;
            for (const auto &item : source("l")->browse(QString::fromLatin1(listing), 1, query).items)
                out << item.title;
            return out;
        };
        use({server});
        QCOMPARE(titles("popular"), QStringList{"top"});
        QCOMPARE(titles("latest"), QStringList{"new"});
        QCOMPARE(titles("search", "x"), (QStringList{"top", "found"}));
        server.hiddenCatalogues = {QStringLiteral("movie/top")};
        use({server});
        QCOMPARE(servers::byId("l")->hiddenCatalogues, server.hiddenCatalogues);
        QCOMPARE(titles("popular"), QStringList{"new"});
        QCOMPARE(titles("search", "x"), QStringList{"found"});
        // A filter kept from before finds its catalogue by name, also one
        // that is left out now.
        const auto of = [&](int state) {
            const QJsonArray filter{QJsonObject{{"type", "select"}, {"name", "Catalogue"}, {"state", state}, {"values", QJsonArray{"Top films", "New shows"}}}};
            return source("l")->browse(QStringLiteral("search"), 1, {}, filter).items.value(0).title;
        };
        QCOMPARE(of(0), QStringLiteral("top"));
        QCOMPARE(of(1), QStringLiteral("new"));
    }

    // The test asks an add-on only for what it offers.
    void tested() {
        const auto run = [](const QString &id) {
            QStringList out;
            for (const auto &row : sourcetest::run(QStringLiteral("aniyomi:server-") + id))
                out << row.toMap().value("step").toString() + QLatin1Char(' ') + row.toMap().value("state").toString();
            return out;
        };
        m_subtitles["one.test"] = {QJsonObject{{"url", "https://x.test/a.srt"}, {"lang", "eng"}}};
        use({addon("l", "lists.test"), addon("s", "streams.test"), addon("1", "one.test"), addon("p", "peers.test"), addon("c", "setup.test")});
        QCOMPARE(run("l"), (QStringList{"popular ok", "search ok", "details ok", "episodes ok", "videos ok"}));
        QCOMPARE(run("s"), (QStringList{"episodes ok", "videos ok"}));
        QCOMPARE(run("1"), QStringList{"subtitles ok"});
        QCOMPARE(run("p"), (QStringList{"episodes ok", "videos ok"}));
        QVERIFY_THROWS_EXCEPTION(Error, run("c"));
    }

    void onlyPeers() {
        use({addon("p", "peers.test")});
        const auto hosters = source("p")->hosters(episode("p"));
        QCOMPARE(hosters.size(), 1);
        const auto row = hosters.first().toObject();
        QVERIFY(row.value("videos").toArray().isEmpty());
        auto ready = row.toVariantMap();
        ready.insert("state", "ready");
        QVERIFY(anime::bestVideo({ready}).isNull());
        const auto choices = row.value("torrents").toArray();
        QCOMPARE(choices.size(), 2);
        QCOMPARE(choices.first().toObject().value("fileIdx").toInt(-1), 0);
        QCOMPARE(choices.last().toObject().value("hash").toString(), QString(40, 'b'));
        QVERIFY(!QJsonDocument(choices).toJson().contains("tracker"));
        QCOMPARE(m_calls, 0);
    }

    void devicePairing() {
        QVERIFY(!debrid::connected());
        QVariantMap shown;
        {
            const auto cancelled = std::make_shared<std::atomic_bool>(false);
            CancelScope scope(cancelled);
            QVERIFY_THROWS_EXCEPTION(Error, debrid::pairAccount([&](const QVariantMap &) { cancelled->store(true); }));
        }
        QVERIFY(!debrid::connected());
        QCOMPARE(m_polls, 0);
        debrid::pairAccount([&](const QVariantMap &value) { shown = value; });
        QCOMPARE(m_polls, 2);
        QCOMPARE(shown.value("code").toString(), QStringLiteral("012345"));
        QCOMPARE(shown.value("url").toString(), QStringLiteral("https://torbox.app/oauth/device?app=SCANCORE&code=012345"));
        QVERIFY(!QJsonDocument::fromVariant(shown).toJson().contains("private-device-code"));
        QVERIFY(debrid::connected());
        QVERIFY(debrid::disconnect());
    }

    void manualTransfers() {
        const QString hash(40, 'a');
        QCOMPARE(debrid::magnet(QString(32, 'A')), "magnet:?xt=urn:btih:" + QString(40, '0'));
        QVERIFY(debrid::magnet(hash + "&tr=evil").isEmpty());
        QVERIFY(!debrid::connected());
        QVariantMap source{{"hash", hash}};
        QVERIFY_THROWS_EXCEPTION(Error, debrid::resolve(source));
        QVERIFY_THROWS_EXCEPTION(Error, debrid::connectAccount("invalid"));
        debrid::connectAccount(" test-key ");
        QVERIFY(debrid::connected());
        const auto before = m_calls;
        profiles::setMaturity(profiles::active(), profiles::Kids);
        QVERIFY(!debrid::connected());
        QVERIFY_THROWS_EXCEPTION(Error, debrid::resolve(source));
        QVERIFY_THROWS_EXCEPTION(Error, debrid::connectAccount("test-key"));
        QCOMPARE(m_calls, before);
        profiles::setMaturity(profiles::active(), profiles::All);
        QVERIFY(debrid::connected());
        QCOMPARE(debrid::resolve(source).value("url").toString(), QStringLiteral("https://cdn.test/1"));
        source.insert("fileIdx", 0);
        QCOMPARE(debrid::resolve(source).value("filename").toString(), QStringLiteral("one.mp4"));
        source.insert("fileIdx", 2);
        QVERIFY_THROWS_EXCEPTION(Error, debrid::resolve(source));
        source.remove("fileIdx");
        m_download = "https://cdn.test/?x=test-key";
        QVERIFY_THROWS_EXCEPTION(Error, debrid::resolve(source));
        m_download = "file:///bad";
        QVERIFY_THROWS_EXCEPTION(Error, debrid::resolve(source));
        QVERIFY(debrid::disconnect());
        QVERIFY(!debrid::connected());
    }

    // The streams come without asking a single subtitle add-on.
    void streamsDoNotWait() {
        use({addon("s", "streams.test"), addon("1", "one.test"), addon("2", "two.test")});
        m_wait = {{"one.test", 5000}, {"two.test", 5000}};
        QElapsedTimer clock;
        clock.start();
        QCOMPARE(source("s")->hosters(episode()).size(), 1);
        QVERIFY2(clock.elapsed() < 2000, qPrintable(QString::number(clock.elapsed())));
        QCOMPARE(asked("/subtitles/").size(), 0);
    }

    // An address as people paste it, with what belongs to it after a "?".
    void addresses() {
        const auto base = [](const char *address) { return addons::baseUrl(QString::fromLatin1(address)); };
        QCOMPARE(base("https://a.test/manifest.json"), QStringLiteral("https://a.test"));
        QCOMPARE(base(" stremio://a.test/x/manifest.json "), QStringLiteral("https://a.test/x"));
        QCOMPARE(base("STREMIO://a.test/manifest.json/"), QStringLiteral("https://a.test"));
        QCOMPARE(base("https://a.test/manifest.json#top"), QStringLiteral("https://a.test"));
        const auto keyed = base("Stremio://a.test/x/manifest.json?key=a/b&n=1");
        QCOMPARE(keyed, QStringLiteral("https://a.test/x?key=a/b&n=1"));
        QCOMPARE(addons::baseUrl(keyed), keyed);
        QCOMPARE(addons::under(keyed, QStringLiteral("/manifest.json")), QStringLiteral("https://a.test/x/manifest.json?key=a/b&n=1"));
        QCOMPARE(addons::under(base("https://a.test/"), QStringLiteral("/configure")), QStringLiteral("https://a.test/configure"));
    }

    // Each is asked about the file that was picked, not the first one.
    void askedAboutThePickedFile() {
        use({addon("s", "streams.test"), addon("1", "one.test")});
        const auto hosters = source("s")->hosters(episode());
        const auto found = addons::subtitlesFor(QStringLiteral("aniyomi:server-s"), episode(), videoOf(hosters, 1));
        QCOMPARE(urls(found), QStringList{QStringLiteral("https://one.test/a.srt")});
        const auto requests = asked("/subtitles/");
        QCOMPARE(requests.size(), 1);
        QCOMPARE(requests.first(), QStringLiteral("one.test/subtitles/series/tt1%3A1%3A2/"
                                                  "videoHash=2222bbbb&videoSize=9000000000&filename=Show%20S01E02%202160p%20%26%20more.mkv.json"));
    }

    // Together, not one after the other, and in the order of the list.
    void askedTogether() {
        use({addon("s", "streams.test"), addon("1", "one.test"), addon("2", "two.test"), addon("3", "three.test")});
        m_wait = {{"one.test", 900}, {"two.test", 600}, {"three.test", 300}};
        QList<int> parts;
        QElapsedTimer clock;
        clock.start();
        const auto found = addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"), {},
                                             [&](const QJsonArray &some) { parts.append(int(some.size())); });
        QVERIFY2(clock.elapsed() < 1700, qPrintable(QString::number(clock.elapsed())));
        QCOMPARE(urls(found), (QStringList{"https://one.test/a.srt", "https://two.test/b.srt", "https://three.test/c.srt"}));
        // Those that answered first were handed over before the slow one.
        QCOMPARE(parts, (QList<int>{1, 2}));
    }

    // The release one is for: as the add-on says, or as its file is called.
    void subtitleNames() {
        use({addon("1", "one.test")});
        m_subtitles["one.test"] = {
            QJsonObject{{"url", "https://x.test/1"}, {"lang", "eng"}, {"title", "Show.S01E02.1080p.WEB-GRP"}},
            QJsonObject{{"url", "https://x.test/f/Show%20-%20S01E02%20(720p).srt"}, {"lang", "eng"}, {"hearing_impaired", true}},
            QJsonObject{{"url", "https://x.test/123456.srt"}, {"lang", "eng"}, {"ai_translated", true}},
        };
        const auto found = addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"));
        QCOMPARE(found.size(), 3);
        QCOMPARE(found[0].toObject().value("name").toString(), QStringLiteral("Show.S01E02.1080p.WEB-GRP"));
        QCOMPARE(found[1].toObject().value("name").toString(), QStringLiteral("Show - S01E02 (720p).srt"));
        QVERIFY(found[1].toObject().value("hi").toBool() && !found[1].toObject().contains("machine"));
        QVERIFY(!found[2].toObject().contains("name") && found[2].toObject().value("machine").toBool());
    }

    // One that fails or sends something else takes nothing from the others.
    void brokenOnes() {
        use({addon("1", "one.test"), addon("n", "nonsense.test"), addon("2", "two.test")});
        m_broken = {QStringLiteral("one.test")};
        QCOMPARE(urls(addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"))), QStringList{QStringLiteral("https://two.test/b.srt")});
        // A failure is not kept: the next time it is asked again.
        m_broken.clear();
        QCOMPARE(addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2")).size(), 2);
    }

    // Those that fit this release's timing first, and none twice.
    void wellTimedFirst() {
        use({addon("1", "one.test"), addon("2", "two.test")});
        m_subtitles["one.test"] = {QJsonObject{{"url", "https://x.test/late.srt"}, {"lang", "eng"}, {"subGroup", 3}},
                                   QJsonObject{{"url", "https://x.test/same.srt"}, {"lang", "eng"}},
                                   QJsonObject{{"lang", "eng"}}};
        m_subtitles["two.test"] = {QJsonObject{{"url", "https://x.test/same.srt"}, {"lang", "eng"}},
                                   QJsonObject{{"url", "https://x.test/fits.srt"}, {"lang", "eng"}, {"subGroup", 0}}};
        QCOMPARE(urls(addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"))),
                 (QStringList{"https://x.test/fits.srt", "https://x.test/late.srt", "https://x.test/same.srt"}));
    }

    // An answer is kept for this file; another file asks again.
    void kept() {
        use({addon("1", "one.test")});
        const addons::Release small{QStringLiteral("a.mkv"), 10, {}}, big{QStringLiteral("b.mkv"), 20, {}};
        for (int i = 0; i < 3; ++i)
            QCOMPARE(addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"), small).size(), 1);
        QCOMPARE(asked("/subtitles/").size(), 1);
        addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"), big);
        QCOMPARE(asked("/subtitles/").size(), 2);
    }

    // Only add-ons that cover the type and the id are asked, and nothing at
    // all is for other sources.
    void onlyWhatFits() {
        use({addon("s", "streams.test"), addon("f", "films.test"), addon("1", "one.test")});
        addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2"));
        QCOMPARE(asked("films.test/subtitles").size(), 0);
        QCOMPARE(asked("streams.test/subtitles").size(), 0);
        QCOMPARE(addons::subtitles(QStringLiteral("series"), QStringLiteral("kitsu:1:2")).size(), 0);
        QCOMPARE(asked("/subtitles/").size(), 1);
        QCOMPARE(addons::subtitlesFor(QStringLiteral("aniyomi:12345"), episode(), {}).size(), 0);
        QCOMPARE(addons::subtitlesFor(QStringLiteral("aniyomi:server-s"), ext::wrapUrl(QStringLiteral("aniyomi:server-s"), QStringLiteral("meta/series/tt1")), {}).size(), 0);
        QCOMPARE(asked("/subtitles/").size(), 1);
    }

    // Leaving the player stops the requests at once.
    void cancelled() {
        use({addon("1", "one.test")});
        m_wait = {{"one.test", 5000}};
        const auto flag = std::make_shared<std::atomic_bool>(false);
        QElapsedTimer clock;
        clock.start();
        std::unique_ptr<QThread> stop(QThread::create([flag] { QThread::msleep(200); flag->store(true); }));
        stop->start();
        {
            CancelScope scope(flag);
            QVERIFY_THROWS_EXCEPTION(Error, addons::subtitles(QStringLiteral("series"), QStringLiteral("tt1:1:2")));
        }
        stop->wait();
        QVERIFY2(clock.elapsed() < 2000, qPrintable(QString::number(clock.elapsed())));
    }

    // A download gets them with the video.
    void download() {
        use({addon("s", "streams.test"), addon("1", "one.test")});
        const auto link = episode();
        const auto video = addons::withSubtitles(QStringLiteral("aniyomi:server-s"), link, videoOf(source("s")->hosters(link), 1));
        QStringList found;
        for (const auto &t : video.value("subtitles").toList())
            found.append(t.toMap().value("url").toString());
        // The stream's own first, then the add-ons'.
        QCOMPARE(found, (QStringList{"https://cdn.test/own.srt", "https://one.test/a.srt"}));
        // Asked a second time (the player had them already): none twice.
        QCOMPARE(addons::withSubtitles(QStringLiteral("aniyomi:server-s"), link, video).value("subtitles").toList().size(), 2);
    }

    // What is playing is only told to an add-on that may know it.
    // OpenSubtitles, with a key of the viewer's.
    void onlineSubtitles() {
        qputenv("SCANCORE_OPENSUBTITLES", "https://subs.test");
        opensubs::Wanted wanted;
        wanted.imdb = QStringLiteral("tt0903747");
        wanted.season = 1;
        wanted.episode = 2;
        wanted.languages = {QStringLiteral("en"), QStringLiteral("pt")};
        wanted.hash = QStringLiteral("AAAABBBBCCCCDDDD");
        const auto found = opensubs::search(QStringLiteral(" good "), wanted);
        QCOMPARE(m_query, QStringLiteral("parent_imdb_id=903747&season_number=1&episode_number=2&languages=en,pt-br,pt-pt&moviehash=aaaabbbbccccdddd"));
        // The one in two halves is of no use.
        QCOMPARE(found.size(), 1);
        const auto one = found.first().toObject();
        QCOMPARE(one.value("url").toString(), QStringLiteral("opensubtitles:77"));
        QVERIFY(opensubs::isOne(one.value("url").toString()) && one.value("hi").toBool() && one.value("same").toBool() && !one.value("forced").toBool());
        QCOMPARE(one.value("name").toString(), QStringLiteral("Show.S01E02.1080p.WEB-DL-GRP"));
        QCOMPARE(opensubs::fileAddress(QStringLiteral("good"), QStringLiteral("opensubtitles:77")), QUrl(QStringLiteral("https://subs.test/file/77.srt")));
        // A key it does not know, and a day's downloads used up.
        for (const auto &[key, status] : {std::pair{QStringLiteral("bad"), 401}, std::pair{QStringLiteral("spent"), 406}})
            try {
                opensubs::fileAddress(key, QStringLiteral("opensubtitles:77"));
                QFAIL("should have thrown");
            } catch (const Error &e) {
                QCOMPARE(e.status(), status);
            }
        qunsetenv("SCANCORE_OPENSUBTITLES");
    }
    void releasesThatFit() {
        const auto playing = QStringLiteral("Show.S01E02.1080p.WEB-DL.x264-GRP.mkv");
        const auto fits = [&](const char *name) { return opensubs::fits(playing, QString::fromLatin1(name)); };
        QCOMPARE(fits("Show S01E02 1080p WEB-DL x264-GRP"), 100);
        QVERIFY(fits("Show.S01E02.720p.WEBRip-GRP") > fits("Show.S01E02.1080p.WEB-DL-OTHER"));
        QVERIFY(fits("Show.S01E02.1080p.WEB-DL-OTHER") > fits("Show.S01E02.1080p.BluRay-OTHER"));
        QCOMPARE(fits(""), 0);
    }

    void events() {
        use({addon("s", "streams.test")});
        addons::playerEvent(QStringLiteral("aniyomi:server-s"), episode(), QStringLiteral("start"), 3, 60);
        QCOMPARE(asked("/player/").size(), 0);
        use({addon("s", "streams.test", true)});
        addons::playerEvent(QStringLiteral("aniyomi:server-s"), episode(), QStringLiteral("start"), 3, 60);
        QCOMPARE(asked("/player/"), QStringList{QStringLiteral("streams.test/player/series/tt1%3A1%3A2/action=start&currentTime=3000&duration=60000.json")});
    }
};

QTEST_GUILESS_MAIN(Addons)
#include "tst_addons.moc"
