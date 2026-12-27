// LNReader plugins in SCANCORE's runtime (src/plugins), offline: a fixture
// plugin (tests/fixtures/plugins) against a fixture site on novels.test.

#include "core/Cookies.h"
#include "core/Database.h"
#include "core/Http.h"
#include "plugins/PluginSource.h"
#include "plugins/Runtime.h"

#include <QElapsedTimer>
#include <QFile>
#include <QHostAddress>
#include <QJsonDocument>
#include <QTcpServer>
#include <QTemporaryDir>
#include <QTimeZone>
#include <QUrlQuery>
#include <QtTest>

using namespace sc;
using namespace sc::plugins;

class Plugins : public QObject {
    Q_OBJECT

    QTemporaryDir m_dir;
    PluginRef m_plugin{QStringLiteral("lnreader:fixture"), QStringLiteral("fixture"),
                       QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/plugins/fixture.js")};
    QByteArray m_lastSearch;
    Headers m_redirectHeaders;
    Headers m_asked;
    int m_busyCalls = 0;

private slots:
    void initTestCase() {
        Database::open(m_dir.filePath(QStringLiteral("test.db")));
        Http::setTestHandler([this](const Request &request) -> std::optional<Response> {
            if (request.url.host() == QLatin1String("music.test")) {
                m_redirectHeaders = request.headers;
                Response r;
                r.status = 200;
                r.finalUrl = request.url;
                r.contentType = "application/json";
                r.body = R"([{"n":7,"name":"Gurenge","by":"LiSA","s":239.5}])";
                return r;
            }
            if (request.url.host() != QLatin1String("novels.test"))
                return std::nullopt;
            Response r;
            r.status = 200;
            r.finalUrl = request.url;
            r.contentType = "text/html; charset=utf-8";
            const auto path = request.url.path();
            if (path == QLatin1String("/book.epub")) {
                r.body = QByteArray::fromHex("504b00ff80cafe");
                r.contentType = "application/epub+zip";
                return r;
            }
            if (path == QLatin1String("/popular")) {
                r.body = "<a href=\"/novel/1\" data-cover=\"https://novels.test/c1.jpg\">First Book</a>"
                         "<a href=\"/novel/2\" data-cover=\"\">Second Book</a>";
                if (request.url.query().contains(QLatin1String("sort=hot")))
                    r.body = "<a href=\"/novel/2\" data-cover=\"\">Second Book</a>";
            } else if (path == QLatin1String("/search") && request.method == "POST") {
                m_lastSearch = request.body;
                r.contentType = "application/json";
                r.body = R"({"results":[{"name":"First Book","path":"/novel/1"}]})";
            } else if (path == QLatin1String("/novel/1")) {
                r.body = "<h1>First Book</h1><div class=\"summary\">\n  A long\n  story.\n</div>"
                         "<li data-path=\"/novel/1/c1\" data-time=\"2026-01-01\">Chapter 1</li>"
                         "<li data-path=\"/novel/1/c2\" data-time=\"\">Chapter 2</li>";
            } else if (path == QLatin1String("/novel/1/c1")) {
                r.body = "<p>It began.</p><p>It went on.</p>";
            } else if (path == QLatin1String("/hop")) {
                r.status = 302;
                r.headers = {{"Location", QUrlQuery(request.url).queryItemValue(QStringLiteral("to"), QUrl::FullyDecoded).toUtf8()}};
            } else if (path == QLatin1String("/inspect-headers")) {
                m_redirectHeaders = request.headers;
            } else if (path == QLatin1String("/checked")) {
                // Cloudflare: only the browser that has its pass gets in.
                m_asked = request.headers;
                r.status = 403;
                r.body = "<title>Just a moment...</title>";
            } else if (path == QLatin1String("/busy")) {
                // Refused until asked again, naming the delay in the query.
                if (++m_busyCalls == 1) {
                    r.status = 429;
                    r.headers = {{"Retry-After", QUrlQuery(request.url).queryItemValue(QStringLiteral("after")).toUtf8()}};
                }
            } else {
                r.status = 404;
            }
            return r;
        });
    }

    void guardedRedirectHeaders() {
        Request request;
        request.guard = [](const QUrl &) { return QString(); };
        request.headers = {{"Authorization", "fixture"}, {"cOoKiE", "session=fixture"},
                           {"X-Source-Secret", "fixture"}, {"Range", "bytes=0-31"}};
        const auto follow = [&](const QString &target) {
            request.url = QUrl(QStringLiteral("https://novels.test/hop"));
            QUrlQuery query;
            query.addQueryItem(QStringLiteral("to"), target);
            request.url.setQuery(query);
            m_redirectHeaders.clear();
            QCOMPARE(Http::send(request).status, 200);
        };
        follow(QStringLiteral("https://novels.test:443/inspect-headers"));
        QCOMPARE(m_redirectHeaders, request.headers);
        const Headers transfer{{"Range", "bytes=0-31"}};
        follow(QStringLiteral("https://novels.test:8443/inspect-headers"));
        QCOMPARE(m_redirectHeaders, transfer);
        follow(QStringLiteral("https://music.test/inspect-headers"));
        QCOMPARE(m_redirectHeaders, transfer);
    }

    // Requests without a guard follow redirects by hand when they carry
    // credentials: those stay with their origin, the rest goes on.
    void unguardedRedirectCredentials() {
        Request request;
        request.headers = {{"Authorization", "fixture"}, {"Cookie", "session=fixture"}, {"X-Auth-Token", "fixture"},
                           {"Referer", "https://novels.test/"}, {"Range", "bytes=0-31"}};
        const auto follow = [&](const QString &target) {
            request.url = QUrl(QStringLiteral("https://novels.test/hop"));
            QUrlQuery query;
            query.addQueryItem(QStringLiteral("to"), target);
            request.url.setQuery(query);
            m_redirectHeaders.clear();
            QCOMPARE(Http::send(request).status, 200);
        };
        follow(QStringLiteral("https://novels.test/inspect-headers"));
        QCOMPARE(m_redirectHeaders, request.headers);
        const Headers kept{{"Referer", "https://novels.test/"}, {"Range", "bytes=0-31"}};
        follow(QStringLiteral("https://novels.test:8443/inspect-headers"));
        QCOMPARE(m_redirectHeaders, kept);
        follow(QStringLiteral("https://music.test/inspect-headers"));
        QCOMPARE(m_redirectHeaders, kept);
        // Never down to http.
        request.url = QUrl(QStringLiteral("https://novels.test/hop?to=http%3A%2F%2Fnovels.test%2Finspect-headers"));
        QVERIFY_THROWS_EXCEPTION(Error, Http::send(request));
        QVERIFY(Http::isCredentialHeader("x-api-key"));
        QVERIFY(Http::isCredentialHeader("X-CSRF-Token"));
        QVERIFY(!Http::isCredentialHeader("Accept-Language"));
        QVERIFY(!Http::isCredentialHeader("Referer"));
    }

    // A 429 naming a short delay is retried once after it; a long one is not.
    void retryAfter() {
        Response busy;
        const auto now = QDateTime(QDate(2026, 10, 21), QTime(7, 28), QTimeZone::UTC);
        busy.headers = {{"Retry-After", "3"}};
        QCOMPARE(Http::retryAfterMs(busy, now), 3000);
        busy.headers = {{"retry-after", "Wed, 21 Oct 2026 07:28:05 GMT"}};
        QCOMPARE(Http::retryAfterMs(busy, now), 5000);
        busy.headers = {{"Retry-After", "soon"}};
        QCOMPARE(Http::retryAfterMs(busy, now), -1);
        busy.headers = {};
        QCOMPARE(Http::retryAfterMs(busy, now), -1);

        m_busyCalls = 0;
        QElapsedTimer timer;
        timer.start();
        QCOMPARE(Http::get(QUrl(QStringLiteral("https://novels.test/busy?after=1"))).status, 200);
        QCOMPARE(m_busyCalls, 2);
        QVERIFY(timer.elapsed() >= 950);
        m_busyCalls = 0;
        timer.restart();
        QCOMPARE(Http::get(QUrl(QStringLiteral("https://novels.test/busy?after=120"))).status, 429);
        QCOMPARE(m_busyCalls, 1);
        QVERIFY(timer.elapsed() < 500);
    }

    // Music plugins (docs/music-plugins.md) run in the same runtime.
    void musicPlugin() {
        const PluginRef music{QStringLiteral("music:musicfix"), QStringLiteral("musicfix"),
                              QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/plugins/music-fixture.js")};
        QCOMPARE(Runtime::info(music).value("name").toString(), QStringLiteral("Fixture Music"));
        const auto songs = Runtime::call(music, QStringLiteral("searchSongs"), {QStringLiteral("gurenge"), 1}).toArray();
        QCOMPARE(songs.size(), 1);
        const auto song = songs.first().toObject();
        QCOMPARE(song.value("title").toString(), QStringLiteral("Gurenge"));
        QCOMPARE(song.value("artist").toString(), QStringLiteral("LiSA"));
        // What it put on the song comes back to it.
        const auto stream = Runtime::call(music, QStringLiteral("streamOf"), {song}).toObject();
        QCOMPARE(stream.value("url").toString(), QStringLiteral("https://music.test/stream/s7.ogg"));
        QCOMPARE(stream.value("headers").toObject().value("Referer").toString(), QStringLiteral("https://music.test/"));
        QVERIFY(Runtime::call(music, QStringLiteral("lyricsOf"), {song}).toObject().value("synced").toString().startsWith("[00:01.00]"));
        // Optional methods it lacks say so.
        QVERIFY_THROWS_EXCEPTION(Error, Runtime::call(music, QStringLiteral("popularSongs"), {1}));
        // The home view (docs/music-plugins.md): an item comes back as given.
        const auto home = Runtime::call(music, QStringLiteral("musicHome"), {QJsonValue()}).toObject();
        QCOMPARE(home.value("tab").toString(), QStringLiteral("all"));
        const auto album = home.value("shelves").toArray().at(0).toObject().value("items").toArray().at(0).toObject();
        QCOMPARE(Runtime::call(music, QStringLiteral("musicOpen"), {album, QJsonValue()}).toObject().value("title").toString(), QStringLiteral("First"));
        QCOMPARE(Runtime::call(music, QStringLiteral("musicRadio"), {song}).toArray().at(0).toObject().value("title").toString(), QStringLiteral("Ten"));
        // A novel plugin is not a music plugin, nor the other way round.
        const PluginRef wrong{QStringLiteral("music:fixture"), QStringLiteral("fixture"), m_plugin.path};
        QVERIFY_THROWS_EXCEPTION(Error, Runtime::call(wrong, QStringLiteral("searchSongs"), {QStringLiteral("x"), 1}));
        const PluginRef wrong2{QStringLiteral("lnreader:musicfix"), QStringLiteral("musicfix"), music.path};
        QVERIFY_THROWS_EXCEPTION(Error, Runtime::info(wrong2));
    }

    void declaresItself() {
        const auto info = Runtime::info(m_plugin);
        QCOMPARE(info.value("id").toString(), QStringLiteral("fixture"));
        QCOMPARE(info.value("version").toString(), QStringLiteral("1.2.0"));
        QCOMPARE(info.value("filters").toObject().value("sort").toObject().value("type").toString(), QStringLiteral("Picker"));
        QVERIFY(info.value("pluginSettings").toObject().contains("greeting"));
    }

    void binaryResponse() {
        const auto bytes = Runtime::call(m_plugin, QStringLiteral("binary"), {}).toArray();
        QCOMPARE(bytes, QJsonArray({80, 75, 0, 255, 128, 202, 254}));
    }

    void royalRoadBrowserCheck() {
        QFile fixture(m_dir.filePath(QStringLiteral("royalroad.js")));
        QVERIFY(fixture.open(QIODevice::WriteOnly));
        QVERIFY(fixture.write(R"js(
            exports.default = {
                id: "royalroad",
                parseNovel: function () {},
                searchNovels: function (query) { return Promise.reject(new Error(query)); }
            };
        )js") > 0);
        fixture.close();

        ext::SourceEntry entry;
        entry.key = QStringLiteral("lnreader:royalroad");
        entry.id = QStringLiteral("royalroad");
        entry.baseUrl = QStringLiteral("https://www.royalroad.com/");
        entry.path = fixture.fileName();
        PluginSource source(entry);
        const auto check = [&](const QString &message, const QString &verifyUrl) {
            try {
                source.browse(QStringLiteral("search"), 1, message, {});
                QFAIL("Expected the fixture plugin to reject the request.");
            } catch (const Error &error) {
                QVERIFY(error.message().contains(message));
                QCOMPARE(error.verifyUrl(), verifyUrl);
            }
        };
        check(QStringLiteral("Captcha error, please open in webview"), QStringLiteral("https://www.royalroad.com/"));
        check(QStringLiteral("Could not reach site (403) try to open in webview."), QStringLiteral("https://www.royalroad.com/"));
        check(QStringLiteral("Royal Road's bot check could not be passed."),
              QStringLiteral("https://www.royalroad.com/"));
        check(QStringLiteral("The site is unavailable."), QString());
    }

    // A site's check: plugins ask as the browser it is passed in, a pass is
    // used with no other name, and the check opens on the page that was
    // refused.
    void passesAreForOneBrowser() {
        ext::SourceEntry entry;
        entry.key = QStringLiteral("lnreader:checked");
        entry.id = QStringLiteral("checked");
        entry.baseUrl = QStringLiteral("https://www.novels.test/");
        entry.path = QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/plugins/checked.js");
        PluginSource source(entry);
        const auto agent = [this] {
            QByteArrayList all;
            for (const auto &[name, value] : m_asked)
                if (name.compare("User-Agent", Qt::CaseInsensitive) == 0)
                    all.append(value);
            return all.join('|');
        };
        const auto verify = [&](const QString &page) {
            try {
                source.browse(QStringLiteral("search"), 1, page, {});
            } catch (const Error &error) {
                return error.verifyUrl();
            }
            return QStringLiteral("no error");
        };
        int found = 0;
        Http::setCheckAgent([&] { ++found; return QByteArray("Web view 150"); });
        source.browse(QStringLiteral("popular"), 1, {}, {});
        QCOMPARE(agent(), QByteArray("Web view 150"));
        const auto page = QStringLiteral("https://novels.test/checked?s=a%20b");
        QCOMPARE(verify(page), page);
        QCOMPARE(agent(), QByteArray("Plugin"));
        QNetworkCookie pass("cf_clearance", "1");
        pass.setDomain(QStringLiteral(".novels.test"));
        pass.setPath(QStringLiteral("/"));
        pass.setExpirationDate(QDateTime::currentDateTimeUtc().addDays(1));
        QVERIFY(CookieJar::shared().insertCookie(pass));
        QVERIFY(Http::passedCheck(QUrl(page)) && !Http::passedCheck(QUrl(QStringLiteral("https://other.test/"))));
        QCOMPARE(verify(page), page);
        QCOMPARE(agent(), QByteArray("Web view 150"));
        QCOMPARE(found, 1);
        // Another site's page is not the source's to open.
        QCOMPARE(verify(QStringLiteral("https://music.test/checked")), QString());
        CookieJar::shared().deleteCookie(pass);
        Http::setCheckAgent({});
        QCOMPARE(Http::checkAgent(), Http::userAgent());
    }

    // When a chapter came out goes along with it.
    void chapterDates() {
        ext::SourceEntry entry;
        entry.key = m_plugin.key;
        entry.id = m_plugin.id;
        entry.path = m_plugin.path;
        PluginSource source(entry);
        QList<novels::ChapterRef> chapters;
        source.book(source.search(QStringLiteral("first")).first().url, chapters);
        QCOMPARE(chapters.size(), 2);
        QCOMPARE(chapters[0].released, QStringLiteral("2026-01-01"));
        QVERIFY(chapters[1].released.isEmpty());
    }

    void browsesAndFilters() {
        QElapsedTimer timer;
        timer.start();
        const auto popular = Runtime::call(m_plugin, QStringLiteral("popularNovels"), {1, QJsonObject{{"showLatestNovels", false}}}).toArray();
        QCOMPARE(popular.size(), 2);
        QCOMPARE(popular[0].toObject().value("name").toString(), QStringLiteral("First Book"));
        QCOMPARE(popular[0].toObject().value("cover").toString(), QStringLiteral("https://novels.test/c1.jpg"));
        // A warm engine answers quickly (timer, fake network, regexes).
        timer.restart();
        const auto hot = Runtime::call(m_plugin, QStringLiteral("popularNovels"),
                                       {1, QJsonObject{{"filters", QJsonObject{{"sort", QJsonObject{{"value", "hot"}}}}}}})
                             .toArray();
        QCOMPARE(hot.size(), 1);
        QVERIFY2(timer.elapsed() < 200, qPrintable(QStringLiteral("%1 ms").arg(timer.elapsed())));
    }

    void searchesWithAForm() {
        const auto found = Runtime::call(m_plugin, QStringLiteral("searchNovels"), {QStringLiteral("first one"), 2}).toArray();
        QCOMPARE(found.size(), 1);
        QVERIFY(m_lastSearch.contains("name=\"q\"\r\n\r\nfirst one"));
        QVERIFY(m_lastSearch.contains("name=\"page\"\r\n\r\n2"));
    }

    void readsABookAndAChapter() {
        const auto novel = Runtime::call(m_plugin, QStringLiteral("parseNovel"), {QStringLiteral("/novel/1")}).toObject();
        QCOMPARE(novel.value("name").toString(), QStringLiteral("First Book"));
        // The "s" regex flag worked (the summary spans lines).
        QCOMPARE(novel.value("summary").toString(), QStringLiteral("A long\n  story."));
        QCOMPARE(novel.value("chapters").toArray().size(), 2);
        QCOMPARE(novel.value("status").toString(), QStringLiteral("Ongoing"));
        const auto html = Runtime::call(m_plugin, QStringLiteral("parseChapter"), {QStringLiteral("/novel/1/c1")}).toString();
        QCOMPARE(html, QStringLiteral("<p>It began.</p><p>It went on.</p>"));
    }

    void keepsItsStorage() {
        QCOMPARE(Runtime::call(m_plugin, QStringLiteral("remember"), {QStringLiteral("kept")}).toString(), QStringLiteral("kept"));
        // A fresh engine reads it back from the database.
        Runtime::unload(m_plugin.key);
        QCOMPARE(Runtime::call(m_plugin, QStringLiteral("recall")).toObject().value("value").toString(), QStringLiteral("kept"));
    }

    void bundledLibraries() {
        if (!Runtime::missingLibraries().isEmpty())
            QSKIP("This build has no bundled plugin libraries.");
        const auto html = QStringLiteral("<ul class=\"list\"><li><a href=\"/b/1\"> One </a></li><li class=\"ad\">Ad</li>"
                                         "<li><a href=\"/b/2\">Two</a></li></ul><p class=\"body\">Hi <b>there</b></p>");
        QElapsedTimer timer;
        timer.start();
        QJsonObject out;
        try {
            out = Runtime::call(m_plugin, QStringLiteral("scrape"), {html}).toObject();
        } catch (const Error &e) {
            QFAIL(qPrintable(e.message()));
        }
        QCOMPARE(out.value("titles").toArray(), (QJsonArray{"One", "Two"}));
        QCOMPARE(out.value("first").toString(), QStringLiteral("/b/1"));
        QCOMPARE(out.value("items").toInt(), 3);
        QCOMPARE(out.value("date").toString(), QStringLiteral("2026-01-13"));
        QCOMPARE(out.value("body").toString(), QStringLiteral("Hi <b>there</b>"));
        qInfo("cheerio, htmlparser2 and dayjs: %lld ms", timer.elapsed());
    }

    void webApis() {
        const auto out = Runtime::call(m_plugin, QStringLiteral("text")).toArray();
        QCOMPARE(out[0].toInt(), 6);
        QCOMPARE(out[1].toString(), QStringLiteral("héllo"));
        QCOMPARE(out[2].toString(), QStringLiteral("aGk="));
        QCOMPARE(out[3].toString(), QStringLiteral("hi"));
        QCOMPARE(out[4].toString(), QStringLiteral("https://x.test/a?b=1#c"));
    }

    void newerLibraries() {
        const auto out = Runtime::call(m_plugin, QStringLiteral("newerLibs")).toArray();
        QCOMPARE(out[0].toString(), QStringLiteral("Novel not found (404), it may have been removed from this source."));
        QCOMPARE(out[1].toString(), QStringLiteral("Too many requests (429). Please try again later."));
        QCOMPARE(out[2].toBool(), true);
        QCOMPARE(out[3].toBool(), false);
        QCOMPARE(out[4].toBool(), true);
        QCOMPARE(out[5].toString(), QStringLiteral("<p>It began.</p><p>It went on.</p>"));
        QCOMPARE(out[6].toString(), QStringLiteral("MultiText"));
        // A MultiText filter is one comma-separated field.
        const QJsonObject filters{{"tags", QJsonObject{{"type", "MultiText"}, {"label", "Tags"}, {"value", QJsonArray{"a", "b"}}}}};
        const auto sheet = PluginSource::toFilterSheet(filters);
        QCOMPARE(sheet[0].toObject().value("state").toString(), QStringLiteral("a, b"));
        const auto back = PluginSource::fromFilterSheet(filters, {QJsonObject{{"key", "tags"}, {"state", " x , ,y"}}});
        QCOMPARE(back.value("tags").toObject().value("value").toArray(), (QJsonArray{"x", "y"}));
    }

    void failuresAndLimits() {
        try {
            Runtime::call(m_plugin, QStringLiteral("fails"));
            QFAIL("no error");
        } catch (const Error &e) {
            QCOMPARE(e.message(), QStringLiteral("The site changed."));
        }
        // Plugins cannot reach this device or its network.
        try {
            Runtime::call(m_plugin, QStringLiteral("local"));
            QFAIL("reached a local address");
        } catch (const Error &e) {
            QVERIFY(e.message().contains(QLatin1String("this device")));
        }
        // Nor SCANCORE's own site or the sync server, whose cookies are the
        // account's session; the same hosts get no cookies from browser
        // checks or extensions.
        QVERIFY(CookieJar::isProtected(QUrl(QStringLiteral("https://scancore.onl/api/auth/session"))));
        QVERIFY(CookieJar::isProtected(QUrl(QStringLiteral("https://www.scancore.onl/"))));
        QVERIFY(!CookieJar::isProtected(QUrl(QStringLiteral("https://notscancore.onl/"))));
        QVERIFY(!CookieJar::isProtected(QUrl(QStringLiteral("https://sync.example.com/"))));
        Database::setPref(QStringLiteral("account.site"), QStringLiteral("https://sync.example.com"));
        CookieJar::refreshProtected();
        QVERIFY(CookieJar::isProtected(QUrl(QStringLiteral("https://sync.example.com/api/sync"))));
        for (const auto *url : {"https://scancore.onl/api/auth/session", "https://sync.example.com/api/sync"}) {
            try {
                Runtime::call(m_plugin, QStringLiteral("reach"), {QString::fromLatin1(url)});
                QFAIL("reached SCANCORE's own site");
            } catch (const Error &e) {
                QVERIFY(e.message().contains(QLatin1String("own site")));
            }
        }
        // Nor by a redirect from a site they may reach: every hop is asked.
        for (const auto *to : {"https://scancore.onl/api/auth/session", "https://127.0.0.1:9/", "https://[::ffff:127.0.0.1]/"}) {
            try {
                Runtime::call(m_plugin, QStringLiteral("reach"),
                              {QStringLiteral("https://novels.test/hop?to=") + QString::fromLatin1(QUrl::toPercentEncoding(QString::fromLatin1(to)))});
                QFAIL("followed a redirect it may not");
            } catch (const Error &e) {
                QVERIFY2(e.message().contains(QLatin1String("own site")) || e.message().contains(QLatin1String("this device")),
                         qPrintable(e.message()));
            }
        }
        // Addresses that are this device or its network, however written.
        for (const auto *local : {"127.0.0.1", "10.1.2.3", "100.101.15.55", "169.254.1.1", "172.20.0.1", "192.168.1.1", "0.0.0.0",
                                  "::1", "::", "::ffff:127.0.0.1", "fe80::1", "fd7a:115c:a1e0::1", "64:ff9b::a00:1"})
            QVERIFY2(Http::isLocalAddress(QHostAddress(QString::fromLatin1(local))), local);
        for (const auto *global : {"1.1.1.1", "104.16.1.1", "2606:4700::1111"})
            QVERIFY2(!Http::isLocalAddress(QHostAddress(QString::fromLatin1(global))), global);
        // Of a site's addresses, the first that takes a connection when the
        // usual one does not.
        {
            QTcpServer server;
            QVERIFY(server.listen(QHostAddress(QStringLiteral("127.0.0.1"))));
            const QHostAddress live(QStringLiteral("127.0.0.1")), dead(QStringLiteral("127.0.0.77"));
            const auto port = server.serverPort();
            QCOMPARE(Http::answering({dead, live}, port, 400), live);
            QVERIFY(Http::answering({live, dead}, port, 400).isNull());
            QVERIFY(Http::answering({live}, port, 400).isNull());
            server.close();
            QVERIFY(Http::answering({dead, live}, port, 400).isNull());
        }
        Database::setPref(QStringLiteral("account.site"), QString());
        CookieJar::refreshProtected();
        // A plugin that never returns is stopped at its limit, and the
        // engine still works afterwards.
        QElapsedTimer timer;
        timer.start();
        try {
            Runtime::call(m_plugin, QStringLiteral("spin"), {}, 800);
            QFAIL("spin returned");
        } catch (const Error &e) {
            QCOMPARE(e.status(), 504);
        }
        QVERIFY(timer.elapsed() < 2000);
        QCOMPARE(Runtime::call(m_plugin, QStringLiteral("popularNovels"), {1, QJsonObject{}}).toArray().size(), 2);
    }
};

QTEST_MAIN(Plugins)
#include "tst_plugins.moc"
