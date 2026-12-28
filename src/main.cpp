#include "app/Account.h"
#include "app/Activity.h"
#include "app/App.h"
#ifdef SCANCORE_HAVE_NATIVE_BROWSER
#include "app/NativeBrowser.h"
#endif
#include "app/Profiler.h"
#include "app/Customize.h"
#include "app/DesktopNotices.h"
#include "app/Downloads.h"
#include "app/Extensions.h"
#include "app/Images.h"
#include "app/Platform.h"
#include "app/MpvPlayer.h"
#include "app/Presence.h"
#include "app/CrashLog.h"
#include "app/HomeWidget.h"
#include "app/KeptSongs.h"
#include "app/Library.h"
#include "app/Notifications.h"
#include "app/Playlists.h"
#include "app/SingleInstance.h"
#include "app/Sync.h"
#include "app/Trackers.h"
#include "app/Translator.h"
#include "app/Updater.h"
#include "core/Cookies.h"
#include "core/Database.h"
#include "core/Profiles.h"
#include "core/Rescue.h"
#include "core/Http.h"
#include "core/ImageCache.h"
#include "core/Parallel.h"
#include "core/Task.h"
#include "core/translation/Languages.h"
#include "extensions/Health.h"
#include "extensions/Manager.h"
#include "sources/Manifest.h"
#include "sources/anime/Registry.h"
#include "sources/catalogue/Catalogue.h"
#include "sources/comics/Registry.h"
#include "sources/local/Local.h"
#include "sources/novels/Registry.h"

#ifdef SCANCORE_HAVE_WEBVIEW
#include <QtWebView/QtWebView>
#endif
// Phones have no Widgets: no tray, and one copy of the app at a time.
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
#define SCANCORE_PHONE
#endif
#ifdef SCANCORE_PHONE
#include <QFileOpenEvent>
#include <QGuiApplication>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QtCore/private/qandroidextras_p.h>
#endif
#else
#include <QApplication>
#include <QMenu>
#include <QSystemTrayIcon>
#endif
#ifdef Q_OS_ANDROID
#include <QtCore/private/qandroidextras_p.h>
#endif
#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#include <dwmapi.h>
#endif
#include <QCryptographicHash>
#if defined(Q_OS_UNIX)
#include <signal.h>
#include <unistd.h>
#endif
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFontDatabase>
#include <QIcon>
#include <QJsonDocument>
#include <QJsonObject>
#include <QOffscreenSurface>
#include <QOpenGLContext>
#include <QOpenGLFunctions>
#include <QPointer>
#include <QSurfaceFormat>
#include <QFontMetrics>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QThreadPool>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QResizeEvent>
#include <QStandardPaths>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QTimer>
#include <QUuid>

#include <cstdio>
#include <cstdlib>
#include <stdexcept>
#include <utility>
#include <QUrl>

#ifdef SCANCORE_HAVE_WEBENGINE
#include <QtWebEngineCore/qtwebenginecoreglobal.h>
#include <QtWebEngineQuick/QtWebEngineQuick>
#endif
#ifdef SCANCORE_HAVE_PDF
#include <QBuffer>
#include <QPdfDocument>
#endif

using namespace sc;

namespace {

void loadFonts() {
    // (Space Grotesk is a file for each weight: out of one file for all of them
    // Windows drew whichever weight it had met first.)
    for (const auto *font : {":/fonts/DMSans.ttf", ":/fonts/DMSans-Italic.ttf", ":/fonts/SpaceGrotesk-Regular.ttf",
                             ":/fonts/SpaceGrotesk-SemiBold.ttf", ":/fonts/SpaceGrotesk-Bold.ttf"})
        QFontDatabase::addApplicationFont(QString::fromLatin1(font));
#ifndef Q_OS_ANDROID
    App::bundledFont(QStringLiteral("Literata"));
    App::bundledFont(QStringLiteral("Selawik"));
#endif
    QFont font(QStringLiteral("DM Sans"));
    font.setPixelSize(14);
    font.setHintingPreference(QFont::PreferNoHinting);
    QGuiApplication::setFont(font);
    // Titles in Korean, Japanese and Chinese need the system's fallback
    // fonts, which the first such title looks up on the interface thread:
    // on a cold start (after an update or a restart) Windows took many
    // seconds there, long enough for a hang report. Looked up here instead,
    // in the background, while the interface loads.
    // (Windows only: elsewhere the fallback fonts are found quickly, and a
    // phone would map its large CJK fonts for nothing.)
#ifdef Q_OS_WIN
    QThreadPool::globalInstance()->start([font] {
        static const QString scripts = QStringLiteral("\uB098 \uD63C\uC790 \u8EE2\u751F\u3057\u305F \u3042\u30AB \u5168\u804C\u6CD5\u5E08 \u0E44\u0E17\u0E22 \u0627\u0644\u0639\u0631\u0628\u064A\u0629 \u0420\u0443\u0441");
        for (const auto weight : {QFont::Normal, QFont::DemiBold}) {
            QFont f = font;
            f.setWeight(weight);
            QFontMetrics(f).horizontalAdvance(scripts);
        }
    });
#endif
}

#if defined(Q_OS_MACOS) || defined(SCANCORE_PHONE)
// Finder opens files (a .sct theme, a comic) with an event, not arguments;
// links SCANCORE answers (scancore://, a repository's one-tap link) come the
// same way on macOS, Android and iOS.
class FileOpenFilter : public QObject {
public:
    using QObject::QObject;
    bool eventFilter(QObject *watched, QEvent *event) override {
        if (event->type() != QEvent::FileOpen)
            return QObject::eventFilter(watched, event);
        const auto *open = static_cast<QFileOpenEvent *>(event);
        const auto target = open->file().isEmpty() ? open->url().toString() : open->file();
        QTimer::singleShot(0, App::instance(), [target] { emit App::instance()->openRequested(target); });
        return true;
    }
};
#endif

#ifdef Q_OS_ANDROID
// Android can replace a visible surface without changing application state.
// Schedule one repaint after exposure, once Qt has processed the event.
class AndroidSurfaceEvents final : public QObject {
public:
    using QObject::QObject;
    quint64 generation = 0;
    bool eventFilter(QObject *object, QEvent *event) override {
        const auto type = event->type();
        if (type != QEvent::Expose && type != QEvent::PlatformSurface && type != QEvent::Resize)
            return false;
        auto *window = qobject_cast<QQuickWindow *>(object);
        if (!window || window->parent())
            return false;
        if (type == QEvent::Resize) {
            const auto *resize = static_cast<QResizeEvent *>(event);
            const auto before = resize->oldSize();
            const auto after = resize->size();
            if (before.isEmpty() || after.isEmpty() ||
                (before.width() > before.height()) == (after.width() > after.height()))
                return false;
            // Time the UI transition independently of stream startup. A swap
            // says nothing about whether the decoder has a video frame yet.
            QElapsedTimer elapsed;
            elapsed.start();
            qDebug() << "Android rotation" << before << "to" << after;
            QObject::connect(window, &QQuickWindow::frameSwapped, window, [elapsed, after] {
                qDebug() << "Android next swap after rotation" << after << elapsed.elapsed() << "ms";
            }, Qt::SingleShotConnection);
        } else if (type == QEvent::PlatformSurface) {
            const auto change = static_cast<QPlatformSurfaceEvent *>(event)->surfaceEventType();
            qDebug() << "Android surface" << change << "generation" << generation;
        } else {
            qDebug() << "Android exposure" << window->isExposed() << "generation" << generation;
            repaint(window, 0);
        }
        return false;
    }
    void repaint(QQuickWindow *window, int delay) {
        QTimer::singleShot(delay, window, [this, window, request = generation] {
            if (request == generation && QGuiApplication::applicationState() == Qt::ApplicationActive &&
                window->isVisible() && window->isExposed())
                window->update();
        });
    }
};

// An Android intent's link (its data), handed to the window as a FileOpen
// event would be on macOS.
class AndroidLinks : public QtAndroidPrivate::NewIntentListener {
public:
    static void open(const QJniObject &intent) {
        if (!intent.isValid())
            return;
        const auto action = intent.callObjectMethod("getAction", "()Ljava/lang/String;").toString();
        if (action != QLatin1String("android.intent.action.VIEW"))
            return;
        const auto data = intent.callObjectMethod("getDataString", "()Ljava/lang/String;").toString();
        if (data.isEmpty())
            return;
        QTimer::singleShot(0, App::instance(), [data] { emit App::instance()->openRequested(data); });
    }
    bool handleNewIntent(JNIEnv *, jobject intent) override {
        open(QJniObject(intent));
        return false;
    }
};
#endif

// PDF pages on this device, drawn as pictures for the comic reader.
void registerPdf() {
#ifdef SCANCORE_HAVE_PDF
    local::setPdfRenderer({[](const QString &path) {
                               QPdfDocument doc;
                               return doc.load(path) == QPdfDocument::Error::None ? doc.pageCount() : 0;
                           },
                           [](const QString &path, int page, int width) -> QByteArray {
                               QPdfDocument doc;
                               if (doc.load(path) != QPdfDocument::Error::None)
                                   return {};
                               const auto size = doc.pagePointSize(page);
                               if (size.isEmpty())
                                   return {};
                               const auto image = doc.render(page, QSize(width, int(width * size.height() / size.width())));
                               QByteArray png;
                               QBuffer buffer(&png);
                               buffer.open(QIODevice::WriteOnly);
                               image.save(&buffer, "PNG");
                               return png;
                           }});
#endif
}

// Before 2.13.0 the app's folders were named in another spelling
// (kOldName): they move to SCANCORE's once, before anything opens them. On
// Windows and macOS, whose file names ignore case, the same folder simply
// carries on. Absolute paths stored under the old data folder are rewritten
// once the database is open (openStorage).
constexpr auto kOldName = "ScanCore";
QString g_movedFrom, g_movedTo;
void moveOldFolders() {
    for (const auto location : {QStandardPaths::AppDataLocation, QStandardPaths::CacheLocation}) {
        const QFileInfo now(QStandardPaths::writableLocation(location));
        const auto old = now.absolutePath() + QLatin1Char('/') + QLatin1String(kOldName);
        if (now.fileName() == QLatin1String(kOldName) || now.exists() || !QFileInfo(old).isDir())
            continue;
        if (QDir().rename(old, now.absoluteFilePath())) {
            qInfo("Moved %s to %s", qPrintable(old), qPrintable(now.absoluteFilePath()));
            if (location == QStandardPaths::AppDataLocation) {
                g_movedFrom = old;
                g_movedTo = now.absoluteFilePath();
            }
        } else {
            qWarning("Could not move %s to %s", qPrintable(old), qPrintable(now.absoluteFilePath()));
        }
    }
}

// Started again by the one before (Customize::restart: a language or a
// profile): that one is quitting, so wait for it to end (10 s at most)
// before the single-instance check would hand this start over to it.
void waitForRestartedFrom() {
    const auto pid = qEnvironmentVariableIntValue("SCANCORE_RESTART_AFTER");
    qunsetenv("SCANCORE_RESTART_AFTER");
    if (pid <= 0)
        return;
#if defined(Q_OS_WIN)
    if (const HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, DWORD(pid))) {
        WaitForSingleObject(process, 10000);
        CloseHandle(process);
    }
#elif defined(Q_OS_UNIX) && !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
    QElapsedTimer waited;
    waited.start();
    while (::kill(pid_t(pid), 0) == 0 && waited.elapsed() < 10000)
        ::usleep(50000);
#endif
}

// Without its library SCANCORE cannot start: it says why, in a window that
// needs nothing of it (its own look comes from the library).
int sayWhyNot(QGuiApplication &app, const QString &why) {
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("why"), why);
    // (Not `title`, `close` or `closing`: a window has those itself.)
    engine.rootContext()->setContextProperty(QStringLiteral("heading"), QObject::tr("SCANCORE could not start"));
    engine.rootContext()->setContextProperty(QStringLiteral("goodbye"), QObject::tr("Close"));
    engine.loadData(R"(
import QtQuick
import QtQuick.Window
Window {
    id: w
    width: 460; height: 260; visible: true; color: "#0b0b0c"; title: "SCANCORE"
    Column {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 420)
        spacing: 14
        Text { width: parent.width; text: heading; color: "#f4f4f5"; font.pixelSize: 20; font.weight: Font.DemiBold; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter }
        Text { width: parent.width; text: why; textFormat: Text.PlainText; color: "#a1a1aa"; font.pixelSize: 14; wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: word.width + 44; height: 42; radius: 21; color: "#f4f4f5"
            Text { id: word; anchors.centerIn: parent; text: goodbye; color: "#0b0b0c"; font.pixelSize: 14; font.weight: Font.DemiBold }
            TapHandler { onTapped: Qt.quit() }
        }
    }
    Item { focus: true; Keys.onPressed: (e) => { if ([Qt.Key_Escape, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Select, Qt.Key_Back].includes(e.key)) Qt.quit() } }
})");
    if (engine.rootObjects().isEmpty())
        return 1;
    app.exec();
    return 1;
}

// The library. One that is damaged is put together again from what can still
// be read and the newest copies (core/Rescue.h), by SCANCORE itself only:
// its background processes leave that to the next real start.
void openLibrary(const QString &db, bool mayRepair) {
    const auto repair = [&] {
        qWarning("The library file is damaged: putting it together again");
        const auto done = rescue::repair(db);
        qWarning("The library is back: %d titles, %d of them from a copy", done.titles, done.copied);
        Database::setPref(QStringLiteral("library.rescued"),
                          QVariantMap{{"titles", done.titles}, {"copied", done.copied}, {"kept", done.kept}});
        // What this device had sent to the account or folder comes back too.
        Database::setPref(QStringLiteral("sync.restoreOwn"), true);
    };
    if (rescue::unfinished(db)) {
        if (!mayRepair)
            throw Error(QStringLiteral("The library is being repaired"));
        return repair();
    }
    if (mayRepair && rescue::suspected(db) && rescue::damaged(db))
        return repair();
    if (mayRepair)
        QFile::remove(db + QStringLiteral(".suspect"));
    try {
        Database::open(db);
        // (Its first pages can be whole when these are not.)
        for (const auto *table : {"prefs", "series", "library", "progress"})
            Database::scalar(QStringLiteral("SELECT rowid FROM %1 ORDER BY rowid DESC LIMIT 1").arg(QLatin1String(table)));
    } catch (const Error &) {
        Database::close();
        if (!mayRepair || !rescue::damaged(db))
            throw;
        repair();
    }
}

void openStorage(bool mayRepair = false) {
    const auto data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const auto cache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    QDir().mkpath(data);
    QDir().mkpath(cache);
    // The profile in use: the first keeps scancore.db in the data folder.
    profiles::load(data);
    const auto db = profiles::databasePath();
    // A backup chosen in Settings is swapped in before anything opens the
    // database.
    const auto pending = db + QStringLiteral(".restore");
    const auto previous = db + QStringLiteral(".previous");
    bool restored = false;
    if (QFile::exists(pending)) {
        const bool replaces = QFile::exists(db);
        // Close the previous library cleanly so committed WAL entries
        // remain in the rollback copy, including after an unclean exit.
        if (QFile::exists(db)) {
            bool ready = false;
            const auto name = QStringLiteral("restore-checkpoint");
            {
                auto old = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), name);
                old.setDatabaseName(db);
                if (old.open()) {
                    QSqlQuery checkpoint(old);
                    ready = checkpoint.exec(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)")) &&
                            checkpoint.next() && checkpoint.value(0).toInt() == 0;
                }
            }
            QSqlDatabase::removeDatabase(name);
            if (!ready || (QFile::exists(previous) && !QFile::remove(previous)) || !QFile::rename(db, previous))
                throw Error(QStringLiteral("Could not preserve the current library. Restore is still pending."));
        }
        if (!QFile::rename(pending, db)) {
            if (QFile::exists(previous))
                QFile::rename(previous, db);
            throw Error(QStringLiteral("Could not put the restored library in place."));
        }
        restored = replaces;
    }
    openLibrary(db, mayRepair);
    if (restored)
        profiles::keepExtensions(previous);
    if (!g_movedFrom.isEmpty()) {
        // Downloads, extensions, covers and settings that named a file in
        // the old folder.
        static const QList<QPair<const char *, const char *>> columns{
            {"downloads", "path"}, {"ext_installed", "path"}, {"series", "cover"}, {"prefs", "value"}, {"series_settings", "value"}};
        for (const auto &[table, column] : columns)
            Database::exec(QStringLiteral("UPDATE %1 SET %2 = REPLACE(%2, ?, ?) WHERE %2 LIKE ?").arg(QLatin1String(table), QLatin1String(column)),
                           {g_movedFrom + QLatin1Char('/'), g_movedTo + QLatin1Char('/'), QStringLiteral("%") + g_movedFrom + QStringLiteral("/%")});
    }
    // Switched from another profile: its extensions come along.
    profiles::carryExtensions();
    CookieJar::shared().load(profiles::cookiesPath());
    // The size chosen in Settings → Storage (it was always 1 GB before).
    const qint64 cacheMb = std::max<qint64>(128, Database::pref(QStringLiteral("setting.imageCacheMB"), ImageCache::kDefaultMb).toLongLong());
    ImageCache::init(cache + QStringLiteral("/images"), cacheMb * 1024 * 1024);
    // Covers kept apart from the cache: the library's and those of the
    // series read lately (Continue reading, History).
    ImageCache::setKeptCovers([] {
        QStringList urls;
        const auto rows = Database::query(QStringLiteral(R"(
            SELECT cover FROM series WHERE cover <> '' AND cover NOT LIKE 'file:%' AND cover NOT LIKE 'content:%' AND
                cover NOT LIKE '/%' AND (
                id IN (SELECT series_id FROM library) OR
                id IN (SELECT series_id FROM progress GROUP BY series_id ORDER BY MAX(updated_at) DESC LIMIT 200)))"));
        for (const auto &row : rows)
            urls.append(row.toMap().value(QStringLiteral("cover")).toString());
        return urls + KeptSongs::covers();
    });
    registerPdf();
#ifdef SCANCORE_MAL_CLIENT_ID
    catalogue::setMalClientId(QStringLiteral(SCANCORE_MAL_CLIENT_ID));
#endif
    Manifest::load(data + QStringLiteral("/manifest.json"));
    QElapsedTimer sourceTimer;
    sourceTimer.start();
    ext::Manager::setStorage(data + QStringLiteral("/extensions"));
    comics::Registry::rebuild();
    novels::Registry::rebuild();
    anime::Registry::rebuild();
    qInfo() << "Source registries ready in" << sourceTimer.elapsed() << "ms";
}

// The video player (libmpv's render API) draws with OpenGL, so the
// interface does too: Linux and Android do already; Windows and macOS would
// pick Direct3D and Metal, so OpenGL is asked for where it works. Without
// it (Windows on ARM, until Microsoft's OpenGL pack is installed), or with
// another graphics API chosen (QSG_RHI_BACKEND), the player draws with the
// processor. With Qt's software renderer anime from extensions cannot play
// and the web players remain.
void chooseGraphicsApi() {
    const auto backend = qEnvironmentVariable("QSG_RHI_BACKEND");
    if (QQuickWindow::sceneGraphBackend() == QLatin1String("software") || QGuiApplication::platformName() == QLatin1String("offscreen")) {
        MpvPlayer::setSceneSupported(false);
        return;
    }
    if (!backend.isEmpty() && backend != QLatin1String("opengl")) {
        MpvPlayer::setSceneOpenGL(false);
        return;
    }
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // Desktop OpenGL where the driver has it: Wayland may otherwise pick
    // OpenGL ES, where mpv's renderer garbles Anime4K's Best networks.
    QSurfaceFormat desktop = QSurfaceFormat::defaultFormat();
    desktop.setRenderableType(QSurfaceFormat::OpenGL);
    QOpenGLContext desktopProbe;
    desktopProbe.setFormat(desktop);
    if (desktopProbe.create() && !desktopProbe.isOpenGLES())
        QSurfaceFormat::setDefaultFormat(desktop);
#endif
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    QOpenGLContext probe;
    if (!probe.create()) {
        qInfo("No OpenGL: the player draws videos with the processor.");
        MpvPlayer::setSceneOpenGL(false);
        return;
    }
#ifdef Q_OS_WIN
    // Without a graphics driver Qt brings an OpenGL of its own that draws
    // with the processor, and mpv's pictures come out torn or black there.
    QOffscreenSurface nowhere;
    nowhere.create();
    if (backend.isEmpty() && probe.makeCurrent(&nowhere)) {
        const QByteArray by(reinterpret_cast<const char *>(probe.functions()->glGetString(GL_RENDERER)));
        probe.doneCurrent();
        if (by.contains("llvmpipe") || by.contains("GDI Generic")) {
            qInfo("OpenGL by %s: the player draws videos with the processor.", by.constData());
            MpvPlayer::setSceneOpenGL(false);
            return;
        }
    }
#endif
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
#endif
}

// Installed, removed, trusted or switched extensions change the sources:
// the registries are rebuilt once a burst of changes settles.
void watchExtensions() {
    static QTimer *rebuild = [] {
        auto *timer = new QTimer(App::instance());
        timer->setSingleShot(true);
        timer->setInterval(150);
        QObject::connect(timer, &QTimer::timeout, App::instance(), [] {
            comics::Registry::rebuild();
            novels::Registry::rebuild();
            anime::Registry::rebuild();
            emit App::instance()->manifestChanged();
            Extensions::instance()->notifyExtensionsChanged();
        });
        return timer;
    }();
    ext::Manager::setChangedCallback([] { QMetaObject::invokeMethod(rebuild, qOverload<>(&QTimer::start)); });
}

#ifdef Q_OS_ANDROID
// Downloads what is queued, then ends the process; with no window. Nothing
// left, or nothing may be downloaded now, for a few seconds.
void downloadQueue(QObject *app) {
    auto *downloads = Downloads::instance();
    auto *idle = new QTimer(app);
    idle->setInterval(6000);
    idle->setSingleShot(true);
    const auto look = [downloads, idle] {
        if (downloads->pending() > 0 && !downloads->paused() && !downloads->waiting())
            idle->stop();
        else if (!idle->isActive())
            idle->start();
    };
    QObject::connect(downloads, &Downloads::changed, idle, look);
    QObject::connect(downloads, &Downloads::policyChanged, idle, look);
    QObject::connect(idle, &QTimer::timeout, app, [] { QCoreApplication::quit(); });
    look();
}

// Android's downloads after SCANCORE was swiped away (DownloadRunner.java).
int runDownloads(int &argc, char **argv) {
    // A binder, so the transfer sees this process end (it waits for that).
    QAndroidService app(argc, argv, [](const QAndroidIntent &) { return new QAndroidBinder; });
    QCoreApplication::setOrganizationName(QStringLiteral("Medium Dev"));
    QCoreApplication::setOrganizationDomain(QStringLiteral("mediumdev.com"));
    QCoreApplication::setApplicationName(QStringLiteral("SCANCORE"));
    QCoreApplication::setApplicationVersion(QStringLiteral(SCANCORE_VERSION));
    App::setWindowless(true);
    try {
        openStorage();
        Extensions::instance()->startHost();
    } catch (const Error &e) {
        qCritical().noquote() << "Downloads:" << e.message();
        return 1;
    }
    // A library check that went on with the queue: one is enough.
    if (Database::pref(QStringLiteral("downloads.inCheck")).toBool()) {
        platform::takeOverDownloads(true);
        Database::setPref(QStringLiteral("downloads.inCheck"), QVariant());
    }
    // Tapped on a notification: before anything else, and while this runs.
    Notifications::carryOut();
    auto *tapped = new QTimer(&app);
    QObject::connect(tapped, &QTimer::timeout, &app, &Notifications::carryOut);
    tapped->start(3000);
    downloadQueue(&app);
    const int code = app.exec();
    CancelScope::cancelAll();
    Extensions::instance()->stopHost();
    CookieJar::shared().save();
    return code;
}

// Android's library check while SCANCORE is closed (LibraryCheckJob.java
// starts LibraryCheckService, which runs main with --library-check in a
// process of its own): storage, extensions and the check, no interface. New
// chapters are noted and notified as when SCANCORE checks; the downloads they
// start get what is left of the job's time, the rest waits for SCANCORE.
int checkLibrary(int &argc, char **argv) {
    // A binder, so the job sees this process end (it waits for that).
    QAndroidService app(argc, argv, [](const QAndroidIntent &) { return new QAndroidBinder; });
    QCoreApplication::setOrganizationName(QStringLiteral("Medium Dev"));
    QCoreApplication::setOrganizationDomain(QStringLiteral("mediumdev.com"));
    QCoreApplication::setApplicationName(QStringLiteral("SCANCORE"));
    QCoreApplication::setApplicationVersion(QStringLiteral(SCANCORE_VERSION));
    App::setWindowless(true);
    try {
        openStorage();
        Extensions::instance()->startHost();
    } catch (const Error &e) {
        qCritical().noquote() << "Library check:" << e.message();
        return 1;
    }
    // Ended a little before Android stops the job (about ten minutes).
    QTimer::singleShot(9 * 60 * 1000, &app, [] {
        qWarning("Library check: out of time");
        CancelScope::cancelAll();
        QCoreApplication::quit();
    });
    Notifications::carryOut();
    auto *task = Library::instance()->checkUpdates(true);
    QObject::connect(task, &Task::changed, &app, [task, &app] {
        if (task->loading())
            return;
        qInfo().noquote() << "Library check:" << (task->ok() ? QJsonDocument::fromVariant(task->result()).toJson(QJsonDocument::Compact)
                                                             : task->error().toUtf8());
        // Notifications are kept from the pool, then shown from here.
        QTimer::singleShot(0, &app, [&app] {
            Task::waitAll(20000);
            QCoreApplication::processEvents();
            if (Database::scalar(QStringLiteral("SELECT 1 FROM downloads WHERE status = 'queued' LIMIT 1")).isNull()) {
                QCoreApplication::quit();
                return;
            }
            Database::setPref(QStringLiteral("downloads.inCheck"), true);
            downloadQueue(&app);
        });
    });
    const int code = app.exec();
    CancelScope::cancelAll();
    Extensions::instance()->stopHost();
    CookieJar::shared().save();
    return code;
}
#endif

} // namespace

// Development hook: SCANCORE_PROFILE=1 logs how long start-up takes, step
// by step, up to the first frame on screen.
static QElapsedTimer g_startClock;
static void startStep(const char *step) {
    if (sc::Profiler::enabled())
        qInfo("start-up: %-22s %5lld ms", step, g_startClock.elapsed());
}

#if defined(Q_OS_ANDROID)
// What main returns, for the process's end (EndProcess below).
static int g_exitCode = 0;
#endif

#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
// The AppImage brings its own Qt, but the session's Qt settings still reach
// it: QML import and plugin paths into the system's Qt, a platform theme
// (qt6ct) or style (kvantum) built against that Qt. The bundled Qt loaded
// those and crashed in Qt Quick before the window appeared (#44). Paths
// outside the image are dropped, and a theme or style the image does not
// carry is left out.
static void keepAppImageQtOwn() {
    const QByteArray appDir = qgetenv("APPDIR");
    if (appDir.isEmpty() || qEnvironmentVariableIsEmpty("APPIMAGE"))
        return;
    for (const char *name : {"QML_IMPORT_PATH", "QML2_IMPORT_PATH", "QT_PLUGIN_PATH", "QT_QPA_PLATFORM_PLUGIN_PATH"}) {
        if (!qEnvironmentVariableIsSet(name))
            continue;
        QByteArrayList inside;
        for (const QByteArray &path : qgetenv(name).split(':'))
            if (path.startsWith(appDir))
                inside.append(path);
        if (inside.isEmpty())
            qunsetenv(name);
        else
            qputenv(name, inside.join(':'));
    }
    // Plugin files are named lib<name>.so or libq<name>.so (libqgtk3.so).
    const auto bundled = [&appDir](const char *folder, const QByteArray &name) {
        const QDir dir(QString::fromLocal8Bit(appDir + "/usr/plugins/" + folder));
        const auto plain = QString::fromLocal8Bit(name);
        return !dir.entryList({QStringLiteral("lib%1*").arg(plain), QStringLiteral("libq%1*").arg(plain)}, QDir::Files).isEmpty();
    };
    if (const QByteArray theme = qgetenv("QT_QPA_PLATFORMTHEME"); !theme.isEmpty() && !bundled("platformthemes", theme))
        qunsetenv("QT_QPA_PLATFORMTHEME");
    if (const QByteArray style = qgetenv("QT_STYLE_OVERRIDE").toLower();
        !style.isEmpty() && style != "fusion" && style != "windows" && !bundled("styles", style))
        qunsetenv("QT_STYLE_OVERRIDE");
}
#endif

int main(int argc, char *argv[]) {
#if defined(Q_OS_ANDROID)
    // Once main returns, Android's render threads (hwuiTask) may still be
    // drawing while the process's static destructors run: they lock a mutex
    // already destroyed and the app aborts (SIGABRT on every exit SCANCORE
    // makes itself). Declared first, so it runs once main's own objects are
    // gone: the process then ends without the static destructors.
    struct EndProcess {
        ~EndProcess() { _exit(g_exitCode); }
    } endProcess;
#endif
    g_startClock.start();
#if defined(Q_OS_ANDROID) && defined(SCANCORE_TEST_HOOKS)
    // The test copy only: files/env.json sets environment variables, to try
    // memory settings without a new build.
    if (QFile env(QStringLiteral("/data/data/com.mediumdev.scancore.test/files/env.json")); env.open(QIODevice::ReadOnly)) {
        const auto values = QJsonDocument::fromJson(env.readAll()).object();
        for (auto it = values.begin(); it != values.end(); ++it)
            qputenv(it.key().toUtf8().constData(), it->toString().toUtf8());
    }
#endif
#if defined(Q_OS_ANDROID)
    for (int i = 1; i < argc; ++i)
        if (qstrcmp(argv[i], "--library-check") == 0)
            return g_exitCode = checkLibrary(argc, argv);
        else if (qstrcmp(argv[i], "--downloads") == 0)
            return g_exitCode = runDownloads(argc, argv);
#endif
    // Where Qt hashes through OpenSSL 3 (Arch's own Qt, for one), every hash
    // loads OpenSSL's default provider and unloads it when done; the last
    // unload frees it while another thread may be using it (decoding the
    // TLS certificates for a request), and the app crashed at startup. A
    // hash kept for the whole run (never destroyed, not even at exit, when
    // worker threads may still be hashing) holds one load, so it is never
    // freed.
    [[maybe_unused]] static const auto *providerHold = new QCryptographicHash(QCryptographicHash::Sha256);
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    keepAppImageQtOwn();
#endif
    // Without a graphics card (Qt's software renderer) the page is drawn on
    // the interface thread: on one of its own, Qt crashes when a shape (a
    // spinner that is done) goes while it is being drawn.
    if (qgetenv("QT_QUICK_BACKEND") == "software" && !qEnvironmentVariableIsSet("QSG_RENDER_LOOP"))
        qputenv("QSG_RENDER_LOOP", "basic");
#if !defined(SCANCORE_PHONE) && QT_VERSION < QT_VERSION_CHECK(6, 11, 3)
    // Qt clears up QML's memory in slices of 5 ms, and before 6.11.3 (and
    // 6.12.1) what a page being built had just made could be thrown away
    // between two of them: empty properties, or a crash (QTBUG-148459). In
    // one go it cannot.
    if (!qEnvironmentVariableIsSet("QV4_GC_TIMELIMIT"))
        qputenv("QV4_GC_TIMELIMIT", "0");
#endif
#ifdef SCANCORE_HAVE_WEBENGINE
#ifdef Q_OS_LINUX
    // Chromium's GPU compositor shares textures with Qt Quick through GBM;
    // where GBM is unavailable it falls back to Vulkan, and some Mesa drivers
    // then crash on import. Compositing the player in software avoids that
    // and video still decodes on the GPU. WebGL took the same Vulkan path
    // and crashed the app in Mesa (Intel with an NVIDIA laptop GPU), and
    // Cloudflare's browser check draws with WebGL, so no Cloudflare site
    // could be passed there; without Vulkan Chromium uses GL, as it does
    // where GBM works. Users can override the flags.
    if (qEnvironmentVariableIsEmpty("QTWEBENGINE_CHROMIUM_FLAGS"))
        qputenv("QTWEBENGINE_CHROMIUM_FLAGS", "--disable-gpu-compositing --disable-features=Vulkan");
    // A global MANGOHUD=1 injects MangoHud's Vulkan layer into Chromium's
    // in-process GPU thread, which then aborts with "free(): invalid
    // pointer" shortly after startup. Set DISABLE_MANGOHUD=0 to keep it.
    if (!qEnvironmentVariableIsSet("DISABLE_MANGOHUD"))
        qputenv("DISABLE_MANGOHUD", "1");
    // Qt's Wayland plugin turns the threaded render loop off for NVIDIA's
    // driver, and on the GUI thread every page load, list refresh or script
    // stalls the animations (Retro's tiles and panoramas stuttered on
    // Linux). Threaded rendering runs fine there (tested under Hyprland and
    // cage, NVIDIA 615); QSG_RENDER_LOOP=basic brings the old one back.
    if (!qEnvironmentVariableIsSet("QSG_RENDER_LOOP") && !qEnvironmentVariableIsSet("QML_BAD_GUI_RENDER_LOOP"))
        qputenv("QSG_RENDER_LOOP", "threaded");
#endif
    QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts);
    QtWebEngineQuick::initialize();
    // The engine's own Chromium version, so sites see one browser (see
    // Http::chromeUserAgent): before anything is requested or the extension
    // host starts with it.
    if (const int major = QByteArray(qWebEngineChromiumVersion()).split('.').value(0).toInt(); major > 0)
        sc::Http::setUserAgent(sc::Http::chromeUserAgent(major));
#endif
#if defined(SCANCORE_HAVE_NATIVE_BROWSER) && defined(Q_OS_WIN)
    // The system's browser engine's own Chromium version (WebView2's), so
    // sites see one browser in its checks and in SCANCORE's requests.
    if (const int major = sc::nativeBrowserVersion().split(QLatin1Char('.')).value(0).toInt(); major > 0)
        sc::Http::setUserAgent(sc::Http::chromeUserAgent(major));
#endif
#ifdef SCANCORE_HAVE_WEBVIEW
#ifdef Q_OS_WIN
    // Let the player start the next episode without a click, as it does in
    // Qt WebEngine and on Android.
    if (qEnvironmentVariableIsEmpty("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS"))
        qputenv("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS", "--autoplay-policy=no-user-gesture-required");
#endif
    QtWebView::initialize();
#endif
    // The one picture all icons share: Qt makes it as large as the window,
    // 32 MB on a phone. Well over a hundred icons fit in this one, 4 MB.
    for (const char *side : {"QSG_ATLAS_WIDTH", "QSG_ATLAS_HEIGHT"})
        if (!qEnvironmentVariableIsSet(side))
            qputenv(side, "1024");
#ifdef Q_OS_ANDROID
    // Qt 6.12 tells a resting finger as a mouse again ten times a second.
    if (!qEnvironmentVariableIsSet("QT_QUICK_FRAME_SYNCHRONOUS_HOVER_INTERVAL"))
        qputenv("QT_QUICK_FRAME_SYNCHRONOUS_HOVER_INTERVAL", "-1");
#endif
#ifdef SCANCORE_PHONE
    // Animations by the clock. Qt moves them a fixed step a frame, for the
    // screen's rate as the app starts: phones that start apps at 60 Hz and
    // go to 120 when asked (App: highRefresh), or change it as they please,
    // then ran every glide at twice its speed, or at 60 steps a second.
    if (!qEnvironmentVariableIsSet("QSG_USE_SIMPLE_ANIMATION_DRIVER"))
        qputenv("QSG_USE_SIMPLE_ANIMATION_DRIVER", "1");
#ifdef Q_OS_ANDROID
    sc::platform::scaleForTv();
#endif
    using Application = QGuiApplication;
#else
    using Application = QApplication;
#endif
    Application app(argc, argv);
    startStep("application");
    sc::platform::setUpTouch();
#if defined(Q_OS_MACOS) || defined(SCANCORE_PHONE)
    app.installEventFilter(new FileOpenFilter(&app));
#endif
    Application::setOrganizationName(QStringLiteral("Medium Dev"));
    Application::setOrganizationDomain(QStringLiteral("mediumdev.com"));
    Application::setApplicationName(QStringLiteral("SCANCORE"));
    Application::setApplicationDisplayName(QStringLiteral("SCANCORE"));
    Application::setApplicationVersion(QStringLiteral(SCANCORE_VERSION));
    // Development hook for testing updates.
    if (qEnvironmentVariableIsSet("SCANCORE_PRETEND_VERSION"))
        Application::setApplicationVersion(qEnvironmentVariable("SCANCORE_PRETEND_VERSION"));
    // Development hook: SCANCORE_TEST_PROFILE=1 keeps every file in Qt's test
    // folders (on Windows %APPDATA%\qttest and %LOCALAPPDATA%\qttest), which
    // XDG_* variables do on Linux, so tests never open the real library.
    const auto testProfile = qEnvironmentVariable("SCANCORE_TEST_PROFILE");
    const auto testId = QUuid::fromString(testProfile);
    if (!testProfile.isEmpty())
        QStandardPaths::setTestModeEnabled(true);
    if (!testId.isNull())
        Application::setApplicationName(QStringLiteral("SCANCORE ") + testId.toString(QUuid::Id128));
    Application::setDesktopFileName(QStringLiteral("com.mediumdev.scancore"));
    if (testId.isNull())
        moveOldFolders();
    // Crash reports (Settings → About), and the recent log they carry.
    sc::crashlog::install();
    // Development hook: SCANCORE_CRASH_TEST=segv|abort|throw crashes on
    // purpose a few seconds after starting, to check the reports.
    if (const auto test = qEnvironmentVariable("SCANCORE_CRASH_TEST"); !test.isEmpty())
        QTimer::singleShot(4000, [test] {
            qWarning("Crash test: %s", qPrintable(test));
            if (test == QLatin1String("abort"))
                qFatal("Crash test");
            if (test == QLatin1String("throw"))
                throw std::runtime_error("crash test");
            volatile int *nowhere = nullptr;
            *nowhere = 1;
        });
    // Development hook, for a test profile: SCANCORE_SLOW_SITES="graphql.anilist.co=6000 api.ani.zip=down"
    // has a site wait that many milliseconds before each answer, or never answer
    // ("down:20": not in the first 20 seconds).
    if (const auto sites = qEnvironmentVariable("SCANCORE_SLOW_SITES"); !sites.isEmpty() && !testId.isNull()) {
        QHash<QString, int> waits, until;
        for (const auto &site : sites.split(QLatin1Char(' '), Qt::SkipEmptyParts)) {
            const auto host = site.section(QLatin1Char('='), 0, 0), how = site.section(QLatin1Char('='), 1);
            waits.insert(host, how.startsWith(QLatin1String("down")) ? -1 : how.toInt());
            if (how.startsWith(QLatin1String("down:")))
                until.insert(host, how.mid(5).toInt());
        }
        QElapsedTimer since;
        since.start();
        sc::Http::setTestHandler([waits, until, since](const sc::Request &request) -> std::optional<sc::Response> {
            int wait = waits.value(request.url.host());
            if (const int seconds = until.value(request.url.host()); seconds > 0 && since.elapsed() > seconds * 1000)
                wait = 0;
            for (int waited = 0; waited < wait && !sc::CancelScope::cancelled(); waited += 50)
                QThread::msleep(50);
            if (wait >= 0)
                return std::nullopt;
            throw sc::Error(QStringLiteral("%1 did not answer").arg(request.url.host()), 503);
        });
    }
    Application::setWindowIcon(QIcon(QStringLiteral(":/branding/scancore.svg")));
#ifndef SCANCORE_PHONE
    QApplication::setQuitOnLastWindowClosed(false);
#endif

#ifndef SCANCORE_PHONE
    // Files and links given on the command line (a theme, for example).
    QStringList openArguments;
    for (const auto &argument : QCoreApplication::arguments().mid(1))
        if (!argument.startsWith(QLatin1Char('-')))
            openArguments.append(QUrl::fromUserInput(argument, QDir::currentPath(), QUrl::AssumeLocalFile).toString());
    // Launching again while SCANCORE runs (in the tray, say) brings that one
    // back instead of starting a second copy on the same library.
    waitForRestartedFrom();
    SingleInstance instance;
    if (instance.forwardToRunning(openArguments))
        return 0;
    instance.listen();
#endif

    QQuickStyle::setStyle(QStringLiteral("Basic"));
    loadFonts();
    startStep("fonts");

    try {
        try {
            openStorage(true);
        } catch (const Error &) {
            // Broken further in than its first look goes: the second one
            // looks at all of it and puts it together again.
            const auto db = sc::profiles::databasePath();
            if (!sc::rescue::suspected(db))
                throw;
            sc::Database::close();
            openStorage(true);
        }
        startStep("storage and sources");
        watchExtensions();
        Extensions::instance()->startHost();
    } catch (const Error &e) {
        qCritical().noquote() << e.message();
        return sayWhyNot(app, e.message());
    }

    startStep("extensions");
    chooseGraphicsApi();
    startStep("graphics");
    MpvPlayer::interpreter = {[](const QString &language) {
                                  auto *translator = Translator::instance();
                                  return translator->textReady() && !translation::sameLanguage(language, translator->target());
                              },
                              [](const QStringList &lines, const QString &language) { return Translator::instance()->texts(lines, language); }};

#ifndef SCANCORE_PHONE
    // A see-through window needs an alpha channel from the start.
    if (Customize::savedThemeIsTranslucent()) {
        Customize::setTranslucentWindow(true);
        QQuickWindow::setDefaultAlphaBuffer(true);
    }
#endif

    Account::instance();
    Activity::instance();
    Sync::instance();
    HomeWidget::instance()->start();
    auto *appState = App::instance();
    // Used by background jobs too: made here, or the first job to need one
    // makes it on its own thread, and the first page to show it ends the app.
    Trackers::instance();
    Playlists::instance();
    Notifications::instance();
    platform::setNoticeTapped(&Notifications::carryOut);
    QTimer::singleShot(0, appState, &Notifications::carryOut);
    startStep("what the pages use");
    Customize::applyLanguage();
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("remote"), new RemoteImageProvider);
    engine.addImageProvider(QStringLiteral("icon"), new IconProvider);
    engine.addImageProvider(QStringLiteral("colorwheel"), new ColorWheelProvider);
    // 2.12.0 called the Retro look "Metro": its settings, the mode and its
    // accents move to their new names once.
    for (const auto &key : appState->settings().keys()) {
        if (!key.startsWith(QLatin1String("metro")))
            continue;
        const auto renamed = QStringLiteral("retro") + key.mid(5);
        if (!appState->settings().contains(renamed))
            appState->setSetting(renamed, appState->settings().value(key));
        Database::query(QStringLiteral("DELETE FROM prefs WHERE key = ?"), {QStringLiteral("setting.") + key});
    }
    if (appState->settings().value(QStringLiteral("uiMode")) == QLatin1String("metro"))
        appState->setSetting(QStringLiteral("uiMode"), QStringLiteral("retro"));
    if (const auto accent = appState->settings().value(QStringLiteral("accent")).toString(); accent.startsWith(QLatin1String("metro-")))
        appState->setSetting(QStringLiteral("accent"), QStringLiteral("retro-") + accent.mid(6));
#ifndef SCANCORE_PHONE
    startStep("engine");
    appState->showAppIcon();
    QSystemTrayIcon tray(QApplication::windowIcon());
    QMenu trayMenu;
    trayMenu.addAction(QStringLiteral("Open SCANCORE"), appState, &App::activateRequested);
    trayMenu.addSeparator();
    trayMenu.addAction(QStringLiteral("Quit"), &app, &QApplication::quit);
    tray.setContextMenu(&trayMenu);
    tray.setToolTip(QStringLiteral("SCANCORE"));
    QObject::connect(&tray, &QSystemTrayIcon::activated, appState, [appState](QSystemTrayIcon::ActivationReason reason) {
        if (reason == QSystemTrayIcon::Trigger)
            emit appState->activateRequested();
    });
    if (QSystemTrayIcon::isSystemTrayAvailable())
        tray.show();
    appState->setTrayIcon(&tray);
#endif

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app, [] { QCoreApplication::exit(1); },
                     Qt::QueuedConnection);
    startStep("before the interface");
#ifdef SCANCORE_TEST_HOOKS
    if (qEnvironmentVariableIsSet("LAB_BLANK"))
        engine.loadData("import QtQuick\nimport QtQuick.Window\nWindow { visible: true; color: '#0c0c0d' }");
    else
#endif
    engine.loadFromModule("Scancore", "Main");
    if (engine.rootObjects().isEmpty())
        return 1;
    startStep("interface created");
    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first())) {
        QObject::connect(window, &QQuickWindow::frameSwapped, window, [] { startStep("first frame"); },
                         Qt::SingleShotConnection);
#ifdef Q_OS_WIN
        // A new window is white until its first frame is drawn, half a second
        // or so: Main.qml leaves it hidden, and it is shown cloaked (there and
        // drawing, but not on screen) until that frame, so it appears as it
        // looks.
        if (!window->isVisible()) {
            const auto hwnd = reinterpret_cast<HWND>(window->winId());
            BOOL cloak = TRUE;
            DwmSetWindowAttribute(hwnd, DWMWA_CLOAK, &cloak, sizeof(cloak));
            const auto uncloak = [hwnd] {
                BOOL off = FALSE;
                DwmSetWindowAttribute(hwnd, DWMWA_CLOAK, &off, sizeof(off));
            };
            QObject::connect(window, &QQuickWindow::frameSwapped, window, uncloak, Qt::SingleShotConnection);
            // Whatever happens to that frame, the window is not kept away.
            QTimer::singleShot(3000, window, uncloak);
            window->setVisible(true);
        }
#endif
        // Development hook: SCANCORE_START {"losesGraphics": true} drops every
        // picture on the graphics chip when the window hides, as a phone short
        // of memory can.
        if (appState->startAction().value(QStringLiteral("losesGraphics")).toBool()) {
            window->setPersistentSceneGraph(false);
            window->setPersistentGraphics(false);
        }
        Profiler::instance()->attach(window);
        QObject::connect(appState, &App::activateRequested, window, [window] {
            if (window->visibility() == QWindow::Hidden || window->visibility() == QWindow::Minimized)
                window->setVisibility(QWindow::Windowed);
            window->show();
            window->raise();
            window->requestActivate();
        });
    }
    // The window decides whether closing hides to the tray; once it is gone
    // there is nothing left to show.
    QObject::connect(engine.rootObjects().first(), &QObject::destroyed, &app, &Application::quit);

#ifndef SCANCORE_PHONE
    // A button on a notification is done where the window is, or is not.
    const auto open = [appState](const QStringList &arguments) {
        QStringList links = arguments;
        links.removeIf([](const QString &link) { return Notifications::pressed(link); });
        if (links.isEmpty() && !arguments.isEmpty())
            return;
        emit appState->activateRequested();
        for (const auto &link : std::as_const(links))
            emit appState->openRequested(link);
    };
    QObject::connect(&instance, &SingleInstance::activated, appState, open);
    desktopnotices::start([open](const QString &link) { open(link.isEmpty() ? QStringList() : QStringList(link)); });
    platform::setNotifier(&desktopnotices::show);
    QTimer::singleShot(0, appState, [appState, openArguments] {
        for (const auto &argument : openArguments)
            if (!Notifications::pressed(argument))
                emit appState->openRequested(argument);
    });
#elif defined(Q_OS_ANDROID)
    // SCANCORE keeps running once it leaves the screen
    // (android.app.background_running), but Android takes its windows'
    // surfaces away, and Qt's Android plugin may still count a window as on
    // screen then (a layout or insets change exposes it again). Its render
    // thread then asks Android for a new surface and waits for one, which a
    // stopped activity never gets; coming back, the interface waited on that
    // thread for good (#46: no answer after being minimized a while). The
    // windows are hidden while SCANCORE is in the background, so nothing
    // draws there, and shown again as they were when it comes back. From
    // the pause on (Inactive, which Qt sets only in onPause, never for the
    // notification shade or split screen): the surface goes soon after,
    // and a frame drawn without it while the keyboard was being put away
    // aborted the app (QTBUG-141579).
    // Starting up passes through Inactive too, before the first Active:
    // nothing to hide then.
    auto *surfaces = new AndroidSurfaceEvents(&app);
    app.installEventFilter(surfaces);
    QObject::connect(&app, &QGuiApplication::applicationStateChanged, surfaces,
                     [surfaces, started = QGuiApplication::applicationState() == Qt::ApplicationActive](Qt::ApplicationState state) mutable {
        // A link opened while SCANCORE is in front pauses and resumes it at
        // once, and the resume can be told from within the pause: heard in
        // the wrong order, the windows were hidden with nothing left to show
        // them again (a frozen page).
        if (state != QGuiApplication::applicationState())
            return;
        ++surfaces->generation;
        qDebug() << "Android application" << state << "generation" << surfaces->generation;
        static QList<std::pair<QPointer<QQuickWindow>, QWindow::Visibility>> away;
        if (state == Qt::ApplicationActive)
            started = true;
        // An episode's small window is SCANCORE's own, shown while Android
        // counts it as paused; off the screen altogether it is closed.
        auto *self = App::instance();
        if (state == Qt::ApplicationInactive && self->pipReady())
            return;
        if (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden)
            self->pipOver();
        if (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden || (state == Qt::ApplicationInactive && started)) {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *window : windows) {
                auto *quick = qobject_cast<QQuickWindow *>(window);
                if (!quick || !quick->isVisible())
                    continue;
                away.append({quick, quick->visibility()});
                quick->hide();
            }
        } else if (state == Qt::ApplicationActive) {
            const auto windows = std::exchange(away, {});
            for (const auto &[window, visibility] : windows) {
                if (!window)
                    continue;
                window->setVisibility(visibility);
                // The first frame back can come while Android is still
                // handing the window its surface, and draw only the window's
                // colour; a still page then asks for no other (the Glass look
                // came back blank until it was left again). A few more frames
                // over the next moments put the page back.
                for (const int ms : {120, 500, 1500})
                    surfaces->repaint(window, ms);
            }
        }
    });
    // Links SCANCORE answers (a repository's one-tap aniyomi:// link,
    // scancore://): Qt hands Android's VIEW intents to native listeners,
    // never as a FileOpen event, so they were dropped. The one that
    // started the app, and each one sent while it runs.
    static AndroidLinks links;
    QtAndroidPrivate::registerNewIntentListener(&links);
    QTimer::singleShot(0, appState, [] {
        const QJniObject activity = QNativeInterface::QAndroidApplication::context();
        if (activity.isValid())
            AndroidLinks::open(activity.callObjectMethod("getIntent", "()Landroid/content/Intent;"));
    });
#endif

    Presence::instance();
    appState->startBackgroundWork();
    Updater::instance()->startAutomatic();

    // A hang (the interface not answering, or quitting taking too long)
    // leaves a report like a crash. First, so it sees quitting start.
    sc::crashlog::watchHangs();
    // Every wait here is bounded: an installer updating SCANCORE (Windows'
    // Restart Manager) and the system shutting down wait for the process
    // to end.
    static bool workLeft = false;
    QObject::connect(&app, &Application::aboutToQuit, [] {
        CancelScope::cancelAll();
        Extensions::instance()->stopHost();
        const QDeadlineTimer until(3000);
        workLeft = !Task::finishAll(3000);
        // (Covers and pages being loaded, searches over many sources.)
        workLeft |= !finishPools(int(std::max<qint64>(until.remainingTime(), 200)));
        ext::health::flush();
        workLeft |= !Database::finish(200);
        closeConnections();
        CookieJar::shared().save();
    });
    const int code = app.exec();
#if defined(Q_OS_ANDROID)
    g_exitCode = code;
#endif
    // If tearing down hangs, the hang watcher ends the process with it.
    sc::crashlog::setExitCode(code);
    // Work still running (a site that never answers) would meet the
    // database and Qt torn down under it: end here, everything is saved.
    if ((workLeft && !(Task::waitAll(0) && Database::finish(0))) || !finishPools(0)) {
        qWarning("Quitting with work still running");
        std::fflush(nullptr);
        std::_Exit(code);
    }
    return code;
}
