// Offline tests for the HTML layer and parsers. Live site checks are a
// separate, opt-in run because sites change and CI must stay deterministic.

#include "app/Resolve.h"
#ifndef Q_MOC_RUN
#include "app/SoundCloud.h"
#include <QScopeGuard>
#endif
#include "core/Database.h"
#include "core/Html.h"
#include "core/Parallel.h"
#include "core/Proto.h"
#include "core/Text.h"
#include "sources/Manifest.h"
#include "sources/comics/ComicSource.h"
#include "sources/comics/Registry.h"
#include "sources/local/Local.h"
#include "sources/novels/NovelSource.h"
#include "sources/novels/Registry.h"
#include "sources/novels/WtrLab.h"

#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QTemporaryDir>
#include <QVersionNumber>
#include <QtTest>

using namespace sc;

// Markup and data shaped like each site's, in tests/fixtures.
static QByteArray fixture(const char *name) {
    QFile file(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/") + QLatin1String(name));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// parallelByKeyEach's outcomes by job, and the order they came in.
template <typename T>
static QList<Outcome<T>> byKey(const QList<std::function<T()>> &jobs, const QStringList &keys, int perKey,
                               QList<int> *order = nullptr) {
    QList<Outcome<T>> out(jobs.size());
    parallelByKeyEach<T>(jobs, keys, perKey, [&](int i, const Outcome<T> &r) {
        out[i] = r;
        if (order)
            order->append(i);
    });
    return out;
}

class Parsing : public QObject {
    Q_OBJECT

private slots:
    void selectorsReturnDocumentOrder() {
        HtmlDocument doc(QStringLiteral("<ul><li class=a>1</li><li class=b>2</li><li class=a>3</li></ul>"));
        const auto nodes = doc.select(QStringLiteral("li.a, li.b"));
        QCOMPARE(nodes.size(), 3);
        QCOMPARE(nodes[0].text(), QStringLiteral("1"));
        QCOMPARE(nodes[2].text(), QStringLiteral("3"));
    }

    void attributesAndClosest() {
        HtmlDocument doc(QStringLiteral("<div class=\"row\"><h3 class=\"title\"><a href=\"/n/x\" title=\"X\">X</a></h3><img data-src=\"/c.jpg\"></div>"));
        const auto a = doc.first(QStringLiteral("h3[class*='title'] > a"));
        QCOMPARE(a.attr("title"), QStringLiteral("X"));
        const auto row = a.closest(QStringLiteral(".row"));
        QVERIFY(!row.isNull());
        QCOMPARE(novels::imgSrc(row.first(QStringLiteral("img")), QStringLiteral("https://example.com/")),
                 QStringLiteral("https://example.com/c.jpg"));
    }

    void resolveRejectsScripts() {
        QVERIFY(resolveUrl(QStringLiteral("https://a.test/"), QStringLiteral("javascript:alert(1)")).isEmpty());
        QVERIFY(resolveUrl(QStringLiteral("https://a.test/"), QStringLiteral("data:image/png;base64,AA")).isEmpty());
        QCOMPARE(resolveUrl(QStringLiteral("https://a.test/x/"), QStringLiteral("../y")), QStringLiteral("https://a.test/y"));
    }

    void entities() {
        QCOMPARE(decodeEntities(QStringLiteral("Tom &amp; Jerry &#8211; Ep")), QString::fromUtf8("Tom & Jerry – Ep"));
    }

    void chapterIllustrations() {
        HtmlDocument doc(QStringLiteral("<p>A</p><img src='../a.jpg' alt='Hill &amp; sky'><img src='file:///secret'>"
                                        "<img src='/pixel' width='1'><p>B</p>"));
        const auto blocks = novels::textBlocks(doc.body(), {}, QStringLiteral("https://site.test/ch/1"));
        QCOMPARE(blocks.size(), 3);
        QCOMPARE(blocks[1].kind, QStringLiteral("image"));
        QCOMPARE(blocks[1].image, QStringLiteral("https://site.test/a.jpg"));
        QCOMPARE(blocks[1].text, QStringLiteral("Hill & sky"));
    }

    void textBlocksKeepFormattingOnly() {
        HtmlDocument doc(QStringLiteral(
            "<div id=c><p>Hello <i>world</i> <script>x()</script></p><p style=\"display:none\">hidden</p>"
            "<h2>Title</h2>line one<br>line two<p><a href=\"https://evil.test\" onclick=\"x\">link</a> &lt;b&gt;</p></div>"));
        const auto blocks = novels::textBlocks(doc.first(QStringLiteral("#c")));
        QCOMPARE(blocks.size(), 5);
        QCOMPARE(blocks[0].text, QStringLiteral("Hello world"));
        QCOMPARE(blocks[0].html, QStringLiteral("Hello <i>world</i>"));
        QCOMPARE(blocks[1].kind, QStringLiteral("heading"));
        QCOMPARE(blocks[2].text, QStringLiteral("line one"));
        QCOMPARE(blocks[3].text, QStringLiteral("line two"));
        // Markup from the page arrives escaped, never as tags.
        QCOMPARE(blocks[4].html, QStringLiteral("link &lt;b&gt;"));
    }

    void chapterNumbers() {
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Chapter 12.5 - The end")), QStringLiteral("12.5"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Ep. 7")), QStringLiteral("7"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Prologue")), QStringLiteral("0"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Season 2 Chapter 14")), QStringLiteral("14"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Ch.5")), QStringLiteral("5"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Vol. 3 Chap 21")), QStringLiteral("21"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Episode 40")), QStringLiteral("40"));
        // Spanish labels.
        QCOMPARE(comics::chapterNumberFrom(QString::fromUtf8("Capítulo 12")), QStringLiteral("12"));
        QCOMPARE(comics::chapterNumberFrom(QString::fromUtf8("CAPÍTULO 7.5")), QStringLiteral("7.5"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Capitulo 3")), QStringLiteral("3"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Cap. 12")), QStringLiteral("12"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Cap 9: El regreso")), QStringLiteral("9"));
        QCOMPARE(comics::chapterNumberFrom(QString::fromUtf8("Temporada 2 Capítulo 12")), QStringLiteral("12"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Episodio 4")), QStringLiteral("4"));
        // Decomposed accents (NFD) read the same.
        QCOMPARE(comics::chapterNumberFrom(QString::fromUtf8("Capi\xcc\x81tulo 30")), QStringLiteral("30"));
        // A label has to start a word: "Batch" and "Match" are not "ch".
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Match 2 Chapter 10")), QStringLiteral("10"));
        QCOMPARE(comics::chapterNumberFrom(QStringLiteral("Captain 3")), QStringLiteral("3"));
        QList<comics::Chapter> list{{QStringLiteral("10")}, {QStringLiteral("2")}, {QStringLiteral("2.5")}};
        comics::sortChapters(list);
        QCOMPARE(list[0].number, QStringLiteral("2"));
        QCOMPARE(list[2].number, QStringLiteral("10"));
    }

    void titleNormalizer() {
        // Plain English titles: as before, words split on anything else.
        QCOMPARE(normalizedTitle(QStringLiteral("Solo Leveling: Ragnarok")), QStringLiteral("solo leveling ragnarok"));
        QCOMPARE(normalizedTitle(QStringLiteral("  The  Beginning-After_the END! ")), QStringLiteral("the beginning after the end"));
        QCOMPARE(normalizedTitle(QStringLiteral("Re:Zero (2nd Season)")), QStringLiteral("re zero 2nd season"));
        QCOMPARE(titleKey(QStringLiteral("Re:Zero (2nd Season)")), QStringLiteral("rezero2ndseason"));
        // Accents and the tilde fold away; Spanish punctuation separates.
        QCOMPARE(normalizedTitle(QString::fromUtf8("Año 2")), QStringLiteral("ano 2"));
        QCOMPARE(normalizedTitle(QString::fromUtf8("¿Quién es él?")), QStringLiteral("quien es el"));
        QCOMPARE(normalizedTitle(QString::fromUtf8("¡La Pequeña Señorita!")), QStringLiteral("la pequena senorita"));
        QCOMPARE(titleKey(QString::fromUtf8("Pequeña")), titleKey(QStringLiteral("pequena")));
        QCOMPARE(titleKey(QString::fromUtf8("PINGÜINO")), QStringLiteral("pinguino"));
        // Decomposed input folds the same as composed input.
        QCOMPARE(normalizedTitle(QString::fromUtf8("Pequen\xcc\x83" "a")), QStringLiteral("pequena"));
        // Letters with no accent to drop are kept, not split.
        QCOMPARE(normalizedTitle(QString::fromUtf8("Ørsted Æon")), QString::fromUtf8("ørsted æon"));
        // Other scripts stay whole and distinct.
        QCOMPARE(normalizedTitle(QString::fromUtf8("俺だけレベルアップな件")), QString::fromUtf8("俺だけレベルアップな件"));
        QCOMPARE(normalizedTitle(QString::fromUtf8("나 혼자만 레벨업")), QString::fromUtf8("나 혼자만 레벨업"));
        QCOMPARE(titleKey(QString::fromUtf8("全职法师 2")), QString::fromUtf8("全职法师2"));
        QVERIFY(!normalizedTitle(QString::fromUtf8("進撃の巨人")).isEmpty());
        // Japanese voicing marks change the word, so they are not dropped.
        QVERIFY(titleKey(QString::fromUtf8("がっこう")) != titleKey(QString::fromUtf8("かっこう")));
        QCOMPARE(normalizedTitle(QString::fromUtf8("Только я")), QString::fromUtf8("только я"));
        QVERIFY(normalizedTitle(QStringLiteral("?!... --")).isEmpty());
    }

    void languageNames() {
        QCOMPARE(languageName(QStringLiteral("en")), QStringLiteral("English"));
        QCOMPARE(languageName(QStringLiteral("es")), QString::fromUtf8("Español"));
        QCOMPARE(languageName(QStringLiteral("es-la")), QString::fromUtf8("Español"));
        QCOMPARE(languageName(QStringLiteral("zz")), QStringLiteral("zz"));
    }

    void chapterLabels() {
        QCOMPARE(comics::chapterLabel(QStringLiteral("en"), QStringLiteral("3")), QStringLiteral("Chapter 3"));
        QCOMPARE(comics::chapterLabel(QStringLiteral("en"), QStringLiteral("3"), QStringLiteral("Start")), QStringLiteral("Chapter 3: Start"));
        QCOMPARE(comics::chapterLabel(QStringLiteral("es"), QStringLiteral("3")), QString::fromUtf8("Capítulo 3"));
        QCOMPARE(comics::chapterLabel(QStringLiteral("es-la"), QStringLiteral("4.5"), QStringLiteral("Fin")), QString::fromUtf8("Capítulo 4.5: Fin"));
        // Unknown languages fall back to English.
        QCOMPARE(comics::chapterLabel(QStringLiteral("xx"), QStringLiteral("1")), QStringLiteral("Chapter 1"));
        QCOMPARE(comics::chapterLabel(QStringLiteral("pt-br"), QStringLiteral("2")), QString::fromUtf8("Capítulo 2"));
        QCOMPARE(comics::chapterLabel(QStringLiteral("ko"), QStringLiteral("12")), QString::fromUtf8("12화"));
        QCOMPARE(comics::chapterLabel(QStringLiteral("fr"), QStringLiteral("1"), QStringLiteral("Début")), QString::fromUtf8("Chapitre 1: Début"));
    }

    void minVersion() {
        QVERIFY(!Manifest::appVersion().isEmpty());
        QVERIFY(Manifest::supports(QJsonObject{}));
        QVERIFY(Manifest::supports(QJsonObject{{"minVersion", "1.0.0"}}));
        QVERIFY(Manifest::supports(QJsonObject{{"minVersion", Manifest::appVersion()}}));
        QVERIFY(!Manifest::supports(QJsonObject{{"minVersion", "999.0"}}));
        // A version this build cannot read counts as newer.
        QVERIFY(!Manifest::supports(QJsonObject{{"minVersion", "soon"}}));
    }


    void challengeDetection() {
        Response page;
        page.status = 200;
        page.contentType = "text/html; charset=UTF-8";
        // Cloudflare's beacon on an ordinary page is not a check.
        page.body = "<html><head><title>Solo Leveling - M440</title>"
                    "<script src=\"/cdn-cgi/challenge-platform/scripts/jsd/main.js\"></script></head></html>";
        QVERIFY(!page.isChallenge());
        page.status = 403;
        QVERIFY(page.isChallenge());
        page.status = 200;
        page.body = "<!DOCTYPE html><html><head><title>Just a moment...</title></head></html>";
        QVERIFY(page.isChallenge());
    }








    // Volumes, chapters and extras from their titles, in the ways Chinese,
    // Japanese, Korean and English sources write them.
    void chapterParts() {
        for (const auto &value : QJsonDocument::fromJson(fixture("chapter-parts.json")).array()) {
            const auto pair = value.toArray();
            QCOMPARE(chapterPart(pair.at(0).toString()), pair.at(1).toString());
        }
    }






    // Search fans out to every source and shows each answer as it arrives;
    // one that hangs is cut off at the deadline instead of holding the rest.
    void fanOutStreamsAndTimesOut() {
        const auto stuck = std::make_shared<std::atomic_bool>(false);
        QList<std::function<int()>> jobs{
            [] {
                QThread::msleep(150);
                return 2;
            },
            [] { return 1; },
            [stuck] {
                while (!CancelScope::cancelled())
                    QThread::msleep(5);
                stuck->store(true);
                return 3;
            },
        };
        QList<int> order;
        QList<int> statuses(3, 0);
        QElapsedTimer timer;
        timer.start();
        qint64 firstAt = -1;
        parallelEach<int>(jobs, 400, [&](int i, const Outcome<int> &r) {
            if (firstAt < 0)
                firstAt = timer.elapsed();
            order.append(i);
            statuses[i] = r.ok() ? 200 : r.status;
        });
        QCOMPARE(order, (QList<int>{1, 0, 2}));
        QVERIFY2(firstAt < 100, qPrintable(QStringLiteral("first answer after %1 ms").arg(firstAt)));
        QCOMPARE(statuses, (QList<int>{200, 200, 504}));
        QTRY_VERIFY_WITH_TIMEOUT(stuck->load(), 1000);
    }

    void soundCloudNativePlayback() {
#ifndef Q_MOC_RUN
        const auto old = soundcloud::token();
        const auto reset = qScopeGuard([old] {
            Http::setTestHandler({});
            if (old.isNull()) qunsetenv("SCANCORE_SOUNDCLOUD_ACCESS_TOKEN");
            else qputenv("SCANCORE_SOUNDCLOUD_ACCESS_TOKEN", old);
        });
        qputenv("SCANCORE_SOUNDCLOUD_ACCESS_TOKEN", "fixture");
        int calls = 0;
        Http::setTestHandler([&](const Request &req) -> std::optional<Response> {
            ++calls;
            Response r;
            r.status = 200;
            if (req.url.host() != "api.soundcloud.com" || !req.headers.contains({"Authorization", "OAuth fixture"})
                || req.guard(QUrl("https://example.org")).isEmpty()) throw Error("unexpected request");
            if (req.url.path() == "/tracks") {
                if (QUrlQuery(req.url).queryItemValue("q", QUrl::FullyDecoded) != "A & B") throw Error("wrong search");
                r.body = R"({"collection":[
                    {"urn":"soundcloud:tracks:123","user":{"username":"Artist"},"title":"Test","duration":1500,
                     "permalink_url":"https://soundcloud.com/artist/test","streamable":true,"access":"playable","sharing":"public"},
                    {"urn":"soundcloud:tracks:124","user":{"username":"Artist"},"title":"Preview",
                     "permalink_url":"https://soundcloud.com/artist/test2","streamable":true,"access":"preview","sharing":"public"}
                ]})";
            } else if (req.url.path() == "/users")
                r.body = R"([{"urn":"soundcloud:users:42","username":"User","followers_count":123}])";
            else if (req.url.path() == "/users/soundcloud:users:42/playlists")
                r.body = R"({"collection":[{"urn":"soundcloud:playlists:7","title":"Set","playlist_type":"album","sharing":"public"},
                                          {"urn":"soundcloud:playlists:8","title":"Private","sharing":"private"}]})";
            else if (req.url.path() == "/tracks/soundcloud:tracks:123/related" || req.url.path() == "/playlists/soundcloud:playlists:7/tracks")
                r.body = "[]";
            else if (req.url.path() == "/tracks/soundcloud:tracks:123/streams")
                r.body = R"({"hls_aac_160_url":"https://sndcdn.com.example/bad","hls_aac_96_url":"https://playback.media-streaming.soundcloud.cloud/test.m3u8"})";
            else if (req.url.path() == "/tracks/soundcloud:tracks:789/streams") r.status = 401;
            else r.status = 429;
            return r;
        });
        const auto list = soundcloud::search("A & B");
        QCOMPARE(list.size(), 1);
        const auto song = list.first().toMap();
        QCOMPARE(song.value("duration").toDouble(), 1.5);
        const auto result = soundcloud::stream(song.value("id").toString());
        QCOMPARE(result.value("url").toString(), QStringLiteral("https://playback.media-streaming.soundcloud.cloud/test.m3u8"));
        QVERIFY(result.value("headers").toMap().isEmpty());
        QVERIFY_THROWS_EXCEPTION(Error, soundcloud::stream("soundcloud:tracks:456"));
        QVERIFY_THROWS_EXCEPTION(Error, soundcloud::stream("soundcloud:tracks:789"));
        QVERIFY_THROWS_EXCEPTION(Error, soundcloud::stream("../other"));
        const auto people = soundcloud::browse("artists", "User", false);
        QCOMPARE(people.size(), 1);
        const auto sets = soundcloud::browse("releases", people.first().toMap().value("id").toString(), false);
        QCOMPARE(sets.size(), 1);
        QVERIFY(sets.first().toMap().value("album").toBool());
        QVERIFY(soundcloud::browse("set", "soundcloud:playlists:7", false).isEmpty());
        QVERIFY(soundcloud::browse("radio", "soundcloud:tracks:123", false).isEmpty());
        QVERIFY_THROWS_EXCEPTION(Error, soundcloud::browse("set", "../other", false));
        QVERIFY_THROWS_EXCEPTION(Error, soundcloud::browse("recent", "", false));
        qunsetenv("SCANCORE_SOUNDCLOUD_ACCESS_TOKEN");
        QVERIFY_THROWS_EXCEPTION(Error, soundcloud::search("no access"));
        QCOMPARE(calls, 8);
#endif
    }

    void wtrLabPublicMetadata() {
        using novels::WtrLab;
        const auto url = QStringLiteral("https://wtr-lab.com/en/novel/123/a-book");
        QCOMPARE(WtrLab::canonical(QUrl("http://www.wtr-lab.com/novel/123/a-book/chapter-2?lang=en#x")), url);
        QVERIFY(WtrLab::canonical(QUrl("https://wtr-lab.com.example/en/novel/123/a-book")).isEmpty());
        QVERIFY(WtrLab::canonical(QUrl("https://wtr-lab.com/en/novel/123/..")).isEmpty());
        QVERIFY_THROWS_EXCEPTION(Error, WtrLab::metadata("<html>missing</html>"));
        const auto data = WtrLab::metadata(R"(<script id="__NEXT_DATA__" type="application/json">
            {"props":{"pageProps":{"serie":{"serie_data":{"id":999,"raw_id":123,"slug":"a-book",
            "chapter_count":3,"data":{"title":"A book","author":"Author"}},
            "last_chapters":[{"order":3,"title":"Finale"}]}}}}</script>)");
        QList<novels::ChapterRef> chapters;
        const auto row = data.value("serie").toObject().value("serie_data");
        const QJsonObject list{{"series", QJsonArray{row}}, {"count", "11"}};
        QVERIFY(WtrLab::parseList(list, 1).hasNextPage);
        QVERIFY(!WtrLab::parseList(list, 2).hasNextPage);
        QCOMPARE(WtrLab::parseList(list, 1).items.first().url, url);
        const auto book = WtrLab::parseBook(url, data, chapters);
        QCOMPARE(book.title, QStringLiteral("A book"));
        QCOMPARE(chapters.size(), 3);
        QCOMPARE(chapters.first().url, url + "/chapter-1");
        QCOMPARE(chapters.last().title, QStringLiteral("Finale"));
        QCOMPARE(chapters.last().number, QStringLiteral("3"));
        QVERIFY_THROWS_EXCEPTION(Error, WtrLab::parseBook(url + "/invalid", {}, chapters));
        QVERIFY_THROWS_EXCEPTION(Error, WtrLab::parseBook(QStringLiteral("https://wtr-lab.com/en/novel/456/other"), data, chapters));
    }

    void automaticBatchLimitsAllSites() {
        std::atomic_int active{0};
        std::atomic_bool exceeded{false};
        QList<std::function<int()>> jobs;
        QStringList keys;
        for (int i = 0; i < 9; ++i) {
            keys.append(QString::number(i));
            jobs.append([&] {
                if (++active > 3)
                    exceeded = true;
                QThread::msleep(15);
                --active;
                return 1;
            });
        }
        int completed = 0;
        parallelByKeyEach<int>(jobs, keys, 3, [&](int, const Outcome<int> &outcome) {
            if (outcome.ok())
                ++completed;
        }, 3);
        QCOMPARE(completed, 9);
        QVERIFY(!exceeded.load());
    }

    // Library updates: one request at a time per site, sites side by side,
    // each outcome as it comes, and the fan-out pool left to searches.
    void batchesOneAtATimePerSite() {
        QMutex mutex;
        QHash<QString, int> running;
        QHash<QString, int> most;
        int sitesAtOnce = 0;
        int mostSitesAtOnce = 0;
        const QStringList keys{"a", "b", "a", "c", "a", "b"};
        QList<std::function<int()>> jobs;
        for (int i = 0; i < keys.size(); ++i)
            jobs.append([&, i, key = keys[i]] {
                {
                    QMutexLocker lock(&mutex);
                    if (running[key]++ == 0)
                        mostSitesAtOnce = std::max(mostSitesAtOnce, ++sitesAtOnce);
                    most[key] = std::max(most[key], running[key]);
                }
                // Long enough for the sites started together to overlap on a
                // busy machine.
                QThread::msleep(150);
                {
                    QMutexLocker lock(&mutex);
                    if (--running[key] == 0)
                        --sitesAtOnce;
                }
                if (i == 3)
                    throw Error(QStringLiteral("gone"), 404);
                return i * 10;
            });
        QList<int> order;
        const auto results = byKey(jobs, keys, 1, &order);
        for (int i = 0; i < 6; ++i)
            if (i != 3)
                QCOMPARE(*results[i].value, i * 10);
        QCOMPARE(results[3].status, 404);
        QCOMPARE(order.size(), 6);
        // A site's jobs one after another, in their order; sites side by
        // side. (Nothing timed: CI machines are slower by any amount.)
        QVERIFY(order.indexOf(0) < order.indexOf(2) && order.indexOf(2) < order.indexOf(4));
        QVERIFY(order.indexOf(1) < order.indexOf(5));
        QCOMPARE(most.value("a"), 1);
        QCOMPARE(most.value("b"), 1);
        QVERIFY(mostSitesAtOnce > 1);
        QCOMPARE(fanoutPool().activeThreadCount(), 0);

        // Cancelled: what has not begun is not run.
        const auto cancel = std::make_shared<std::atomic_bool>(true);
        CancelScope scope(cancel);
        for (const auto &r : byKey(jobs, keys, 1))
            QCOMPARE(r.status, 499);
    }

    // A site answering quickly is asked a little more at once, never more
    // than allowed; one that pushes back is paused and asked again; one
    // whose browser check could not be passed is not asked for the rest.
    void batchesFollowEachSitesPace() {
        QMutex mutex;
        QHash<QString, int> running;
        QHash<QString, int> most;
        QHash<QString, int> asked;
        int limited = 0;
        QStringList keys;
        for (int i = 0; i < 12; ++i)
            keys.append(QStringLiteral("quick"));
        keys << "busy" << "busy" << "checked" << "checked" << "checked";
        QList<std::function<int()>> jobs;
        for (int i = 0; i < keys.size(); ++i)
            jobs.append([&, i, key = keys[i]]() -> int {
                {
                    QMutexLocker lock(&mutex);
                    ++asked[key];
                    most[key] = std::max(most[key], ++running[key]);
                }
                // Quick for the scheduler (under 5 s), and long enough for the
                // three it allows at once to overlap on a busy machine.
                QThread::msleep(150);
                QMutexLocker lock(&mutex);
                --running[key];
                // The busy site's first answer is "too many requests".
                if (key == QLatin1String("busy") && limited++ == 0)
                    throw Error(QStringLiteral("Too many requests"), 429);
                if (key == QLatin1String("checked"))
                    throw Error(QStringLiteral("Browser check"), 403, QStringLiteral("https://checked.test/"));
                return i;
            });
        QElapsedTimer timer;
        timer.start();
        const auto results = byKey(jobs, keys, 3);
        QCOMPARE(most.value("quick"), 3);
        for (int i = 0; i < 12; ++i)
            QCOMPARE(*results[i].value, i);
        // Asked again after its pause, and both answered.
        QCOMPARE(asked.value("busy"), 3);
        QCOMPARE(*results[12].value, 12);
        QCOMPARE(*results[13].value, 13);
        QVERIFY(timer.elapsed() >= 4900);
        QCOMPARE(most.value("busy"), 1);
        // Only the first met the check; the rest were skipped.
        QCOMPARE(asked.value("checked"), 1);
        QCOMPARE(results[14].verifyUrl, QStringLiteral("https://checked.test/"));
        QCOMPARE(results[15].status, 499);
        QCOMPARE(results[16].status, 499);
    }

    void gunzip() {
        // Python's gzip, with a file name in the header.
        const auto packed = QByteArray::fromHex("1f8b08080000000002ff6261636b75702e7461636869626b000b7676f473f60f7255484a4cce2e2d50081ee58ff2e9c8070008b786ca80020000");
        QCOMPARE(local::gunzip(packed), QByteArray("SCANCORE backup ").repeated(40));
        QVERIFY(local::gunzip(packed.left(12)).isEmpty());
        QVERIFY(local::gunzip("not gzip at all").isEmpty());
    }

    void protoWriterRoundTrip() {
        // What a Mihon backup export writes reads back the same, gzipped.
        ProtoWriter chapter;
        chapter.text(1, QStringLiteral("/chapter/1"));
        chapter.boolean(4, true);
        chapter.fixed32(9, 12.5f);
        ProtoWriter manga;
        manga.varint(1, quint64(Q_INT64_C(2499283573021220255)));
        manga.text(3, QString::fromUtf8("Título"));
        manga.message(16, chapter);
        ProtoWriter backup;
        backup.message(1, manga);
        const auto packed = local::gzip(backup.data());
        QVERIFY(packed.startsWith("\x1f\x8b"));
        const auto data = local::gunzip(packed);
        QCOMPARE(data, backup.data());
        Proto root(data);
        QVERIFY(root.next());
        QCOMPARE(root.field(), 1);
        Proto m(root.bytes());
        QVERIFY(m.next());
        QCOMPARE(m.varint(), quint64(Q_INT64_C(2499283573021220255)));
        QVERIFY(m.next());
        QCOMPARE(m.text(), QString::fromUtf8("Título"));
        QVERIFY(m.next());
        QCOMPARE(m.field(), 16);
        Proto c(m.bytes());
        QVERIFY(c.next() && c.text() == QStringLiteral("/chapter/1"));
        QVERIFY(c.next() && c.varint() == 1);
        QVERIFY(c.next());
        QCOMPARE(c.number(), 12.5);
    }


    // The published source list holds no sites: reading comes from
    // extensions and the reader's own files and servers.
    void manifestHoldsNoSites() {
        QFile file(QStringLiteral(SCANCORE_SOURCE_DIR "/sources/manifest.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto doc = QJsonDocument::fromJson(file.readAll()).object();
        QVERIFY(doc.value("version").toInt() >= 1);
        QVERIFY(doc.value("comics").isArray());
        QVERIFY(doc.value("comics").toArray().isEmpty());
        QVERIFY(doc.value("novels").toArray().isEmpty());
        QVERIFY(!doc.contains("anime"));
    }

    // Last: it opens a database (for the content language), which the
    // tests above run without.
    void resolveNames() {
        QTemporaryDir dir;
        Database::open(dir.filePath(QStringLiteral("resolve.db")));
        // No source is in the content language: the sources' own order.
        Database::setPref(QStringLiteral("language"), QStringLiteral("fr"));
        // Stand-in sources for "Read from".
        struct Config {
            QString language;
        };
        struct Fake {
            QString name;
            Config cfg;
            QList<comics::Summary> hits;
            QString key() const { return name; }
            QString label() const { return name; }
            const Config &config() const { return cfg; }
            QList<comics::Summary> search(const QString &) const { return hits; }
        };
        const auto hit = [](const QString &title, const QString &url, const QStringList &names = {}) {
            comics::Summary s;
            s.title = title;
            s.url = url;
            s.names = names;
            return s;
        };
        // Listed only under its Russian name, known in English as an
        // alternative: found. A spin-off carrying the series' name as an
        // alternative loses to the series itself.
        auto ru = std::make_shared<Fake>(Fake{QStringLiteral("ru"), {QStringLiteral("ru")},
                                              {hit(QString::fromUtf8("Поднятие уровня"), QStringLiteral("ru:1"), {QStringLiteral("Solo Leveling")})}});
        auto es = std::make_shared<Fake>(Fake{QStringLiteral("es"), {QStringLiteral("es")},
                                              {hit(QStringLiteral("Solo Leveling: Spin-off"), QStringLiteral("es:2"), {QStringLiteral("Solo Leveling")}),
                                               hit(QStringLiteral("Solo Leveling"), QStringLiteral("es:1"))}});
        auto none = std::make_shared<Fake>(Fake{QStringLiteral("en"), {QStringLiteral("en")}, {hit(QStringLiteral("Other"), QStringLiteral("en:1"))}});
        const auto matches = resolveAcross<std::shared_ptr<Fake>>({ru, es, none}, {QStringLiteral("Solo Leveling")});
        QCOMPARE(matches.size(), 2);
        QCOMPARE(matches[0].toMap().value("url").toString(), QStringLiteral("ru:1"));
        QCOMPARE(matches[1].toMap().value("url").toString(), QStringLiteral("es:1"));
    }

    // "Read from" asks built-in sources unless an extension is picked.
    void resolveScope() {
        const QString mangadex = QStringLiteral("mihon:2499283573021220255");
        QVERIFY(resolveAsks({}, QStringLiteral("asura"), true, false, true));
        QVERIFY(!resolveAsks({}, QStringLiteral("asura"), true, false, false));
        QVERIFY(!resolveAsks({}, mangadex, true, true, true));
        QVERIFY(resolveAsks(QStringLiteral("extensions"), mangadex, true, true, false));
        QVERIFY(!resolveAsks(QStringLiteral("extensions"), mangadex, false, true, false));
        QVERIFY(!resolveAsks(QStringLiteral("extensions"), QStringLiteral("asura"), true, false, true));
        QVERIFY(resolveAsks(mangadex, mangadex, true, true, false));
        QVERIFY(!resolveAsks(mangadex, QStringLiteral("mihon:1"), true, true, true));
        QVERIFY(!resolveAsks(mangadex, QStringLiteral("asura"), true, false, true));
    }
};

QTEST_GUILESS_MAIN(Parsing)
#include "tst_parsing.moc"
