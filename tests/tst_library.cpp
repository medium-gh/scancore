// The library's own logic on a scratch database: moving series between
// sources.

#include "app/LibraryUpload.h"
#include "app/Playlists.h"
#include "core/Backups.h"
#include "core/Database.h"
#include "core/Epub.h"
#include "core/Http.h"
#include "core/ImageCache.h"
#include "core/KeptAnswers.h"
#include "core/ListOrder.h"
#include "core/Migration.h"
#include "core/Proto.h"
#include "core/Profiles.h"
#include "core/Rescue.h"
#include "sources/local/Local.h"
#include "sources/local/ComicExport.h"
#include "sources/local/LocalSources.h"
#include "sources/local/LocalVideos.h"
#include "sources/local/MihonLayout.h"
#include "sources/local/Moved.h"
#include "core/Task.h"
#include "core/ThemeLook.h"
#include "core/UpdateRules.h"

#include <QBuffer>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QRandomGenerator>
#include <QSemaphore>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QThread>
#include <QtCore/private/qzipwriter_p.h>
#include <QtTest>

using namespace sc;

class LibraryTests : public QObject {
    Q_OBJECT

    QTemporaryDir m_dir;

    static void addUnits(const QString &seriesId, const QStringList &numbers) {
        int index = 0;
        for (const auto &n : numbers)
            Database::exec(QStringLiteral("INSERT INTO units(series_id, unit_key, idx, number, title, url) VALUES(?, ?, ?, ?, ?, ?)"),
                           {seriesId, seriesId + QLatin1Char('/') + n, index++, n, QStringLiteral("Chapter ") + n,
                            seriesId + QLatin1Char('/') + n});
    }
    static void read(const QString &seriesId, const QString &number, double percent, qint64 at) {
        Database::exec(QStringLiteral("INSERT INTO progress(series_id, unit_key, unit_number, percent, completed, updated_at) "
                                      "VALUES(?, ?, ?, ?, ?, ?)"),
                       {seriesId, seriesId + QLatin1Char('/') + number, number, percent, percent >= 1 ? 1 : 0, at});
    }
    static QVariantMap progress(const QString &seriesId, const QString &number) {
        return Database::one(QStringLiteral("SELECT percent, completed, updated_at FROM progress WHERE series_id = ? AND unit_number = ?"),
                             {seriesId, number});
    }

private slots:
    // A source changed its chapters' links: what was read stays read.
    void keepsMarksWhenLinksChange() {
        const auto id = QStringLiteral("comic:s:links");
        const auto unit = [](const QString &key, const QString &number, const QString &group = {}) {
            return QVariantMap{{"key", key}, {"number", number}, {"title", QStringLiteral("Chapter ") + number}, {"url", key}, {"scanlator", group}};
        };
        const auto key = [&](const QString &number) {
            return Database::scalar(QStringLiteral("SELECT unit_key FROM progress WHERE series_id = ? AND unit_number = ?"), {id, number}).toString();
        };
        addUnits(id, {QStringLiteral("1"), QStringLiteral("2"), QStringLiteral("3"), QStringLiteral("4")});
        read(id, QStringLiteral("1"), 1, 100);
        read(id, QStringLiteral("2"), 1, 200);
        read(id, QStringLiteral("3"), 0.4, 300);
        // The same list, and one with a chapter more: nothing moves.
        QVariantList same;
        for (int n = 1; n <= 5; n++)
            same.append(unit(id + QLatin1Char('/') + QString::number(n), QString::number(n)));
        migration::followLinks(id, same);
        QCOMPARE(key(QStringLiteral("1")), id + QStringLiteral("/1"));
        // New links for all but the first; the second is there from two groups.
        migration::followLinks(id, {unit(id + QStringLiteral("/1"), QStringLiteral("1")), unit(QStringLiteral("n2b"), QStringLiteral("2"), QStringLiteral("B")),
                                    unit(QStringLiteral("n2"), QStringLiteral("2")), unit(QStringLiteral("n3"), QStringLiteral("3")),
                                    unit(QStringLiteral("n4"), QStringLiteral("4")), unit(QStringLiteral("n5"), QStringLiteral("5"))});
        QCOMPARE(key(QStringLiteral("1")), id + QStringLiteral("/1"));
        QCOMPARE(key(QStringLiteral("2")), QStringLiteral("n2"));
        QCOMPARE(key(QStringLiteral("3")), QStringLiteral("n3"));
        const auto third = progress(id, QStringLiteral("3"));
        QCOMPARE(third.value("percent").toDouble(), 0.4);
        QCOMPARE(third.value("updated_at").toLongLong(), 300);
        QCOMPARE(Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE series_id = ?"), {id}).toInt(), 3);
    }

    // A page made a piece at a time can start listening after the answer.
    void lateListener() {
        QScopedPointer<Task> task(Task::run([] { return QVariant(7); }));
        QTRY_VERIFY(task->ok());
        QSignalSpy first(task.data(), &Task::finished), second(task.data(), &Task::finished);
        QTRY_COMPARE(first.size(), 1);
        QCOMPARE(second.size(), 1);
        QCOMPARE(first.first().first().toInt(), 7);
        // Told once: what listens later was not waiting for it.
        QSignalSpy third(task.data(), &Task::finished);
        QTest::qWait(20);
        QCOMPARE(third.size(), 0);
        QCOMPARE(first.size(), 1);

        QScopedPointer<Task> wrong(Task::run([]() -> QVariant { throw Error(QStringLiteral("no")); }));
        QTRY_VERIFY(wrong->done());
        QSignalSpy ended(wrong.data(), &Task::finished), failed(wrong.data(), &Task::failed);
        QTRY_COMPARE(failed.size(), 1);
        QCOMPARE(ended.size(), 0);

        // The same from QML, whose Connections is not a plain connection.
        QScopedPointer<Task> page(Task::run([] { return QVariant(9); }));
        QTRY_VERIFY(page->ok());
        QQmlEngine engine;
        QQmlEngine::setObjectOwnership(page.data(), QQmlEngine::CppOwnership);
        engine.rootContext()->setContextProperty(QStringLiteral("late"), page.data());
        QQmlComponent component(&engine);
        component.setData("import QtQml\nQtObject { id: root; property int heard: 0; property var c: Connections { target: late; function onFinished(r) { root.heard += r } } }", {});
        QScopedPointer<QObject> made(component.create());
        QVERIFY2(made, qPrintable(component.errorString()));
        QTRY_COMPARE(made->property("heard").toInt(), 9);
        QTest::qWait(20);
        QCOMPARE(made->property("heard").toInt(), 9);
    }

    // What a page need not wait for comes after its answer and takes its
    // place, unless nobody wants it any more.
    void restOfATask() {
        QSemaphore go;
        QScopedPointer<Task> task(Task::run([] { return QVariant(1); }, [&go](const QVariant &first) {
            go.acquire();
            Task::amend(first.toInt() + 1);
        }));
        QSignalSpy finished(task.data(), &Task::finished), changed(task.data(), &Task::changed);
        QTRY_COMPARE(finished.size(), 1);
        QCOMPARE(task->result().toInt(), 1);
        const auto before = changed.size();
        go.release();
        QTRY_COMPARE(task->result().toInt(), 2);
        QCOMPARE(changed.size(), before + 1);
        QCOMPARE(finished.size(), 1);

        std::atomic_bool ended = false;
        QScopedPointer<Task> dropped(Task::run([] { return QVariant(1); }, [&](const QVariant &) {
            go.acquire();
            Task::amend(5);
            ended = CancelScope::cancelled();
        }));
        QTRY_VERIFY(dropped->ok());
        dropped->cancel();
        QVERIFY(dropped->ok());
        go.release();
        QTRY_VERIFY(ended);
        QTest::qWait(20);
        QCOMPARE(dropped->result().toInt(), 1);

        // Not after an answer that failed.
        std::atomic_bool asked = false;
        QScopedPointer<Task> wrong(Task::run([]() -> QVariant { throw Error(QStringLiteral("no")); }, [&](const QVariant &) { asked = true; }));
        QTRY_VERIFY(wrong->done());
        QVERIFY(Task::waitAll(2000));
        QVERIFY(!asked);
    }

    void initTestCase() {
        QVERIFY(m_dir.isValid());
        Database::open(m_dir.filePath(QStringLiteral("library.db")));
    }

    // The library's connections go from thread to thread. Opening one can take
    // the system ten seconds (its virus scanner looks through the file first):
    // that holds nobody up.
    void connectionsAreShared() {
        const auto previous = Database::path();
        const auto links = [] {
            int count = 0;
            for (const auto &name : QSqlDatabase::connectionNames())
                count += name.startsWith(QStringLiteral("sc-"));
            return count;
        };
        std::atomic_bool stuck = true;
        std::atomic_int opened = 0;
        Database::beforeOpening([&] {
            ++opened;
            while (stuck)
                QThread::msleep(2);
        });
        const auto tidy = qScopeGuard([&] {
            stuck = false;
            QVERIFY(Database::path() == previous || (Database::open(previous), true));
            Database::beforeOpening({});
        });
        Database::open(m_dir.filePath(QStringLiteral("shared.db")));

        // Many threads at once with one connection between them.
        std::atomic_int wrong = 0;
        const auto crowd = [&](int threads, const std::function<void(int)> &work) {
            QList<QThread *> all;
            for (int i = 0; i < threads; ++i)
                all.append(QThread::create([&, i] {
                    try {
                        work(i);
                    } catch (const std::exception &) {
                        ++wrong;
                    }
                }));
            for (auto *t : std::as_const(all))
                t->start();
            for (auto *t : std::as_const(all)) {
                if (!t->wait(20000))
                    ++wrong;
                delete t;
            }
        };
        const auto writeAndRead = [&](int i) {
            for (int k = 0; k < 10; ++k) {
                const auto key = QStringLiteral("crowd.%1.%2").arg(i).arg(k);
                Database::setPref(key, k);
                Database::cachePut(key, QByteArray(20000, char('a' + k)), 60);
                if (Database::pref(key).toInt() != k || Database::cacheGet(key)->size() != 20000)
                    ++wrong;
            }
        };
        QElapsedTimer timer;
        timer.start();
        crowd(16, writeAndRead);
        QCOMPARE(wrong.load(), 0);
        QVERIFY2(timer.elapsed() < 1900, qPrintable(QString::number(timer.elapsed())));
        QCOMPARE(links(), 1);
        QCOMPARE(opened.load(), 1);

        // A transaction that waits for another thread's reading: that thread
        // opens its own in the end.
        Database::transaction([&] {
            Database::setPref(QStringLiteral("crowd.within"), 1);
            QCOMPARE(Database::pref(QStringLiteral("crowd.within")).toInt(), 1);
            crowd(1, [&](int) {
                if (Database::pref(QStringLiteral("crowd.within")).isValid())
                    ++wrong;
            });
        });
        QCOMPARE(wrong.load(), 0);
        QCOMPARE(links(), 2);
        QCOMPARE(Database::pref(QStringLiteral("crowd.within")).toInt(), 1);

        // Any number of threads: a few connections.
        stuck = false;
        crowd(40, writeAndRead);
        QCOMPARE(wrong.load(), 0);
        QVERIFY2(links() <= 7, qPrintable(QString::number(links())));

        // Long readings leave one for the interface.
        const auto slow = QStringLiteral("WITH RECURSIVE c(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM c WHERE n < 2000000) SELECT COUNT(*) FROM c");
        QList<QThread *> readers;
        for (int i = 0; i < 9; ++i) {
            readers.append(QThread::create([&] { Database::scalar(slow); }));
            readers.last()->start();
        }
        QThread::msleep(60);
        timer.restart();
        QCOMPARE(Database::pref(QStringLiteral("crowd.0.3")).toInt(), 3);
        const auto waited = timer.elapsed();
        const bool busy = !readers.last()->isFinished();
        for (auto *t : std::as_const(readers)) {
            QVERIFY(t->wait(20000));
            delete t;
        }
        QVERIFY(busy);
        QVERIFY2(waited < 100, qPrintable(QString::number(waited)));

        // An attached file stays with the thread that attached it.
        {
            const Database::Session session;
            Database::exec(QStringLiteral("ATTACH DATABASE ? AS other"), {previous});
            QVERIFY(Database::scalar(QStringLiteral("SELECT COUNT(*) FROM other.sqlite_master")).toInt() > 5);
            Database::exec(QStringLiteral("DETACH DATABASE other"));
        }
        Database::trim();
        crowd(4, writeAndRead);
        QCOMPARE(wrong.load(), 0);

        // Another library: none of the old connections answers for it.
        Database::open(previous);
        QVERIFY(!Database::pref(QStringLiteral("crowd.within")).isValid());
        QTRY_VERIFY(links() <= 2);
    }

    // A page shows last time's answer while it asks again, and two asking for
    // the same thing ask once.
    void keptAnswersComeFirst() {
        std::atomic_int asked = 0;
        const auto work = [&asked]() -> QVariant {
            const auto key = QStringLiteral("test:kept");
            if (const auto hit = keptAnswer(key))
                return QString::fromUtf8(*hit);
            const OneAtATime turn(key);
            if (const auto hit = Database::cacheGet(key))
                return QString::fromUtf8(*hit);
            ++asked;
            QThread::msleep(60);
            Database::cachePut(key, "new", 60);
            return QStringLiteral("new");
        };
        const auto first = [&work] { return Task::run([work] { return keptFirst(work); }); };
        // Nothing kept: nothing to show before the answer.
        {
            QScopedPointer<Task> one(first()), two(first());
            QTRY_VERIFY(one->done() && two->done());
            QCOMPARE(one->result().toString(), QStringLiteral("new"));
            QCOMPARE(two->result().toString(), QStringLiteral("new"));
            QVERIFY(!one->partial().isValid());
            QCOMPARE(asked.load(), 1);
        }
        // Fresh: not asked for.
        {
            QScopedPointer<Task> task(first());
            QTRY_VERIFY(task->done());
            QVERIFY(!task->partial().isValid());
            QCOMPARE(asked.load(), 1);
        }
        Database::cachePut(QStringLiteral("test:kept"), "old", -60);
        QScopedPointer<Task> task(first());
        QTRY_COMPARE(task->partial().toString(), QStringLiteral("old"));
        QTRY_VERIFY(task->done());
        QCOMPARE(task->result().toString(), QStringLiteral("new"));
        QCOMPARE(asked.load(), 2);
        QVERIFY(!AsKept::now());
    }

    void profileIsolation() {
        QTemporaryDir scratch;
        QVERIFY(scratch.isValid());
        profiles::load(scratch.path());
        const auto child = profiles::add("Test", {});
        QVERIFY(!child.isEmpty());
        profiles::setMaturity(child, profiles::Kids);
        QCOMPARE(profiles::maturity(child), int(profiles::Kids));
        QVERIFY(profiles::databasePath(child) != profiles::databasePath());
        QVERIFY(profiles::cookiesPath(child) != profiles::cookiesPath());
        // Cookies kept beside a profile's library move to the folder that
        // no backup takes, and go when the profile does.
        const auto beside = scratch.filePath("profiles/" + child + "/cookies.txt");
        QVERIFY(QDir().mkpath(QFileInfo(beside).path()));
        QFile was(beside);
        QVERIFY(was.open(QIODevice::WriteOnly) && was.write("kept") == 4);
        was.close();
        profiles::load(scratch.path());
        QVERIFY(!QFile::exists(beside));
        QCOMPARE(profiles::cookiesPath(child), scratch.filePath("cookies/" + child + ".txt"));
        QCOMPARE(QFileInfo(profiles::cookiesPath(child)).size(), 4);
        const auto pin = QString::number(QRandomGenerator::global()->bounded(1000, 10000));
        QVERIFY(profiles::setPin(child, pin));
        QVERIFY(profiles::locked(child));
        QVERIFY(!profiles::checkPin(child, QString()));
        QVERIFY(profiles::checkPin(child, pin));
        QVERIFY(profiles::remove(child));
        QVERIFY(!QFile::exists(scratch.filePath("cookies/" + child + ".txt")));
    }

    void restrictedSync() {
        const QVariantMap unknown{{"title", "Book"}};
        const QVariantMap mature{{"extra", QVariantMap{{"isAdult", true}}}};
        const QVariantMap thriller{{"genres", "Drama, Thriller"}, {"isAdult", false}};
        for (int level : {profiles::NoAdult, profiles::Kids}) {
            QVERIFY(!profiles::allowsSeries(unknown, level, true));
            QVERIFY(!profiles::allowsSeries(mature, level));
            QVERIFY(!profiles::allowsSeries({{"genres", "Drama, Adult"}, {"isAdult", false}}, level, true));
            QVERIFY(!profiles::allowsSeries({{"extra", R"({"isAdult":true})"}}, level));
            QVERIFY(!profiles::allowsSeries({{"nsfw", true}}, level, true));
            QVERIFY(profiles::allowsSeries({{"isAdult", false}}, level, true));
        }
        QVERIFY(!profiles::allowsSeries(thriller, profiles::Kids, true));
        QVERIFY(profiles::allowsSeries(thriller, profiles::NoAdult, true));
        QVERIFY(profiles::allowsSeries(unknown, profiles::All, true));
    }

    void videoNames_data() {
        QTest::addColumn<QString>("file");
        QTest::addColumn<QString>("title");
        QTest::addColumn<int>("season");
        QTest::addColumn<double>("number");
        QTest::addColumn<QString>("episode");
        QTest::addColumn<int>("year");
        const auto row = [](const char *file, const char *title, int season, double number, const char *episode = "", int year = 0) {
            QTest::newRow(file) << QString::fromUtf8(file) << QString::fromUtf8(title) << season << number << QString::fromUtf8(episode) << year;
        };
        row("[Group] Lamp Harbour - 05v2 [1080p][A1B2C3D4].mkv", "Lamp Harbour", -1, 5);
        row("Lamp.Harbour.S01E02.The.Quiet.Tide.1080p.WEB-DL.x264-GRP.mkv", "Lamp Harbour", 1, 2, "The Quiet Tide");
        row("Lamp Harbour S2 - 11.mkv", "Lamp Harbour", 2, 11);
        row("Lamp Harbour 2x07 Low Water.mp4", "Lamp Harbour", 2, 7, "Low Water");
        row("Lamp Harbour Episode 3.mp4", "Lamp Harbour", -1, 3);
        row("Lamp Harbour - 12.5.mkv", "Lamp Harbour", -1, 12.5);
        row("03 - The Pier.mkv", "", -1, 3, "The Pier");
        row("The Long Walk (2019) 1080p BluRay.mkv", "The Long Walk", -1, -1, "", 2019);
        row("The.Long.Walk.2019.2160p.x265.mkv", "The Long Walk", -1, -1, "", 2019);
        row("Holiday.mp4", "Holiday", -1, -1);
    }
    void videoNames() {
        QFETCH(QString, file);
        const auto name = local::readVideoName(file);
        QTEST(name.title, "title");
        QTEST(name.season, "season");
        QTEST(name.number, "number");
        QTEST(name.episode, "episode");
        QTEST(name.year, "year");
    }
    // Two episodes in one file, and what a name says of where it is from.
    void videoNamesFurther() {
        const auto two = local::readVideoName("Lamp.Harbour.S01E02-E03.1080p.WEB-DL.mkv");
        QCOMPARE(two.number, 2.0);
        QCOMPARE(two.last, 3.0);
        QVERIFY(two.marked);
        const auto pair = local::readVideoName("[Group] Lamp Harbour - 05-06 [1080p].mkv");
        QCOMPARE(pair.number, 5.0);
        QCOMPARE(pair.last, 6.0);
        const auto one = local::readVideoName("Lamp Harbour - 07.mkv");
        QVERIFY(one.last < 0);
        QVERIFY(!one.marked);
        QVERIFY(!local::readVideoName("Holiday in Rome.mp4").marked);
        // (A title with a number of its own after it is no pair.)
        QVERIFY(local::readVideoName("Lamp Harbour - 08 - 100 Boats.mkv").last < 0);
    }

    // A folder of videos becomes shows with their seasons, and films.
    void playlists() {
        try {
        auto *lists = Playlists::instance();
        const auto song = [](const QString &id, const QString &title) {
            return QVariantMap{{"id", id}, {"title", title}, {"artists", QStringList{"Ann", "Bo"}}, {"source", ":ytm"}, {"duration", 61.0}, {"raw", QVariantMap{{"videoId", id}}}};
        };
        const auto titles = [&](const QString &id) {
            QStringList out;
            for (const auto &s : lists->get(id).value("songs").toList())
                out.append(s.toMap().value("title").toString());
            return out.join(QLatin1Char(' '));
        };
        const QVariantMap file{{"id", "local:/music/d.mp3"}, {"title", "D"}, {"local", true}, {"audio", "file:///music/d.mp3"}, {"file", "/music/d.mp3"}};
        QVERIFY(lists->make("  ").isEmpty());
        const auto id = lists->make("  Night  drive ", {song("a", "A"), song("b", "B"), song("a", "A")});
        QCOMPARE(lists->get(id).value("title").toString(), QStringLiteral("Night drive"));
        QCOMPARE(titles(id), QStringLiteral("A B"));
        // SoundCloud's stay out, and no song twice.
        QCOMPARE(lists->add(id, {QVariantMap{{"id", "x"}, {"source", ":soundcloud"}}, song("b", "B"), song("c", "C"), file}), 2);
        QCOMPARE(titles(id), QStringLiteral("A B C D"));
        lists->move(id, 0, 2);
        QCOMPARE(titles(id), QStringLiteral("B C A D"));
        lists->move(id, 0, 9);
        QCOMPARE(titles(id), QStringLiteral("B C A D"));
        lists->remove(id, "c");
        QCOMPARE(titles(id), QStringLiteral("B A D"));
        QVERIFY(lists->has(id, "a") && !lists->has(id, "c"));
        QCOMPARE(lists->all().first().toMap().value("count").toInt(), 3);

        // What other devices get: no place of a file, and it is known again.
        auto sent = Playlists::forSync();
        const auto text = QString::fromUtf8(QJsonDocument(sent).toJson());
        QVERIFY(!text.contains(QLatin1String("/music/")));
        auto p = sent.value(id).toArray();
        QCOMPARE(Playlists::merge(sent), 0);
        p[0] = QStringLiteral("Renamed there");
        p[3] = p.at(3).toInteger() + 5;
        QCOMPARE(Playlists::merge({{id, p}}), 1);
        QCOMPARE(lists->get(id).value("title").toString(), QStringLiteral("Renamed there"));
        QCOMPARE(lists->get(id).value("songs").toList().last().toMap().value("file").toString(), QStringLiteral("/music/d.mp3"));
        // Deleted there, then taken back here.
        p[1] = QJsonArray();
        p[3] = p.at(3).toInteger() + 5;
        p[4] = 1;
        QCOMPARE(Playlists::merge({{id, p}}), 1);
        QVERIFY(lists->get(id).isEmpty());
        lists->putBack(id);
        QCOMPARE(titles(id), QStringLiteral("B A D"));
        QVERIFY(Playlists::forSync().value(id).toArray().at(3).toInteger() > p.at(3).toInteger());
        QCOMPARE(Playlists::merge({{"never-here", QJsonArray{"Gone", QJsonArray(), 1, 2, 1}}}), 0);

        // A file and back: the same songs from the same places.
        const auto csv = QString::fromUtf8(Playlists::toCsv({song("a", "Say \"hi\", you"), file}));
        const auto back = Playlists::fromCsv(csv);
        QCOMPARE(back.size(), 2);
        QCOMPARE(back.first().toMap().value("title").toString(), QStringLiteral("Say \"hi\", you"));
        QCOMPARE(back.first().toMap().value("raw").toMap().value("videoId").toString(), QStringLiteral("a"));
        QCOMPARE(back.last().toMap().value("source").toString(), QStringLiteral(":find"));
        // Another app's, with its own names for things.
        const auto theirs = Playlists::fromCsv("\"Track URI\",\"Track Name\",\"Album Name\",\"Artist Name(s)\",\"Track Duration (ms)\"\n"
                                               "\"x:1\",\"One, two\",\"LP\",\"Ann;Bo\",\"125000\"\n\"x:2\",\"\",\"LP\",\"Ann\",\"1\"\n");
        QCOMPARE(theirs.size(), 1);
        QCOMPARE(theirs.first().toMap().value("artists").toStringList(), (QStringList{"Ann", "Bo"}));
        QCOMPARE(theirs.first().toMap().value("duration").toDouble(), 125.0);
        QVERIFY_THROWS_EXCEPTION(Error, Playlists::fromCsv("a,b\n1,2\n"));
        // The pages of other services.
        const auto page = Playlists::fromSpotify(QString::fromUtf8("<html><script id=\"__NEXT_DATA__\" type=\"application/json\">{\"props\":{\"pageProps\":{\"state\":{\"data\":{\"entity\":{"
            "\"title\":\"Mine\",\"coverArt\":{\"sources\":[{\"url\":\"https://i/s\",\"width\":64},{\"url\":\"https://i/l\",\"width\":640}]},\"trackList\":[{\"title\":\"One\",\"subtitle\":\"Ann,\u00a0Bo\",\"duration\":198840},"
            "{\"title\":\"\"}]}}}}}}</script></html>"));
        QCOMPARE(page.value("title").toString(), QStringLiteral("Mine"));
        QCOMPARE(page.value("cover").toString(), QStringLiteral("https://i/l"));
        QCOMPARE(page.value("songs").toList().size(), 1);
        QCOMPARE(page.value("songs").toList().first().toMap().value("artists").toStringList(), (QStringList{"Ann", "Bo"}));
        QCOMPARE(page.value("songs").toList().first().toMap().value("duration").toDouble(), 198.84);
        const auto album = Playlists::fromAppleMusic("<script type=\"application/json\" id=\"serialized-server-data\">{\"data\":[{\"data\":{\"sections\":["
            "{\"itemKind\":\"containerDetailHeaderLockup\",\"items\":[{\"title\":\"LP\",\"subtitleLinks\":[{\"title\":\"Ann & Bo\"}]}]},"
            "{\"itemKind\":\"trackLockup\",\"items\":[{\"title\":\"One\",\"duration\":125000},{\"title\":\"Two\",\"artistName\":\"Cy\",\"tertiaryLinks\":[{\"title\":\"Hits\"}]}]}]}}]}</script>");
        QCOMPARE(album.value("title").toString(), QStringLiteral("LP"));
        QCOMPARE(album.value("songs").toList().first().toMap().value("artists").toStringList(), (QStringList{"Ann", "Bo"}));
        QCOMPARE(album.value("songs").toList().last().toMap().value("album").toString(), QStringLiteral("Hits"));
        QVERIFY(Playlists::fromAppleMusic("<html></html>").value("songs").toList().isEmpty());
        const auto third = Playlists::fromDeezer(QJsonDocument::fromJson("{\"title\":\"Mix\",\"tracks\":{\"data\":[{\"title\":\"One\",\"duration\":429,\"artist\":{\"name\":\"Ann\"},"
            "\"album\":{\"title\":\"LP\",\"cover_big\":\"https://d/c\"}}]}}").object());
        QCOMPARE(third.value("songs").toList().first().toMap().value("cover").toString(), QStringLiteral("https://d/c"));
        const auto m3u = Playlists::fromM3u("#EXTM3U\r\n#EXTINF:200,Ann - A song\r\nD:\\music\\a song.mp3\r\nmusic/Bo - Other.mp3\r\n", "/nowhere");
        QCOMPARE(m3u.size(), 2);
        QCOMPARE(m3u.first().toMap().value("title").toString(), QStringLiteral("A song"));
        QCOMPARE(m3u.last().toMap().value("artists").toStringList(), QStringList{"Bo"});
        // Known by name only until found: then everywhere it is.
        const auto wanted = lists->make("Imported", m3u);
        QCOMPARE(lists->foundAgain(m3u.first().toMap().value("id").toString(), song("z", "A song")), 1);
        QCOMPARE(lists->get(wanted).value("songs").toList().first().toMap().value("id").toString(), QStringLiteral("z"));
        lists->drop(wanted);
        lists->drop(id);
        QVERIFY(lists->all().isEmpty());
        } catch (const Error &e) {
            QFAIL(qPrintable(e.message()));
        }
    }
    void videoShelf() {
        QCOMPARE(local::seasonOfFolder("Season 2"), 2);
        QCOMPARE(local::seasonOfFolder("S03"), 3);
        QCOMPARE(local::seasonOfFolder("Specials"), 0);
        QCOMPARE(local::seasonOfFolder("Lamp Harbour"), -1);
        QTemporaryDir scratch;
        QVERIFY(scratch.isValid());
        const auto put = [&](const QString &path) {
            const auto full = scratch.filePath(path);
            QDir().mkpath(QFileInfo(full).absolutePath());
            QFile f(full);
            return f.open(QIODevice::WriteOnly) && f.write("x") == 1;
        };
        for (const auto &path : {"Lamp Harbour/Season 1/Lamp Harbour S01E01.mkv", "Lamp Harbour/Season 1/Lamp Harbour S01E02.mkv",
                                 "Lamp Harbour/Season 1/Lamp Harbour S01E02.en.srt", "Lamp Harbour/Season 2/01.mkv", "Lamp Harbour/Specials/Extra.mkv",
                                 "Lamp Harbour/poster.jpg", "Two Tides - 01.mkv", "Two Tides - 02.mkv", "The Long Walk (2019).mkv", "Ocean 11.mkv", "notes.txt"})
            QVERIFY(put(QString::fromUtf8(path)));
        Database::setPref("setting.videoFolders", QVariantList{scratch.path()});
        const auto undo = qScopeGuard([] {
            Database::setPref("setting.videoFolders", QVariantList());
            local::forgetVideos();
        });
        local::forgetVideos();
        const auto source = local::videoSource();
        const auto items = source->browse("popular", 1).items;
        QHash<QString, QString> shows; // title -> link
        for (const auto &item : items)
            shows.insert(item.title, item.url);
        QCOMPARE(shows.size(), 4);
        for (const auto &title : {"Lamp Harbour", "Two Tides", "The Long Walk", "Ocean 11"})
            QVERIFY2(shows.contains(title), title);
        const auto episodes = source->episodes(shows["Lamp Harbour"]);
        QCOMPARE(episodes.size(), 4);
        QCOMPARE(source->episodes(shows["Two Tides"]).size(), 2);
        QCOMPARE(source->episodes(shows["Ocean 11"]).size(), 1);
        QCOMPARE(source->browse("search", 1, "tides").items.size(), 1);

        // What of them may be looked up by name: shows and releases, not
        // what somebody filmed.
        QVERIFY(put("Birthday at the lake.mp4"));
        local::forgetVideos();
        const auto own = local::ownShows(true);
        QCOMPARE(own.size(), 5);
        const auto called = [&](const QString &title) {
            return *std::find_if(own.begin(), own.end(), [&](const auto &show) { return show.title == title; });
        };
        const auto lamp = called("Lamp Harbour");
        QVERIFY(lamp.named && !lamp.film);
        QVERIFY(!called("Birthday at the lake").named);
        QHash<int, QList<double>> seasons;
        for (const auto &part : lamp.parts)
            seasons.insert(part.season, part.numbers);
        QCOMPARE(seasons.value(1), (QList<double>{1, 2}));
        QCOMPARE(seasons.value(2), (QList<double>{1}));
        // (As its page counts them.)
        int first = 0;
        for (const auto &value : local::unitsOf(lamp))
            first += value.toMap().value("season").toInt() == 1;
        QCOMPARE(first, 2);
        QVERIFY(QFile::remove(scratch.filePath("Two Tides - 01.mkv")));
    }

    void comicDownloadFolder() {
        QTemporaryDir scratch;
        QVERIFY(scratch.isValid());
        QStandardPaths::setTestModeEnabled(true);
        QCOMPARE(local::comicFolderName(" ../A:B*?<>|. "), QString(".. A B"));
        QCOMPARE(local::comicFolderName(".."), QString("Comic"));
        QCOMPARE(local::comicFolderName("CON"), QString("_CON"));
        QCOMPARE(local::chapterName("1", ""), QString("Chapter 001"));
        QCOMPARE(local::chapterName("", "Ch. 12.5 - Part 2"), QString("Chapter 012.5"));
        QCOMPARE(local::chapterName("1000", ""), QString("Chapter 1000"));
        const QStringList files{scratch.filePath("a.jpg"), scratch.filePath("b.png")};
        for (const auto &path : files) {
            QFile f(path);
            QVERIFY(f.open(QIODevice::WriteOnly));
            QVERIFY(f.write(path.toUtf8()) > 0);
        }
        const auto save = [&](bool images) {
            return local::exportComic(scratch.path(), "Title?", local::chapterName("12.5", ""), files, images);
        };
        const auto archive = save(false);
        const auto path = archive.value("cbz").toString();
        QCOMPARE(path, scratch.filePath("SCANCORE/Title/Chapter 012.5.cbz"));
        QCOMPARE(local::zipEntries(path), QStringList({"001.jpg", "002.png"}));
        QCOMPARE(local::zipEntry(path, "002.png"), files.last().toUtf8());
        QCOMPARE(local::comicPages(archive).size(), 2);
        const auto other = save(false);
        QVERIFY(other != archive);
        QVERIFY(local::removeComic(other));
        QVERIFY(QFileInfo::exists(path));
        const auto images = save(true);
        QCOMPARE(local::comicPages(images).size(), 2);
        const auto first = scratch.filePath("SCANCORE/Title/Chapter 012.5/001.jpg");
        QVERIFY(QFileInfo::exists(first));
        QVERIFY(QFile::copy(first, first + ".mine"));
        QVERIFY(local::removeComic(images));
        QVERIFY(!QFileInfo::exists(first));
        QVERIFY(QFileInfo::exists(first + ".mine"));
        QVERIFY(local::removeComic(archive));
        QVERIFY(!QFileInfo::exists(path));
    }

    void libraryCooldown() {
        const auto site = QStringLiteral("https://sync.test");
        for (int n = 0; n < 36; ++n) {
            const auto id = QStringLiteral("novel:fixture:%1").arg(n, 2, 10, QLatin1Char('0'));
            Database::exec(QStringLiteral("INSERT INTO series(id,media,source,source_url,title) VALUES(?,'novel','fixture',?,'Example')"),
                           {id, site + "/" + id});
            Database::exec(QStringLiteral("INSERT INTO library(series_id,category,added_at,changed_at) VALUES(?,'reading',7,7)"), {id});
        }
        QList<QByteArray> sent;
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            sent.append(request.body);
            Response r;
            r.status = sent.size() == 3 ? 429 : sent.size() == 2 ? 404 : 200;
            r.headers.emplaceBack("Retry-After", "180");
            return r;
        });
        const auto cleanup = qScopeGuard([] {
            Http::setTestHandler({});
            Database::exec(QStringLiteral("DELETE FROM library WHERE series_id LIKE 'novel:fixture:%'"));
            Database::exec(QStringLiteral("DELETE FROM series WHERE source='fixture'"));
            Database::setPref(LibraryUpload::key, QVariant());
        });
        const auto resume = [&] {
            auto state = Database::pref(LibraryUpload::key).toMap();
            state["until"] = 0;
            Database::setPref(LibraryUpload::key, state);
            return LibraryUpload::run(site, {});
        };
        const auto first = LibraryUpload::run(site, {});
        QCOMPARE(first.saved, 1);
        QVERIFY(first.delay >= 180);
        QCOMPARE(sent.size(), 3);
        QCOMPARE(LibraryUpload::run(site, {}).saved, 0);
        QCOMPARE(sent.size(), 3);
        QCOMPARE(resume().saved, 30);
        QCOMPARE(sent[2], sent[3]);
        QCOMPARE(resume().saved, 4);
        QCOMPARE(sent.size(), 37);
        QCOMPARE(QSet<QByteArray>(sent.begin(), sent.end()).size(), 36);
        QCOMPARE(LibraryUpload::run(site, {}).delay, 0);
        QCOMPARE(sent.size(), 37);
    }

    void libraryBackoffAndPrivacy() {
        const auto site = QStringLiteral("https://sync.test");
        Database::exec(QStringLiteral("INSERT INTO series(id,media,source,source_url,title) VALUES"
                                      "('comic:local:book','comic','local','file:///private','Private'),"
                                      "('comic:test:book','comic','fixture','https://sync.test/book','Book')"));
        Database::exec(QStringLiteral("INSERT INTO library(series_id,added_at,changed_at) VALUES"
                                      "('comic:local:book',8,8),('comic:test:book',8,8)"));
        const auto cleanup = qScopeGuard([] {
            Http::setTestHandler({});
            Database::exec(QStringLiteral("DELETE FROM library WHERE series_id IN ('comic:local:book','comic:test:book')"));
            Database::exec(QStringLiteral("DELETE FROM series WHERE id IN ('comic:local:book','comic:test:book')"));
            Database::setPref(LibraryUpload::key, QVariant());
        });
        int calls = 0;
        int status = 503;
        QByteArray body;
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            ++calls;
            body = request.body;
            Response r;
            r.status = status;
            r.body = R"({"imported":1})";
            return r;
        });
        auto resume = [&] {
            auto state = Database::pref(LibraryUpload::key).toMap();
            state["until"] = 0;
            Database::setPref(LibraryUpload::key, state);
            return LibraryUpload::run(site, {});
        };
        for (int n = 0; n < 4; ++n) {
            const auto result = resume();
            QCOMPARE(calls, n + 1);
            QVERIFY(n == 3 ? result.delay == 0 : result.delay >= (65 << n));
            QCOMPARE(QJsonDocument::fromJson(body).object().value("urls").toArray(), QJsonArray{site + "/book"});
            QCOMPARE(LibraryUpload::run(site, {}).saved, 0);
            QCOMPARE(calls, n + 1);
        }
        status = 401;
        QVERIFY_THROWS_EXCEPTION(Error, resume());
        status = 200;
        QCOMPARE(resume().saved, 1);
        QCOMPARE(resume().saved, 0);
        QCOMPARE(calls, 6);
    }

    void novelFolders() {
        QTemporaryDir dir;
        QVERIFY(dir.isValid());
        QVERIFY(QDir(dir.path()).mkpath(QStringLiteral("Shelf/Deep")));
        EpubBook book;
        book.author = QStringLiteral("Test Author");
        book.cover = "cover bytes";
        book.chapters.append({QStringLiteral("One"), {QVariantMap{{"kind", "paragraph"}, {"text", "First."}}}});
        for (const auto &name : QStringList{"A #1.EpUb", "B.epub", "Shelf/C.EPUB", "Shelf/Deep/D.epub", "other.txt"}) {
            book.title = QStringLiteral("Title ") + name.front();
            QFile file(dir.filePath(name));
            QVERIFY(file.open(QIODevice::WriteOnly));
            QVERIFY(file.write(writeEpub(book)) > 0);
        }
        const auto key = QStringLiteral("setting.localFolders");
        const auto tree = QStringLiteral("content://provider/tree/primary%3ABooks");
        Database::setPref(key, QVariantList{tree});
        QCOMPARE(local::folders(), QStringList{tree});
        const auto source = local::createNovelSource({});
        QVERIFY(source->owns(QUrl(tree + QStringLiteral("/document/42"))));
        Database::setPref(key, QVariantList{dir.path()});
        const auto books = source->search({});
        QCOMPARE(books.size(), 3);
        QCOMPARE(books.first().title, QStringLiteral("Title A"));
        for (const auto &item : books) {
            QCOMPARE(item.author, book.author);
            QCOMPARE(item.chapterCount, 1);
            QFile cover(QUrl(item.cover).toLocalFile());
            QVERIFY(cover.open(QIODevice::ReadOnly));
            QCOMPARE(cover.readAll(), book.cover);
            QList<novels::ChapterRef> chapters;
            QCOMPARE(source->book(item.url, chapters).title, item.title);
            QCOMPARE(chapters.size(), 1);
            QString title;
            QVERIFY(!source->chapter(chapters.first().url, title).isEmpty());
        }
        Database::setPref(key, QVariantList{});
        QVERIFY(source->search({}).isEmpty());
    }

    // Library lists in the user's order (issue #9): built-in and own lists
    // together, new ones after their neighbour, hidden ones skipped when
    // moving in the library.
    void listOrder() {
        const QStringList builtin{"reading", "planned", "paused", "completed", "dropped"};
        QCOMPARE(lists::ordered(builtin + QStringList{"c-a"}, {}), builtin + QStringList{"c-a"});
        // Stored by an older version: no order at all, or before c-b existed.
        const QStringList stored{"c-a", "completed", "reading", "gone"};
        QCOMPARE(lists::ordered(builtin + QStringList{"c-a", "c-b"}, stored),
                 (QStringList{"c-a", "c-b", "completed", "dropped", "reading", "planned", "paused"}));
        const QStringList order{"reading", "planned", "paused", "completed", "dropped", "c-a"};
        QCOMPARE(lists::moved(order, {}, "c-a", -1, false), (QStringList{"reading", "planned", "paused", "completed", "c-a", "dropped"}));
        QCOMPARE(lists::moved(order, {"dropped", "completed"}, "c-a", -1, true),
                 (QStringList{"reading", "planned", "c-a", "paused", "completed", "dropped"}));
        QCOMPARE(lists::moved(order, {}, "reading", -1, false), order);
        QCOMPARE(lists::moved(order, {"planned", "paused", "completed", "dropped"}, "reading", 1, true),
                 (QStringList{"planned", "paused", "completed", "dropped", "c-a", "reading"}));
    }

    // Mihon's downloads folder: sources, series, chapter folders and CBZ,
    // matched to the chapters of a library entry by hash, name or number.
    void mihonDownloads() {
        QTemporaryDir tree;
        QVERIFY(tree.isValid());
        const auto touch = [&](const QString &relative) {
            const auto path = tree.filePath(relative);
            QVERIFY(QDir().mkpath(QFileInfo(path).path()));
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write("x");
        };
        const QString url1 = QStringLiteral("/chapter/one"), url2 = QStringLiteral("/chapter/two");
        const auto hash1 = local::mihon::hashesFor(url1).first();
        touch(QStringLiteral("downloads/Comix (EN)/Solo Leveling/Group_Chapter 1_%1/001.jpg").arg(hash1));
        touch(QStringLiteral("downloads/Comix (EN)/Solo Leveling/Chapter 2.cbz"));
        touch(QStringLiteral("downloads/Comix (EN)/Solo Leveling/Group_Chapter 3_ffffff.cbz"));
        touch(QStringLiteral("downloads/Comix (EN)/Solo Leveling/Chapter 9_tmp/001.jpg"));
        QVERIFY(local::mihon::isDownloads(tree.filePath(QStringLiteral("downloads"))));
        QVERIFY(local::mihon::isDownloads(tree.filePath(QStringLiteral("downloads/Comix (EN)"))));
        QVERIFY(!local::mihon::isDownloads(tree.filePath(QStringLiteral("downloads/Comix (EN)/Solo Leveling"))));
        const auto sources = local::mihon::sources(tree.filePath(QStringLiteral("downloads")));
        QCOMPARE(sources.size(), 1);
        QCOMPARE(sources[0].name, QStringLiteral("Comix"));
        QCOMPARE(sources[0].lang, QStringLiteral("en"));
        const auto series = local::mihon::series(sources[0]);
        QCOMPARE(series.size(), 1);
        auto chapters = local::mihon::chapters(series[0].path);
        QCOMPARE(chapters.size(), 3); // the unfinished "_tmp" one is left out
        std::sort(chapters.begin(), chapters.end(), [](const auto &a, const auto &b) { return a.path < b.path; });
        const QList<local::mihon::Unit> units{{url1, QStringLiteral("Chapter 1 renamed"), QStringLiteral("Group"), QStringLiteral("1")},
                                              {url2, QStringLiteral("Chapter 2"), {}, QStringLiteral("2")},
                                              {QStringLiteral("/chapter/three"), QStringLiteral("Chapter 3"), QStringLiteral("Group"), QStringLiteral("3")}};
        QList<int> matched;
        for (const auto &c : chapters)
            matched.append(local::mihon::matchChapters({c}, units).first());
        // "Chapter 2.cbz" (no scanlator), "Group_Chapter 1_<hash>" (by hash,
        // though the title changed), "Group_Chapter 3_ffffff" (a hash that is
        // not the address's, by name).
        for (int i = 0; i < chapters.size(); ++i) {
            const auto name = QFileInfo(chapters[i].path).fileName();
            QCOMPARE(matched[i], name.contains(QLatin1String("Chapter 1")) ? 0 : name.contains(QLatin1String("Chapter 2")) ? 1 : 2);
        }
        QCOMPARE(local::mihon::chapterTitle(QStringLiteral("Group_Chapter 1_%1").arg(hash1)), QStringLiteral("Chapter 1"));
        QCOMPARE(local::mihon::chapterTitle(QStringLiteral("Chapter 2.cbz")), QStringLiteral("Chapter 2"));
        QCOMPARE(local::mihon::normalized(QStringLiteral("Re:Zero — Starting Life!")), local::mihon::normalized(QStringLiteral("Re_Zero  Starting Life")));
    }

    // Release radar: the next chapter from a series' rhythm.
    void releaseRhythm() {
        constexpr qint64 day = 86400;
        const qint64 now = 1'800'000'000;
        QCOMPARE(*updates::releaseDate(QStringLiteral("2026-10-21T12:00:00Z")), qint64(1792584000));
        QVERIFY(updates::releaseDate(QStringLiteral("2026-10-21")).has_value());
        QVERIFY(!updates::releaseDate(QStringLiteral("3 days ago")));
        // Weekly, last out two days ago: due in five days.
        QList<qint64> weekly;
        for (int i = 0; i < 8; ++i)
            weekly.append(now - 2 * day - i * 7 * day);
        auto r = updates::rhythm(weekly, now);
        QVERIFY(r.known);
        QCOMPARE(qRound(r.gapDays), 7);
        QCOMPARE(r.next, now + 5 * day);
        QVERIFY(!r.late);
        // One late chapter does not move the median; two chapters on one day
        // are one release.
        weekly[3] -= 3 * day;
        weekly.append(weekly[0] - 3600);
        QCOMPARE(qRound(updates::rhythm(weekly, now).gapDays), 7);
        // Due yesterday: late. Three weeks overdue: stopped keeping time.
        QList<qint64> due;
        for (int i = 0; i < 5; ++i)
            due.append(now - 8 * day - i * 7 * day);
        QVERIFY(updates::rhythm(due, now).late);
        QList<qint64> stopped;
        for (int i = 0; i < 5; ++i)
            stopped.append(now - 21 * day - i * 7 * day);
        QVERIFY(!updates::rhythm(stopped, now).known);
        // Too few releases, or monthly-plus gaps: no guess.
        QVERIFY(!updates::rhythm({now - day, now - 8 * day}, now).known);
        QVERIFY(!updates::rhythm({now - day, now - 61 * day, now - 121 * day}, now).known);
    }

    // Checks by themselves look at a series once a chapter is due, keep
    // looking while it is late, and space out looks at one on a break.
    void releaseDue() {
        constexpr qint64 day = 86400;
        const qint64 now = 1'800'000'000;
        const auto weeklyFrom = [&](qint64 lastAgo) {
            QList<qint64> out;
            for (int i = 0; i < 8; ++i)
                out.append(now - lastAgo - i * 7 * day);
            return out;
        };
        // Out two days ago, looked at an hour ago: not due for five days.
        QVERIFY(!updates::due(weeklyFrom(2 * day), now - 3600, now));
        // Never looked at, or not for four weeks: due whatever the rhythm.
        QVERIFY(updates::due(weeklyFrom(2 * day), 0, now));
        QVERIFY(updates::due(weeklyFrom(2 * day), now - 28 * day, now));
        // The next one is due within a day: looked at, and at every check
        // until it comes (or a day past due).
        QVERIFY(updates::due(weeklyFrom(6 * day + day / 2), now - day, now));
        QVERIFY(updates::due(weeklyFrom(6 * day + day / 2), now - 3600, now));
        QVERIFY(updates::due(weeklyFrom(8 * day), now - 3600, now));
        // Three days late and looked at since it was due: wait for the next.
        QVERIFY(!updates::due(weeklyFrom(10 * day), now - 3600, now));
        // Not looked at since it was due: due.
        QVERIFY(updates::due(weeklyFrom(10 * day), now - 5 * day, now));
        // Chapters dated ahead of their release do not count.
        auto ahead = weeklyFrom(2 * day);
        ahead.prepend(now + 5 * day);
        QVERIFY(!updates::due(ahead, now - 3600, now));
        // No rhythm to go by: too few dated releases, or several a day.
        QVERIFY(updates::due({now - day, now - 8 * day}, now - 3600, now));
        QVERIFY(updates::due({}, now - 3600, now));
        QVERIFY(updates::due({now - day / 2, now - day, now - 2 * day, now - 3 * day}, now - 3600, now));
        // On a break (40 days since a weekly release): every two weeks;
        // longer (60 days): every four.
        QVERIFY(!updates::due(weeklyFrom(40 * day), now - 10 * day, now));
        QVERIFY(updates::due(weeklyFrom(40 * day), now - 14 * day, now));
        QVERIFY(!updates::due(weeklyFrom(60 * day), now - 20 * day, now));
    }

    // Library health: series saved twice share a title or tracker entry.
    void duplicateGroups() {
        const auto groups = updates::groupsSharingKeys({{"c:t:solo"}, {"c:t:other"}, {"c:t:sololeveling", "c:a:1"},
                                                        {"c:a:1"}, {"c:t:solo"}, {}});
        QCOMPARE(groups.size(), 2);
        QCOMPARE(groups[0], QList<int>({0, 4}));
        QCOMPARE(groups[1], QList<int>({2, 3}));
        // A large library stays fast (one pass, no pairwise comparison).
        QList<QStringList> many;
        for (int i = 0; i < 50000; ++i)
            many.append({QStringLiteral("c:t:%1").arg(i % 40000), QStringLiteral("c:a:%1").arg(i)});
        QElapsedTimer timer;
        timer.start();
        QCOMPARE(updates::groupsSharingKeys(many).size(), 10000);
        QVERIFY2(timer.elapsed() < 500, qPrintable(QStringLiteral("%1 ms").arg(timer.elapsed())));
    }

    void chapterValues() {
        QCOMPARE(*migration::chapterValue(QStringLiteral("12")), 12.0);
        QCOMPARE(*migration::chapterValue(QStringLiteral(" 12.5 ")), 12.5);
        QCOMPARE(*migration::chapterValue(QStringLiteral("0.003")), 0.003);
        QCOMPARE(*migration::chapterValue(QStringLiteral("Chapter 7")), 7.0);
        // As discussions number them (sc::chapterNumber): a prologue is 0,
        // and a volume's number is not the chapter's.
        QCOMPARE(*migration::chapterValue(QStringLiteral("Prologue")), 0.0);
        QCOMPARE(*migration::chapterValue(QStringLiteral("Vol.3 Ch.12")), 12.0);
        QCOMPARE(*migration::chapterValue(QString(), QStringLiteral("Chapter 45: The End")), 45.0);
        QVERIFY(!migration::chapterValue(QStringLiteral("Extra 2")));
    }

    void ownFilesKeepTheirPlace() {
        QTemporaryDir dir;
        const auto root = QFileInfo(dir.path()).canonicalFilePath();
        const auto folders = QStringLiteral("setting.localFolders");
        Database::setPref(folders, QVariantList{root});
        const auto tidy = qScopeGuard([&] { Database::setPref(folders, QVariantList()); });
        const auto write = [&](const QString &name, int bytes, int day) {
            QDir(root).mkpath(QFileInfo(name).path());
            QFile file(root + QLatin1Char('/') + name);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(QByteArray(bytes, 'x'));
            file.flush();
            QVERIFY(file.setFileTime(QDateTime(QDate(2026, 1, day), QTime(12, 0)), QFileDevice::FileModificationTime));
        };
        const auto url = [&](const QString &name) { return QUrl::fromLocalFile(root + QLatin1Char('/') + name).toString(); };
        const auto id = [&](const QString &name) { return QStringLiteral("comic:local:") + url(name); };
        const auto keep = [&](const QString &name, const QString &title, const QStringList &chapters) {
            Database::exec(QStringLiteral("INSERT INTO series(id, media, source, source_url, title) VALUES(?, 'comic', 'local', ?, ?)"), {id(name), url(name), title});
            Database::exec(QStringLiteral("INSERT INTO library(series_id, category, added_at, changed_at) VALUES(?, 'paused', 1, 1)"), {id(name)});
            int n = 0;
            for (const auto &chapter : chapters) {
                Database::exec(QStringLiteral("INSERT INTO units(series_id, unit_key, idx, number, title, url) VALUES(?, ?, ?, ?, '', ?)"), {id(name), url(chapter), n, QString::number(n + 1), url(chapter)});
                ++n;
            }
            Database::exec(QStringLiteral("INSERT INTO progress(series_id, unit_key, unit_number, unit_url, position, percent, completed, updated_at) VALUES(?, ?, '1', ?, '{\"page\":7}', 0.4, 0, 500)"),
                           {id(name), url(chapters.last()), url(chapters.last())});
        };
        const auto place = [&](const QString &name, const QString &chapter) {
            return Database::one(QStringLiteral("SELECT position, percent, updated_at FROM progress WHERE series_id = ? AND unit_key = ? AND unit_url = ?"), {id(name), url(chapter), url(chapter)});
        };
        const auto inLibrary = [&](const QString &name) { return Database::scalar(QStringLiteral("SELECT category FROM library WHERE series_id = ?"), {id(name)}).toString(); };

        write("One.cbz", 1000, 1);
        write("Two/Ch 1.cbz", 2001, 2);
        write("Two/Ch 2.cbz", 2002, 2);
        write("Three.cbz", 3000, 3);
        write("Four.cbz", 4000, 4);
        keep("One.cbz", "One", {"One.cbz"});
        keep("Two", "My name for it", {"Two/Ch 1.cbz", "Two/Ch 2.cbz"});
        keep("Three.cbz", "Three", {"Three.cbz"});
        keep("Four.cbz", "Four", {"Four.cbz"});
        Database::exec(QStringLiteral("INSERT INTO bookmarks(series_id, unit_key, created_at) VALUES(?, ?, 1)"), {id("Two"), url("Two/Ch 1.cbz")});
        Database::exec(QStringLiteral("INSERT INTO series_settings(series_id, value) VALUES(?, ?)"),
                       {id("Two"), QStringLiteral("{\"pageMarks\":[{\"page\":3,\"unitKey\":\"%1\"}]}").arg(url("Two/Ch 1.cbz"))});
        // Nothing has moved: they are only looked at.
        QVERIFY(local::followMoves().isEmpty());

        QDir at(root);
        QVERIFY(at.rename("One.cbz", "One, the new name #1.cbz"));
        QVERIFY(at.rename("Two", "Zwei"));
        // Two copies: nobody can say which it is.
        QVERIFY(QFile::remove(root + "/Three.cbz"));
        write("Three a.cbz", 3000, 3);
        write("Three b.cbz", 3000, 3);
        // Another file of the same size alone is not it.
        QVERIFY(QFile::remove(root + "/Four.cbz"));
        write("Fourth.cbz", 4000, 20);
        QCOMPARE(local::followMoves().size(), 2);

        const auto one = place("One, the new name #1.cbz", "One, the new name #1.cbz");
        QCOMPARE(one.value("position").toString(), QStringLiteral("{\"page\":7}"));
        QCOMPARE(one.value("percent").toDouble(), 0.4);
        QCOMPARE(one.value("updated_at").toInt(), 500);
        QCOMPARE(inLibrary("One, the new name #1.cbz"), QStringLiteral("paused"));
        QCOMPARE(inLibrary("One.cbz"), QString());
        QCOMPARE(Database::scalar(QStringLiteral("SELECT title FROM series WHERE id = ?"), {id("One, the new name #1.cbz")}).toString(), QStringLiteral("One, the new name #1"));
        QVERIFY(!place("Zwei", "Zwei/Ch 2.cbz").isEmpty());
        QCOMPARE(Database::scalar(QStringLiteral("SELECT title FROM series WHERE id = ?"), {id("Zwei")}).toString(), QStringLiteral("My name for it"));
        QCOMPARE(Database::scalar(QStringLiteral("SELECT unit_key FROM bookmarks WHERE series_id = ?"), {id("Zwei")}).toString(), url("Zwei/Ch 1.cbz"));
        QVERIFY(Database::scalar(QStringLiteral("SELECT value FROM series_settings WHERE series_id = ?"), {id("Zwei")}).toString().contains(url("Zwei/Ch 1.cbz")));
        QCOMPARE(inLibrary("Three.cbz"), QStringLiteral("paused"));
        QCOMPARE(inLibrary("Four.cbz"), QStringLiteral("paused"));
        // One of the copies gone again: now it is clear. Into the folder of
        // one that was read itself meanwhile nothing is carried.
        QVERIFY(QFile::remove(root + "/Three b.cbz"));
        QCOMPARE(local::followMoves().size(), 1);
        QCOMPARE(inLibrary("Three a.cbz"), QStringLiteral("paused"));
        QVERIFY(!migration::readdress(id("Four.cbz"), id("Zwei"), url("Four.cbz"), url("Zwei")));
        QCOMPARE(inLibrary("Four.cbz"), QStringLiteral("paused"));

        // The folder is away (a card that is out): nothing changes, and it is
        // all there when it is back.
        QVERIFY(QDir().rename(root, root + "-out"));
        QVERIFY(local::followMoves().isEmpty());
        QVERIFY(QDir().rename(root + "-out", root));
        QVERIFY(local::followMoves().isEmpty());
        QCOMPARE(inLibrary("Zwei"), QStringLiteral("paused"));

        // An unknown size never fits.
        QVERIFY(local::samePlaces({{"a", "a.cbz", false, -1, 5}}, {{"b", "b.cbz", false, -1, 5}}).isEmpty());
        QCOMPARE(local::samePlaces({{"a", "a.cbz", false, 9, 5}}, {{"b", "b.cbz", false, 9, 6}}).size(), 1);
        QVERIFY(local::samePlaces({{"a", "a.cbz", false, 9, 5}}, {{"b", "b.pdf", false, 9, 5}}).isEmpty());
        for (const auto *table : {"series", "units", "progress", "library", "bookmarks", "series_settings"})
            Database::exec(QStringLiteral("DELETE FROM %1 WHERE %2 LIKE 'comic:local:%'").arg(QLatin1String(table), QLatin1String(table) == QLatin1String("series") ? QStringLiteral("id") : QStringLiteral("series_id")));
    }

    void moveCarriesProgressAndEntry() {
        const auto from = QStringLiteral("comic:old:1");
        const auto to = QStringLiteral("comic:new:1");
        addUnits(from, {"1", "2", "3", "4", "5"});
        Database::exec(QStringLiteral("INSERT INTO library(series_id, category, lists, favourite, added_at, known_units, changed_at) "
                                      "VALUES(?, 'paused', ',c-1,c-2,', 1, 100, 5, 100)"),
                       {from});
        read(from, "1", 1, 1000);
        read(from, "2", 1, 2000);
        read(from, "3", 1, 3000);
        read(from, "4", 0.4, 4000);
        // The new source splits chapter 2 and has one more.
        addUnits(to, {"1", "2", "2.5", "3", "4", "5", "6"});
        Database::exec(QStringLiteral("INSERT INTO bookmarks(series_id, unit_key, created_at) VALUES(?, ?, 1)"), {from, from + "/5"});
        Database::exec(QStringLiteral("INSERT INTO series_settings(series_id, value) VALUES(?, '{\"sort\":\"asc\"}')"), {from});

        const auto result = migration::move(from, to);
        // 1, 2, 2.5 and 3: everything up to the furthest chapter read.
        QCOMPARE(result.read, 4);
        QCOMPARE(result.nextKey, to + QStringLiteral("/4"));
        QCOMPARE(progress(to, "2.5").value("completed").toInt(), 1);
        QCOMPARE(progress(to, "3").value("updated_at").toLongLong(), 3000);
        // Chapter 4 keeps how far it got, unfinished, and stays the latest.
        QCOMPARE(progress(to, "4").value("percent").toDouble(), 0.4);
        QCOMPARE(progress(to, "4").value("completed").toInt(), 0);
        QVERIFY(progress(to, "5").isEmpty());
        // Its bookmark and settings came along.
        QVERIFY(Database::scalar(QStringLiteral("SELECT 1 FROM bookmarks WHERE series_id = ? AND unit_key = ?"), {to, to + "/5"}).isValid());
        QCOMPARE(Database::scalar(QStringLiteral("SELECT value FROM series_settings WHERE series_id = ?"), {to}).toString(),
                 QStringLiteral("{\"sort\":\"asc\"}"));

        const auto entry = Database::one(QStringLiteral("SELECT category, lists, favourite, added_at, known_units FROM library WHERE series_id = ?"), {to});
        QCOMPARE(entry.value("category").toString(), QStringLiteral("paused"));
        QCOMPARE(entry.value("lists").toString(), QStringLiteral(",c-1,c-2,"));
        QCOMPARE(entry.value("favourite").toInt(), 1);
        QCOMPARE(entry.value("added_at").toLongLong(), 100);
        QCOMPARE(entry.value("known_units").toInt(), 7);
        // The old one is gone (and remembered as removed, for sync), with
        // its history.
        QVERIFY(!Database::scalar(QStringLiteral("SELECT 1 FROM library WHERE series_id = ?"), {from}).isValid());
        QVERIFY(Database::scalar(QStringLiteral("SELECT 1 FROM library_removed WHERE series_id = ?"), {from}).isValid());
        QCOMPARE(Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE series_id = ?"), {from}).toInt(), 0);
        // The move is remembered, so sync does not bring the old progress
        // back (it stood in Continue for the moved series).
        const auto moved = migration::movedAt(from, migration::moves());
        QVERIFY(moved > 0);
        QCOMPARE(migration::movedAt(to, migration::moves()), 0);

        // Another device made the same move: its old progress from before
        // goes, anything read there since stays.
        Database::exec(QStringLiteral("DELETE FROM prefs WHERE key = 'library.moved'"));
        read(from, "1", 1, moved - 10);
        read(from, "6", 0.5, moved + 10);
        QCOMPARE(migration::applyMoves({{from, QVariantList{to, moved}}}), 1);
        QCOMPARE(Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE series_id = ?"), {from}).toInt(), 1);
        QCOMPARE(migration::applyMoves({{from, QVariantList{to, moved}}}), 0);
        Database::exec(QStringLiteral("DELETE FROM progress WHERE series_id = ?"), {from});

        // Moving back: that move no longer stands.
        migration::move(to, from);
        QCOMPARE(migration::movedAt(from, migration::moves()), 0);
        QVERIFY(migration::movedAt(to, migration::moves()) > 0);
    }

    void copyKeepsTheOld() {
        const auto from = QStringLiteral("novel:old:2");
        const auto to = QStringLiteral("novel:new:2");
        addUnits(from, {"1", "2"});
        addUnits(to, {"1", "2"});
        Database::exec(QStringLiteral("INSERT INTO library(series_id, category, added_at, changed_at) VALUES(?, 'reading', 5, 5)"), {from});
        read(from, "1", 1, 10);
        migration::Options options;
        options.keepOld = true;
        QCOMPARE(migration::move(from, to, options).read, 1);
        QVERIFY(Database::scalar(QStringLiteral("SELECT 1 FROM library WHERE series_id = ?"), {from}).isValid());
        QVERIFY(Database::scalar(QStringLiteral("SELECT 1 FROM library WHERE series_id = ?"), {to}).isValid());
        QCOMPARE(Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE series_id = ?"), {from}).toInt(), 1);
    }

    void updateRules() {
        using namespace updates;
        QVERIFY(finishedStatus(QStringLiteral("Completed")));
        QVERIFY(finishedStatus(QStringLiteral("Finalizado")));
        QVERIFY(finishedStatus(QString::fromUtf8("완결")));
        QVERIFY(!finishedStatus(QStringLiteral("Ongoing")));
        QVERIFY(!finishedStatus(QString::fromUtf8("연재중")));
        QVERIFY(!finishedStatus(QString()));

        const Rules rules;
        // Dropped series are not checked unless asked for.
        QVERIFY(shouldCheck({QStringLiteral("reading"), QStringLiteral("Ongoing"), 10, 10, true}, rules));
        QVERIFY(!shouldCheck({QStringLiteral("dropped"), QStringLiteral("Ongoing"), 10, 10, true}, rules));
        QVERIFY(!shouldCheck({QStringLiteral("reading"), QStringLiteral("Completed"), 10, 10, true}, rules));
        Rules strict;
        strict.skipUnread = true;
        strict.skipNotStarted = true;
        QVERIFY(!shouldCheck({QStringLiteral("reading"), QString(), 10, 4, true}, strict));
        QVERIFY(!shouldCheck({QStringLiteral("planned"), QString(), 10, 10, false}, strict));
        QVERIFY(shouldCheck({QString(), QString(), 10, 10, true}, strict));

        // On several lists: any that is checked will do, unless it is set
        // aside on one that is not.
        Rules weekly;
        weekly.lists = {QStringLiteral("c-1")};
        const auto on = [](const char *list, const QStringList &more) {
            return Entry{QString::fromLatin1(list), QString(), 10, 10, true, more};
        };
        QVERIFY(shouldCheck(on("reading", {QStringLiteral("c-2"), QStringLiteral("c-1")}), weekly));
        QVERIFY(shouldCheck(on("c-1", {}), weekly));
        QVERIFY(shouldCheck(on("c-2", {QStringLiteral("c-1")}), weekly));
        QVERIFY(!shouldCheck(on("reading", {QStringLiteral("c-2")}), weekly));
        QVERIFY(!shouldCheck(on("dropped", {QStringLiteral("c-1")}), weekly));
        weekly.lists.append(QStringLiteral("dropped"));
        QVERIFY(shouldCheck(on("dropped", {}), weekly));
    }

    // One built-in list at a time, and any number of the user's own.
    void severalLists() {
        using namespace lists;
        const auto at = [](const QString &main, const QStringList &more = {}) { return Placed{main, more}; };
        const QString reading = QStringLiteral("reading"), done = QStringLiteral("completed"), a = QStringLiteral("c-1"), b = QStringLiteral("c-2");
        QCOMPARE(put(at(reading), a, true).all(), (QStringList{reading, a}));
        QCOMPARE(put(at(reading, {a}), done, true).all(), (QStringList{done, a}));
        QCOMPARE(put(at(reading, {a}), a, true).all(), (QStringList{reading, a}));
        QCOMPARE(put(at(reading, {a, b}), a, false).all(), (QStringList{reading, b}));
        // Off the built-in one: the first of its own stands for it.
        QCOMPARE(put(at(reading, {a, b}), reading, false).all(), (QStringList{a, b}));
        QCOMPARE(put(at(a, {b}), done, true).all(), (QStringList{done, a, b}));
        QCOMPARE(put(at(a, {b}), a, false).all(), (QStringList{b}));
        // Never on none.
        QCOMPARE(put(at(a), a, false).all(), QStringList{reading});
        QCOMPARE(put(at(reading), reading, false).all(), QStringList{reading});
        QCOMPARE(put(at(done), done, false).all(), QStringList{reading});

        QCOMPARE(packed({a, b, a, done, QString(), QStringLiteral("x,y")}), QStringLiteral(",c-1,c-2,"));
        QCOMPARE(packed({}), QString());
        // (The column takes no null: a series on built-in lists alone.)
        QVERIFY(!packed({}).isNull());
        QCOMPARE(placed(QString(), QString()).all(), QStringList{reading});
        QCOMPARE(placed(a, QStringLiteral(",c-2,c-1,")).all(), (QStringList{a, b}));

        // Another app's: its first built-in one, the others kept.
        QCOMPARE(gathered({a, done, QStringLiteral("planned"), b}).all(), (QStringList{done, a, b}));
        QCOMPARE(gathered({a, b}).all(), (QStringList{a, b}));
        QCOMPARE(gathered({QString()}).all(), QStringList{reading});
    }

    // A theme file's look keeps known settings with sensible values and
    // known pages only.
    void themeLook() {
        // Built in code: a raw string literal here makes AutoMoc skip the file.
        const QJsonObject in{
            {"mode", "dark"}, {"accentName", "violet"},
            {"settings", QJsonObject{{"navStyle", "dock"}, {"roundness", "blobby"}, {"textScale", 9},
                                     {"motionIntensity", "subtle"}, {"transitionStyle", "scale"}, {"glassBlur", 99},
                                     {"readerRailCurrent", "#000"}, {"readerRailRead", "red"}, {"libraryCheckHours", 1},
                                     {"readerProgressWidth", 6.2}}},
            {"pages", QJsonObject{
                {"home", QJsonObject{{"order", QJsonArray{"continue", "trending", "../x", "continue"}},
                                     {"hidden", QJsonObject{{"popular", true}, {"x", false}}},
                                     {"look", QJsonObject{{"continue", QJsonObject{{"style", "grid"}, {"count", 999},
                                                                                  {"subtitles", false}, {"apart", true}, {"evil", 1}}}}}}},
                {"settings", QJsonObject{{"order", QJsonArray{"a"}}}}}}};
        const auto out = theme::sanitizeLook(in);
        QCOMPARE(out.value("mode").toString(), QStringLiteral("dark"));
        QCOMPARE(out.value("accentName").toString(), QStringLiteral("violet"));
        const auto settings = out.value("settings").toObject();
        QCOMPARE(settings.value("navStyle").toString(), QStringLiteral("dock"));
        QCOMPARE(settings.value("motionIntensity").toString(), QStringLiteral("subtle"));
        QCOMPARE(settings.value("transitionStyle").toString(), QStringLiteral("scale"));
        QCOMPARE(settings.value("glassBlur").toDouble(), 16.0);
        QVERIFY(!settings.contains("roundness"));
        QCOMPARE(settings.value("textScale").toDouble(), 1.4);
        QCOMPARE(settings.value("readerRailCurrent").toString(), QStringLiteral("#000000"));
        QVERIFY(!settings.contains("readerRailRead"));
        QVERIFY(!settings.contains("libraryCheckHours"));
        QCOMPARE(settings.value("readerProgressWidth").toInt(), 6);
        const auto pages = out.value("pages").toObject();
        QCOMPARE(pages.keys(), QStringList{QStringLiteral("home")});
        const auto home = pages.value("home").toObject();
        QCOMPARE(home.value("order").toArray().size(), 2);
        QCOMPARE(home.value("hidden").toObject().keys(), QStringList{QStringLiteral("popular")});
        const auto look = home.value("look").toObject().value("continue").toObject();
        QCOMPARE(look.value("count").toInt(), 200);
        QVERIFY(look.value("apart").toBool());
        QVERIFY(!look.contains("evil"));
        QVERIFY(theme::sanitizeLook(QJsonObject{{"mode", "neon"}}).isEmpty());
    }

    // Aniyomi's backup: anime in the current layout (3, 4, 103) and the
    // older one (501-503), categories by name, and episodes seen, part-way
    // and bookmarked by their links.
    void aniyomiBackup() {
        const auto episode = [](const QString &link, float number, bool seen, qint64 at = 0, qint64 total = 0, bool bookmark = false) {
            ProtoWriter e;
            e.text(1, link);
            e.text(2, QStringLiteral("Episode ") + link.mid(4));
            e.boolean(4, seen);
            e.boolean(5, bookmark);
            e.varint(6, quint64(at));
            e.fixed32(9, number);
            e.varint(16, quint64(total));
            return e;
        };
        const auto anime = [&](quint64 source, const QString &url, const QString &title, quint64 category) {
            ProtoWriter a;
            a.varint(1, source);
            a.text(2, url);
            a.text(3, title);
            a.message(16, episode(QStringLiteral("/ep/1"), 1, true));
            a.message(16, episode(QStringLiteral("/ep/2"), 2, false, 600000, 1440000, true));
            a.varint(17, category);
            ProtoWriter tracking;
            tracking.varint(1, 2);
            tracking.varint(100, 21);
            a.message(18, tracking);
            return a;
        };
        const auto category = [](const QString &name, quint64 order) {
            ProtoWriter c;
            c.text(1, name);
            c.varint(2, order);
            return c;
        };
        const auto source = [](const QString &name, quint64 id) {
            ProtoWriter c;
            c.text(1, name);
            c.varint(2, id);
            return c;
        };
        ProtoWriter current;
        current.message(4, category(QStringLiteral("Plan to watch"), 3));
        current.message(3, anime(777, QStringLiteral("/anime/one"), QStringLiteral("One Piece"), 3));
        current.message(103, source(QStringLiteral("Some Source"), 777));
        // Aniyomi's repositories: anime (107) and manga (108); its 106 is
        // extension packages, with no address.
        const auto repo = [](const QString &url, const QString &name) {
            ProtoWriter r;
            r.text(1, url);
            r.text(2, name);
            return r;
        };
        current.message(106, repo(QStringLiteral("eu.kanade.tachiyomi.animeextension.en.one"), QStringLiteral("apk bytes")));
        current.message(107, repo(QStringLiteral("https://example.org/anime/index.min.json"), QStringLiteral("Anime repo")));
        current.message(108, repo(QStringLiteral("https://example.org/manga"), QStringLiteral("Manga repo")));
        const auto repos = backups::parseMihonBackup(current.data()).repositories;
        QCOMPARE(repos.size(), 2);
        QCOMPARE(repos[0].url, QStringLiteral("https://example.org/anime/index.min.json"));
        QCOMPARE(repos[1].name, QStringLiteral("Manga repo"));
        ProtoWriter legacy;
        legacy.message(502, category(QStringLiteral("On hold"), 1));
        legacy.message(501, anime(778, QStringLiteral("/anime/two"), QStringLiteral("Two"), 1));
        legacy.message(503, source(QStringLiteral("Old Source"), 778));

        for (const auto &[data, key, list] : {std::tuple{current.data(), QStringLiteral("aniyomi:777"), QStringLiteral("planned")},
                                              std::tuple{legacy.data(), QStringLiteral("aniyomi:778"), QStringLiteral("paused")}}) {
            const auto items = backups::parseMihon(data);
            QCOMPARE(items.size(), 1);
            const auto &item = items.first();
            QCOMPARE(item.media, QStringLiteral("anime"));
            QCOMPARE(item.extensionKey, key);
            QCOMPARE(item.category, list);
            QCOMPARE(item.anilistId, 21);
            QCOMPARE(item.doneLinks, QSet<QString>{QStringLiteral("/ep/1")});
            QCOMPARE(item.bookmarkLinks, QSet<QString>{QStringLiteral("/ep/2")});
            QCOMPARE(item.parts.keys(), QStringList{QStringLiteral("/ep/2")});
            QCOMPARE(item.parts.value(QStringLiteral("/ep/2")).position.value("seconds").toDouble(), 600.0);
            QCOMPARE(item.numbers, QList<double>{1.0});
            // Every episode listed, to restore without asking the site.
            QCOMPARE(item.episodes.size(), 2);
            QCOMPARE(item.episodes[1].url, QStringLiteral("/ep/2"));
            QCOMPARE(item.episodes[1].name, QStringLiteral("Episode 2"));
            QCOMPARE(item.episodes[1].number, 2.0);
        }
        QCOMPARE(backups::categoryNamed(QStringLiteral("Reading")), QStringLiteral("reading"));
        QCOMPARE(backups::categoryNamed(QStringLiteral("Completed")), QStringLiteral("completed"));
        QCOMPARE(backups::categoryNamed(QStringLiteral("Favourites")), QString());
    }

    // Mihon's backup as Mihon writes it today: lists in its order (empty
    // ones too, Default being none), a series in two lists, date added,
    // history, a chapter part-read, chapter and reader settings, hidden
    // groups, other trackers and the extension repositories. Its chapters come
    // newest first, as the source lists them.
    void mihonBackup() {
        const auto chapter = [](const QString &link, float number, bool read, qint64 page = 0) {
            ProtoWriter c;
            c.text(1, link);
            c.text(2, QStringLiteral("Chapter ") + QString::number(number));
            c.text(3, QStringLiteral("Some Group"));
            c.boolean(4, read);
            c.varint(6, quint64(page));
            c.varint(7, 1720000000000ull);
            c.varint(8, 1700000000000ull + quint64(number) * 86400000ull);
            c.fixed32(9, number);
            c.varint(10, quint64(3 - number));
            return c;
        };
        const auto category = [](const QString &name, quint64 order) {
            ProtoWriter c;
            c.text(1, name);
            c.varint(2, order);
            return c;
        };
        ProtoWriter manga;
        manga.varint(1, 2499283573021220255ull);
        manga.text(2, QStringLiteral("/manga/x"));
        manga.text(3, QStringLiteral("Some Manga"));
        manga.text(4, QStringLiteral("An Artist"));
        manga.text(5, QStringLiteral("An Author"));
        manga.text(6, QStringLiteral("What it is about."));
        manga.text(7, QStringLiteral("Drama"));
        manga.text(7, QStringLiteral("Mystery"));
        manga.varint(13, 1700000000000ull);
        manga.message(16, chapter(QStringLiteral("/c/3"), 3, false));
        manga.message(16, chapter(QStringLiteral("/c/2"), 2, false, 7));
        manga.message(16, chapter(QStringLiteral("/c/1"), 1, true));
        // In "Favourites" (order 3) and "Weekly" (order 2): Weekly comes first.
        manga.varint(17, 3);
        manga.varint(17, 2);
        ProtoWriter kitsu;
        kitsu.varint(1, 3);
        kitsu.varint(100, 4321);
        manga.message(18, kitsu);
        ProtoWriter updates;
        updates.varint(1, 7);
        updates.varint(100, 55555);
        manga.message(18, updates);
        manga.varint(101, 0x1 | 0x2);
        manga.varint(103, 2);
        ProtoWriter history;
        history.text(1, QStringLiteral("/c/2"));
        history.varint(2, 1710000000000ull);
        manga.message(104, history);
        manga.text(108, QStringLiteral("Bad Group"));
        ProtoWriter repo;
        repo.text(1, QStringLiteral("https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.min.json"));
        repo.text(2, QStringLiteral("Keiyoushi"));
        repo.text(5, QStringLiteral("9add655a78e96c4ec7a53ef89dccb557cb5d767489fac5e785d671a5a75d4da2"));
        ProtoWriter backup;
        backup.message(1, manga);
        backup.message(2, category(QStringLiteral("Favourites"), 3));
        backup.message(2, category(QStringLiteral("Weekly"), 2));
        backup.message(2, category(QStringLiteral("Plan to read"), 1));
        backup.message(2, category(QStringLiteral("Empty one"), 4));
        backup.message(106, repo);
        // Settings of two sources set up there (one with none of the
        // library on it), and an app setting that is not a source's.
        for (const auto *key : {"source_2499283573021220255", "source_7", "source_7", "source_x"}) {
            ProtoWriter prefs;
            prefs.text(1, QString::fromLatin1(key));
            backup.message(105, prefs);
        }

        const auto parsed = backups::parseMihonBackup(backup.data());
        QCOMPARE(parsed.configuredSources, (QList<quint64>{2499283573021220255ull, 7}));
        QCOMPARE(parsed.lists, (QStringList{QStringLiteral("Weekly"), QStringLiteral("Favourites"), QStringLiteral("Empty one")}));
        QCOMPARE(parsed.repositories.size(), 1);
        QCOMPARE(parsed.repositories[0].name, QStringLiteral("Keiyoushi"));
        QCOMPARE(parsed.repositories[0].signingKey.size(), 64);
        QCOMPARE(parsed.items.size(), 1);
        const auto &item = parsed.items[0];
        QCOMPARE(item.extensionKey, QStringLiteral("mihon:2499283573021220255"));
        QCOMPARE(item.category, QStringLiteral("custom:Weekly"));
        QCOMPARE(item.otherCategories, QStringList{QStringLiteral("custom:Favourites")});
        QCOMPARE(item.addedAt, qint64(1700000000));
        QCOMPARE(item.doneLinks, QSet<QString>{QStringLiteral("/c/1")});
        QCOMPARE(item.parts.keys(), QStringList{QStringLiteral("/c/2")});
        QCOMPARE(item.parts.value(QStringLiteral("/c/2")).position.value("panel").toInt(), 7);
        QCOMPARE(item.readAt.value(QStringLiteral("/c/2")), qint64(1710000000));
        QCOMPARE(item.trackerIds.value("kitsu").toLongLong(), 4321);
        QCOMPARE(item.trackerIds.value("mangaupdates").toLongLong(), 55555);
        QCOMPARE(item.settings.value("sort").toString(), QStringLiteral("asc"));
        QCOMPARE(item.settings.value("onlyUnread").toBool(), true);
        QCOMPARE(item.settings.value("hiddenScanlators").toStringList(), QStringList{QStringLiteral("Bad Group")});
        QCOMPARE(item.reader.value("readerMode").toString(), QStringLiteral("paged"));
        QCOMPARE(item.reader.value("readerDirection").toString(), QStringLiteral("rtl"));
        // All that puts it in the library without its source: the chapters,
        // oldest first, and what it is.
        QCOMPARE(item.episodes.size(), 3);
        QCOMPARE(item.episodes[0].url, QStringLiteral("/c/1"));
        QCOMPARE(item.episodes[2].url, QStringLiteral("/c/3"));
        QCOMPARE(item.episodes[2].name, QStringLiteral("Chapter 3"));
        QCOMPARE(item.episodes[2].number, 3.0);
        QCOMPARE(item.episodes[0].group, QStringLiteral("Some Group"));
        QCOMPARE(item.episodes[0].released, QStringLiteral("2023-11-15T22:13:20Z"));
        QCOMPARE(item.author, QStringLiteral("An Author"));
        QCOMPARE(item.description, QStringLiteral("What it is about."));
        QCOMPARE(item.genres, (QStringList{QStringLiteral("Drama"), QStringLiteral("Mystery")}));
    }

    // LNReader's zip: the novel on its plugin, chapters read by link, the
    // one part-way, bookmarks, the category; novels outside the library and
    // local ones left out.
    // A real Komikku 1.14.1 backup made on the emulator (no user data):
    // a merged entry (source 6969) and its parts written again after it,
    // a hidden category, custom info, a saved search and feed, trackers
    // and history.
    void komikkuBackup() {
        QFile file(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/komikku-1.14.1.tachibk"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        const auto backup = backups::parseMihonBackup(local::gunzip(file.readAll()));
        // Plain, Weekly, Finished, Hidden List; the merged entry is Plain's
        // MangaDex entry, so it joins it; the merged child is not a favourite.
        QStringList titles;
        for (const auto &item : backup.items)
            titles.append(item.title());
        QCOMPARE(titles, (QStringList{"Plain Series", "Weekly Series", "Finished Series", "Hidden List Series"}));
        QCOMPARE(backup.lists, (QStringList{"Weekly", "Secret", "Empty one"}));
        QCOMPARE(backup.hiddenLists, QStringList{"custom:Secret"});
        QCOMPARE(backup.savedSearches, 1);
        QCOMPARE(backup.merged, 1);
        QCOMPARE(backup.customInfo, 2);
        const auto &plain = backup.items[0];
        QCOMPARE(plain.extensionKey, QStringLiteral("mihon:2499283573021220255"));
        QVERIFY(plain.merged);
        QVERIFY(plain.titles.contains(QStringLiteral("Merged Thing")));
        // The merged entry's list, as Plain itself had none.
        QCOMPARE(plain.category, QStringLiteral("custom:Weekly"));
        QCOMPARE(plain.anilistId, 30002);
        QCOMPARE(plain.trackerIds.value("mangaupdates").toLongLong(), 123456);
        QVERIFY(plain.doneLinks.contains(QStringLiteral("/chapter/c1")));
        QVERIFY(plain.bookmarkLinks.contains(QStringLiteral("/chapter/c2")));
        QVERIFY(plain.parts.contains(QStringLiteral("/chapter/c2")));
        QCOMPARE(plain.readAt.value(QStringLiteral("/chapter/c1")), qint64(1791999900));
        QCOMPARE(plain.episodes.size(), 3);
        QCOMPARE(plain.episodes[0].url, QStringLiteral("/chapter/c1"));
        QCOMPARE(plain.episodes[2].url, QStringLiteral("/chapter/c3"));
        const auto &weekly = backup.items[1];
        QCOMPARE(weekly.titles, (QStringList{"Weekly Series", "My Custom Title"}));
        QCOMPARE(weekly.malId, 4242);
        QCOMPARE(weekly.settings.value("hiddenScanlators").toStringList(), QStringList{"Bad Group"});
        QCOMPARE(weekly.reader.value("readerMode").toString(), QStringLiteral("strip"));
        // In Weekly (order 1) and Completed (2): the first by order.
        QCOMPARE(backup.items[2].category, QStringLiteral("custom:Weekly"));
        QCOMPARE(backup.items[2].otherCategories, QStringList{"completed"});
        QCOMPARE(backup.items[3].category, QStringLiteral("custom:Secret"));
    }

    void lnreaderBackup() {
        QBuffer buffer;
        buffer.open(QIODevice::WriteOnly);
        {
            QZipWriter zip(&buffer);
            zip.addFile(QStringLiteral("Version.json"), QByteArray("{\"version\":\"2.0.0\"}"));
            const QJsonObject novel{{"id", 5}, {"path", "novel/lord"}, {"pluginId", "royalroad"}, {"name", "Lord of Mysteries"},
                                    {"cover", "https://example.com/c.jpg"}, {"inLibrary", 1}, {"isLocal", 0},
                                    {"author", "Someone"}, {"summary", "A city in fog."}, {"genres", "Fantasy, Mystery"},
                                    {"chapters", QJsonArray{QJsonObject{{"path", "c/1"}, {"unread", 0}, {"chapterNumber", 1},
                                                                        {"name", "Crimson"}, {"releaseTime", "2024-05-01"}},
                                                            QJsonObject{{"path", "c/2"}, {"unread", 1}, {"progress", 40}, {"bookmark", 1}},
                                                            QJsonObject{{"path", "c/3"}, {"unread", 1}}}}};
            zip.addFile(QStringLiteral("NovelAndChapters/5.json"), QJsonDocument(novel).toJson());
            const QJsonObject away{{"id", 6}, {"path", "x"}, {"pluginId", "royalroad"}, {"name", "Not saved"}, {"inLibrary", 0}};
            zip.addFile(QStringLiteral("NovelAndChapters/6.json"), QJsonDocument(away).toJson());
            zip.addFile(QStringLiteral("Category.json"),
                        QJsonDocument(QJsonArray{QJsonObject{{"id", 2}, {"name", "Completed"}, {"novelIds", QJsonArray{5}}},
                                                 QJsonObject{{"id", 3}, {"name", "Weekend"}, {"novelIds", QJsonArray{5, 6}}}}).toJson());
        }
        const auto items = backups::parseLNReader(buffer.data());
        QCOMPARE(items.size(), 1);
        const auto &item = items.first();
        QCOMPARE(item.media, QStringLiteral("novel"));
        QCOMPARE(item.extensionKey, QStringLiteral("lnreader:royalroad"));
        QCOMPARE(item.url, QStringLiteral("novel/lord"));
        QCOMPARE(item.category, QStringLiteral("completed"));
        QCOMPARE(item.otherCategories, QStringList{QStringLiteral("custom:Weekend")});
        QCOMPARE(item.doneLinks, QSet<QString>{QStringLiteral("c/1")});
        QCOMPARE(item.parts.keys(), QStringList{QStringLiteral("c/2")});
        QCOMPARE(item.parts.value(QStringLiteral("c/2")).percent, 0.4);
        QCOMPARE(item.bookmarkLinks, QSet<QString>{QStringLiteral("c/2")});
        QCOMPARE(item.episodes.size(), 3);
        QCOMPARE(item.episodes[0].name, QStringLiteral("Crimson"));
        QCOMPARE(item.episodes[0].released, QStringLiteral("2024-05-01"));
        QCOMPARE(item.episodes[1].number, -1.0);
        QCOMPARE(item.author, QStringLiteral("Someone"));
        QCOMPARE(item.genres, (QStringList{QStringLiteral("Fantasy"), QStringLiteral("Mystery")}));
        QVERIFY_THROWS_EXCEPTION(Error, backups::parseLNReader(QByteArray("not a zip")));
    }

    // Covers an extension fetched: a page a site sent instead (a browser
    // check) is not kept, and what could not be decoded is downloaded
    // again (missing covers that stayed missing on one device).
    void imageCacheKeepsOnlyPictures() {
        ImageCache::init(m_dir.filePath(QStringLiteral("images")), 64 * 1024 * 1024);
        QByteArray answer = "<!DOCTYPE html><html><head><title>Just a moment...</title></head></html>";
        int calls = 0;
        ImageCache::setRefererWriter(QStringLiteral("testsource"), [&](const QString &, const QString &, const QString &path) {
            ++calls;
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(answer);
        });
        const auto url = QStringLiteral("https://example.test/cover.avif");
        bool refused = false;
        try {
            ImageCache::fetch(url, QStringLiteral("testsource:x"));
        } catch (const Error &e) {
            refused = e.status() == 502;
        }
        QVERIFY(refused);
        answer = QByteArray("\x89PNG\r\n\x1a\n", 8) + "picture";
        QCOMPARE(ImageCache::fetch(url, QStringLiteral("testsource:x")), answer);
        QCOMPARE(calls, 2);
        // Kept now; forgotten, it is fetched again.
        QCOMPARE(ImageCache::fetch(url, QStringLiteral("testsource:x")), answer);
        QCOMPARE(calls, 2);
        ImageCache::forget(url);
        QCOMPARE(ImageCache::fetch(url, QStringLiteral("testsource:x")), answer);
        QCOMPARE(calls, 3);
    }

    // Library covers stay when the cache is trimmed or cleared, so they show
    // without asking the site again; one no longer kept ages out as before.
    void imageCacheKeepsLibraryCovers() {
        QTemporaryDir cache;
        ImageCache::init(cache.filePath(QStringLiteral("images")), 64 * 1024 * 1024);
        const QByteArray png = QByteArray("\x89PNG\r\n\x1a\n", 8) + "cover";
        int calls = 0;
        ImageCache::setRefererWriter(QStringLiteral("testsource"), [&](const QString &, const QString &, const QString &path) {
            ++calls;
            QFile file(path);
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(png);
        });
        const auto kept = QStringLiteral("https://example.test/kept.png");
        const auto other = QStringLiteral("https://example.test/other.png");
        QStringList keep{kept};
        ImageCache::setKeptCovers([&] { return keep; });
        ImageCache::fetch(kept, QStringLiteral("testsource:x"));
        ImageCache::fetch(other, QStringLiteral("testsource:x"));
        QCOMPARE(calls, 2);

        ImageCache::clear();
        QCOMPARE(ImageCache::sizeOnDisk(), 0);
        QCOMPARE(ImageCache::fetch(kept, QStringLiteral("testsource:x")), png);
        QCOMPARE(calls, 2);
        QCOMPARE(ImageCache::fetch(other, QStringLiteral("testsource:x")), png);
        QCOMPARE(calls, 3);

        // Out of the library: back in the cache, which Clear empties.
        keep.clear();
        ImageCache::trim();
        QVERIFY(ImageCache::sizeOnDisk() > 0);
        ImageCache::clear();
        ImageCache::fetch(kept, QStringLiteral("testsource:x"));
        QCOMPARE(calls, 4);
        ImageCache::setKeptCovers({});
    }

    void refusesNothingToMoveTo() {
        QVERIFY_THROWS_EXCEPTION(Error, migration::move(QStringLiteral("comic:a:1"), QStringLiteral("comic:a:1")));
        QVERIFY_THROWS_EXCEPTION(Error, migration::move(QStringLiteral("comic:a:1"), QStringLiteral("comic:empty:1")));
    }

    // A library (or a backup, which is one) of the very first version goes
    // through every step since and keeps what was in it.
    void upgradesTheFirstLibrary() {
        const auto path = m_dir.filePath(QStringLiteral("first.db"));
        {
            auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("first"));
            db.setDatabaseName(path);
            QVERIFY(db.open());
            // (As 1.0.0 made it.)
            const auto made = QStringLiteral(R"(
            CREATE TABLE series (
                id TEXT PRIMARY KEY,
                media TEXT NOT NULL,
                source TEXT NOT NULL,
                source_url TEXT NOT NULL,
                title TEXT NOT NULL,
                cover TEXT,
                description TEXT,
                author TEXT,
                status TEXT,
                genres TEXT,
                extra TEXT,
                updated_at INTEGER
            );
            CREATE TABLE units (
                series_id TEXT NOT NULL,
                unit_key TEXT NOT NULL,
                idx INTEGER NOT NULL,
                number TEXT,
                title TEXT,
                url TEXT,
                released_at TEXT,
                PRIMARY KEY (series_id, unit_key)
            );
            CREATE INDEX units_series ON units(series_id, idx);
            CREATE TABLE library (
                series_id TEXT PRIMARY KEY,
                category TEXT NOT NULL DEFAULT 'reading',
                added_at INTEGER NOT NULL,
                last_checked INTEGER,
                known_units INTEGER NOT NULL DEFAULT 0,
                new_units INTEGER NOT NULL DEFAULT 0,
                latest_title TEXT
            );
            CREATE TABLE progress (
                series_id TEXT NOT NULL,
                unit_key TEXT NOT NULL,
                unit_title TEXT,
                unit_number TEXT,
                unit_url TEXT,
                position TEXT,
                percent REAL NOT NULL DEFAULT 0,
                completed INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL,
                PRIMARY KEY (series_id, unit_key)
            );
            CREATE INDEX progress_recent ON progress(updated_at DESC);
            CREATE TABLE prefs (key TEXT PRIMARY KEY, value TEXT);
            CREATE TABLE cache (key TEXT PRIMARY KEY, value BLOB, expires INTEGER NOT NULL);
            CREATE TABLE downloads (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                series_id TEXT NOT NULL,
                unit_key TEXT NOT NULL,
                unit_title TEXT,
                unit_url TEXT,
                status TEXT NOT NULL,
                done INTEGER NOT NULL DEFAULT 0,
                total INTEGER NOT NULL DEFAULT 0,
                error TEXT,
                path TEXT,
                created_at INTEGER NOT NULL,
                UNIQUE (series_id, unit_key)
            );
            INSERT INTO series(id, media, source, source_url, title, cover, genres) VALUES
                ('comic:s:1', 'comic', 's', 'one', 'First', 'https://x.test/1.jpg', '["Drama"]'), ('anime:s:2', 'anime', 's', 'two', 'Second', '', '');
            INSERT INTO units(series_id, unit_key, idx, number, title, url) VALUES('comic:s:1', 'c1', 0, '1', 'Chapter 1', 'one/1'), ('comic:s:1', 'c2', 1, '2', 'Chapter 2', 'one/2');
            INSERT INTO library(series_id, category, added_at, known_units, new_units) VALUES('comic:s:1', 'reading', 1000, 2, 1), ('anime:s:2', 'paused', 2000, 0, 0);
            INSERT INTO progress(series_id, unit_key, unit_title, percent, completed, updated_at) VALUES('comic:s:1', 'c1', 'Chapter 1', 1, 1, 3000), ('comic:s:1', 'c2', 'Chapter 2', 0.4, 0, 4000);
            INSERT INTO prefs(key, value) VALUES('setting.theme', '{"v":"dark"}');
            INSERT INTO downloads(series_id, unit_key, unit_title, status, done, total, path, created_at) VALUES('comic:s:1', 'c1', 'Chapter 1', 'done', 20, 20, '/x', 5000);
            PRAGMA user_version = 1)");
            for (const auto &statement : made.split(QLatin1Char(';'))) {
                QSqlQuery q(db);
                QVERIFY2(q.exec(statement), qPrintable(statement + q.lastError().text()));
            }
            db.close();
        }
        QSqlDatabase::removeDatabase(QStringLiteral("first"));
        const auto previous = Database::path();
        const auto back = qScopeGuard([&] { Database::open(previous); });
        Database::open(path);
        QCOMPARE(Database::scalar(QStringLiteral("PRAGMA user_version")).toInt(), 18);
        QVERIFY(QFile::exists(path + QStringLiteral(".before-update")));
        QVERIFY(!rescue::damaged(path));
        const auto of = [](const char *what) { return Database::scalar(QString::fromLatin1(what)); };
        QCOMPARE(of("SELECT group_concat(category) FROM (SELECT category FROM library ORDER BY added_at)").toString(), QStringLiteral("reading,paused"));
        QCOMPARE(of("SELECT percent FROM progress WHERE unit_key = 'c2'").toDouble(), 0.4);
        QCOMPARE(of("SELECT COUNT(*) FROM units").toInt(), 2);
        QCOMPARE(of("SELECT path FROM downloads WHERE status = 'done'").toString(), QStringLiteral("/x"));
        QCOMPARE(Database::pref(QStringLiteral("setting.theme")).toString(), QStringLiteral("dark"));
    }

    // A further connection still on its way as the library is closed: nothing
    // opens the file after that, or makes a new one in its place.
    void closedMeansClosed() {
        const auto previous = Database::path();
        const auto path = m_dir.filePath(QStringLiteral("closed.db"));
        std::atomic_int opened = 0;
        Database::beforeOpening([&] {
            QThread::msleep(300);
            ++opened;
        });
        const auto tidy = qScopeGuard([&] {
            Database::close();
            Database::beforeOpening({});
            Database::open(previous);
        });
        Database::open(path);
        Database::close();
        QVERIFY(opened > 0);
        QVERIFY(QFile::rename(path, path + QStringLiteral(".moved")));
        QThread::msleep(500);
        QVERIFY(!QFile::exists(path));
    }

    // A library with broken pages, one that is no database any more, and one
    // that is only from before an upgrade.
    void damagedLibrary() {
        const auto previous = Database::path();
        const auto path = m_dir.filePath(QStringLiteral("broken.db"));
        const auto back = qScopeGuard([&] { Database::open(previous); });
        const auto fill = [](int from, int to) {
            Database::transaction([&] {
                for (int i = from; i < to; ++i) {
                    const auto id = QStringLiteral("comic:s:%1").arg(i);
                    Database::exec(QStringLiteral("INSERT INTO series(id, media, source, source_url, title, description) VALUES(?, 'comic', 's', ?, ?, ?)"),
                                   {id, i, QStringLiteral("Title %1").arg(i), QString(300, QLatin1Char('a' + i % 26))});
                    Database::exec(QStringLiteral("INSERT INTO library(series_id, category, added_at) VALUES(?, 'reading', 1)"), {id});
                    Database::exec(QStringLiteral("INSERT INTO progress(series_id, unit_key, percent, updated_at) VALUES(?, '1', 0.5, 2)"), {id});
                }
            });
        };
        const auto count = [](const char *table) { return Database::scalar(QStringLiteral("SELECT COUNT(*) FROM %1").arg(QLatin1String(table))).toInt(); };
        const auto settle = [&] {
            Database::query(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)"));
            Database::close();
        };
        Database::open(path);
        fill(0, 2000);
        settle();
        QVERIFY(!rescue::damaged(path));
        // A copy from then, and more read since.
        QDir(m_dir.path()).mkpath(QStringLiteral("recovery"));
        const auto copy = m_dir.filePath(QStringLiteral("recovery/a.scancore"));
        QVERIFY(QFile::copy(path, copy));
        Database::open(path);
        fill(2000, 2300);
        Database::setPref(QStringLiteral("setting.kept"), 7);
        settle();
        const auto spoil = [&](qint64 at, qint64 bytes) {
            QFile file(path);
            QVERIFY(file.open(QIODevice::ReadWrite));
            file.seek(at);
            file.write(QByteArray(bytes, '\x5a'));
        };
        const auto size = QFileInfo(path).size();
        spoil((size / 2) & ~4095LL, 12 * 4096);
        QVERIFY(rescue::damaged(path));
        auto done = rescue::repair(path);
        QVERIFY(QFile::exists(done.kept));
        QVERIFY(!rescue::damaged(path));
        qInfo("%d titles, %d of them from the copy", done.titles, done.copied);
        QVERIFY(done.titles >= 2200);
        QVERIFY(!rescue::suspected(path));
        {
            // Cut short: the new file is there and holds next to nothing.
            const int all = done.titles;
            Database::close();
            QFile::remove(path + QStringLiteral(".damaged"));
            QVERIFY(QFile::rename(path, path + QStringLiteral(".damaged")));
            Database::open(path);
            settle();
            QVERIFY(!rescue::unfinished(path));
            QFile note(path + QStringLiteral(".suspect"));
            QVERIFY(note.open(QIODevice::WriteOnly) && note.write("moved") == 5);
            note.close();
            QVERIFY(rescue::unfinished(path));
            QVERIFY(QFile::rename(copy, copy + QStringLiteral(".away")));
            done = rescue::repair(path);
            QCOMPARE(done.titles, all);
            QVERIFY(!rescue::suspected(path) && !rescue::unfinished(path));
            // Broken in many places: what is between them is not given up.
            settle();
            const auto whole = QFileInfo(path).size() / 4096;
            for (qint64 page = 20; page < whole; page += 23)
                spoil(page * 4096, 4096);
            QVERIFY(rescue::damaged(path));
            done = rescue::repair(path);
            qInfo("%d of %d titles from a file with %lld broken pages of %lld", done.titles, all, (whole + 2) / 23, whole);
            QVERIFY(done.titles > all * 8 / 10);
            QVERIFY(QFile::rename(copy + QStringLiteral(".away"), copy));
        }
        qInfo("%d in the library, %d known, %d places", count("library"), count("series"), count("progress"));
        QVERIFY(count("library") >= done.titles && count("series") >= done.titles);
        QVERIFY(count("progress") >= 2000);
        QCOMPARE(Database::pref(QStringLiteral("setting.kept")).toInt(), 7);
        // Its start gone: nothing in it can be read, the copy can.
        settle();
        spoil(0, 4096);
        QVERIFY(rescue::damaged(path));
        done = rescue::repair(path);
        QCOMPARE(done.titles, 2000);
        QCOMPARE(done.copied, 2000);
        // Neither: a new, empty one, and the old file kept.
        settle();
        spoil(0, 4096);
        QVERIFY(QFile::remove(copy));
        done = rescue::repair(path);
        QCOMPARE(done.titles, 0);
        QVERIFY(QFile::exists(done.kept));
        // A copy before an upgrade, with what was in it.
        fill(0, 5);
        Database::exec(QStringLiteral("ALTER TABLE library DROP COLUMN lists"));
        Database::exec(QStringLiteral("PRAGMA user_version = 17"));
        settle();
        Database::open(path);
        QCOMPARE(Database::scalar(QStringLiteral("PRAGMA user_version")).toInt(), 18);
        QVERIFY(QFile::exists(path + QStringLiteral(".before-update")));
        QCOMPARE(count("library"), 5);
        settle();
    }

    // A library one schema short that already has that schema's column (an
    // earlier build added it without raising the number) still opens.
    void upgradeKeepsAnAddedColumn() {
        const auto path = m_dir.filePath(QStringLiteral("ahead.db"));
        {
            auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), QStringLiteral("ahead"));
            db.setDatabaseName(path);
            QVERIFY(db.open());
            QSqlQuery q(db);
            QVERIFY(q.exec(QStringLiteral("CREATE TABLE downloads (id INTEGER PRIMARY KEY, status TEXT, created_at INTEGER, "
                                          "priority INTEGER NOT NULL DEFAULT 0)")));
            // (What later steps change, with songs heard before them.)
            QVERIFY(q.exec(QStringLiteral("CREATE TABLE progress (series_id TEXT, unit_key TEXT)")));
            QVERIFY(q.exec(QStringLiteral("CREATE TABLE units (series_id TEXT, key TEXT)")));
            QVERIFY(q.exec(QStringLiteral("CREATE TABLE library (series_id TEXT, category TEXT)")));
            QVERIFY(q.exec(QStringLiteral("CREATE TABLE music_plays (day TEXT NOT NULL, song TEXT NOT NULL, title TEXT, artist TEXT, "
                                          "cover TEXT, seconds INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, song))")));
            QVERIFY(q.exec(QStringLiteral("INSERT INTO music_plays(day, song, seconds) VALUES('2026-11-02', 'a', 200)")));
            QVERIFY(q.exec(QStringLiteral("PRAGMA user_version = 13")));
            db.close();
        }
        QSqlDatabase::removeDatabase(QStringLiteral("ahead"));
        const auto previous = Database::path();
        int version = 0, index = 0, heard = 0;
        QString problem;
        auto *thread = QThread::create([&] {
            try {
                Database::open(path);
                version = Database::scalar(QStringLiteral("PRAGMA user_version")).toInt();
                index = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM sqlite_master WHERE name = 'downloads_queue'")).toInt();
                heard = Database::scalar(QStringLiteral("SELECT seconds FROM music_plays WHERE song = 'a' AND device = ''")).toInt();
            } catch (const Error &e) {
                problem = e.message();
            }
        });
        thread->start();
        QVERIFY(thread->wait(10000));
        delete thread;
        Database::open(previous);
        QCOMPARE(problem, QString());
        QCOMPARE(version, 18);
        QCOMPARE(index, 1);
        QCOMPARE(heard, 200);
    }
};

QTEST_GUILESS_MAIN(LibraryTests)
#include "tst_library.moc"
