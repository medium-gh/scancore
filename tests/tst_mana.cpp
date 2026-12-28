// Mana sources, offline: the ciphers they have the app decrypt with (published
// vectors), their repositories and links, and a small source
// (tests/fixtures/mana) run end to end against mana.test.
//
// SCANCORE_MANA_DIR=<folder of .mana files> also tries real ones: each must
// load, and with SCANCORE_MANA_ASK=<search words> those named in
// SCANCORE_MANA_ONLY (or all) are asked for titles, chapters and pages.

#include "core/Database.h"
#include "core/Http.h"
#include "core/Text.h"
#include "extensions/ExtensionSource.h"
#include "extensions/Host.h"
#include "extensions/Index.h"
#include "extensions/Manager.h"
#include "mana/Cipher.h"
#include "mana/ManaHost.h"
#include "mana/Script.h"
#include "sources/comics/Registry.h"
#include "sources/novels/Registry.h"

#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMutex>
#include <QTemporaryDir>
#include <QtConcurrent>
#include <QtTest>

using namespace sc;

namespace {

QString b64(const char *hex) { return QString::fromLatin1(QByteArray::fromHex(hex).toBase64()); }

QByteArray file(const QString &path) {
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}

const QByteArray kSources = QByteArray("{'repositoryName': 'Test Mana', 'sources': [ "
                                       "{'id': 'fixture', 'name': 'Fixture', 'version': '1.2.3', 'description': 'Comics from mana.test.', 'website': 'https://mana.test', "
                                       "'rating': 0, 'supportedLanguages': ['en_US'], 'thumbnail': 'Fix ture.png', 'path': 'fixture', 'environment': 'source'}, "
                                       "{'id': 'books', 'name': 'Books', 'version': '2.0.0', 'description': 'Web novels from books.test.', 'website': 'https://books.test', "
                                       "'rating': 2, 'supportedLanguages': ['pt_BR'], 'thumbnail': 'b.png', 'path': 'books', 'environment': 'source'}, "
                                       "{'id': 'both', 'name': 'Both', 'version': '1.0.0', 'description': 'Comics and novels.', 'website': 'https://both.test', "
                                       "'rating': 1, 'supportedLanguages': ['en_US', 'fr_FR'], 'thumbnail': 'b.png', 'path': 'both', 'environment': 'source'}, "
                                       "{'id': 'lists', 'name': 'Lists', 'version': '1.0.0', 'website': 'https://lists.test', 'path': 'lists', 'environment': 'tracker'}, "
                                       "{'id': '../bad', 'name': 'Bad', 'version': '1.0.0', 'path': 'bad', 'environment': 'source'}]}").replace('\'', '"');

const QByteArray kList = QByteArray("[{'id': 'one/1', 'title': 'One', 'cover': 'https://mana.test/c.png'}, {'id': 'novel', 'title': 'A Book', 'cover': ''},"
                                    " {'id': 'page', 'title': 'All titles', 'link': {}}]").replace('\'', '"');

} // namespace

class ManaTests : public QObject {
    Q_OBJECT

    QTemporaryDir m_dir;
    QMutex m_mutex;
    QStringList m_asked;

    QStringList asked() {
        QMutexLocker lock(&m_mutex);
        return std::exchange(m_asked, {});
    }

private slots:
    void initTestCase() {
        Database::open(m_dir.filePath(QStringLiteral("test.db")));
        ext::Manager::setStorage(m_dir.filePath(QStringLiteral("extensions")));
        ext::setHost(ext::Kind::Mana, std::make_shared<mana::ManaHost>());
        ext::ExtensionSource::installImageWriter();
        Http::setTestHandler([this](const Request &request) -> std::optional<Response> {
            Response r;
            r.status = 200;
            r.finalUrl = request.url;
            const auto path = request.url.path();
            if (request.url.host() == QLatin1String("repo.test")) {
                r.body = path == QLatin1String("/main/sources.json") ? kSources
                    : path == QLatin1String("/main/sources/fixture.mana") || path == QLatin1String("/main/sources/books.mana")
                    ? file(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/mana/source.js")) : QByteArray();
                r.status = r.body.isEmpty() ? 404 : 200;
                return r;
            }
            if (request.url.host() != QLatin1String("mana.test"))
                return std::nullopt;
            {
                QMutexLocker lock(&m_mutex);
                m_asked.append(path + QLatin1Char('?') + request.url.query(QUrl::FullyDecoded));
            }
            if (path == QLatin1String("/list"))
                r.body = kList;
            else if (path.startsWith(QLatin1String("/title/")))
                r.body = R"({"name": "Ünï One"})";
            else if (path == QLatin1String("/p1.png"))
                r.body = "cut picture";
            else if (path == QLatin1String("/c.png"))
                r.body = "cover picture";
            else
                r.status = 404;
            return r;
        });
    }
    void cleanupTestCase() { Http::setTestHandler({}); }

    // ------------------------------------------------ ciphers
    void ciphers_data() {
        QTest::addColumn<QJsonObject>("spec");
        QTest::addColumn<QByteArray>("data");
        QTest::addColumn<QByteArray>("plain");
        const auto hex = [](const char *text) { return QByteArray::fromHex(text); };
        // NIST SP 800-38A.
        QTest::newRow("CTR, 128 bits") << QJsonObject{{"algorithm", 0}, {"key", b64("2b7e151628aed2a6abf7158809cf4f3c")},
                                                      {"counter", b64("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff")}, {"length", 128}}
                                       << hex("874d6191b620e3261bef6864990db6ce9806f66b7970fdff8617187bb9fffdff")
                                       << hex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51");
        QTest::newRow("CBC, 128 bits") << QJsonObject{{"algorithm", 1}, {"key", b64("2b7e151628aed2a6abf7158809cf4f3c")},
                                                      {"iv", b64("000102030405060708090a0b0c0d0e0f")}, {"padding", 2}}
                                       << hex("7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b2")
                                       << hex("6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51");
        QTest::newRow("CBC, 256 bits") << QJsonObject{{"algorithm", 1}, {"key", b64("603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4")},
                                                      {"iv", b64("000102030405060708090a0b0c0d0e0f")}, {"padding", 2}}
                                       << hex("f58c4c04d6e5f1ba779eabfb5f7bfbd6") << hex("6bc1bee22e409f96e93d7e117393172a");
        // The GCM specification's test case 4.
        QTest::newRow("GCM") << QJsonObject{{"algorithm", 2}, {"key", b64("feffe9928665731c6d6a8f9467308308")}, {"iv", b64("cafebabefacedbaddecaf888")},
                                            {"additionalData", b64("feedfacedeadbeeffeedfacedeadbeefabaddad2")}}
                             << hex("42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091"
                                    "5bc94fbc3221a5db94fae95ae7121a47")
                             << hex("d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39");
        QTest::newRow("XOR") << QJsonObject{{"algorithm", 3}, {"key", b64("0102")}} << hex("010203") << hex("000002");
        QTest::newRow("XOR, a part") << QJsonObject{{"algorithm", 3}, {"key", b64("ff")}, {"offset", 1}, {"limit", 1}} << hex("000000") << hex("00ff00");
    }
    void ciphers() {
        QFETCH(QJsonObject, spec);
        QFETCH(QByteArray, data);
        QFETCH(QByteArray, plain);
        QCOMPARE(mana::decrypt(spec, data).toHex(), plain.toHex());
    }
    void tamperedIsRefused() {
        auto data = QByteArray::fromHex("42831ec2217774244b7221b784d0d49c5bc94fbc3221a5db94fae95ae7121a47");
        const QJsonObject spec{{"algorithm", 2}, {"key", b64("feffe9928665731c6d6a8f9467308308")}, {"iv", b64("cafebabefacedbaddecaf888")}};
        QVERIFY_THROWS_EXCEPTION(Error, mana::decrypt(spec, data));
        QVERIFY_THROWS_EXCEPTION(Error, mana::decrypt({{"algorithm", 1}, {"key", b64("00")}, {"iv", b64("00")}}, data));
        QVERIFY_THROWS_EXCEPTION(Error, mana::decrypt({{"algorithm", 42}}, data));
    }
    void keysFromPasswords() {
        const auto text = [](const char *s) { return QString::fromLatin1(QByteArray(s).toBase64()); };
        // openssl enc -aes-256-cbc -md md5 -k password -S 0102030405060708 -P
        QCOMPARE(mana::deriveKey({{"algorithm", 4}, {"password", text("password")}, {"salt", b64("0102030405060708")}, {"keySize", 32}, {"ivSize", 16}}).toHex(),
                 QByteArray("e7b0971e52ca5cc8d0539fb3412f6316f7ba2e6ee293d9f3457b99436b51ce028d450e2ed75a84a923d4eac9fe49226b"));
        // RFC 6070 and its SHA-256 twin.
        QCOMPARE(mana::deriveKey({{"algorithm", 5}, {"password", text("password")}, {"salt", text("salt")}, {"iterations", 4096}, {"hash", 0}, {"length", 20}}).toHex(),
                 QByteArray("4b007901b765489abead49d926f721d065a429c1"));
        QCOMPARE(mana::deriveKey({{"algorithm", 5}, {"password", text("password")}, {"salt", text("salt")}, {"iterations", 4096}, {"hash", 1}, {"length", 32}}).toHex(),
                 QByteArray("c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a"));
    }

    // ------------------------------------------------ repositories
    void repository() {
        const auto doc = ext::parseIndex(kSources, QUrl(QStringLiteral("https://repo.test/main/sources.json")));
        QVERIFY(doc.repo.has_value());
        QCOMPARE(doc.repo->kind, ext::Kind::Mana);
        QCOMPARE(doc.repo->name, QStringLiteral("Test Mana"));
        // The tracker and the one with a name that is no name are left out.
        QCOMPARE(doc.packages.size(), 3);
        const auto &comic = doc.packages[0];
        QCOMPARE(comic.fileUrl, QStringLiteral("https://repo.test/main/sources/fixture.mana"));
        QCOMPARE(comic.iconUrl, QStringLiteral("https://repo.test/main/assets/Fix ture.png"));
        QCOMPARE(comic.versionCode, 1002003);
        QCOMPARE(comic.lang, QStringLiteral("en"));
        QCOMPARE(ext::mediaOf(comic.kind, comic.mediaTypes), QStringLiteral("comic"));
        QCOMPARE(doc.packages[1].lang, QStringLiteral("pt-BR"));
        QCOMPARE(doc.packages[1].warning, ext::ContentWarning::Nsfw);
        QCOMPARE(ext::mediaOf(doc.packages[1].kind, doc.packages[1].mediaTypes), QStringLiteral("novel"));
        QCOMPARE(doc.packages[2].lang, QStringLiteral("all"));
        QCOMPARE(doc.packages[2].mediaTypes, (QStringList{QStringLiteral("comic"), QStringLiteral("novel")}));
    }
    void links() {
        const auto add = ext::Manager::parseLink(QStringLiteral("mana://add-repo?url=https%3A%2F%2Frepo.test%2Fmain&name=Test"));
        QVERIFY(add.has_value());
        QCOMPARE(add->url, QStringLiteral("https://repo.test/main"));
        QCOMPARE(add->kind, ext::Kind::Mana);
        const auto one = ext::Manager::parseLink(QStringLiteral("mana://install-source?repo=https%3A%2F%2Frepo.test%2Fmain&id=fixture"));
        QVERIFY(one.has_value());
        QCOMPARE(one->url, QStringLiteral("https://repo.test/main"));
        QVERIFY(!ext::Manager::parseLink(QStringLiteral("mana://add-repo")).has_value());
    }

    // ------------------------------------------------ a source, end to end
    void installs() {
        // The address its site gives, without the file's name.
        const auto preview = ext::Manager::preview(QStringLiteral("https://repo.test/main"));
        QCOMPARE(preview.repo.kind, ext::Kind::Mana);
        ext::Manager::add(preview);
        const auto installed = ext::Manager::install(ext::Kind::Mana, QStringLiteral("fixture"));
        QVERIFY(installed.trusted);
        ext::Manager::install(ext::Kind::Mana, QStringLiteral("books"));
        comics::Registry::rebuild();
        sc::novels::Registry::rebuild();
        QVERIFY(comics::Registry::byKey(QStringLiteral("mana:fixture")));
        QVERIFY(!comics::Registry::byKey(QStringLiteral("mana:books")));
        QVERIFY(sc::novels::Registry::byKey(QStringLiteral("mana:books")));
        QVERIFY(!sc::novels::Registry::byKey(QStringLiteral("mana:fixture")));
    }
    void lists() {
        const auto source = comics::Registry::byKey(QStringLiteral("mana:fixture"));
        QVERIFY(source && source->isExtension());
        asked();
        const auto popular = source->browse(QStringLiteral("popular"), 1, {}, {});
        // (A row that leads to a page of the source is not a title.)
        QCOMPARE(popular.items.size(), 2);
        QCOMPARE(popular.items[0].title, QStringLiteral("One"));
        QCOMPARE(popular.items[0].url, QStringLiteral("mana:fixture:one%2F1"));
        QVERIFY(popular.hasNextPage);
        QCOMPARE(asked().value(0), QStringLiteral("/list?sort=views&q=&f={}&page=1"));
        source->search(QStringLiteral("one piece"));
        QCOMPARE(asked().value(0), QStringLiteral("/list?sort=&q=one piece&f={}&page=1"));
    }
    void filters() {
        const auto source = comics::Registry::byKey(QStringLiteral("mana:fixture"));
        QVERIFY(source);
        auto sheet = source->filters();
        QCOMPARE(sheet.size(), 3);
        QCOMPARE(sheet[0].toObject().value("state").toObject().value("index").toInt(), 1);
        auto sort = sheet[0].toObject();
        sort["state"] = QJsonObject{{"index", 0}, {"ascending", true}};
        auto done = sheet[1].toObject();
        done["state"] = true;
        auto genre = sheet[2].toObject();
        auto boxes = genre.value("filters").toArray();
        auto horror = boxes[1].toObject();
        horror["state"] = 2;
        boxes[1] = horror;
        genre["filters"] = boxes;
        asked();
        source->browse(QStringLiteral("search"), 1, {}, QJsonArray{sort, done, genre});
        QCOMPARE(asked().value(0), QStringLiteral(R"(/list?sort=az&q=&f={"done":true,"genre":{"included":[],"excluded":[{"id":"b","title":"Horror"}]}}&page=1)"));
    }
    void reads() {
        const auto source = std::dynamic_pointer_cast<ext::ExtensionSource>(comics::Registry::byKey(QStringLiteral("mana:fixture")));
        QVERIFY(source);
        const auto series = source->details(QStringLiteral("mana:fixture:one%2F1")).value();
        QCOMPARE(series.title, QString::fromUtf8("Ünï One"));
        QCOMPARE(series.author, QStringLiteral("Ann, Bo"));
        QCOMPARE(series.genres, QStringList{QStringLiteral("Action")});
        QCOMPARE(series.trackerIds.value(QStringLiteral("anilist")).toInt(), 30002);
        const auto chapters = source->chapters(QStringLiteral("mana:fixture:one%2F1"));
        // The reader's language only, from the first on.
        QCOMPARE(chapters.size(), 2);
        QCOMPARE(chapters[0].title, QStringLiteral("Chapter 1"));
        QCOMPARE(chapters[1].title, QStringLiteral("Chapter 2: The end"));
        QCOMPARE(chapters[1].scanlator, QStringLiteral("Team"));
        QCOMPARE(chapters[1].url, QStringLiteral("mana:fixture:one%2F1/2%2Fb"));
        const auto pages = source->panels(chapters[1].url);
        QCOMPARE(pages.size(), 2);
    }
    void pictures() {
        // Cut into tiles: the app puts them together, told where they go.
        QJsonObject plan;
        mana::ManaHost::setPuzzle([&](const QByteArray &picture, const mana::ManaHost::Tiles &where) {
            plan = where(QSize(40, 60));
            return "whole of " + picture;
        });
        const auto source = std::dynamic_pointer_cast<ext::ExtensionSource>(comics::Registry::byKey(QStringLiteral("mana:fixture")));
        const auto target = m_dir.filePath(QStringLiteral("page"));
        const auto link = QStringLiteral("one%2F1/1");
        source->fetchImage({{"index", 0}, {"url", link}, {"imageUrl", "https://mana.test/p1.png"}}, target);
        QCOMPARE(file(target), QByteArray("whole of cut picture"));
        QCOMPARE(plan.value("size").toObject().value("height").toInt(), 60);
        QCOMPARE(plan.value("commands").toArray().at(0).toObject().value("source").toObject().value("origin").toObject().value("y").toInt(), 2);
        mana::ManaHost::setPuzzle({});
        // One the source gives as text, and a cover.
        source->fetchImage({{"index", 1}, {"url", link}, {"imageUrl", ""}}, target);
        QCOMPARE(file(target), QByteArray("raw picture"));
        source->fetchImage({{"imageUrl", "https://mana.test/c.png"}}, target, true);
        QCOMPARE(file(target), QByteArray("cover picture"));
        QVERIFY_THROWS_EXCEPTION(Error, source->fetchImage({{"imageUrl", "https://mana.test/none.png"}}, target, true));
        // Never this device or the account's own site.
        QVERIFY_THROWS_EXCEPTION(Error, source->fetchImage({{"imageUrl", "http://127.0.0.1:1/x.png"}}, target, true));
    }
    void settings() {
        const auto source = comics::Registry::byKey(QStringLiteral("mana:fixture"));
        QVERIFY(source);
        auto first = source->preferences().at(0).toObject();
        QCOMPARE(first.value("type").toString(), QStringLiteral("switch"));
        QCOMPARE(first.value("value").toBool(), false);
        source->setPreference(QStringLiteral("adult"), true);
        QCOMPARE(source->preferences().at(0).toObject().value("value").toBool(), true);
        // It is kept when the engine is started afresh.
        mana::Script::unload(QStringLiteral("mana:fixture"));
        QCOMPARE(source->preferences().at(0).toObject().value("value").toBool(), true);
    }
    void novels() {
        const auto source = sc::novels::Registry::byKey(QStringLiteral("mana:books"));
        QVERIFY(source && source->isExtension());
        QList<sc::novels::ChapterRef> chapters;
        const auto book = source->book(QStringLiteral("mana:books:novel"), chapters);
        QCOMPARE(book.title, QString::fromUtf8("Ünï One"));
        QCOMPARE(chapters.size(), 2);
        QCOMPARE(chapters[0].number, QStringLiteral("1"));
        QString title;
        const auto blocks = source->chapter(chapters[0].url, title);
        QCOMPARE(blocks.size(), 2);
        QCOMPARE(blocks[1].text, QStringLiteral("Second & last."));
    }
    void names_data() {
        QTest::addColumn<double>("number");
        QTest::addColumn<QString>("title");
        QTest::addColumn<QString>("name");
        QTest::newRow("none") << 12.0 << QString() << QStringLiteral("Chapter 12");
        QTest::newRow("own") << 12.0 << QStringLiteral("The end") << QStringLiteral("Chapter 12: The end");
        QTest::newRow("said") << 12.0 << QStringLiteral("Ch. 12: The end") << QStringLiteral("Ch. 12: The end");
        QTest::newRow("half") << 12.5 << QStringLiteral("Episode 12.5") << QStringLiteral("Episode 12.5");
        QTest::newRow("another number") << 12.0 << QStringLiteral("112 days") << QStringLiteral("Chapter 12: 112 days");
        QTest::newRow("no number") << -1.0 << QStringLiteral("Prologue") << QStringLiteral("Prologue");
    }
    void names() {
        QFETCH(double, number);
        QFETCH(QString, title);
        QTEST(mana::ManaHost::chapterName(number, title), "name");
    }
    // A source that never ends is stopped, and others go on meanwhile.
    void brokenOnes() {
        const auto write = [&](const char *name, const QByteArray &code) {
            const auto path = m_dir.filePath(QString::fromLatin1(name));
            QFile f(path);
            return f.open(QIODevice::WriteOnly) && f.write(code) == code.size() ? path : QString();
        };
        const auto broken = write("broken.js", "globalThis.Target = class { constructor() { throw new Error('No luck'); } };");
        try {
            mana::Script::call({QStringLiteral("mana:broken"), broken}, QStringLiteral("info"), {});
            QFAIL("It has to fail");
        } catch (const Error &e) {
            QVERIFY2(e.message().contains(QLatin1String("No luck")), qPrintable(e.message()));
        }
        const auto empty = write("empty.js", "var nothing = 1;");
        QVERIFY_THROWS_EXCEPTION(Error, mana::Script::call({QStringLiteral("mana:empty"), empty}, QStringLiteral("info"), {}));
        const auto slow = write("slow.js", "globalThis.Target = class { search() { return new Promise(function () {}); } };");
        QVERIFY_THROWS_EXCEPTION(Error, mana::Script::call({QStringLiteral("mana:slow"), slow}, QStringLiteral("search"), {}, 400));
    }

    // ------------------------------------------------ real ones, by hand
    void realOnes() {
        const auto folder = qEnvironmentVariable("SCANCORE_MANA_DIR");
        if (folder.isEmpty())
            QSKIP("SCANCORE_MANA_DIR is not set.");
        const auto words = qEnvironmentVariable("SCANCORE_MANA_ASK");
        const auto only = qEnvironmentVariable("SCANCORE_MANA_ONLY").split(QLatin1Char(','), Qt::SkipEmptyParts);
        QStringList names;
        for (const auto &info : QDir(folder).entryInfoList({QStringLiteral("*.mana")}, QDir::Files))
            if (only.isEmpty() || only.contains(info.completeBaseName()))
                names.append(info.absoluteFilePath());
        QMutex mutex;
        int good = 0, bad = 0;
        QThreadPool several;
        several.setMaxThreadCount(6);
        QtConcurrent::blockingMap(&several, names, [&](const QString &path) {
            const auto name = QFileInfo(path).completeBaseName();
            const mana::SourceRef ref{QStringLiteral("mana:") + name, path};
            const auto wrapped = [&](const QString &method, const QJsonObject &with) { return mana::Script::call(ref, method, with).value; };
            QString step = QStringLiteral("load"), line;
            QElapsedTimer clock;
            clock.start();
            bool ok = false;
            try {
                line = wrapped(QStringLiteral("info"), {}).toObject().value("version").toString();
                if (!words.isEmpty()) {
                    step = QStringLiteral("popular");
                    const auto popular = wrapped(step, {{"page", 1}}).toObject().value("items").toArray();
                    step = QStringLiteral("search");
                    auto found = wrapped(step, {{"page", 1}, {"query", words}}).toObject().value("items").toArray();
                    line += QStringLiteral(" popular %1 found %2").arg(popular.size()).arg(found.size());
                    if (found.isEmpty())
                        found = popular;
                    if (found.isEmpty())
                        throw Error(QStringLiteral("nothing listed"));
                    const auto url = found[0].toObject().value("url").toString();
                    step = QStringLiteral("details");
                    line += QStringLiteral(" \"%1\"").arg(wrapped(step, {{"url", url}}).toObject().value("title").toString().left(40));
                    step = QStringLiteral("chapters");
                    const auto chapters = wrapped(step, {{"url", url}}).toArray();
                    line += QStringLiteral(" chapters %1").arg(chapters.size());
                    if (chapters.isEmpty())
                        throw Error(QStringLiteral("no chapters"));
                    const auto chapter = chapters.last().toObject().value("url").toString();
                    step = QStringLiteral("pages");
                    const auto pages = wrapped(step, {{"url", chapter}}).toArray();
                    line += QStringLiteral(" pages %1").arg(pages.size());
                    if (pages.isEmpty())
                        throw Error(QStringLiteral("no pages"));
                    step = QStringLiteral("picture");
                    line += QStringLiteral(" picture %1 kB").arg(mana::Script::call(ref, QStringLiteral("fetchImage"), {{"page", pages[0]}}).body.size() / 1024);
                }
                ok = true;
            } catch (const Error &e) {
                line += QStringLiteral(" | %1: %2 %3 %4").arg(step, QString::number(e.status()), e.message().left(160), e.verifyUrl().isEmpty() ? QString() : QStringLiteral("(check)"));
            }
            mana::Script::unload(ref.key);
            QMutexLocker lock(&mutex);
            ++(ok ? good : bad);
            qInfo().noquote() << (ok ? "OK  " : "FAIL") << name << line << clock.elapsed() << "ms";
        });
        qInfo() << good << "good," << bad << "bad";
        if (words.isEmpty())
            QCOMPARE(bad, 0);
    }
};

QTEST_GUILESS_MAIN(ManaTests)
#include "tst_mana.moc"
