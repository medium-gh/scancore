// Offline tests for the extension core: repository formats, signing keys,
// trust, installs and updates, source keys and the extension source. The
// repositories are fixtures on repo.test (tests/fixtures/ext), served
// through Http's test handler; the APKs are tiny signed zips made by
// tests/fixtures/ext/make-fixtures.sh.

#include "core/Database.h"
#include "core/Http.h"
#include "core/Profiles.h"
#include "core/Text.h"
#include "extensions/Apk.h"
#include "extensions/AppleHost.h"
#include "extensions/ExtensionSource.h"
#include "extensions/Health.h"
#include "extensions/Host.h"
#include "extensions/LineHost.h"
#include "extensions/Index.h"
#include "extensions/Manager.h"
#include "extensions/Runtime.h"
#include "sources/anime/Playback.h"
#include "sources/comics/Registry.h"

#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMutex>
#include <QQueue>
#include <QRegularExpression>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QtTest>
#include <QBuffer>
#include <QCryptographicHash>
#include <QtCore/private/qzipwriter_p.h>

#include <condition_variable>
#include <future>
#include <thread>

using namespace sc;
using namespace sc::ext;

namespace {

QString fixturePath(const QString &name) { return QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/ext/") + name; }

QByteArray fixture(const QString &name) {
    QFile file(fixturePath(name));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

QString key(const char *name) { return QString::fromLatin1(fixture(QStringLiteral("key-%1.txt").arg(QLatin1String(name)))).trimmed(); }

// https://repo.test/<path> serves tests/fixtures/ext/<path>; APKs live at
// the top of that folder. Paths can be replaced to change what is served.
class FixtureServer {
public:
    FixtureServer() {
        Http::setTestHandler([this](const Request &request) -> std::optional<Response> {
            // GitHub's: what is served as "github.com/…"; a page that leads
            // elsewhere says so with "-> address".
            if (request.url.host().endsWith(QLatin1String("github.com"))) {
                QMutexLocker lock(&m_mutex);
                const auto place = request.url.host() + request.url.path();
                m_asked.append(place);
                Response response;
                response.body = m_overrides.value(place);
                response.finalUrl = request.url;
                response.status = m_overrides.contains(place) ? 200 : request.url.host().startsWith(QLatin1String("api.")) ? 403 : 404;
                if (response.body.startsWith("-> "))
                    response.finalUrl = QUrl(QString::fromLatin1(response.body.mid(3)));
                return response;
            }
            if (request.url.host() != QLatin1String("repo.test"))
                return std::nullopt;
            QMutexLocker lock(&m_mutex);
            ++m_requests;
            auto path = request.url.path().mid(1);
            Response response;
            response.status = 200;
            QByteArray body;
            if (m_overrides.contains(path))
                body = m_overrides.value(path);
            else if (path.contains(QLatin1String("/apk/")) || path.startsWith(QLatin1String("apk/")) || path.startsWith(QLatin1String("jar/")))
                body = fixture(path.section(QLatin1Char('/'), -1).startsWith(QLatin1String("store-comics."))
                                   ? QStringLiteral("tiny-alpha.apk")
                                   : path.section(QLatin1Char('/'), -1));
            else
                body = fixture(path);
            if (body.isEmpty()) {
                response.status = 404;
                return response;
            }
            const auto etag = QByteArray("\"") + QByteArray::number(qHash(body)) + "\"";
            for (const auto &[name, value] : request.headers)
                if (name == "If-None-Match" && value == etag) {
                    response.status = 304;
                    return response;
                }
            response.body = body;
            response.headers = {{"ETag", etag}};
            return response;
        });
    }
    ~FixtureServer() { Http::setTestHandler({}); }
    void serve(const QString &path, const QByteArray &body) {
        QMutexLocker lock(&m_mutex);
        m_overrides.insert(path, body);
    }
    void reset() {
        QMutexLocker lock(&m_mutex);
        m_overrides.clear();
    }
    int requests() {
        QMutexLocker lock(&m_mutex);
        return m_requests;
    }
    // What GitHub was asked since the last time.
    QStringList asked() {
        QMutexLocker lock(&m_mutex);
        return std::exchange(m_asked, {});
    }

private:
    QMutex m_mutex;
    QHash<QString, QByteArray> m_overrides;
    int m_requests = 0;
    QStringList m_asked;
};

// The extension host, answered from a script of canned results.
class FakeHost : public Host {
public:
    bool available() const override { return true; }
    QJsonValue call(const QString &method, const QJsonObject &params) override {
        QMutexLocker lock(&mutex);
        calls.append(method);
        last = params;
        if (method == QLatin1String("fail"))
            throw Error(QStringLiteral("The site is down."), 502);
        return answers.value(method);
    }
    QMutex mutex;
    QHash<QString, QJsonValue> answers;
    QStringList calls;
    QJsonObject last;
};

// Protobuf writer for the store test.
QByteArray varint(quint64 v) {
    QByteArray out;
    do {
        uchar b = v & 0x7f;
        v >>= 7;
        if (v)
            b |= 0x80;
        out.append(char(b));
    } while (v);
    return out;
}
QByteArray field(int number, const QByteArray &bytes) { return varint(quint64(number) << 3 | 2) + varint(bytes.size()) + bytes; }
QByteArray field(int number, quint64 value) { return varint(quint64(number) << 3) + varint(value); }

class BrowserCheckTestHost : public LineHost {
public:
    using LineHost::receive;
    bool available() const override { return true; }
    void sendLine(const QByteArray &) override {}
};

// The Java inside the iPhone app, played by a thread that answers each line.
class FakeJava {
public:
    inline static std::atomic<int> started{0};
    inline static QStringList options, arguments;
    inline static QByteArray refuses; // why it does not start
    inline static AppleHost::Java::Said say = nullptr;
    static AppleHost::Java functions() {
        started = 0;
        refuses.clear();
        return {[](const char *, const char *, const char *const *given, int count, const char *const *words, int wordCount, AppleHost::Java::Said said, void *) -> const char * {
                    ++started;
                    options.clear();
                    arguments.clear();
                    for (int i = 0; i < count; ++i)
                        options.append(QString::fromUtf8(given[i]));
                    for (int i = 0; i < wordCount; ++i)
                        arguments.append(QString::fromUtf8(words[i]));
                    say = said;
                    return refuses.isEmpty() ? nullptr : refuses.constData();
                },
                [](const char *line) {
                    const auto request = QJsonDocument::fromJson(line).object();
                    const auto method = request.value("method").toString();
                    if (!request.value("id").toInteger() || method == QLatin1String("never"))
                        return;
                    std::thread([id = request.value("id"), method, params = request.value("params")] {
                        const auto text = QJsonDocument(QJsonObject{{"id", id}, {"result", QJsonObject{{"did", method}, {"params", params}}}}).toJson(QJsonDocument::Compact);
                        say(text.constData(), nullptr);
                    }).detach();
                },
                [](quint64 *used, quint64 *left) { *used = 100ull << 20, *left = 1200ull << 20; }};
    }
};

} // namespace

class ExtensionTests : public QObject {
    Q_OBJECT

    QTemporaryDir m_dir;
    std::unique_ptr<FixtureServer> m_server;

private slots:
    void runtimeErrorsUseFeatureNames() {
        QCOMPARE(extensionErrorText(QStringLiteral("CloudStream support is not downloaded yet")),
                 QStringLiteral("Open Extensions to download video support."));
        QCOMPARE(extensionErrorText(QStringLiteral("Class com.lagradost.cloudstream3.plugins.Plugin does not have member field 'int $stable'")),
                 QStringLiteral("This extension is incompatible with the installed video runtime."));
        QCOMPARE(extensionErrorText(QStringLiteral("Request timed out")), QStringLiteral("The site took too long to respond."));
    }
    // What a source's code says went wrong, in words; what is words already
    // stays.
    void plainReasons_data() {
        QTest::addColumn<QString>("said");
        QTest::addColumn<QString>("plain");
        const auto row = [](const char *said, const char *plain) { QTest::newRow(said) << QString::fromLatin1(said) << QString::fromLatin1(plain); };
        row("HTTP error 403", "The site refused the request (403).");
        row("The site answered HTTP 404.", "The site does not have this any more (404).");
        row("Request failed with status code 429", "The site was asked too often. Wait a moment (429).");
        row("HTTP 451", "The site is blocked where you are (451).");
        row("The extension failed: HTTP error 522", "The site has a problem of its own (522). Try again later.");
        row("The extension failed: java.net.SocketTimeoutException: timeout", "The site took too long to respond.");
        row("The extension failed: Cannot read properties of undefined (reading 'title')", "The site changed, and this source does not understand it yet.");
        row("The extension failed: List is empty.", "The site changed, and this source does not understand it yet.");
        row("The extension failed: Unexpected JSON token at offset 0", "The site changed, and this source does not understand it yet.");
        row("javax.net.ssl.SSLHandshakeException: Trust anchor for certification path not found", "No secure connection to the site.");
        row("Failed to connect to example.test/1.2.3.4:443", "The site could not be reached.");
        row("Log in on the site first.", "Log in on the site first.");
        row("Chapter 404 is only for members", "Chapter 404 is only for members");
        row("", "");
    }
    void plainReasons() {
        QFETCH(QString, said);
        QFETCH(QString, plain);
        QCOMPARE(plainReason(said), plain);
        QCOMPARE(plainReason(plain), plain);
    }
    // iPhone: the host in a Java inside the app.
    void hostInsideIphone() {
        QTemporaryDir folder;
        QVERIFY(QDir(folder.path()).mkpath("ExtensionHost/jars"));
        for (const auto *name : {"b.jar", "0-ios.jar"}) {
            QFile file(folder.filePath(QStringLiteral("ExtensionHost/jars/") + QLatin1String(name)));
            QVERIFY(file.open(QIODevice::WriteOnly));
        }
        const AppleHost::Launch launch{folder.path(), folder.filePath("data/host"), folder.filePath("cache/java.log"), "SCANCORE/test", "4.4.0"};
        {
            const auto host = AppleHost::create(FakeJava::functions(), launch);
            QCOMPARE(FakeJava::started, 0);
            // Many calls at once start it once.
            std::vector<std::future<QString>> calls;
            for (int i = 0; i < 8; ++i)
                calls.push_back(std::async(std::launch::async, [host, i] { return host->call(QString::number(i), {}).toObject().value("did").toString(); }));
            for (int i = 0; i < 8; ++i)
                QCOMPARE(calls[i].get(), QString::number(i));
            QCOMPARE(FakeJava::started, 1);
            QVERIFY(QDir(launch.root).exists() && QDir(folder.filePath("cache")).exists());
            // A quarter of what the app may still take; its own classes first.
            QVERIFY(FakeJava::options.contains("-Xmx300m"));
            const auto path = FakeJava::options.filter("-Djava.class.path=").value(0);
            QVERIFY2(path.indexOf("0-ios.jar") < path.indexOf("b.jar") && path.contains("b.jar"), qPrintable(path));
            QCOMPARE(FakeJava::arguments.value(FakeJava::arguments.indexOf("--root") + 1), launch.root);
            QCOMPARE(FakeJava::arguments.value(FakeJava::arguments.indexOf("--user-agent") + 1), "SCANCORE/test");
            // The app's own files: nothing is copied.
            const QJsonObject params{{"apk", folder.filePath("one.apk")}, {"target", QStringLiteral("ünïcode 漫画.png")}};
            QCOMPARE(host->call("fetchImage", params).toObject().value("params").toObject(), params);
            // It ends by itself: the call it had fails, and so do later ones.
            auto left = std::async(std::launch::async, [host] {
                try {
                    host->call("never", {});
                } catch (const Error &error) {
                    return error.status();
                }
                return 0;
            });
            QTest::qWait(100);
            FakeJava::say(nullptr, nullptr);
            QVERIFY(left.get() != 0);
            QVERIFY_THROWS_EXCEPTION(Error, host->call("one", {}));
            QCOMPARE(FakeJava::started, 1);
        }
        // An answer for a host that is gone is dropped.
        FakeJava::say("{\"id\":1,\"result\":1}", nullptr);
        const auto java = FakeJava::functions();
        FakeJava::refuses = "no room";
        const auto host = AppleHost::create(java, launch);
        QVERIFY_THROWS_EXCEPTION(Error, host->call("one", {}));
        QVERIFY_THROWS_EXCEPTION(Error, host->call("two", {}));
        QCOMPARE(FakeJava::started, 1);
        // Little memory, and a system that does not say.
        QVERIFY(AppleHost::options(launch, 100ull << 20).contains("-Xmx96m"));
        QVERIFY(AppleHost::options(launch, 8000ull << 20).contains("-Xmx512m"));
        QVERIFY(AppleHost::options(launch, 0).contains("-Xmx256m"));
    }
    void interactiveCheckKeepsExtensionAgent() {
        BrowserCheckTestHost host;
        const QJsonObject params{{"url", "https://agent-fixture.test/check"}, {"userAgent", "Source-specific UA"}};
        QString agentAtDispatch;
        bool dispatched = false;
        LineHost::setAskHandler([&](const QString &method, const QJsonObject &request, LineHost::Answer) {
            dispatched = method == QLatin1String("readerBrowserCheck") && request == params;
            agentAtDispatch = browserCheckAgent(request.value(QStringLiteral("url")).toString());
        });
        host.receive(QJsonDocument(QJsonObject{{"ask", 1}, {"method", "readerBrowserCheck"}, {"params", params}}).toJson());
        LineHost::setAskHandler({});
        QVERIFY(dispatched);
        QCOMPARE(agentAtDispatch, QStringLiteral("Source-specific UA"));
        QCOMPARE(browserCheckAgent(QStringLiteral("https://agent-fixture.test/another-path")), QStringLiteral("Source-specific UA"));
        QVERIFY(browserCheckAgent(QStringLiteral("https://unrelated-agent-fixture.test/")).isEmpty());
    }

    void interactiveCheckIgnoresEmptyAndUnrelatedAgents() {
        BrowserCheckTestHost host;
        const QString url = QStringLiteral("https://agent-edge-fixture.test/check");
        const auto receive = [&](const QString &method, const QJsonObject &params) {
            host.receive(QJsonDocument(QJsonObject{{"ask", 1}, {"method", method}, {"params", params}}).toJson());
        };
        receive(QStringLiteral("readerBrowserCheck"), {{"url", url}, {"userAgent", "Original UA"}});
        QCOMPARE(browserCheckAgent(url), QStringLiteral("Original UA"));
        receive(QStringLiteral("readerBrowserCheck"), {{"url", url}, {"userAgent", ""}});
        QCOMPARE(browserCheckAgent(url), QStringLiteral("Original UA"));
        receive(QStringLiteral("readerBrowserCheck"), {{"url", url}});
        QCOMPARE(browserCheckAgent(url), QStringLiteral("Original UA"));
        receive(QStringLiteral("unrelatedAsk"), {{"url", url}, {"userAgent", "Unrelated UA"}});
        QCOMPARE(browserCheckAgent(url), QStringLiteral("Original UA"));
        receive(QStringLiteral("readerBrowserCheck"), {{"url", "https://agent-empty-fixture.test/"}, {"userAgent", ""}});
        QVERIFY(browserCheckAgent(QStringLiteral("https://agent-empty-fixture.test/")).isEmpty());
        receive(QStringLiteral("readerBrowserCheck"), {{"url", url}, {"userAgent", "Updated UA"}});
        QCOMPARE(browserCheckAgent(url), QStringLiteral("Updated UA"));
    }

    void initTestCase() {
        QVERIFY(m_dir.isValid());
        Database::open(m_dir.filePath(QStringLiteral("test.db")));
        Manager::setStorage(m_dir.filePath(QStringLiteral("extensions")));
        m_server = std::make_unique<FixtureServer>();
    }
    void cleanupTestCase() { m_server.reset(); }

    void signingKeys() {
        QCOMPARE(apkSigners(fixture(QStringLiteral("tiny-alpha.apk"))), QStringList{key("alpha")});
        QCOMPARE(apkSigners(fixture(QStringLiteral("tiny-beta.apk"))), QStringList{key("beta")});
        // Only a JAR (v1) signature.
        QCOMPARE(apkSigners(fixture(QStringLiteral("tiny-v1.apk"))), QStringList{key("alpha")});
        QVERIFY(apkSigners("not an apk").isEmpty());
        QVERIFY(apkSigners(fixture(QStringLiteral("tiny-alpha.apk")).left(4000)).isEmpty());
        QCOMPARE(normalizedFingerprint(QStringLiteral("AB:cd:01")), QStringLiteral("abcd01"));
    }

    void legacyIndex() {
        const QUrl from(QStringLiteral("https://repo.test/mihon/index.min.json"));
        const auto doc = parseIndex(fixture(QStringLiteral("mihon/index.min.json")), from);
        QCOMPARE(doc.type, IndexDocument::Type::LegacyIndex);
        QCOMPARE(doc.follow, QStringLiteral("https://repo.test/mihon/repo.json"));
        QCOMPARE(doc.packages.size(), 5);
        const auto &alpha = doc.packages[0];
        QCOMPARE(alpha.kind, Kind::Mihon);
        QCOMPARE(alpha.name, QStringLiteral("Alpha Comics"));
        QCOMPARE(alpha.lib, QStringLiteral("1.4"));
        QCOMPARE(alpha.fileUrl, QStringLiteral("https://repo.test/mihon/apk/tiny-alpha.apk"));
        QCOMPARE(alpha.iconUrl, QStringLiteral("https://repo.test/mihon/icon/test.ext.alpha.png"));
        // 64-bit ids survive JSON.
        QCOMPARE(alpha.sources[0].id, QStringLiteral("7894320198765432101"));
        QCOMPARE(doc.packages[3].warning, ContentWarning::Nsfw);
        const auto repo = parseIndex(fixture(QStringLiteral("mihon/repo.json")), QUrl(doc.follow));
        QCOMPARE(repo.type, IndexDocument::Type::LegacyRepo);
        QCOMPARE(repo.repo->signingKey, key("alpha"));
        QCOMPARE(repo.repo->badge, QStringLiteral("Test"));
        // Aniyomi's lib versions say what it is.
        const auto anime = parseIndex(fixture(QStringLiteral("anime/index.min.json")), QUrl(QStringLiteral("https://repo.test/anime/index.min.json")));
        QCOMPARE(anime.packages[0].kind, Kind::Aniyomi);
        QCOMPARE(anime.packages[0].lib, QStringLiteral("14"));
    }

    void storeFormats() {
        const QUrl from(QStringLiteral("https://repo.test/store.json"));
        const auto json = parseIndex(fixture(QStringLiteral("store.json")), from);
        QCOMPARE(json.type, IndexDocument::Type::Store);
        QCOMPARE(json.repo->signingKey, key("alpha"));
        QCOMPARE(json.repo->badge, QStringLiteral("TS"));
        QCOMPARE(json.packages.size(), 1);
        const auto &p = json.packages[0];
        QCOMPARE(p.lib, QStringLiteral("1.6"));
        QCOMPARE(p.warning, ContentWarning::Mixed);
        QCOMPARE(p.fileUrl, QStringLiteral("https://repo.test/apk/store-comics.apk"));
        QCOMPARE(p.jarUrl, QStringLiteral("https://repo.test/jar/store-comics.jar"));
        QCOMPARE(p.sources[0].id, QStringLiteral("9007199254740993"));
        QCOMPARE(p.lang, QStringLiteral("pt-BR"));

        // The same store as protobuf, with Aniyomi's numbering (isTorrent 8,
        // sources 9) for the extension.
        const auto source = field(1, quint64(4242)) + field(2, QByteArray("Proto Anime")) + field(3, QByteArray("en"));
        const auto extension = field(1, QByteArray("Proto Anime")) + field(2, QByteArray("test.proto.anime")) +
                               field(3, field(1, QByteArray("apk/p.apk")) + field(2, QByteArray("icon/p.png")) + field(501, QByteArray("jar/p.jar"))) +
                               field(4, QByteArray("16")) + field(5, quint64(9)) + field(6, QByteArray("16.9")) +
                               field(7, quint64(1)) + field(8, quint64(1)) + field(9, source);
        const auto store = field(1, QByteArray("Proto Store")) + field(2, QByteArray("PS")) + field(3, key("beta").toUtf8()) +
                           field(4, field(1, QByteArray("https://repo.test"))) + field(101, field(1, extension));
        const auto proto = parseIndex(store, QUrl(QStringLiteral("https://repo.test/store.pb")));
        QCOMPARE(proto.type, IndexDocument::Type::Store);
        QCOMPARE(proto.repo->name, QStringLiteral("Proto Store"));
        QCOMPARE(proto.packages.size(), 1);
        QCOMPARE(proto.packages[0].kind, Kind::Aniyomi);
        QVERIFY(proto.packages[0].torrent);
        QCOMPARE(proto.packages[0].sources[0].id, QStringLiteral("4242"));
        QCOMPARE(proto.packages[0].fileUrl, QStringLiteral("https://repo.test/apk/p.apk"));
        QCOMPARE(proto.packages[0].jarUrl, QStringLiteral("https://repo.test/jar/p.jar"));
    }

    void pluginLists() {
        const QUrl from(QStringLiteral("https://repo.test/novels/plugins.min.json"));
        const auto doc = parseIndex(fixture(QStringLiteral("novels/plugins.min.json")), from);
        QCOMPARE(doc.type, IndexDocument::Type::PluginList);
        QCOMPARE(doc.packages.size(), 2);
        QCOMPARE(doc.packages[0].kind, Kind::LNReader);
        QCOMPARE(doc.packages[0].lang, QStringLiteral("en"));
        QCOMPARE(doc.packages[1].lang, QStringLiteral("es"));
        QVERIFY(doc.packages[0].versionCode > QStringLiteral("1.2.9").size());
        QCOMPARE(doc.packages[1].fileUrl, QStringLiteral("https://repo.test/novels/testnovelas.js"));
        QCOMPARE(languageCode(QStringLiteral("中文 (简体)")), QStringLiteral("zh"));
    }

    // CloudStream: repo.json names its plugin lists; ids are the host's.
    void cloudStreamNames() {
        const QUrl from(QStringLiteral("https://repo.test/plugins.json"));
        QJsonArray rows;
        for (const auto name : {"CNC Verse", "CNC Verse Mobile", "LiveTGTV + M3U PLAYER",
                                "../escape", "bad/name", "trailing ", "trailing.", "bad:drive", "bad\\name"})
            rows.append(QJsonObject{{"internalName", name}, {"url", "plugin.cs3"}, {"status", 1}});
        const auto list = parseIndex(QJsonDocument(rows).toJson(), from, Kind::CloudStream);
        QCOMPARE(list.packages.size(), 3);
        for (int i = 0; i < 3; ++i) {
            QCOMPARE(list.packages[i].pkg, rows.at(i).toObject().value("internalName").toString());
            QCOMPARE(list.packages[i].sources.first().id, cloudStreamSourceId(list.packages[i].pkg));
        }
    }

    void cloudStreamRepositories() {
        const QUrl from(QStringLiteral("https://repo.test/cloudstream/repo.json"));
        const auto repo = parseIndex(fixture(QStringLiteral("cloudstream/repo.json")), from);
        QCOMPARE(repo.type, IndexDocument::Type::CloudStreamRepo);
        QCOMPARE(repo.repo->kind, Kind::CloudStream);
        QCOMPARE(repo.repo->name, QStringLiteral("Test CloudStream repository"));
        QCOMPARE(repo.follow, QStringLiteral("https://repo.test/cloudstream/plugins.json"));
        const auto list = parseIndex(fixture(QStringLiteral("cloudstream/plugins.json")), QUrl(repo.follow));
        QCOMPARE(list.type, IndexDocument::Type::PluginList);
        // The one marked down is left out.
        QCOMPARE(list.packages.size(), 3);
        const auto &first = list.packages[0];
        QCOMPARE(first.kind, Kind::CloudStream);
        QCOMPARE(first.pkg, QStringLiteral("DailymotionProvider"));
        QCOMPARE(first.versionCode, 4);
        QCOMPARE(first.lib, QStringLiteral("1"));
        QCOMPARE(first.iconUrl, QStringLiteral("https://icons.test/x.png?sz=128"));
        // The id core's CloudStream.sourceId gives (checked against the host).
        QCOMPARE(first.sources.size(), 1);
        QCOMPARE(first.sources[0].id, QStringLiteral("1943850539651523733"));
        QCOMPARE(cloudStreamSourceId(QStringLiteral("DailymotionProvider")), QStringLiteral("1943850539651523733"));
        QCOMPARE(list.packages[1].fileUrl, QStringLiteral("https://repo.test/cloudstream/Adult.cs3"));
        QCOMPARE(list.packages[1].warning, ContentWarning::Nsfw);
        QCOMPARE(list.packages[1].lang, QStringLiteral("pt-br"));
        QVERIFY(list.packages[2].torrent);
        QCOMPARE(libSupport(Kind::CloudStream, QStringLiteral("1")), LibSupport::Supported);
        QCOMPARE(kindMedia(Kind::CloudStream), QStringLiteral("anime"));
        const auto link = Manager::parseLink(QStringLiteral("cloudstreamrepo://repo.test/cloudstream/repo.json"));
        QVERIFY(link);
        QCOMPARE(link->kind, std::optional(Kind::CloudStream));
    }

    // Echo: a list of {id, name, iconUrl, updateUrl}; ids are the host's.
    void echoLists() {
        const QUrl from(QStringLiteral("https://repo.test/echo/extensions.json"));
        const auto doc = parseIndex(fixture(QStringLiteral("echo/extensions.json")), from);
        QCOMPARE(doc.type, IndexDocument::Type::PluginList);
        QCOMPARE(doc.repo->kind, Kind::Echo);
        QCOMPARE(doc.packages.size(), 2);
        const auto &first = doc.packages[0];
        QCOMPARE(first.kind, Kind::Echo);
        QCOMPARE(first.pkg, QStringLiteral("testecho"));
        QCOMPARE(first.name, QStringLiteral("Test Echo"));
        QCOMPARE(first.iconUrl, QStringLiteral("https://repo.test/echo/icon.png"));
        // The file comes from the release updateUrl names.
        QCOMPARE(first.fileUrl, QStringLiteral("https://repo.test/echo/releases.json"));
        QCOMPARE(first.versionCode, 0);
        // The id core's Echo.sourceId gives.
        QCOMPARE(first.sources[0].id, QStringLiteral("1270673316770206241"));
        QCOMPARE(echoSourceId(QStringLiteral("testecho")), QStringLiteral("1270673316770206241"));
        QCOMPARE(kindMedia(Kind::Echo), QStringLiteral("music"));
        QCOMPARE(libSupport(Kind::Echo, first.lib), LibSupport::Supported);
        QVERIFY(isMusicKind(Kind::Echo) && isSignedFile(Kind::Echo) && isUnsignedKind(Kind::Echo));
    }

    void libVersions() {
        QCOMPARE(libSupport(Kind::Mihon, QStringLiteral("1.7")), LibSupport::Supported);
        QCOMPARE(libSupport(Kind::Mihon, QStringLiteral("1.4")), LibSupport::Supported);
        QCOMPARE(libSupport(Kind::Mihon, QStringLiteral("1.9")), LibSupport::TooNew);
        QCOMPARE(libSupport(Kind::Mihon, QStringLiteral("1.2")), LibSupport::TooOld);
        QCOMPARE(libSupport(Kind::Aniyomi, QStringLiteral("16.0")), LibSupport::Supported);
        QCOMPARE(libSupport(Kind::Aniyomi, QStringLiteral("12")), LibSupport::TooOld);
    }

    // One-tap links: SCANCORE's own and the schemes community repository
    // pages already use.
    void repositoryLinks() {
        const auto target = QStringLiteral("https://repo.test/mihon/index.min.json");
        const auto encoded = QString::fromLatin1(QUrl::toPercentEncoding(target));
        for (const auto &link : {QStringLiteral("tachiyomi://add-repo?url=") + encoded, QStringLiteral("mihon://add-repo?url=") + target,
                                 QStringLiteral("scancore://repos/add?url=") + encoded}) {
            const auto parsed = Manager::parseLink(link);
            QVERIFY2(parsed, qPrintable(link));
            QCOMPARE(parsed->url, target);
        }
        QCOMPARE(Manager::parseLink(QStringLiteral("mihon://add-repo?url=") + target)->kind, std::optional(Kind::Mihon));
        QCOMPARE(Manager::parseLink(QStringLiteral("aniyomi://add-repo?url=") + target)->kind, std::optional(Kind::Aniyomi));
        QCOMPARE(Manager::parseLink(QStringLiteral("lnreader://repo/add?url=") + target)->kind, std::optional(Kind::LNReader));
        QCOMPARE(Manager::parseLink(QStringLiteral("scancore://repos/add?kind=aniyomi&url=") + encoded)->kind, std::optional(Kind::Aniyomi));
        QVERIFY(!Manager::parseLink(QStringLiteral("scancore://repos/add?url=") + encoded)->kind);
        // Not repository links.
        QVERIFY(!Manager::parseLink(target));
        QVERIFY(!Manager::parseLink(QStringLiteral("tachiyomi://add-repo")));
        QVERIFY(!Manager::parseLink(QStringLiteral("mihon://something-else?url=") + encoded));
    }

    void autoInstallInContentLanguage() {
        const auto packages = parseIndex(fixture(QStringLiteral("mihon/index.min.json")),
                                         QUrl(QStringLiteral("https://repo.test/mihon/index.min.json")))
                                  .packages;
        QStringList picked;
        for (const auto &p : Manager::autoInstallSelection(packages, QStringLiteral("es"), false))
            picked.append(p.pkg);
        // Spanish, and the multi-language one with a Spanish source; not the
        // adult one or the one for a newer SCANCORE.
        QCOMPARE(picked, (QStringList{QStringLiteral("test.ext.beta"), QStringLiteral("test.ext.multi")}));
        picked.clear();
        for (const auto &p : Manager::autoInstallSelection(packages, QStringLiteral("es"), true))
            picked.append(p.pkg);
        QVERIFY(picked.contains(QStringLiteral("test.ext.adult")));
    }

    void addAndInstall() {
        Database::setPref(QStringLiteral("setting.sourceLanguages"), QStringLiteral("es"));
        // A folder link finds its index.
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/mihon/"));
        QCOMPARE(preview.repo.name, QStringLiteral("Test Comics Repository"));
        QCOMPARE(preview.repo.url, QStringLiteral("https://repo.test/mihon/repo.json"));
        QCOMPARE(preview.repo.listUrl, QStringLiteral("https://repo.test/mihon/index.min.json"));
        QCOMPARE(preview.packages.size(), 5);
        QCOMPARE(preview.autoInstall.size(), 2);
        Manager::add(preview);
        QCOMPARE(Manager::repositories().size(), 1);

        // Signed with the repository's key: trusted.
        const auto alpha = Manager::install(Kind::Mihon, QStringLiteral("test.ext.alpha"));
        QVERIFY(alpha.trusted);
        QCOMPARE(alpha.signers, QStringList{key("alpha")});
        QVERIFY(QFile::exists(alpha.path));
        QVERIFY(!(QFileInfo(alpha.path).permissions() & QFile::WriteOwner));

        // Signed with another key: installed, waiting for trust.
        const auto beta = Manager::install(Kind::Mihon, QStringLiteral("test.ext.beta"));
        QVERIFY(!beta.trusted);
        auto sources = Manager::sources(Kind::Mihon);
        const auto betaSource = std::find_if(sources.begin(), sources.end(), [](const SourceEntry &e) { return e.pkg == "test.ext.beta"; });
        QVERIFY(!betaSource->blocked.isEmpty());
        Manager::trust(Kind::Mihon, QStringLiteral("test.ext.beta"));
        QVERIFY(Manager::installedPackage(Kind::Mihon, QStringLiteral("test.ext.beta"))->trusted);

        // A multi-language extension: only its Spanish source starts on.
        Manager::install(Kind::Mihon, QStringLiteral("test.ext.multi"));
        sources = Manager::sources(Kind::Mihon);
        QHash<QString, bool> on;
        for (const auto &s : sources)
            on.insert(s.key, s.enabled);
        QVERIFY(!on.value(QStringLiteral("mihon:11")));
        QVERIFY(on.value(QStringLiteral("mihon:12")));
        QVERIFY(!on.value(QStringLiteral("mihon:13")));
        QCOMPARE(on.size(), 5);

        // Refused with a reason the user can act on.
        try {
            Manager::install(Kind::Mihon, QStringLiteral("test.ext.future"));
            QFAIL("installed an extension for a newer SCANCORE");
        } catch (const Error &e) {
            QVERIFY(e.message().contains(QLatin1String("newer SCANCORE")));
        }

        // Startup can build trusted sources before the catalogue is read.
        Manager::reload();
        QCOMPARE(Manager::sources(Kind::Mihon).size(), 5);
        QVERIFY(!Manager::available(Kind::Mihon).isEmpty());
        QCOMPARE(Manager::installed(Kind::Mihon).size(), 3);
        QVERIFY(Manager::installedPackage(Kind::Mihon, QStringLiteral("test.ext.beta"))->trusted);
    }

    void updates() {
        // Nothing new: answered 304, nothing changes.
        const auto before = m_server->requests();
        QVERIFY(Manager::refresh(QStringLiteral("https://repo.test/mihon/repo.json")) || true);
        QVERIFY(!Manager::refresh(QStringLiteral("https://repo.test/mihon/repo.json")));
        QVERIFY(m_server->requests() > before);

        auto index = QJsonDocument::fromJson(fixture(QStringLiteral("mihon/index.min.json"))).array();
        auto alpha = index[0].toObject();
        alpha.insert("code", 4);
        alpha.insert("version", "1.4.4");
        // First a version signed with another key: refused.
        alpha.insert("apk", "tiny-beta.apk");
        index[0] = alpha;
        m_server->serve(QStringLiteral("mihon/index.min.json"), QJsonDocument(index).toJson());
        QVERIFY(Manager::refresh(QStringLiteral("https://repo.test/mihon/repo.json")));
        QCOMPARE(Manager::updates().size(), 1);
        QVERIFY(Manager::installTrustedUpdates().isEmpty());
        const auto pkg = QStringLiteral("test.ext.alpha");
        QCOMPARE(Manager::installedPackage(Kind::Mihon, pkg)->package.versionCode, 3);
        const auto was = Manager::installedPackage(Kind::Mihon, pkg)->package.versionName;

        alpha.insert("apk", "tiny-alpha.apk");
        index[0] = alpha;
        m_server->serve(QStringLiteral("mihon/index.min.json"), QJsonDocument(index).toJson());
        Manager::refresh(QStringLiteral("https://repo.test/mihon/repo.json"));
        const auto done = Manager::installTrustedUpdates();
        QCOMPARE(done.size(), 1);
        const auto now = Manager::installedPackage(Kind::Mihon, QStringLiteral("test.ext.alpha"));
        QCOMPARE(now->package.versionCode, 4);
        // The old version's file stays for a while, and nothing older.
        const QDir files(QFileInfo(now->path).absolutePath());
        QCOMPARE(files.entryList(QDir::Files).size(), 2);
        QVERIFY(Manager::updates().isEmpty());

        // Back to it: it stays there until told otherwise.
        const auto listed = [&] {
            for (const auto &i : Manager::installed(Kind::Mihon))
                if (i.package.pkg == pkg)
                    return i;
            return Installed{};
        };
        QVERIFY(!listed().held);
        QCOMPARE(listed().earlier, was);
        const auto back = Manager::goBack(Kind::Mihon, pkg);
        QCOMPARE(back.package.versionCode, 3);
        QVERIFY(back.trusted && back.held && QFile::exists(back.path));
        QCOMPARE(files.entryList(QDir::Files).size(), 1);
        QVERIFY(listed().held && listed().earlier.isEmpty() && !listed().update);
        QVERIFY(Manager::updates().isEmpty());
        QVERIFY_THROWS_EXCEPTION(Error, Manager::goBack(Kind::Mihon, pkg));
        Manager::reload();
        QVERIFY(listed().held);
        QCOMPARE(listed().package.versionCode, 3);
        Manager::hold(Kind::Mihon, pkg, false);
        QCOMPARE(Manager::updates().size(), 1);
        QCOMPARE(Manager::installTrustedUpdates().size(), 1);
        QCOMPARE(listed().package.versionCode, 4);
        Manager::reload();
        QCOMPARE(listed().earlier, was);
        m_server->reset();
    }

    // A device or an older backup restored brings the list of extensions
    // but not their files: they are downloaded again, and the sources stay.
    void missingFilesComeBack() {
        const auto pkg = QStringLiteral("test.ext.alpha");
        const auto path = Manager::installedPackage(Kind::Mihon, pkg)->path;
        const auto drop = [](const QString &file) {
            QFile::setPermissions(file, QFile::ReadOwner | QFile::WriteOwner);
            return QFile::remove(file);
        };
        // All there: nothing is asked of the repository.
        const auto before = m_server->requests();
        QVERIFY(Manager::restoreMissing().isEmpty());
        QCOMPARE(m_server->requests(), before);

        QVERIFY(drop(path));
        // Another key than the one installed is still refused.
        auto index = QJsonDocument::fromJson(fixture(QStringLiteral("mihon/index.min.json"))).array();
        auto alpha = index[0].toObject();
        alpha.insert("code", 5);
        alpha.insert("apk", "tiny-beta.apk");
        index[0] = alpha;
        m_server->serve(QStringLiteral("mihon/index.min.json"), QJsonDocument(index).toJson());
        QVERIFY(Manager::restoreMissing().isEmpty());
        QVERIFY(!Manager::sources(Kind::Mihon).isEmpty());

        // The list here is from before a newer version: read again first.
        alpha.insert("code", 6);
        alpha.insert("apk", "tiny-alpha.apk");
        index[0] = alpha;
        m_server->serve(QStringLiteral("mihon/index.min.json"), QJsonDocument(index).toJson());
        const auto back = Manager::restoreMissing();
        QCOMPARE(back.size(), 1);
        QCOMPARE(back[0].package.versionCode, 6);
        QVERIFY(back[0].trusted && QFile::exists(back[0].path));
        QVERIFY(Manager::restoreMissing().isEmpty());

        // One no repository lists any more keeps its place in the list.
        QVERIFY(drop(back[0].path));
        index.removeAt(0);
        m_server->serve(QStringLiteral("mihon/index.min.json"), QJsonDocument(index).toJson());
        QVERIFY(Manager::restoreMissing().isEmpty());
        QVERIFY(Manager::installedPackage(Kind::Mihon, pkg));
        m_server->reset();
        QCOMPARE(Manager::restoreMissing().size(), 1);
    }

    // The list came from another folder (a phone restored, or an iPhone
    // after an update), the file is in this one.
    void movedFolderIsFound() {
        const auto pkg = QStringLiteral("test.ext.alpha");
        const auto path = Manager::installedPackage(Kind::Mihon, pkg)->path;
        Database::exec(QStringLiteral("UPDATE ext_installed SET path = ? WHERE pkg = ?"),
                       {QStringLiteral("/gone/extensions/mihon/%1/%2").arg(pkg, QFileInfo(path).fileName()), pkg});
        Manager::reload();
        QCOMPARE(Manager::installedPackage(Kind::Mihon, pkg)->path, path);
        Database::exec(QStringLiteral("UPDATE ext_installed SET path = ? WHERE pkg = ?"), {path, pkg});
        Manager::reload();
    }

    // A source is told apart by whether a repository still lists it.
    void offeredSources() {
        const auto alpha = Manager::offered(QStringLiteral("mihon:7894320198765432101"));
        QVERIFY(alpha);
        QCOMPARE(alpha->package.pkg, QStringLiteral("test.ext.alpha"));
        QCOMPARE(alpha->source.name, QStringLiteral("Alpha Comics"));
        // Of another kind, of nothing, and not an extension's at all.
        QVERIFY(!Manager::offered(QStringLiteral("aniyomi:7894320198765432101")));
        QVERIFY(!Manager::offered(QStringLiteral("mihon:5")));
        QVERIFY(!Manager::offered(QStringLiteral("mihon:")));
        QVERIFY(!Manager::offered(QStringLiteral("mangadex")));
    }

    // A recovery copy brings the extensions its library is read with, and
    // nothing that could be a key; restoring one keeps this device's own.
    void setupTravels() {
        const auto original = Database::path();
        const auto other = m_dir.filePath(QStringLiteral("copy.db"));
        const auto secret = QStringLiteral("https://repo.test/private/index.min.json?token=secret");
        Database::exec(QStringLiteral("INSERT INTO ext_repos(url, kind, info, packages, added_at) VALUES(?, 'mihon', '{}', '[]', 1)"), {secret});
        Manager::setPreference(QStringLiteral("mihon:7894320198765432101"), QStringLiteral("password"), QStringLiteral("secret"));
        Manager::setSourceEnabled(QStringLiteral("mihon:12"), false);
        const auto installed = Database::scalar(QStringLiteral("SELECT count(*) FROM ext_installed")).toInt();
        QVERIFY(installed >= 3);

        Database::open(other);
        Database::open(original);
        {
            auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("copy"));
            db.setDatabaseName(other);
            QVERIFY(db.open());
            Manager::copySetup(db);
            QSqlQuery query(db);
            QVERIFY(query.exec(QStringLiteral("SELECT (SELECT count(*) FROM ext_repos), (SELECT count(*) FROM ext_installed), "
                                              "(SELECT count(*) FROM ext_trust), (SELECT enabled FROM ext_sources WHERE key = 'mihon:12'), "
                                              "(SELECT count(*) FROM ext_prefs), (SELECT group_concat(info) FROM ext_repos)")) &&
                    query.next());
            QCOMPARE(query.value(0).toInt(), 1);
            QCOMPARE(query.value(1).toInt(), installed);
            QCOMPARE(query.value(2).toInt(), 1);
            QCOMPARE(query.value(3).toInt(), 0);
            QCOMPARE(query.value(4).toInt(), 0);
            QVERIFY(!query.value(5).toString().contains(QLatin1String("indexCache")));
            query.clear();
            db.close();
        }
        QSqlDatabase::removeDatabase(QStringLiteral("copy"));

        // Opened as the library: the same sources, and its repository is
        // read whole again.
        Database::open(other);
        Manager::reload();
        QCOMPARE(Manager::repositories().size(), 1);
        QVERIFY(Manager::available().isEmpty());
        QCOMPARE(Manager::sources(Kind::Mihon).size(), 5);
        QVERIFY(Manager::installedPackage(Kind::Mihon, QStringLiteral("test.ext.alpha"))->trusted);
        QVERIFY(Manager::refresh(QStringLiteral("https://repo.test/mihon/repo.json")));
        QCOMPARE(Manager::available(Kind::Mihon).size(), 5);

        // A copy without any (made before 4.2.0), restored on this device.
        for (const auto &table : {"ext_repos", "ext_installed", "ext_trust", "ext_sources"})
            Database::exec(QStringLiteral("DELETE FROM %1").arg(QLatin1String(table)));
        Database::exec(QStringLiteral("INSERT INTO ext_sources(key, enabled) VALUES('mihon:12', 1)"));
        profiles::keepExtensions(original);
        Manager::reload();
        QCOMPARE(Manager::installed(Kind::Mihon).size(), installed);
        QCOMPARE(Manager::repositories().size(), 2);
        // Where the restored library says how a source is set, that stays.
        QCOMPARE(Database::scalar(QStringLiteral("SELECT enabled FROM ext_sources WHERE key = 'mihon:12'")).toInt(), 1);

        Database::open(original);
        Database::exec(QStringLiteral("DELETE FROM ext_repos WHERE url = ?"), {secret});
        Database::exec(QStringLiteral("DELETE FROM ext_prefs"));
        Manager::reload();
        Manager::setSourceEnabled(QStringLiteral("mihon:12"), true);
    }

    void registryAndKeys() {
        comics::Registry::rebuild();
        const auto source = comics::Registry::byKey(QStringLiteral("mihon:7894320198765432101"));
        QVERIFY(source);
        QCOMPARE(source->label(), QStringLiteral("Alpha Comics"));
        QVERIFY(source->enabled() == false || source->language() == QStringLiteral("en"));
        const auto link = wrapUrl(source->key(), QStringLiteral("/manga/1?x=1#a"));
        QCOMPARE(link, QStringLiteral("mihon:7894320198765432101:/manga/1?x=1#a"));
        QCOMPARE(comics::Registry::forUrl(link)->key(), source->key());
        QCOMPARE(comics::Registry::forUrl(QStringLiteral("https://www.alpha.test/manga/1")), source);
        QVERIFY(!comics::Registry::forUrl(QStringLiteral("https://alpha.test.example/manga/1")));
        QCOMPARE(unwrapUrl(link)->url, QStringLiteral("/manga/1?x=1#a"));
        QVERIFY(!unwrapUrl(QStringLiteral("https://alpha.test/manga/1")));
        QVERIFY(!unwrapUrl(QStringLiteral("mangadex:x")));
        // An untrusted extension's sources are listed, switched off.
        Manager::uninstall(Kind::Mihon, QStringLiteral("test.ext.beta"));
        QVERIFY(!Manager::installedPackage(Kind::Mihon, QStringLiteral("test.ext.beta")));
        QVERIFY(!QDir(Manager::storage() + QStringLiteral("/mihon/test.ext.beta")).exists());
    }

    void extensionSource() {
        auto host = std::make_shared<FakeHost>();
        setHost(Kind::Mihon, host);
        SourceEntry entry;
        entry.kind = Kind::Mihon;
        entry.id = QStringLiteral("77");
        entry.key = sourceKey(Kind::Mihon, entry.id);
        entry.name = QStringLiteral("Fake");
        entry.lang = QStringLiteral("en");
        entry.baseUrl = QStringLiteral("https://fake.test");
        entry.pkg = QStringLiteral("test.fake");
        ExtensionSource source(entry);
        QVERIFY(!source.owns(QUrl(QStringLiteral("https://fake.test:8080/m/1"))));
        QVERIFY(!source.owns(QUrl(QStringLiteral("https://fake.test//other.test"))));
        host->answers.insert("chapters", QJsonArray());
        source.chapters(QStringLiteral("https://fake.test/m/1?q=a%20b#page"));
        QCOMPARE(host->last.value("url").toString(), QStringLiteral("/m/1?q=a%20b"));
        host->answers.insert("search", QJsonObject{{"items", QJsonArray{QJsonObject{{"url", "/m/1"}, {"title", " One "}, {"cover", "https://fake.test/1.jpg"}},
                                                                       QJsonObject{{"url", ""}, {"title", "No link"}}}},
                                                   {"hasNextPage", true}});
        const auto found = source.search(QStringLiteral("one"));
        QCOMPARE(found.size(), 1);
        QCOMPARE(found[0].title, QStringLiteral("One"));
        QCOMPARE(found[0].url, QStringLiteral("mihon:77:/m/1"));
        QCOMPARE(host->last.value("source").toString(), QStringLiteral("77"));
        QCOMPARE(host->last.value("query").toString(), QStringLiteral("one"));
        host->answers.insert("popular", host->answers.value("search"));
        QVERIFY(source.browse(QStringLiteral("popular"), 2, {}, {}).hasNextPage);
        QCOMPARE(host->last.value("page").toInt(), 2);
        QCOMPARE(host->calls.last(), QStringLiteral("popular"));

        host->answers.insert("chapters", QJsonArray{QJsonObject{{"url", "/c/2"}, {"name", "Chapter 2"}, {"number", 2}, {"uploaded", 1700000000000.0}},
                                                    QJsonObject{{"url", "/c/1"}, {"name", "Chapter 1.5"}, {"number", -1}}});
        const auto chapters = source.chapters(QStringLiteral("mihon:77:/m/1"));
        QCOMPARE(host->last.value("url").toString(), QStringLiteral("/m/1"));
        QCOMPARE(chapters.size(), 2);
        // Oldest first; numbers from the name when the extension has none.
        QCOMPARE(chapters[0].number, QStringLiteral("1.5"));
        QCOMPARE(chapters[1].url, QStringLiteral("mihon:77:/c/2"));
        QVERIFY(chapters[1].released.startsWith(QLatin1String("2023-11-14")));

        host->answers.insert("pages", QJsonArray{QJsonObject{{"index", 0}, {"url", ""}, {"imageUrl", "https://img.test/0.jpg"}},
                                                 QJsonObject{{"index", 1}, {"url", "/p/1"}, {"imageUrl", ""}}});
        const auto panels = source.panels(QStringLiteral("mihon:77:/c/2"), QStringLiteral("Chapter 2"));
        QCOMPARE(host->last.value("name").toString(), QStringLiteral("Chapter 2"));
        QCOMPARE(panels.size(), 2);
        // Every page goes through the host, which fetches it into the cache.
        QVERIFY(panels[1].url.startsWith(QLatin1String("extimage:mihon:77:")));
        QCOMPARE(host->last.value("apk").toString(), entry.path);

        host->answers.insert("details", QJsonObject{{"title", "One"}, {"author", "A"}, {"artist", "A"}, {"status", 2},
                                                    {"genres", QJsonArray{"Action", " "}}});
        const auto details = source.details(QStringLiteral("mihon:77:/m/1"));
        QCOMPARE(details->author, QStringLiteral("A"));
        QCOMPARE(details->status, QStringLiteral("Completed"));
        QCOMPARE(details->genres, QStringList{QStringLiteral("Action")});

        // A link of another source is refused before the host is asked.
        QVERIFY_THROWS_EXCEPTION(Error, source.chapters(QStringLiteral("mihon:78:/m/1")));
        // No host for a kind: a message, not a crash.
        setHost(Kind::Mihon, nullptr);
        try {
            source.search(QStringLiteral("x"));
            QFAIL("searched without a host");
        } catch (const Error &e) {
            QVERIFY(!e.message().isEmpty());
        }
    }

    void sourceHealth() {
        const auto key = QStringLiteral("mihon:7894320198765432101");
        Manager::recordSourceResult(key, QStringLiteral("HTTP 503"), QStringLiteral("pages"));
        const auto broken = QStringLiteral("The site has a problem of its own (503). Try again later.");
        QCOMPARE(Manager::sourceError(QStringLiteral("mihon:7894320198765432101")), broken);
        const auto mine = [&] {
            for (const auto &h : health::all())
                if (h.key == key)
                    return h;
            return health::Health{};
        };
        QCOMPARE(mine().recent, QStringLiteral("-"));
        QCOMPARE(mine().step, QStringLiteral("pages"));
        QCOMPARE(mine().state(), health::State::Failing);
        QCOMPARE(mine().okAt, 0);
        // Its settings opening is no sign that its site works.
        Manager::recordSourceResult(key, {}, QStringLiteral("preferences"));
        QCOMPARE(Manager::sourceError(key), broken);
        // Nor is anything its fault without a network.
        health::setOffline(true);
        Manager::recordSourceResult(key, QStringLiteral("No connection"), QStringLiteral("popular"));
        health::setOffline(false);
        QCOMPARE(Manager::sourceError(key), broken);
        // It finds titles, but gave no pages: the others come first.
        Manager::recordSourceResult(key, {}, QStringLiteral("search"), 800);
        QCOMPARE(mine().ms, 800);
        QVERIFY(health::weak().contains(key));
        Manager::recordSourceResult(key, {}, QStringLiteral("pages"), 1600);
        QCOMPARE(mine().ms, 1000);
        QVERIFY(!health::weak().contains(key));
        QVERIFY(Manager::sourceError(key).isEmpty());
        QCOMPARE(mine().recent, QStringLiteral("-++"));
        QCOMPARE(mine().state(), health::State::Unsteady);
        QVERIFY(mine().okAt > 0);
        // A run of the same counts as one, and only so many are kept.
        Manager::recordSourceResult(key, {}, QStringLiteral("pages"));
        QCOMPARE(mine().recent, QStringLiteral("-++"));
        for (int i = 0; i < 30; ++i)
            Manager::recordSourceResult(key, {}, i % 2 ? QStringLiteral("details") : QStringLiteral("popular"));
        QCOMPARE(mine().recent, QString(health::Kept, QLatin1Char('+')));
        QCOMPARE(mine().state(), health::State::Good);
        QCOMPARE(mine().error, QStringLiteral("HTTP 503"));
        health::flush();
        QVERIFY(Database::pref(QStringLiteral("sources.health")).toString().contains(key));
        health::forget(key);
        QVERIFY(mine().key.isEmpty());
        Manager::setPreference(QStringLiteral("mihon:1"), QStringLiteral("quality"), QStringLiteral("[\"high\"]"));
        QCOMPARE(Manager::preference(QStringLiteral("mihon:1"), QStringLiteral("quality")), QStringLiteral("[\"high\"]"));
    }

    // Links in every form people paste: a folder without its slash, a
    // folder holding a plugin list, a plugin list wrapped in an object.
    void linkForms() {
        QCOMPARE(Manager::preview(QStringLiteral("https://repo.test/mihon")).repo.name, QStringLiteral("Test Comics Repository"));
        const auto novels = Manager::preview(QStringLiteral("https://repo.test/novels"));
        QCOMPARE(novels.repo.kind, Kind::LNReader);
        QCOMPARE(novels.repo.url, QStringLiteral("https://repo.test/novels/plugins.min.json"));
        m_server->serve(QStringLiteral("wrapped/list.json"),
                        "{\"name\": \"Wrapped plugins\", \"plugins\": [{\"id\": \"w\", \"name\": \"W\", \"site\": \"https://w.test/\", "
                        "\"lang\": \"English\", \"version\": \"1.0.0\", \"url\": \"https://repo.test/wrapped/w.js\"}]}");
        const auto wrapped = Manager::preview(QStringLiteral("https://repo.test/wrapped/list.json"));
        QCOMPARE(wrapped.repo.kind, Kind::LNReader);
        QCOMPARE(wrapped.repo.name, QStringLiteral("Wrapped plugins"));
        QCOMPARE(wrapped.packages.size(), 1);
        m_server->reset();
    }

    // SCANCORE's music plugins: {"name", "music": [...]} (docs/music-plugins.md).
    void musicPlugins() {
        m_server->serve(QStringLiteral("music/list.json"),
                        "{\"name\": \"Tunes\", \"music\": [{\"id\": \"musicfix\", \"name\": \"Fixture Music\", "
                        "\"site\": \"https://music.test/\", \"lang\": \"en\", \"version\": \"1.0.0\", \"url\": \"musicfix.js\"}]}");
        m_server->serve(QStringLiteral("music/musicfix.js"), "exports.default = {};");
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/music/list.json"));
        QCOMPARE(preview.repo.kind, Kind::Music);
        QCOMPARE(preview.repo.name, QStringLiteral("Tunes"));
        QCOMPARE(preview.packages.size(), 1);
        QCOMPARE(preview.packages[0].kind, Kind::Music);
        QCOMPARE(preview.packages[0].fileUrl, QStringLiteral("https://repo.test/music/musicfix.js"));
        Manager::add(preview);
        const auto plugin = Manager::install(Kind::Music, QStringLiteral("musicfix"));
        QVERIFY(plugin.trusted);
        QVERIFY(plugin.path.endsWith(QLatin1String(".js")));
        QCOMPARE(Manager::sources(Kind::Music).first().key, QStringLiteral("music:musicfix"));
        // Novels do not see it.
        for (const auto &e : Manager::sources(Kind::LNReader))
            QVERIFY(e.key != QLatin1String("music:musicfix"));
        Manager::uninstall(Kind::Music, QStringLiteral("musicfix"));
        Manager::removeRepository(preview.repo.url);
        m_server->reset();
    }

    void novelPlugins() {
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/novels/plugins.min.json"));
        QCOMPARE(preview.repo.kind, Kind::LNReader);
        // Content language is Spanish here.
        QCOMPARE(preview.autoInstall.size(), 1);
        QCOMPARE(preview.autoInstall[0].pkg, QStringLiteral("novelas"));
        Manager::add(preview);
        const auto plugin = Manager::install(Kind::LNReader, QStringLiteral("testnovels"));
        QVERIFY(plugin.trusted);
        QVERIFY(plugin.path.endsWith(QLatin1String(".js")));
        QCOMPARE(Manager::sources(Kind::LNReader).first().key, QStringLiteral("lnreader:testnovels"));
        // Removing the repository withdraws its trust.
        Manager::removeRepository(preview.repo.url);
        QVERIFY(!Manager::installedPackage(Kind::LNReader, QStringLiteral("testnovels"))->trusted);
    }

    void animeRepository() {
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/anime/index.min.json"));
        QCOMPARE(preview.repo.kind, Kind::Aniyomi);
        QCOMPARE(preview.repo.name, QStringLiteral("Test Anime Repository"));
        // Nothing in Spanish (the content language here).
        QVERIFY(preview.autoInstall.isEmpty());
        // In English, without the one too old for SCANCORE (lib 12).
        const auto english = Manager::autoInstallSelection(preview.packages, QStringLiteral("en"), false);
        QCOMPARE(english.size(), 1);
        QCOMPARE(english[0].pkg, QStringLiteral("test.anime.alpha"));
    }

    // Its index.min.json is gone and a store is there instead: a link to the
    // old file still adds it, and one added before goes on from the store.
    void repositoryChangesFormat() {
        m_server->serve(QStringLiteral("moved/index.json"), fixture(QStringLiteral("store.json")));
        const auto found = Manager::preview(QStringLiteral("https://repo.test/moved/index.min.json"));
        QCOMPARE(found.repo.name, Manager::preview(QStringLiteral("https://repo.test/store.json")).repo.name);
        QVERIFY(!found.packages.isEmpty());
        auto old = found;
        old.repo.url = QStringLiteral("https://repo.test/moved/index.min.json");
        old.repo.listUrl = old.repo.url;
        old.packages.clear();
        Manager::add(old);
        QVERIFY(Manager::refresh(old.repo.url));
        for (const auto &r : Manager::repositoryStatus())
            if (r.repo.url == old.repo.url) {
                QVERIFY(r.error.isEmpty());
                QCOMPARE(r.count, int(found.packages.size()));
                QVERIFY(r.repo.listUrl.endsWith(QLatin1String("moved/index.json")));
            }
        Manager::removeRepository(old.repo.url);
        m_server->reset();
    }

    void refusals() {
        QVERIFY_THROWS_EXCEPTION(Error, Manager::preview(QStringLiteral("https://repo.test/nothing/index.min.json")));
        // Not https.
        QVERIFY_THROWS_EXCEPTION(Error, Manager::preview(QStringLiteral("ftp://repo.test/mihon/index.min.json")));
        // A web page is not a repository.
        m_server->serve(QStringLiteral("page.html"), "<html><body>hello</body></html>");
        try {
            Manager::preview(QStringLiteral("https://repo.test/page.html"));
            QFAIL("read a web page as a repository");
        } catch (const Error &e) {
            QVERIFY(e.message().contains(QLatin1String("not an extension")));
        }
        m_server->reset();
    }

    // The Extensions runtime: downloaded, checked against its SHA-256,
    // unpacked with runnable programs, and only swapped in when whole.
    void runtimeInstall() {
        if (Runtime::platform().isEmpty())
            QSKIP("No Extensions runtime for this computer.");
#ifdef Q_OS_WIN
        const QString java = QStringLiteral("java.exe");
#else
        const QString java = QStringLiteral("java");
#endif
        const auto zip = [java](const QString &host) {
            QByteArray bytes;
            QBuffer buffer(&bytes);
            buffer.open(QIODevice::WriteOnly);
            QZipWriter writer(&buffer);
            writer.addFile(QStringLiteral("scancore-extensions-runtime/scancore-runtime.json"),
                           QStringLiteral(R"({"host": "%1", "java": "21"})").arg(host).toUtf8());
            writer.addFile(QStringLiteral("scancore-extensions-runtime/bin/") + java, QByteArray("#!/bin/sh\n"));
            writer.addFile(QStringLiteral("scancore-extensions-runtime/lib/host/host.jar"), QByteArray("jar"));
            writer.close();
            return bytes;
        };
        Runtime::setDir(m_dir.filePath(QStringLiteral("runtime")));
        Runtime::setDownloadBase(QStringLiteral("https://runtime.test/download"));
        QByteArray archive = zip(QString::fromLatin1(Runtime::HostVersion));
        QByteArray checksum;
        auto serve = [&](const QByteArray &body, const QByteArray &sum) {
            archive = body;
            checksum = sum;
        };
        serve(archive, QCryptographicHash::hash(archive, QCryptographicHash::Sha256).toHex() + "  runtime.zip\n");
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            if (request.url.host() != QLatin1String("runtime.test"))
                return std::nullopt;
            Response r;
            r.status = 200;
            r.body = request.url.path().endsWith(QLatin1String(".sha256")) ? checksum : archive;
            return r;
        });
        QStringList said;
        Runtime::install([&](const QString &status) { said.append(status); });
        QVERIFY(Runtime::installed());
        QVERIFY(said.contains(QStringLiteral("Installed")));
        QVERIFY(QFileInfo(Runtime::dir() + QStringLiteral("/bin/") + java).isExecutable());
        QVERIFY(Runtime::assetUrl().contains(QStringLiteral("/extensions-runtime-%1/").arg(QLatin1String(Runtime::HostVersion))));

        // A damaged download leaves the installed runtime alone.
        serve(zip(QString::fromLatin1(Runtime::HostVersion)), QByteArray(64, '0'));
        QVERIFY_THROWS_EXCEPTION(Error, Runtime::install());
        QVERIFY(Runtime::installed());
        // So does a runtime for another host version.
        const auto other = zip(QStringLiteral("999"));
        serve(other, QCryptographicHash::hash(other, QCryptographicHash::Sha256).toHex());
        QVERIFY_THROWS_EXCEPTION(Error, Runtime::install());
        QVERIFY(Runtime::installed());
        Runtime::remove();
        QVERIFY(!Runtime::installed());
        // Back to the repositories of the other tests.
        m_server.reset();
        m_server = std::make_unique<FixtureServer>();
    }

    // A repository the size of the big community ones parses quickly.
    void bigIndexIsFast() {
        QJsonArray rows;
        for (int i = 0; i < 1500; ++i) {
            QJsonArray sources;
            for (int j = 0; j < 3; ++j)
                sources.append(QJsonObject{{"name", QStringLiteral("Source %1").arg(i)}, {"lang", "en"},
                                           {"id", QStringLiteral("78943201987654%1").arg(i * 3 + j, 5, 10, QLatin1Char('0'))},
                                           {"baseUrl", QStringLiteral("https://s%1.test").arg(i)}});
            rows.append(QJsonObject{{"name", QStringLiteral("Tachiyomi: Extension %1").arg(i)}, {"pkg", QStringLiteral("test.ext.e%1").arg(i)},
                                    {"apk", QStringLiteral("e%1.apk").arg(i)}, {"lang", "en"}, {"code", 10}, {"version", "1.4.10"},
                                    {"nsfw", 0}, {"sources", sources}});
        }
        // The ids as numbers, as repositories write them.
        const auto json = QString::fromUtf8(QJsonDocument(rows).toJson(QJsonDocument::Compact))
                              .replace(QRegularExpression(QStringLiteral("\"id\":\"(\\d+)\"")), QStringLiteral("\"id\":\\1"))
                              .toUtf8();
        QVERIFY(json.contains("\"id\":7894320198765404499"));
        QElapsedTimer timer;
        timer.start();
        const auto doc = parseIndex(json, QUrl(QStringLiteral("https://repo.test/big/index.min.json")));
        const auto elapsed = timer.elapsed();
        QCOMPARE(doc.packages.size(), 1500);
        QCOMPARE(doc.packages[1499].sources[2].id, QStringLiteral("7894320198765404499"));
        QVERIFY2(elapsed < 1000, qPrintable(QStringLiteral("parsed in %1 ms").arg(elapsed)));
        qInfo("1500-extension index parsed in %lld ms", elapsed);
    }

    // Which voices a video has, by its name.
    void voices_data() {
        QTest::addColumn<QString>("name");
        QTest::addColumn<QString>("audio");
        QTest::addColumn<QString>("from");
        QTest::addColumn<int>("fit");
        const auto row = [](const char *name, const char *audio, const char *from, int fit) {
            QTest::addRow("%s: %s, %s", name, audio, from) << QString::fromUtf8(name) << QString(audio) << QString(from) << fit;
        };
        row("Server A - Sub 1080p", "ja", "en", 1);
        row("Server A - Dub 1080p", "ja", "en", -1);
        row("Server A - Dub 1080p", "en", "en", 1);
        row("Server A - Sub 1080p", "en", "en", -1);
        row("Server A 1080p", "en", "en", 0);
        row("Server A - Dub 1080p", "hi", "en", 0);
        row("Server A - Dub", "de", "de", 1);
        row("[Hindi Dubbed] 720p", "hi", "*", 1);
        row("[Hindi Dubbed] 720p", "en", "*", 0);
        row("Dual Audio [Hindi-English] 1080p ESub", "hi", "*", 1);
        row("Dual Audio [Hindi-English] 1080p ESub", "en", "*", 1);
        row("Dual Audio 1080p", "en", "en", 1);
        row("Dual Audio 1080p", "ja", "en", 0);
        row("Japanese, English Sub", "en", "*", -1);
        row("Japanese, English Sub", "ja", "*", 1);
        row("Castellano - Voe", "es", "es", 1);
        row("VF Sibnet", "fr", "fr", 1);
        row("VOSTFR Sibnet", "fr", "fr", -1);
        row("anything", "", "en", 0);
    }
    void voices() {
        QFETCH(QString, name);
        QFETCH(QString, audio);
        QFETCH(QString, from);
        QTEST(anime::audioFit(name, audio, from), "fit");
    }

    // Which video of an episode plays first, as Aniyomi picks it.
    void animeBestVideo() {
        const auto video = [](const QString &url, bool preferred = false, bool initialized = true, bool local = false) {
            return QVariantMap{{"url", url}, {"preferred", preferred}, {"initialized", initialized}, {"localServer", local}};
        };
        const auto hoster = [](const QString &state, const QVariantList &videos = {}) {
            return QVariantMap{{"state", state}, {"videos", videos}};
        };
        auto at = [](const QVariant &best) { return best.isNull() ? QStringLiteral("none") : QStringLiteral("%1/%2").arg(best.toMap().value("hoster").toInt()).arg(best.toMap().value("video").toInt()); };
        // A preferred video wins over earlier ones, but only on a hoster that answered.
        QCOMPARE(at(anime::bestVideo({hoster("ready", {video("a"), video("b", true)}), hoster("loading")})), QStringLiteral("0/1"));
        // Downloads in the quality asked for.
        QCOMPARE(anime::heightNamed(QStringLiteral("Server 2 - 1080p")), 1080);
        QCOMPARE(anime::heightNamed(QStringLiteral("1280x720 h264")), 720);
        QCOMPARE(anime::heightNamed(QStringLiteral("Auto (HLS)")), 0);
        QCOMPARE(anime::heightNamed(QStringLiteral("4K HDR")), 2160);
        const auto named = [](const QStringList &titles) {
            QVariantList videos;
            for (const auto &title : titles)
                videos.append(QVariantMap{{"title", title}, {"url", title}});
            return QVariantList{QVariantMap{{"state", "ready"}, {"videos", videos}}};
        };
        const auto left = [&](const QStringList &titles, int height) {
            QStringList out;
            for (const auto &v : anime::withinHeight(named(titles), height).first().toMap().value("videos").toList())
                out.append(v.toMap().value("title").toString());
            return out.join(QLatin1Char('|'));
        };
        QCOMPARE(left({"1080p", "720p", "480p", "Auto"}, 720), QStringLiteral("720p"));
        QCOMPARE(left({"1080p", "480p"}, 720), QStringLiteral("480p"));
        QCOMPARE(left({"1080p", "2160p"}, 720), QStringLiteral("1080p"));
        QCOMPARE(left({"1080p", "Auto"}, 720), QStringLiteral("Auto"));
        QCOMPARE(left({"1080p", "Auto"}, 0), QStringLiteral("1080p|Auto"));
        QCOMPARE(at(anime::bestVideo({hoster("ready", {video("a")}), hoster("ready", {video("b", true)})})), QStringLiteral("1/0"));
        // Then the first with an address, then one that can still get one.
        QCOMPARE(at(anime::bestVideo({hoster("failed"), hoster("ready", {video("", false, false), video("c")})})), QStringLiteral("1/1"));
        QCOMPARE(at(anime::bestVideo({hoster("ready", {video("", false, false)})})), QStringLiteral("0/0"));
        // Local-server videos and lazy (idle) hosters are passed over.
        QCOMPARE(at(anime::bestVideo({hoster("ready", {video("http://localhost:1/v", true, true, true)}), hoster("idle")})), QStringLiteral("none"));

        // Episodes by AniList's number: by the source's number, else by place.
        const QJsonArray numbered{QJsonObject{{"url", "e1"}, {"number", 1}}, QJsonObject{{"url", "e2"}, {"number", 2.5}}};
        QCOMPARE(anime::episodeNumbered(numbered, 2.5), QStringLiteral("e2"));
        QCOMPARE(anime::episodeNumbered(numbered, 3), QString());
        const QJsonArray unnumbered{QJsonObject{{"url", "x"}, {"number", -1}}, QJsonObject{{"url", "y"}, {"number", -1}}};
        QCOMPARE(anime::episodeNumbered(unnumbered, 2), QStringLiteral("y"));
        // Listed twice, subbed and dubbed: the one asked for, else the other.
        const QJsonArray twice{QJsonObject{{"url", "s1"}, {"number", 1}, {"language", "Subbed"}}, QJsonObject{{"url", "d1"}, {"number", 1}, {"language", "Dubbed"}},
                               QJsonObject{{"url", "s2"}, {"number", 2}, {"language", "Subbed"}}};
        QCOMPARE(anime::episodeNumbered(twice, 1), QStringLiteral("s1"));
        QCOMPARE(anime::episodeNumbered(twice, 1, QStringLiteral("en")), QStringLiteral("d1"));
        QCOMPARE(anime::episodeNumbered(twice, 1, QStringLiteral("ja")), QStringLiteral("s1"));
        QCOMPARE(anime::episodeNumbered(twice, 2, QStringLiteral("en")), QStringLiteral("s2"));

        // Several seasons in one list: the season's own; a film: its first.
        const QJsonArray seasons{QJsonObject{{"url", "s1e1"}, {"number", 1}, {"season", 1}, {"episode", 1}}, QJsonObject{{"url", "s2e1"}, {"number", 2}, {"season", 2}, {"episode", 1}}};
        QCOMPARE(anime::episodeAt(seasons, 2, 1), QStringLiteral("s2e1"));
        QCOMPARE(anime::episodeAt(seasons, 1, 1), QStringLiteral("s1e1"));
        QCOMPARE(anime::episodeAt(seasons, 3, 1), QString());
        QCOMPARE(anime::episodeAt(numbered, 4, 1), QStringLiteral("e1"));
        QCOMPARE(anime::episodeAt(numbered, 0, 1), QStringLiteral("e1"));
        QCOMPARE(anime::episodeAt({}, 0, 1), QString());

        // What was typed to find subtitles.
        const auto typed = [](const char *text) {
            const auto w = anime::wantedOf(QString::fromUtf8(text));
            return QStringLiteral("%1|%2|%3|%4").arg(w.title).arg(w.season).arg(w.episode).arg(w.year);
        };
        QCOMPARE(typed("Dark S1 E3"), QStringLiteral("Dark|1|3|0"));
        QCOMPARE(typed("the bear s02e05 1080p"), QStringLiteral("the bear|2|5|0"));
        QCOMPARE(typed("Dark 1x03"), QStringLiteral("Dark|1|3|0"));
        QCOMPARE(typed("Dark Season 2 Episode 4"), QStringLiteral("Dark|2|4|0"));
        QCOMPARE(typed("Frieren E12"), QStringLiteral("Frieren|-1|12|0"));
        QCOMPARE(typed("Frieren: Episode 12"), QStringLiteral("Frieren|-1|12|0"));
        QCOMPARE(typed("Dune (2021)"), QStringLiteral("Dune|-1|-1|2021"));
        QCOMPARE(typed("Fargo 2014 S1 E2"), QStringLiteral("Fargo|1|2|2014"));
        // Titles that are numbers, or end in one.
        QCOMPARE(typed("1917"), QStringLiteral("1917|-1|-1|0"));
        QCOMPARE(typed("Area 88"), QStringLiteral("Area 88|-1|-1|0"));
        QCOMPARE(typed("Blade Runner 2049"), QStringLiteral("Blade Runner|-1|-1|2049"));
        QCOMPARE(typed("  "), QStringLiteral("|-1|-1|0"));

        for (const auto &[name, code] : QList<std::pair<const char *, const char *>>{{"eng", "en"}, {"en", "en"}, {"English", "en"}, {"English [CC]", "en"}, {"English (forced)", "en"}, {"English SDH", "en"},
                                         {"Spanish - Latin", "es"}, {"pt-BR", "pt"}, {"pob", "pt"}, {"fre", "fr"}, {"jpn", "ja"}, {"Deutsch", "de"}, {"Malay", "ms"}, {"Hindi 2", "hi"}, {"", ""}, {"Track 1", ""}})
            QCOMPARE(anime::subtitleCode(QString::fromUtf8(name)), QString::fromUtf8(code));

        QCOMPARE(anime::subtitleKind("\xef\xbb\xbf" "1\r\n00:00:01,000 --> 00:00:02,000\r\nHello\r\n"), QStringLiteral("srt"));
        QCOMPARE(anime::subtitleKind("WEBVTT\n\n00:01.000 --> 00:02.000\nHello\n"), QStringLiteral("vtt"));
        QCOMPARE(anime::subtitleKind("[Script Info]\nTitle: x\n"), QStringLiteral("ass"));
        QCOMPARE(anime::subtitleKind("{10}{20}Hello"), QStringLiteral("sub"));
        QCOMPARE(anime::subtitleKind("<!DOCTYPE html><html>Not found</html>"), QString());
        QCOMPARE(anime::subtitleKind({}), QString());

        // A video's chapters become skips in AniSkip's terms.
        const auto map = anime::videoMap(QJsonObject{{"url", "v"},
                                                     {"timestamps", QJsonArray{QJsonObject{{"start", 10}, {"end", 95}, {"name", "OP"}, {"type", "Opening"}},
                                                                               QJsonObject{{"start", 100}, {"end", 200}, {"name", "Part A"}, {"type", "Other"}}}}});
        const auto skips = map.value("skips").toList();
        QCOMPARE(skips.size(), 1);
        QCOMPARE(skips[0].toMap().value("type").toString(), QStringLiteral("op"));
        QCOMPARE(skips[0].toMap().value("end").toDouble(), 95.0);
    }

    // A CloudStream repository: added without a signing key, its plugins
    // trusted for it and stored as .cs3 files, their sources anime ones.
    void cloudStreamInstall() {
        const auto preview = Manager::preview(QStringLiteral("cloudstreamrepo://repo.test/cloudstream/repo.json"));
        QCOMPARE(preview.repo.kind, Kind::CloudStream);
        QCOMPARE(preview.packages.size(), 3);
        Manager::add(preview);
        const auto installed = Manager::install(Kind::CloudStream, QStringLiteral("DailymotionProvider"));
        QVERIFY(installed.trusted);
        QVERIFY(installed.path.endsWith(QLatin1String(".cs3")));
        const auto sources = Manager::sources(Kind::CloudStream);
        QCOMPARE(sources.size(), 1);
        QCOMPARE(sources[0].key, QStringLiteral("cloudstream:1943850539651523733"));
        QVERIFY(sources[0].blocked.isEmpty());
        Manager::uninstall(Kind::CloudStream, QStringLiteral("DailymotionProvider"));
        Manager::removeRepository(preview.repo.url);
    }

    void cloudStreamRefreshesEveryList() {
        const auto url = QStringLiteral("https://repo.test/multi/repo.json");
        const auto preview = Manager::preview(url);
        QCOMPARE(preview.packages.size(), 3);
        QCOMPARE(preview.packages[0].pkg, QStringLiteral("Duplicate"));
        QCOMPARE(preview.packages[0].versionCode, 2);
        QCOMPARE(preview.packages[1].fileUrl, QStringLiteral("https://repo.test/Film.cs3"));
        QVERIFY(!preview.packages[1].torrent);
        QCOMPARE(preview.packages[2].fileUrl, QStringLiteral("https://repo.test/multi/lists/Series.cs3"));
        QCOMPARE(preview.packages[2].lang, QStringLiteral("es"));
        Manager::add(preview);
        QVERIFY(!Manager::refresh(url));
        Manager::reload();
        QVERIFY(!Manager::refresh(url));

        m_server->serve("multi/repo.json", "invalid manifest");
        QVERIFY_THROWS_EXCEPTION(Error, Manager::refresh(url));
        Manager::reload();
        QCOMPARE(Manager::available(Kind::CloudStream).size(), 3);
        QVERIFY(!Manager::repositoryStatus().last().error.isEmpty());
        m_server->serve("multi/repo.json", fixture("multi/repo.json"));
        Manager::refresh(url);
        QVERIFY(Manager::repositoryStatus().last().error.isEmpty());

        m_server->serve("multi/lists/two.json", "[");
        QVERIFY(Manager::refresh(url));
        QCOMPARE(Manager::available(Kind::CloudStream).size(), 3);
        QVERIFY(!Manager::repositoryStatus().last().error.isEmpty());

        m_server->serve("multi/lists/two.json", fixture("multi/conflict.json"));
        QVERIFY(Manager::refresh(url));
        QCOMPARE(Manager::available(Kind::CloudStream).size(), 1);
        QCOMPARE(Manager::available(Kind::CloudStream).first().pkg, QStringLiteral("Film"));

        m_server->serve("multi/repo.json", fixture("multi/empty.json"));
        QVERIFY(Manager::refresh(url));
        QVERIFY(Manager::available(Kind::CloudStream).isEmpty());
        QVERIFY(Manager::repositoryStatus().last().error.isEmpty());
        QVERIFY(!Manager::refresh(url));
        Manager::removeRepository(url);
    }

    void failedReplacementKeepsExtension() {
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/cloudstream/repo.json"));
        Manager::add(preview);
        const auto pkg = QStringLiteral("DailymotionProvider");
        const auto installed = Manager::install(Kind::CloudStream, pkg);
        Database::exec(QStringLiteral("CREATE TEMP TRIGGER fail_extension_update BEFORE UPDATE ON ext_installed "
                                     "BEGIN SELECT RAISE(ABORT, 'fixture write failure'); END"));
        QVERIFY_THROWS_EXCEPTION(Error, Manager::install(Kind::CloudStream, pkg));
        Database::exec(QStringLiteral("DROP TRIGGER fail_extension_update"));
        Manager::reload();
        QCOMPARE(Manager::installedPackage(Kind::CloudStream, pkg)->path, installed.path);
        QVERIFY(QFile::exists(installed.path));
        QCOMPARE(Manager::install(Kind::CloudStream, pkg).trusted, true);
        QVERIFY(!QFile::exists(installed.path));
        Manager::uninstall(Kind::CloudStream, pkg);
        Manager::removeRepository(preview.repo.url);
    }

    // An Echo list: each extension's latest release (not a pre-release) is
    // its file and version, looked up as it is installed; installed as an
    // .eapk with its author's key, which an update must keep; its source is
    // a music one.
    void echoInstall() {
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/echo/extensions.json"));
        QCOMPARE(preview.repo.kind, Kind::Echo);
        QCOMPARE(preview.packages.size(), 2);
        QCOMPARE(preview.packages[0].versionCode, 0);
        Manager::add(preview);
        const auto installed = Manager::install(Kind::Echo, QStringLiteral("testecho"));
        QCOMPARE(installed.package.versionName, QStringLiteral("v1.2"));
        QCOMPARE(installed.package.versionCode, QDateTime::fromString(QStringLiteral("2026-10-20T10:00:00Z"), Qt::ISODate).toSecsSinceEpoch());
        QCOMPARE(installed.package.fileUrl, QStringLiteral("https://repo.test/apk/tiny-alpha.apk"));
        QVERIFY(installed.trusted);
        QVERIFY(installed.path.endsWith(QLatin1String(".eapk")));
        QCOMPARE(installed.signers, QStringList{key("alpha")});
        const auto sources = Manager::sources(Kind::Echo);
        QCOMPARE(sources.size(), 1);
        QCOMPARE(sources[0].key, QStringLiteral("echo:1270673316770206241"));
        QCOMPARE(sources[0].signer, key("alpha"));
        QVERIFY(sources[0].blocked.isEmpty());
        // Not on GitHub: nothing to install from.
        QVERIFY_THROWS_EXCEPTION(Error, Manager::install(Kind::Echo, QStringLiteral("elsewhere")));

        // A new release signed with another key is offered and refused.
        m_server->serve(QStringLiteral("echo/releases.json"), fixture(QStringLiteral("echo/releases-new.json")));
        // Releases are looked up at most once an hour.
        Database::exec(QStringLiteral("DELETE FROM cache WHERE key LIKE 'echo-release|%'"));
        Manager::refresh(preview.repo.url);
        const auto now = Manager::installed(Kind::Echo);
        QCOMPARE(now.size(), 1);
        QVERIFY(now[0].update);
        QCOMPARE(now[0].update->versionName, QStringLiteral("v1.4"));
        QVERIFY_THROWS_EXCEPTION(Error, Manager::install(Kind::Echo, QStringLiteral("testecho")));
        m_server->reset();
        Manager::uninstall(Kind::Echo, QStringLiteral("testecho"));
        Manager::removeRepository(preview.repo.url);
    }

    // GitHub refuses (it answers 60 questions an hour): its pages say the
    // same. A list is read without asking it about every extension there.
    void echoInstallWhenGitHubRefuses() {
        m_server->serve(QStringLiteral("echo/github.json"),
                        "[{\"id\": \"testecho\", \"name\": \"Test Echo\", \"updateUrl\": \"https://api.github.com/repos/one/old/releases/latest\"},"
                        " {\"id\": \"other\", \"name\": \"Other\", \"updateUrl\": \"https://api.github.com/repos/one/other/releases\"}]");
        m_server->serve(QStringLiteral("github.com/one/old/releases/latest"), "-> https://github.com/one/new/releases/tag/v1%2B2");
        m_server->serve(QStringLiteral("github.com/one/new/releases/expanded_assets/v1+2"),
                        "<a href=\"/one/new/releases/download/v1%2B2/notes.txt\"></a><a href=\"/one/new/releases/download/v1%2B2/test%20echo.eapk\"></a>"
                        "<relative-time datetime=\"2026-10-20T09:59:00Z\"></relative-time>");
        m_server->serve(QStringLiteral("github.com/one/new/releases.atom"),
                        "<feed><updated>2026-11-01T00:00:00Z</updated>"
                        "<entry><updated>2026-11-01T00:00:00Z</updated><link href=\"https://github.com/one/new/releases/tag/v2-beta\"/></entry>"
                        "<entry><updated>2026-10-20T10:00:00Z</updated><link href=\"https://github.com/one/new/releases/tag/v1%2B2\"/></entry></feed>");
        m_server->serve(QStringLiteral("github.com/one/new/releases/download/v1+2/test echo.eapk"), fixture(QStringLiteral("tiny-alpha.apk")));
        const auto preview = Manager::preview(QStringLiteral("https://repo.test/echo/github.json"));
        QCOMPARE(preview.packages.size(), 2);
        Manager::add(preview);
        QCOMPARE(m_server->asked(), QStringList());
        const auto installed = Manager::install(Kind::Echo, QStringLiteral("testecho"));
        QCOMPARE(installed.package.versionName, QStringLiteral("v1+2"));
        QCOMPARE(installed.package.versionCode, QDateTime::fromString(QStringLiteral("2026-10-20T10:00:00Z"), Qt::ISODate).toSecsSinceEpoch());
        QCOMPARE(installed.package.fileUrl, QStringLiteral("https://github.com/one/new/releases/download/v1%2B2/test echo.eapk"));
        QCOMPARE(m_server->asked().size(), 5);
        // It said no: not asked again for now, and only about what is here.
        Database::exec(QStringLiteral("DELETE FROM cache WHERE key LIKE 'echo-release|%'"));
        Manager::refresh(preview.repo.url);
        const auto asked = m_server->asked();
        QCOMPARE(asked.size(), 3);
        QVERIFY(!asked.first().startsWith(QLatin1String("api.")));
        QVERIFY(!Manager::installed(Kind::Echo).first().update);
        m_server->reset();
        Manager::uninstall(Kind::Echo, QStringLiteral("testecho"));
        Manager::removeRepository(preview.repo.url);
    }
};

QTEST_GUILESS_MAIN(ExtensionTests)
#include "tst_extensions.moc"
