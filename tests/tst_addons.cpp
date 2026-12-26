// HTTP add-ons as an anime source: which streams are kept, that they show
// without waiting for the subtitle add-ons, that those are asked at the same
// time and about the file that was picked, and what happens when one of them
// is slow, broken or answers nonsense. The add-ons are mocks on *.test
// (Http's test handler).

#include "core/Database.h"
#include "core/Http.h"
#include "extensions/AnimeSource.h"
#include "extensions/Host.h"
#include "sources/addons/Addon.h"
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

    QStringList asked(const QString &part = {}) {
        QMutexLocker lock(&m_mutex);
        return part.isEmpty() ? m_asked : m_asked.filter(part);
    }

    std::shared_ptr<ext::AnimeSource> source(const QString &id) { return anime::Registry::byKey(QStringLiteral("aniyomi:server-") + id); }

    std::optional<Response> answer(const Request &request) {
        const auto host = request.url.host();
        if (!host.endsWith(QLatin1String(".test")))
            return std::nullopt;
        const auto path = request.url.path(QUrl::FullyDecoded);
        Response r;
        r.finalUrl = request.url;
        r.status = 200;
        r.contentType = "application/json";
        const auto json = [&](const QJsonObject &o) { r.body = QJsonDocument(o).toJson(); };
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
            else if (host == QLatin1String("films.test"))
                m.insert("resources", QJsonArray{QJsonObject{{"name", "subtitles"}, {"types", QJsonArray{"movie"}}}});
            else
                m.insert("resources", QJsonArray{"subtitles"});
            json(m);
            return r;
        }
        if (path.startsWith(QLatin1String("/stream/"))) {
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

    // Peer-to-peer, YouTube and archive streams are left out; the rest keep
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

    void onlyPeers() {
        use({addon("p", "peers.test")});
        QVERIFY_THROWS_EXCEPTION(Error, source("p")->hosters(episode("p")));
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
