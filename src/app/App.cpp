#include "SourceFilter.h"
#include "App.h"
#include "BubbleShape.h"
#include "core/QuietSites.h"
#include "KeepAwake.h"

#include "WebBridge.h"
#include "Images.h"
#include "Announcements.h"
#include "SiteNotifications.h"
#include "SoundFocus.h"
#include "Downloads.h"
#include "CrashLog.h"
#include "Library.h"
#include "OwnVideos.h"
#include "Sync.h"
#include "SignInPages.h"
#include "Touch.h"
#include "Live.h"
#include "Extensions.h"
#include "Notifications.h"
#include "Platform.h"
#include "Profiler.h"
#include "core/Cookies.h"
#include "core/Database.h"
#include "core/Profiles.h"
#include "core/Rescue.h"
#include "Profiles.h"
#include "sources/catalogue/Tmdb.h"
#include "core/Http.h"
#include "core/ImageCache.h"
#include "core/StreamRelay.h"
#include "core/SyncExport.h"
#include "extensions/ExtensionSource.h"
#include "extensions/Health.h"
#include "extensions/LineHost.h"
#include "extensions/Manager.h"
#include "core/Task.h"
#include "core/Text.h"
#include "sources/Manifest.h"
#include "sources/anime/Registry.h"
#include "sources/comics/Registry.h"
#include "sources/local/Local.h"
#include "sources/local/LocalSources.h"
#include "sources/novels/Registry.h"

#include <QObject>
#include <QFontDatabase>
#include <QJSValue>
#include <QRegularExpression>
#include <QSet>
#include <QTimer>

#include <algorithm>
#include <utility>
#include <array>
#include <QUrlQuery>
#include <QNetworkInformation>
#include <QClipboard>
#include <QSaveFile>
#include <QScopeGuard>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QCryptographicHash>
#include <QTemporaryDir>
#include <QFileInfo>
#include <QUuid>
#include <QImageReader>
#include <QBuffer>
#include <QDateTime>
#include <QHash>
#include <QDesktopServices>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QGuiApplication>
#include <QInputMethod>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkCookie>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QKeyEvent>
#include <QThreadPool>
#include <QQmlExpression>
#include <QQmlPropertyMap>
#include <QQmlContext>
#include <memory>
#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif
#include <QStandardPaths>
#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QtCore/private/qandroidextras_p.h>
#elif !defined(Q_OS_IOS)
#include <QApplication>
#include <QPainter>
#include <QSystemTrayIcon>
#endif
#include <QVersionNumber>

namespace sc {

namespace {

const QVariantMap kDefaults{
    {"theme", "dark"},
    {"accent", "mono"},
    // A computer's icon (App.appIcon); a phone keeps its own.
    {"appIcon", "black"},
    {"reducedMotion", false},
    // E-ink screens: black and white, no motion, a flash on comic page
    // turns (einkFlash), novels paged by taps.
    {"eink", false},
    {"einkFlash", true},
    // "strip", "paged", or "auto": as each comic is drawn (ComicReader).
    {"readerMode", "auto"},
    {"readerWidth", 820},
    {"readerWidthPercent", 0},
    {"animeCardStatus", true},
    // A show's family by release, or as its "story" goes.
    {"watchOrder", "release"},
    {"wtrBookmark", ""},
    {"readerGap", 0},
    {"readerDirection", "ltr"},
    {"readerSpread", "single"},
    {"readerFirstAlone", true},
    {"readerCrop", false},
    // true (always), "controls" (only with the reader's controls) or false.
    {"readerProgressBar", true},
    // Its width in pixels: 3, 6 or 10.
    {"readerProgressWidth", 3},
    // The vertical strip's scroll bar.
    {"readerStripBar", true},
    // Its colours: pages not read yet, pages read, the page you are on.
    {"readerRailUnread", "#e4e4e7"},
    {"readerRailRead", "#8b8b94"},
    {"readerRailCurrent", "#000000"},
    // Its look ("segments", "line", "floating"), edge ("left", "right",
    // "bottom") and strength (0.3 see-through to 1 solid).
    {"readerProgressLook", "segments"},
    // Anime opened from AniList or MyAnimeList play from: "extensions" (the
    // ones in animeMatchSources, all when empty) or "ask".
    {"animeTrackerPlayer", "extensions"},
    {"animeMatchSources", QStringList()},
    // The source asked first, alone, by kind (comic, novel, anime, series,
    // movie): what it has opens without a question.
    {"defaultSources", QVariantMap()},
    // Episodes of a source's shows are named by "anilist" (and TMDB) or as
    // the "source" has them.
    {"sourceEpisodeNames", "anilist"},
    {"readerProgressEdge", "left"},
    {"readerProgressOpacity", 0.85},
    // Readers open in full screen (their full screen button sets it).
    {"readerFullscreen", false},
    {"novelFont", "Literata"},
    {"novelSize", 19},
    {"novelLineHeight", 1.5},
    {"novelWidth", 720},
    {"novelTheme", "app"},
    {"novelJustify", false},
    // More of the novel reader's typography and look.
    {"novelWeight", 400},
    {"novelParagraphSpacing", 0.9},
    {"novelIndent", false},
    {"novelMargin", 32},
    {"novelDim", 0},
    {"novelTapPages", false},
    {"novelVolumeKeys", false},
    {"novelCustomBg", "#1b1a17"},
    {"novelCustomText", "#e6dfd2"},
    {"novelAutoScrollSpeed", 40},
    // Reading aloud (Speech): voice id, speed and pitch multipliers, go on
    // to the next chapter, keep the spoken paragraph on screen.
    {"ttsVoice", ""},
    {"ttsRate", 1},
    {"ttsPitch", 1},
    {"ttsContinue", true},
    {"ttsFollow", true},
    // Names said another way than they are written: [{word, said}].
    {"ttsWords", QVariantList()},
    {"autoNext", true},
    // The video player's volume (0-130) and speed, kept between episodes.
    {"playerVolume", 100},
    // The player's subtitles (size, outline, colour, a box behind them) and
    // Anime4K sharpening (off, fast, hq).
    {"subtitleScale", 1.0},
    {"subtitleOutline", 3},
    {"subtitleColor", "#ffffff"},
    {"subtitleBox", false},
    {"animeSharpen", "off"},
    // The viewer's own mpv shaders on computers (their files; animeSharpen
    // "own"), and dark scenes without steps between their shades.
    {"playerShaders", QVariantList()},
    {"playerSmooth", false},
    // So many times as loud as the video is.
    {"playerBoost", 1},
    {"playerVoices", false},
    {"playerAdapt", true},
    {"playerAskScore", true},
    {"mobileQuality", -1}, // -1: animeQuality there too
    // Android's video decoding: "copy" (MediaCodec, frames copied back),
    // "direct" (into OpenGL; faster, froze on some phones), "off", or
    // "auto": direct on a TV, copy on a phone.
    {"playerHwdec", "auto"},
    {"playerSpeed", 1},
    // Faster and slower in steps of 0.05 as well.
    {"playerFineSpeed", false},
    // How the picture fills the player (fit, crop, stretch, original) and
    // the phone gestures in full screen (NativePlayer.qml).
    {"playerFit", "fit"},
    {"playerSwipes", true},
    {"playerHoldSeek", false},
    // Held upright: the volume and brightness bar at the side, across from
    // the finger, instead of at the top.
    {"playerSideLevels", false},
    {"playerDoubleTapSeek", true},
    {"playerPip", true},
    {"playerHoldSpeed", true},
    // The player's buttons as the user has them: {left, right, top: their
    // order, off: the hidden ones} (VideoPrefs.buttons).
    {"playerButtons", QVariantMap()},
    {"autoSkip", false},
    {"autoSkipEndings", false},
    // The next episode is never a filler, in every show.
    {"skipFiller", false},
    // What plays first: a picture height (0 for the best) and the audio
    // (VideoPrefs.languages: "" for the source's choice, "ja", "en", …).
    {"animeQuality", 0},
    {"animeAudio", ""},
    // The subtitles picked last in the player, by name ("English [CC]"),
    // or "off"; "" for the system's language (MpvPlayer.subtitleChoice).
    {"subtitleChoice", ""},
    // The language of the second subtitles; "" for none.
    {"subtitleSecond", ""},
    // Subtitles in another language than the reader's are translated.
    {"subtitleTranslate", false},
    {"libraryCheckHours", 2},
    // Which saved series the check looks at, and when it runs by itself.
    {"updateLists", QVariantList{"reading", "planned", "paused", "completed"}},
    {"updateSkipFinished", true},
    {"updateSkipUnread", false},
    {"updateSkipNotStarted", false},
    // Checks by themselves skip series not due a chapter yet (as Mihon).
    {"updateSkipNotDue", true},
    {"updateOnlyUnmetered", false},
    {"updateOnlyCharging", false},
    // New chapters of series on these lists download by themselves.
    {"autoDownloadLists", QVariantList{}},
    // The same for episodes, whose voice may be another than the player's
    // ("": as there), and how high any downloaded video is (0: as the source
    // has it, streams up to 1080).
    {"autoDownloadEpisodeLists", QVariantList{}},
    {"autoDownloadAudio", QString()},
    {"downloadHeight", 0},
    // A downloaded chapter is deleted once read, but for the last few.
    {"deleteAfterRead", false},
    {"keepFinished", 1},
    // How many download side by side (1 to 5), and how fast all of them may
    // go together, in MB a second (0: no limit).
    {"downloadsAtOnce", 3},
    {"downloadSpeed", 0},
    // What the shows whose next episodes stay downloaded may take together.
    {"keptEpisodesGB", 5},
    // Comic reader: colour filter, wide pages, taps and volume keys (the
    // reader's own settings may keep them per series).
    {"readerBrightness", 1},
    {"readerWarmth", 0},
    {"readerGrey", false},
    {"readerInvert", false},
    {"readerSplitWide", false},
    // "sides", "lshape", "kindle", "edge" or "off"; flipped by
    // readerTapInvert ("none", "horizontal", "vertical", "both").
    {"readerTapZones", "sides"},
    {"readerTapInvert", "none"},
    // Tap zones in the vertical strip too (on touch screens).
    {"readerStripTaps", false},
    {"readerVolumeKeys", false},
    {"readerBubbles", true},
    // The readers' settings under a name, [{id, name, media, prefs}], and
    // the one each kind of comic uses, {strip: id, paged: id} (ReadingPreset).
    {"readerPresets", QVariantList()},
    {"readerPresetFor", QVariantMap()},
    // Privacy: incognito (nothing recorded) and when the app lock asks
    // again (minutes away, or -1 for only at start; see Lock).
    {"incognito", false},
    {"lockAfter", 1},
    {"lockBiometric", true},
    {"notifyUpdates", true},
    {"notifyDigest", false},
    {"showNsfwSources", false},
    {"chapterThumbnails", false},
    {"localFolders", QVariantList()},
    {"videoFolders", QVariantList()},
    // Own videos named as shows are: looked up for covers, names and tracking.
    {"matchVideos", true},
    {"audiobookFolders", QVariantList()},
    {"comicDownloadFolder", QString()},
    {"animeDownloadFolder", QString()},
    {"comicDownloadFormat", QStringLiteral("cbz")},
    {"imageCacheMB", ImageCache::kDefaultMb},
    {"closeToTray", false},
    // Android: the one-time question about battery optimisation was asked.
    {"batteryAsked", false},
    {"notificationsAsked", false},
    // Announcements from scancore.onl in the notification area.
    {"announcements", true},
    {"checkAppUpdates", true},
    {"sidebarCollapsed", false},
    // The year whose Wrapped banner on Home was closed (December to 7 January).
    {"wrappedDismissed", 0},
    {"comicSource", "all"},
    // The library: which media, category ("all", "favourites" or one of
    // Router.libraryCategories) and view (grid, compact, list).
    {"libraryMedia", "comic"},
    {"libraryCategory", "all"},
    // Lists whose series stay out of All (shown under their own chip only).
    {"libraryOutOfAll", QVariantList()},
    {"libraryView", "grid"},
    {"anonymousPosts", false},
    {"coverSize", "default"},
    // The top of a comic's or a novel's page: "corner", "depth", "middle" or "cover".
    {"detailsLook", "corner"},
    {"libraryCoverSize_comic", "inherit"},
    {"libraryCoverSize_novel", "inherit"},
    {"libraryCoverSize_anime", "inherit"},
    // A series' chapters: one list ("list") or ten a page ("pages").
    {"chapterList", "list"},
    // The screen stays on while a reader is open.
    {"readerKeepAwake", true},
    // Phones and tablets: the comic and the novel reader on their side.
    {"readerLandscape", false},
    {"novelLandscape", false},
    {"librarySort", "updates"},
    // Lists sorted their own way: {media: sort, "media/list": sort}.
    {"librarySorts", QVariantMap()},
    {"tvLibrarySorts", QVariantMap()},
    // Library filters: "" (off), "only" or "not".
    {"libraryDownloaded", ""},
    {"libraryUnread", ""},
    // The rest of them, {media: rules} (Library.sift and "langs").
    {"libraryFilters", QVariantMap()},
    // Filters kept under a name, as chips beside the lists: [{id, name,
    // media, category, downloaded, unread, rules}].
    {"libraryViews", QVariantList()},
    // The list a series goes on when it is added to the library.
    {"newSeriesList", "reading"},
    {"comickCatalog", true},
    // The tracker catalogue each page browses and searches: comick,
    // anilist, mal or none (novels: anilist, mal or none).
    {"catalogComic", "comick"},
    {"catalogNovel", "anilist"},
    // What finishing a chapter or an episode is told to trackers of:
    // "all", "linked" (only series linked to one) or "none".
    {"trackerUpdates", "all"},
    // Progress made elsewhere comes back from them.
    {"trackerPull", false},
    // Anime: anilist or mal (the Anime page's shelves).
    {"catalogAnime", "anilist"},
    // Content language "All sources" searches; empty for every language.
    {"sourceLanguages", ""},
    {"englishOnlySources", false},
    {"hiddenSources", QVariantMap()},
    {"onboarded", false},
    {"autoUpdate", true},
    // Extension updates signed with a trusted key install by themselves.
    {"autoUpdateExtensions", true},
    {"scrollSpeed", 1},
    // How long a fling glides (Motion.flickDeceleration).
    {"flingGlide", "default"},
    // Android: draw at the screen's fastest refresh rate (Platform).
    {"highRefresh", true},
    // For a slow device, all in one: no motion, no glass, fewer pages ahead
    // and 60 pictures a second. The settings for each stay as they are.
    {"lighter", false},
    {"novelSource", "all"},
    // How each page searches: "catalogue" (the page's catalogue: Comick,
    // AniList, MyAnimeList; a title opens on your sources), "global" (every
    // source that is on) or "picked" (the sources in ...SearchPicks).
    {"comicSearch", "catalogue"},
    {"novelSearch", "catalogue"},
    {"animeSearch", "catalogue"},
    {"pinnedComicQueries", QVariantList()},
    {"pinnedNovelQueries", QVariantList()},
    {"comicSearchPicks", QVariantList()},
    {"novelSearchPicks", QVariantList()},
    {"animeSearchPicks", QVariantList()},
    {"videoSection", QStringLiteral("anime")},
    // What it is about when not anime alone: "all", "tv" or "movie".
    {"showsKind", QStringLiteral("all")},
    // Several sources' results: a row per source ("sources") or one grid
    // ("mixed").
    {"searchResults", "sources"},
    // The extensions last picked in Read from (JSON lists of source keys):
    // kept between launches, and asked first.
    {"readFromExtensions.comic", "[]"},
    {"readFromExtensions.novel", "[]"},
    // The welcome's last covers ({comics, anime}: addresses), shown at once
    // the next time it opens.
    {"welcomeCovers", QVariantMap()},
};

} // namespace

namespace {
bool g_windowless = false;
}

void App::setWindowless(bool on) { g_windowless = on; }
bool App::windowless() { return g_windowless; }

// Development hook: SCANCORE_START {"script": [{"at": ms, "key": "Down"},
// {"at": ms, "shot": "/path.png"}, {"at": ms, "quit": true}]}: keys as a
// remote sends them and the window's frames, at times after the window's
// first frame (tests of the TV interface).
static void runStartSteps(QObject *owner, const QVariantList &script);
static void runStartScript(QObject *owner, const QVariantList &script) {
    auto *poll = new QTimer(owner);
    poll->setInterval(20);
    QObject::connect(poll, &QTimer::timeout, owner, [owner, poll, script] {
        for (auto *w : QGuiApplication::topLevelWindows()) {
            auto *quick = qobject_cast<QQuickWindow *>(w);
            if (!quick || !quick->isVisible())
                continue;
            poll->stop();
            poll->deleteLater();
            // (Frames come quicker than the queue is read: once, not each.)
            QObject::connect(quick, &QQuickWindow::frameSwapped, owner, [owner, script] { runStartSteps(owner, script); },
                             Qt::ConnectionType(Qt::QueuedConnection | Qt::SingleShotConnection));
            return;
        }
    });
    poll->start();
}
static void runStartSteps(QObject *owner, const QVariantList &script) {
    static const QHash<QString, int> names{
        {"Left", Qt::Key_Left}, {"Right", Qt::Key_Right}, {"Up", Qt::Key_Up}, {"Down", Qt::Key_Down},
        {"Select", Qt::Key_Return}, {"Return", Qt::Key_Return}, {"Escape", Qt::Key_Escape},
        {"Back", Qt::Key_Back}, {"Backspace", Qt::Key_Backspace}, {"Space", Qt::Key_Space}};
    for (const auto &stepValue : script) {
        const auto step = stepValue.toMap();
        QTimer::singleShot(step.value(QStringLiteral("at")).toInt(), Qt::PreciseTimer, owner, [step] {
            QQuickWindow *window = nullptr;
            for (auto *w : QGuiApplication::topLevelWindows())
                if (auto *quick = qobject_cast<QQuickWindow *>(w); quick && quick->isVisible())
                    window = quick;
            if (!window)
                return;
            if (step.contains(QStringLiteral("shot"))) {
                // Saved off the interface thread: a large PNG takes seconds,
                // which would hold up the steps after it.
                QThreadPool::globalInstance()->start([image = window->grabWindow(), path = step.value(QStringLiteral("shot")).toString()] { image.save(path, "PNG", 90); });
            } else if (step.contains(QStringLiteral("key"))) {
                const auto name = step.value(QStringLiteral("key")).toString();
                const int key = names.value(name, name.size() == 1 ? name.at(0).toUpper().unicode() : 0);
                const auto text = name.size() == 1 ? name : QString();
                QKeyEvent press(QEvent::KeyPress, key, Qt::NoModifier, text);
                QKeyEvent release(QEvent::KeyRelease, key, Qt::NoModifier, text);
                QCoreApplication::sendEvent(window, &press);
                QCoreApplication::sendEvent(window, &release);
            } else if (step.contains(QStringLiteral("eval"))) {
                // A QML expression in the window's scope, its value logged.
                const auto expression = step.value(QStringLiteral("eval")).toString();
                QQmlExpression evaluate(qmlContext(window), window, expression);
                const auto value = evaluate.evaluate();
                qWarning().noquote() << "EVAL" << expression << "=>"
                                     << QJsonDocument::fromVariant(QVariantList{value.metaType() == QMetaType::fromType<QJSValue>() ? value.value<QJSValue>().toVariant() : value}).toJson(QJsonDocument::Compact)
                                     << (evaluate.hasError() ? evaluate.error().toString() : QString());
            } else if (step.contains(QStringLiteral("prop"))) {
                window->setProperty(step.value(QStringLiteral("prop")).toString().toUtf8().constData(), step.value(QStringLiteral("value")));
            } else if (step.value(QStringLiteral("quit")).toBool()) {
                QThreadPool::globalInstance()->waitForDone(10000);
                QCoreApplication::quit();
            }
        });
    }
}

bool App::severalFingers() { return touch::fingers().several; }
bool App::idleFinger() { return touch::fingers().idle; }

App::App(QObject *parent) : QObject(parent) {
    if (const auto script = startAction().value(QStringLiteral("script")).toList(); !script.isEmpty())
        runStartScript(this, script);
    const auto fastest = [this] { return m_settings.value(QStringLiteral("highRefresh"), true).toBool() && !m_settings.value(QStringLiteral("lighter")).toBool(); };
    const auto flings = [this] {
        const auto on = [this](const char *key) { return m_settings.value(QLatin1String(key)).toBool(); };
        const auto glide = m_settings.value(QStringLiteral("flingGlide")).toString();
        touch::setFriction(on("reducedMotion") || on("lighter") || on("eink") ? 0 : glide == QLatin1String("short") ? 0.022 : glide == QLatin1String("long") ? 0.010 : 0.015);
    };
    connect(this, &App::settingsChanged, this, flings);
    touch::whenFingersChange(this, [this] { emit fingersChanged(); });
    QTimer::singleShot(0, this, flings);
    // Settings restored before the event loop runs are not changes.
    QTimer::singleShot(0, this, [this, fastest] {
        m_running = true;
        if (!g_windowless)
            platform::setFastestRefresh(fastest());
    });
    // Qt's surface can come a moment after the window: ask again for it.
    if (!g_windowless)
        QTimer::singleShot(2500, this, [fastest] { platform::setFastestRefresh(fastest()); });
    // Everything stored, in one read: the defaults' own and those that
    // Settings pages add (text and cover size, the start page and others).
    m_settings = kDefaults;
    const auto stored = Database::prefs(QStringLiteral("setting."));
    for (auto it = stored.begin(); it != stored.end(); ++it)
        m_settings.insert(it.key(), it.value());
    // Before 2.0 the only catalogue was Comick's, switched by comickCatalog.
    if (!stored.contains(QStringLiteral("catalogComic")) && m_settings.value("comickCatalog") == false)
        m_settings.insert(QStringLiteral("catalogComic"), QStringLiteral("none"));
    // A profile kept from adult titles never sees adult sources, whatever
    // was set before; a kids' one sees family films and series alone.
    if (Profiles::instance()->restricted()) {
        m_settings.insert(QStringLiteral("showNsfwSources"), false);
        Database::setPref(QStringLiteral("setting.showNsfwSources"), false);
    }
    auto *live = new QQmlPropertyMap(this);
    live->insert(QVariantHash(m_settings.begin(), m_settings.end()));
    m_live = live;
    catalogue::tmdb::setFamilyOnly(Profiles::instance()->maturity() == profiles::Kids);
    profiles::setAskByDefault(platform::isTv());
    if (platform::isTv())
        video::StreamRelay::songLines = 1080;
    // The network's kind (metered, cellular) for "only on Wi-Fi" checks.
    QNetworkInformation::loadDefaultBackend();
    // Without a network no source is to blame.
    if (auto *network = QNetworkInformation::instance()) {
        ext::health::setOffline(offline());
        connect(network, &QNetworkInformation::reachabilityChanged, this, [this] { ext::health::setOffline(offline()); });
        connect(network, &QNetworkInformation::isMeteredChanged, this, &App::meteredChanged);
        connect(network, &QNetworkInformation::transportMediumChanged, this, &App::meteredChanged);
    }
    m_libraryTimer.setSingleShot(false);
    connect(&m_libraryTimer, &QTimer::timeout, this, [this] {
        const int hours = m_settings.value(QStringLiteral("libraryCheckHours")).toInt();
        if (hours <= 0)
            return;
        const auto last = Database::pref(QStringLiteral("library.lastAutoCheck"), 0).toLongLong();
        const auto elapsed = Database::now() - last;
        if (elapsed >= 0 && elapsed < hours * 3600) {
            m_libraryTimer.start(int(hours * 3600 - elapsed) * 1000);
            return;
        }
        m_libraryTimer.start(hours * 3600 * 1000);
        Library::instance()->checkUpdates(true);
    });
#ifdef Q_OS_ANDROID
    Http::setCheckAgent(platform::webViewAgent);
#endif
    platform::setSiteCheckDone([this](const QString &url) { emit siteChecked(url); });
    connect(this, &App::siteChecked, this, [this](const QString &url) { answerReader(url, true); });
    setClearanceSeen([this](const QString &domain) { emit siteCleared(domain); });
    // Browser checks the desktop extension host asks SCANCORE to pass in a
    // page nobody sees (Android's host has its own web view).
    ext::LineHost::setAskHandler([this](const QString &method, const QJsonObject &params, ext::LineHost::Answer answer) {
        if (method == QLatin1String("readerBrowserCheck")) {
            QMetaObject::invokeMethod(
                this, [this, url = params.value(QStringLiteral("url")).toString(), answer = std::move(answer)] { askReader(url, answer); },
                Qt::QueuedConnection);
            return;
        }
        if (method != QLatin1String("solveBrowserCheck"))
            return answer(QJsonValue());
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [params, answer = std::move(answer)] {
                solveBrowserCheck(QUrl(params.value(QStringLiteral("url")).toString()), params.value(QStringLiteral("userAgent")).toString(),
                                  params.value(QStringLiteral("headers")).toObject(),
                                  [answer](const QJsonArray &cookies) { answer(QJsonObject{{"cookies", cookies}}); });
            },
            Qt::QueuedConnection);
    });
    platform::setWebPlayerPrepared([this] { emit webPlayerPrepared(); });
    platform::setVolumeKeyPressed([this](bool down) { emit volumeKey(down); });
    if (!g_windowless)
        platform::setPipHeard(
            [this](bool on) {
                m_pipReady = m_pipReady && on;
                if (m_pip == on)
                    return;
                m_pip = on;
                emit pipChanged();
            },
            [this](int seconds) { emit pipPressed(seconds); });
    platform::setBackSwiped([this](int state, double progress, bool fromRight) { emit backSwiped(state, progress, fromRight); });
    // The keyboard's state, queued so nothing runs inside the system's
    // keyboard callback (see keyboardVisible).
    if (!g_windowless)
        if (auto *im = QGuiApplication::inputMethod()) {
#ifdef Q_OS_ANDROID
            // The window neither pans nor resizes for the keyboard, so Qt does
            // not measure it: asked of the system while it is up (it slides in,
            // and changes height for emoji or a clipboard strip).
            auto *measure = new QTimer(this);
            measure->setInterval(50);
#endif
            const auto follow = [this, im
#ifdef Q_OS_ANDROID
                                 , measure
#endif
            ] {
                const bool visible = im->isVisible();
#ifdef Q_OS_ANDROID
                const auto rect = visible ? platform::keyboardRect() : QRectF();
                if (visible && !measure->isActive())
                    measure->start();
                else if (!visible && rect.isEmpty())
                    measure->stop();
#else
                const auto rect = im->keyboardRectangle();
#endif
                if (visible == m_keyboardVisible && rect == m_keyboardRect)
                    return;
                m_keyboardVisible = visible;
                m_keyboardRect = rect;
                emit keyboardChanged();
            };
#ifdef Q_OS_ANDROID
            connect(measure, &QTimer::timeout, this, follow);
#endif
            connect(im, &QInputMethod::visibleChanged, this, follow, Qt::QueuedConnection);
            connect(im, &QInputMethod::keyboardRectangleChanged, this, follow, Qt::QueuedConnection);
        }
#ifdef Q_OS_ANDROID
    // The reader may change it in the system's settings while away.
    m_batteryRestricted = platform::batteryRestricted();
    if (!g_windowless)
        connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
            if (state != Qt::ApplicationActive)
                return;
            const bool restricted = platform::batteryRestricted();
            if (restricted != m_batteryRestricted) {
                m_batteryRestricted = restricted;
                emit batteryChanged();
            }
        });
#endif
}

App *App::instance() {
    static auto *app = [] {
        auto *created = new App;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return app;
}

QString App::version() const { return QCoreApplication::applicationVersion(); }

bool App::tv() const { return platform::isTv(); }

namespace {
// Hands the remote's D-pad and Select to SpatialFocus.windowKey first (a
// popup open, or the focus lost); it says whether it took the key. Text
// fields keep their keys.
class TvKeys : public QObject {
public:
    TvKeys(QQuickWindow *window, QObject *spatial) : QObject(window), m_window(window), m_spatial(spatial) {}

protected:
    bool eventFilter(QObject *watched, QEvent *event) override {
        if (watched != m_window || event->type() != QEvent::KeyPress || !m_spatial)
            return false;
        const auto *key = static_cast<QKeyEvent *>(event);
#ifdef Q_OS_ANDROID
        if (m_spatial->property("typing").toBool()) {
            QVariant handled;
            QMetaObject::invokeMethod(m_spatial, "typeKey", Q_RETURN_ARG(QVariant, handled), Q_ARG(QVariant, key->key()));
            if (handled.toBool()) return true;
        }
#endif
        switch (key->key()) {
        case Qt::Key_Left: case Qt::Key_Right: case Qt::Key_Up: case Qt::Key_Down:
        case Qt::Key_Select: case Qt::Key_Enter: case Qt::Key_Return:
            break;
        default:
            return false;
        }
        if (key->modifiers() & ~(Qt::KeypadModifier))
            return false;
        // A field shown keeps its keys. A one-line field has no use for Up
        // and Down unless its view does (a palette's list): offered to it
        // first, they move on when nothing took them (a dialog's link field
        // to its buttons). One hidden with the focus still on it (a
        // dialog's next step) keeps none: the D-pad went nowhere.
        if (const auto *focus = m_window->activeFocusItem(); focus && focus->isVisible()) {
#ifdef Q_OS_ANDROID
            // Select opens the TV keyboard. Sending Return directly to an
            // empty field would submit the form or skip to the next field.
            if ((key->key() == Qt::Key_Select || key->key() == Qt::Key_Return || key->key() == Qt::Key_Enter)
                && (focus->inherits("QQuickTextInput") || focus->inherits("QQuickTextEdit"))
                && !focus->property("readOnly").toBool() && App::instance()->keyboardRect().isEmpty()) {
                QMetaObject::invokeMethod(m_spatial, "startTyping");
                return true;
            }
#endif
            if (focus->inherits("QQuickTextInput") || focus->inherits("QQuickTextEdit")) {
                if (key->key() != Qt::Key_Up && key->key() != Qt::Key_Down)
                    return false;
                // As the window would: the field, then up its parents, but
                // not into a popup's own item, which takes every key.
                QKeyEvent copy(key->type(), key->key(), key->modifiers(), key->text(), key->isAutoRepeat(), key->count());
                bool taken = false;
                for (auto *item = const_cast<QQuickItem *>(focus); item && !item->inherits("QQuickPopupItem"); item = item->parentItem()) {
                    copy.accept();
                    QCoreApplication::sendEvent(item, &copy);
                    if ((taken = copy.isAccepted()))
                        break;
                }
                if (!taken)
                    QMetaObject::invokeMethod(m_spatial, "windowKey", Q_ARG(QVariant, key->key()));
                return true;
            }
        }
        QVariant taken;
        QMetaObject::invokeMethod(m_spatial, "windowKey", Q_RETURN_ARG(QVariant, taken), Q_ARG(QVariant, key->key()));
        return taken.toBool();
    }

private:
    QQuickWindow *m_window;
    QPointer<QObject> m_spatial;
};
} // namespace

void App::reclaimFocus(QObject *window) {
    auto *quickWindow = qobject_cast<QQuickWindow *>(window);
    if (!quickWindow)
        return;
#ifdef Q_OS_WIN
    ::SetFocus(reinterpret_cast<HWND>(quickWindow->winId()));
#endif
    quickWindow->requestActivate();
}

void App::routeTvKeys(QObject *window, QObject *spatialFocus) {
    auto *quickWindow = qobject_cast<QQuickWindow *>(window);
    if (!quickWindow || !spatialFocus || quickWindow->property("scTvKeys").toBool())
        return;
    quickWindow->setProperty("scTvKeys", true);
    quickWindow->installEventFilter(new TvKeys(quickWindow, spatialFocus));
}

QString App::platform() const {
    // Development hook: SCANCORE_LOOK_AS=android lays the interface out as
    // on a phone (screenshots of phone layouts on a computer); the phone's
    // own services stay absent.
    static const auto lookAs = qEnvironmentVariable("SCANCORE_LOOK_AS");
    if (!lookAs.isEmpty())
        return lookAs;
#if defined(Q_OS_ANDROID)
    return QStringLiteral("android");
#elif defined(Q_OS_WIN)
    return QStringLiteral("windows");
#elif defined(Q_OS_MACOS)
    return QStringLiteral("macos");
#elif defined(Q_OS_IOS)
    return QStringLiteral("ios");
#else
    return QStringLiteral("linux");
#endif
}

bool App::mobile() const {
    const auto name = platform();
    return name == QLatin1String("android") || name == QLatin1String("ios");
}

QSize App::androidLaunchSize() const {
#ifdef Q_OS_ANDROID
    // Android already knows the activity's size in dp while Qt is still
    // setting up the first screen and its density.
    const QJniObject context = QNativeInterface::QAndroidApplication::context();
    const auto resources = context.callObjectMethod("getResources", "()Landroid/content/res/Resources;");
    const auto config = resources.callObjectMethod("getConfiguration", "()Landroid/content/res/Configuration;");
    if (config.isValid())
        return {config.getField<jint>("screenWidthDp"), config.getField<jint>("screenHeightDp")};
#endif
    return {};
}

bool App::embeddedBrowser() const {
#if defined(SCANCORE_HAVE_WEBENGINE) || defined(SCANCORE_HAVE_NATIVE_BROWSER)
    return true;
#else
    return false;
#endif
}

bool App::nativeBrowser() const {
#ifdef SCANCORE_HAVE_NATIVE_BROWSER
    return true;
#else
    return false;
#endif
}

// Local resources are registered synchronously on the UI thread. A reader,
// theme change or font picker can therefore use the family on its first frame.
QString App::bundledFont(const QString &family) {
    if (family == QLatin1String("Literata")) {
        static const bool registered = [] {
            QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Literata.ttf"));
            QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Literata-Italic.ttf"));
            return true;
        }();
        Q_UNUSED(registered)
    } else if (family == QLatin1String("Selawik")) {
        static const bool registered = [] {
            for (const auto *file : {":/fonts/Selawik.ttf", ":/fonts/Selawik-Light.ttf", ":/fonts/Selawik-Semilight.ttf",
                                     ":/fonts/Selawik-Semibold.ttf", ":/fonts/Selawik-Bold.ttf"})
                QFontDatabase::addApplicationFont(QString::fromLatin1(file));
            return true;
        }();
        Q_UNUSED(registered)
    }
    return family;
}

QString App::monoFont() const { return QFontDatabase::systemFont(QFontDatabase::FixedFont).family(); }

QString App::dataFolder() const { return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation); }
int App::manifestVersion() const { return Manifest::version(); }

bool App::webEngine() const {
#if defined(SCANCORE_HAVE_WEBENGINE) || defined(SCANCORE_HAVE_WEBVIEW)
    return true;
#else
    return false;
#endif
}

void App::prepareWeb() const { installWebBridge(); }

QVariantMap App::startAction() const {
#if defined(Q_OS_ANDROID) && (defined(QT_DEBUG) || defined(SCANCORE_TEST_HOOKS))
    // Android debug builds have no environment to pass: the same JSON in
    // files/start.json (adb shell run-as …), read once and removed.
    static const auto fromFile = [] {
        QFile file(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/start.json"));
        if (!file.open(QIODevice::ReadOnly))
            return QVariantMap();
        const auto map = QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
        file.remove();
        const auto environment = map.value(QStringLiteral("env")).toMap();
        for (auto it = environment.begin(); it != environment.end(); ++it)
            qputenv(it.key().toUtf8().constData(), it.value().toString().toUtf8());
        return map;
    }();
    if (!fromFile.isEmpty())
        return fromFile;
#endif
    // "@path": the JSON in that file (long test scripts).
    const auto start = qgetenv("SCANCORE_START");
    if (start.startsWith('@')) {
        QFile file(QString::fromLocal8Bit(start.mid(1)));
        if (file.open(QIODevice::ReadOnly))
            return QJsonDocument::fromJson(file.readAll()).object().toVariantMap();
    }
    return QJsonDocument::fromJson(start).object().toVariantMap();
}

QVariant App::plain(const QVariant &value) {
    return value.metaType() == QMetaType::fromType<QJSValue>() ? value.value<QJSValue>().toVariant() : value;
}

void App::pinnedFirst(QVariantList &sources) {
    const SourceFilter filter;
    sources.removeIf([&filter](const QVariant &value) {
        const auto row = value.toMap();
        return !filter.allows(row.value("key").toString(), row.value("language").toString());
    });
    const auto keys = instance()->m_settings.value(QStringLiteral("pinnedSources")).toStringList();
    if (keys.isEmpty())
        return;
    const QSet<QString> pinned(keys.begin(), keys.end());
    for (auto &value : sources) {
        auto row = value.toMap();
        row.insert(QStringLiteral("pinned"), pinned.contains(row.value(QStringLiteral("key")).toString()));
        value = row;
    }
    std::stable_partition(sources.begin(), sources.end(), [](const QVariant &v) { return v.toMap().value(QStringLiteral("pinned")).toBool(); });
}

namespace {

// The settings that make the look, synced between devices (Sync's "look").
// Not the ones that suit one screen: e-ink, text size, scrolling, refresh
// rate, where the sidebar or dock sits.
const QStringList &lookKeys() {
    static const QStringList keys{"theme", "accent", "customAccent", "customTheme", "uiMode", "visualStyle", "materialYou",
                                  "glassBlur", "glassTint", "glassOpacity", "glassRim", "transitionStyle", "roundness", "barRoundness",
                                  "coverSize", "detailsLook", "motionSpeed", "motionIntensity", "reducedMotion", "retroCase", "retroTitle",
                                  "retroTitleColor", "retroLiveTiles", "homeGreeting", "homeName", "videoSection", "showsKind"};
    return keys;
}
constexpr auto kLookChangedPref = "sync.lookChangedAt";

} // namespace

// Settings a restricted profile cannot turn on.
static bool keptFromProfile(const QString &key, const QVariant &value) {
    return key == QLatin1String("showNsfwSources") && value.toBool() && Profiles::instance()->restricted();
}

void App::keepSetting(const QString &key, const QVariant &value) {
    const bool fresh = !m_settings.contains(key);
    m_settings.insert(key, value);
    if (!m_live)
        return;
    static_cast<QQmlPropertyMap *>(m_live)->insert(key, value);
    if (fresh)
        emit settingKeysChanged();
}

void App::setSetting(const QString &key, const QVariant &input) {
    const auto value = plain(input);
    if (m_settings.value(key) == value || keptFromProfile(key, value))
        return;
    keepSetting(key, value);
    Database::setPref(QStringLiteral("setting.") + key, value);
    if (key == QLatin1String("hiddenSources") || key == QLatin1String("englishOnlySources"))
        Extensions::instance()->notifyExtensionsChanged();
    // A change made here (not one restored at start or synced in) dates the look.
    if (m_running && !m_applyingLook && lookKeys().contains(key))
        Database::setPref(QLatin1String(kLookChangedPref), Database::now());
    if (key == QLatin1String("libraryCheckHours") || key == QLatin1String("updateOnlyUnmetered") ||
        key == QLatin1String("updateOnlyCharging"))
        scheduleLibraryCheck();
    if (key == QLatin1String("announcements")) {
        if (value.toBool())
            QMetaObject::invokeMethod(this, [] { Announcements::instance()->start(); }, Qt::QueuedConnection);
        else
            Announcements::instance()->stop();
    }
    // Mihon's downloads in a folder added (or no longer there after one is
    // taken off the list).
    if (key == QLatin1String("highRefresh") || key == QLatin1String("lighter"))
        platform::setFastestRefresh(m_settings.value(QStringLiteral("highRefresh"), true).toBool() && !m_settings.value(QStringLiteral("lighter")).toBool());
    if (key == QLatin1String("downloadsAtOnce") || key == QLatin1String("downloadSpeed"))
        Downloads::instance()->takeSettings();
    if (key == QLatin1String("localFolders") && m_running)
        Downloads::instance()->relinkMihon();
    if (key == QLatin1String("videoFolders")) {
        anime::Registry::rebuild();
        emit manifestChanged();
    }
    if (key == QLatin1String("videoFolders") || key == QLatin1String("matchVideos"))
        OwnVideos::instance()->look();
    if (key == QLatin1String("imageCacheMB")) {
        ImageCache::setBudget(std::max<qint64>(128, value.toLongLong()) * 1024 * 1024);
        // A smaller limit takes effect now, not at the next start.
        runInBackground([] { ImageCache::trim(); });
    }
    ++m_settingsRevision;
    emit settingsChanged();
}

QJsonArray App::lookForSync() {
    QJsonObject values;
    for (const auto &key : lookKeys()) {
        const auto value = Database::pref(QStringLiteral("setting.") + key);
        if (value.isValid())
            values.insert(key, QJsonValue::fromVariant(value));
    }
    return {values, Database::pref(QLatin1String(kLookChangedPref), 0).toLongLong()};
}

bool App::mergeLook(const QJsonArray &look) {
    const qint64 at = look.at(1).toInteger();
    if (look.size() < 2 || at <= Database::pref(QLatin1String(kLookChangedPref), 0).toLongLong())
        return false;
    Database::setPref(QLatin1String(kLookChangedPref), at);
    QVariantMap values;
    const auto remote = look.at(0).toObject();
    for (const auto &key : lookKeys())
        if (remote.contains(key))
            values.insert(key, remote.value(key).toVariant());
    // Stored now, so the snapshot this device writes next has the look
    // with its time, not this device's old one; shown in a moment.
    for (auto it = values.begin(); it != values.end(); ++it)
        Database::setPref(QStringLiteral("setting.") + it.key(), it.value());
    QMetaObject::invokeMethod(instance(), [values] {
        auto *app = instance();
        app->m_applyingLook = true;
        for (auto it = values.begin(); it != values.end(); ++it)
            app->setSetting(it.key(), it.value());
        app->m_applyingLook = false;
    }, Qt::QueuedConnection);
    return true;
}

void App::rememberSetting(const QString &key, const QVariant &input) {
    const auto value = plain(input);
    if (m_settings.value(key) == value || keptFromProfile(key, value))
        return;
    keepSetting(key, value);
    Database::setPref(QStringLiteral("setting.") + key, value);
}

void App::keepPlace(const QVariantMap &place) {
    auto kept = place;
    kept.insert(QStringLiteral("at"), Database::now());
    kept.insert(QStringLiteral("version"), QCoreApplication::applicationVersion());
    Database::setPref(QStringLiteral("place"), kept);
}

QVariantMap App::keptPlace() {
    const auto kept = Database::pref(QStringLiteral("place")).toMap();
    if (kept.isEmpty())
        return {};
    Database::setPref(QStringLiteral("place"), QVariant());
    // The system's own word that it closed SCANCORE behind other apps:
    // Android hands back the saved state then, and only then. iOS says
    // nothing, so only a short while counts there.
    bool closed = startAction().value(QStringLiteral("restored")).toBool();
    qint64 longest = 12 * 3600;
#ifdef Q_OS_ANDROID
    closed = closed || QJniObject::getStaticField<jboolean>("com/mediumdev/scancore/Launch", "restored");
#elif defined(Q_OS_IOS)
    closed = true;
    longest = 3600;
#endif
    const auto age = Database::now() - kept.value(QStringLiteral("at")).toLongLong();
    if (!closed || age < 0 || age > longest || kept.value(QStringLiteral("version")).toString() != QCoreApplication::applicationVersion()
            || Database::pref(QStringLiteral("setting.incognito"), false).toBool())
        return {};
    return kept;
}

QString App::languageName(const QString &code) const {
    const auto base = baseLanguage(code);
    const auto language = QLocale::codeToLanguage(base, QLocale::AnyLanguageCode);
    if (language == QLocale::AnyLanguage || language == QLocale::C)
        return code;
    const auto shorter = QLocale::languageToCode(language, QLocale::ISO639Part1);
    if (const auto known = sc::languageName(shorter); !shorter.isEmpty() && known != shorter)
        return known;
    auto name = QLocale(language).nativeLanguageName();
    if (name.isEmpty())
        name = QLocale::languageToString(language);
    return name.left(1).toUpper() + name.mid(1);
}

QString App::trackName(const QVariantMap &track) const {
    const auto title = track.value(QStringLiteral("title")).toString().trimmed();
    auto lang = track.value(QStringLiteral("lang")).toString();
    // "日本語", "Español" and "eng" as a title are only the language again.
    const auto said = languageCode(title);
    if (lang.isEmpty() || lang == QLatin1String("und"))
        lang = said;
    const auto name = languageNameIn(lang);
    if (title.isEmpty() || (!said.isEmpty() && !title.contains(QLatin1Char('('))))
        return !name.isEmpty() ? name : !title.isEmpty() ? title : tr("Track %1").arg(track.value(QStringLiteral("id")).toInt());
    const auto native = sc::languageName(baseLanguage(lang));
    if (name.isEmpty() || title.contains(name, Qt::CaseInsensitive) || title.contains(languageNameIn(lang, QStringLiteral("en")), Qt::CaseInsensitive)
        || title.startsWith(native, Qt::CaseInsensitive)) {
        // "日本語 (Original)": the language in the app's own words.
        if (!name.isEmpty() && title.startsWith(native, Qt::CaseInsensitive))
            return name + title.mid(native.size());
        return title;
    }
    return name + QStringLiteral(" · ") + title;
}

QString App::styled(const QString &text) {
    return styledSummary(text);
}

QString App::plain(const QString &text) {
    return plainSummary(text);
}

QString App::image(const QString &url, const QString &referer) const {
    if (url.isEmpty())
        return {};
    if (url.startsWith(QLatin1String("file:")) || url.startsWith(QLatin1String("qrc:")) ||
        url.startsWith(QLatin1String("image:")))
        return url;
    return RemoteImageProvider::encode(url, referer);
}

QString App::softImage(const QString &url, const QString &referer) const {
    // Pictures of the app's own have no web address to be fetched by.
    if (url.isEmpty() || url.startsWith(QLatin1String("qrc:")) || url.startsWith(QLatin1String("image:")))
        return image(url, referer);
    return RemoteImageProvider::encode(url, referer) + QStringLiteral("~soft");
}

Task *App::cachedAnimation(const QString &url) const {
    return Task::run([url]() -> QVariant {
        const auto path = ImageCache::cachedPath(url);
        if (path.isEmpty())
            return QString();
        QImageReader reader(path);
        return reader.supportsAnimation() && reader.imageCount() > 1 ? QUrl::fromLocalFile(path).toString() : QString();
    });
}

namespace {
QString coversFile() { return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/opening-covers.jpg"); }
} // namespace

QString App::coversPicture() const {
    const auto path = coversFile();
    return QFile::exists(path) ? QUrl::fromLocalFile(path).toString() : QString();
}

void App::paintCovers(const QStringList &covers) const {
    if (QFileInfo(coversFile()).lastModified().date() == QDate::currentDate())
        return;
    auto *task = Task::run([covers]() -> QVariant {
        QStringList files;
        for (const auto &url : covers)
            if (const auto path = ImageCache::cachedPath(url); !path.isEmpty())
                files.append(path);
        const auto wall = coverWall(files, QSize(1600, 1000));
        QSaveFile file(coversFile());
        if (!wall.isNull() && file.open(QIODevice::WriteOnly) && wall.save(&file, "JPG", 82))
            file.commit();
        return {};
    });
    connect(task, &Task::finished, task, &QObject::deleteLater);
}

QString App::icon(const QString &name, const QString &color) const {
    return QStringLiteral("image://icon/%1?color=%2").arg(name, QString::fromUtf8(QUrl::toPercentEncoding(color)));
}

bool App::openBrowser(const QString &url) const {
    const QUrl parsed(url);
    if (!parsed.isValid() || parsed.host().isEmpty() || (parsed.scheme() != "https" && parsed.scheme() != "http"))
        return false;
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>("com/mediumdev/scancore/BrowserCheck", "openBrowser",
        "(Landroid/content/Context;Ljava/lang/String;)Z", QNativeInterface::QAndroidApplication::context().object(),
        QJniObject::fromString(url).object<jstring>());
#else
    return QDesktopServices::openUrl(parsed);
#endif
}

void App::openUrl(const QString &url) const {
    const QUrl parsed(url);
    if (parsed.scheme() == QLatin1String("https") || parsed.scheme() == QLatin1String("http"))
        QDesktopServices::openUrl(parsed);
}

bool App::openAuthenticator(const QString &uri) const {
    const QUrl parsed(uri);
    return parsed.scheme() == QLatin1String("otpauth") && QDesktopServices::openUrl(parsed);
}

void App::moveToBackground() const {
#ifdef Q_OS_ANDROID
    // On a TV nothing outside SCANCORE could stop a song.
    if (tv())
        SoundFocus::instance()->taken(SoundFocus::Unplugged);
    // What Back on an app's first screen does on Android 12 and later. Runs on
    // the Android UI thread without waiting for it, so it cannot deadlock with
    // Qt's thread.
    QNativeInterface::QAndroidApplication::runOnAndroidMainThread([] {
        QJniObject activity = QNativeInterface::QAndroidApplication::context();
        if (activity.isValid())
            activity.callMethod<jboolean>("moveTaskToBack", "(Z)Z", jboolean(true));
    });
#endif
}

bool App::openSiteCheck(const QString &url, const QString &title, const QString &doneLabel, bool browsing) {
    // Not SCANCORE's own site or the sync server: a check window there would
    // hand the account's session to whoever asked for it.
    if (CookieJar::isProtected(QUrl(url)))
        return true;
    return platform::openSiteCheck(url, title, doneLabel, browsing);
}

bool App::protectedSite(const QString &url) const { return CookieJar::isProtected(QUrl(url)); }

void App::cancelSiteCheck(const QString &url) { answerReader(url, false); }


// One window per site: requests that meet the same check wait on it together.
// Not while SCANCORE is in the background, and not longer than 90 seconds.
void App::askReader(const QString &url, std::function<void(const QJsonValue &)> answer) {
    if (qGuiApp->applicationState() != Qt::ApplicationActive || CookieJar::isProtected(QUrl(url)))
        return answer(QJsonObject{{"passed", false}});
    // A search across many sources: not now (the host does not count it as
    // the reader declining).
    if (isQuietSite(url))
        return answer(QJsonObject{{"passed", false}, {"quiet", true}});
    const auto host = QUrl(url).host();
    const bool open = m_readerChecks.contains(host);
    m_readerChecks[host].append(std::move(answer));
    if (open)
        return;
    emit browserCheckWanted(url);
    QTimer::singleShot(90000, this, [this, url] { answerReader(url, false); });
}

void App::answerReader(const QString &url, bool passed) {
    const auto host = QUrl(url).host();
    const auto waiting = m_readerChecks.take(host);
    if (waiting.isEmpty())
        return;
    QJsonArray cookies;
    if (!CookieJar::isProtected(QUrl(url)))
        for (const auto &cookie : CookieJar::shared().cookiesForUrl(QUrl(QStringLiteral("https://%1/").arg(host))))
            cookies.append(QString::fromUtf8(cookie.toRawForm()));
    const QJsonObject result{{"passed", passed}, {"cookies", cookies}};
    for (const auto &answer : waiting)
        answer(result);
}

QString App::siteAgent(const QString &url) const { return ext::ExtensionSource::checkAgent(url); }

QString App::defaultAgent() const { return QString::fromUtf8(Http::userAgent()); }

void App::setSiteCheckOpen(bool open) const { sc::setSiteCheckOpen(open); }

QString App::chapterNumber(const QString &number, const QString &title) const { return sc::chapterNumber(number, title); }

bool App::sameSite(const QString &home, const QString &url) const { return sc::sameSite(QUrl(home), QUrl(url)); }

void App::finishSiteCheck(const QString &url) {
    QPointer<App> self(this);
    runInBackground([self, url] {
        try {
            if (!signInPage(url))
                ext::ExtensionSource::shareCookies(url);
        } catch (const Error &) {
            // The extension asks again if it still needs the check.
        }
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [self, url] {
                if (self)
                    emit self->siteChecked(url);
            },
            Qt::QueuedConnection);
    });
}

void App::askBatteryUnrestricted() const { platform::askBatteryUnrestricted(); }

QStringList App::appIcons() {
    return {"black", "white", "paper", "red", "blue", "yellow", "dots", "comic"};
}

QString App::appIcon() const {
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    // The system's own answer, asked for once.
    if (m_appIcon.isEmpty() && !tv())
        m_appIcon = platform::appIcon();
    return m_appIcon;
#else
    const auto key = m_settings.value(QStringLiteral("appIcon")).toString();
    return appIcons().contains(key) ? key : appIcons().constFirst();
#endif
}

void App::setAppIcon(const QString &key) {
    if (!appIcons().contains(key) || key == appIcon())
        return;
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    if (!platform::setAppIcon(key))
        return;
    m_appIcon = key;
#else
    setSetting(QStringLiteral("appIcon"), key);
    showAppIcon();
#endif
    emit appIconChanged();
}

#if !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
void App::showAppIcon() {
    QIcon icon(QStringLiteral(":/branding/scancore.svg"));
    if (const auto key = appIcon(); key != appIcons().constFirst()) {
        // The square ones, with the logo's own round corners.
        QImageReader reader(QStringLiteral(":/branding/icons/%1.svg").arg(key));
        reader.setScaledSize(QSize(512, 512));
        const auto square = reader.read();
        icon = QIcon();
        for (const int size : {16, 24, 32, 48, 64, 128, 256, 512}) {
            QPixmap picture(size, size);
            picture.fill(Qt::transparent);
            QPainter painter(&picture);
            painter.setRenderHint(QPainter::Antialiasing);
            painter.setPen(Qt::NoPen);
            painter.setBrush(square.scaled(size, size, Qt::IgnoreAspectRatio, Qt::SmoothTransformation));
            painter.drawRoundedRect(QRectF(0, 0, size, size), size * 0.21875, size * 0.21875);
            painter.end();
            icon.addPixmap(picture);
        }
    }
    QApplication::setWindowIcon(icon);
    if (m_tray)
        m_tray->setIcon(icon);
}
#endif

void App::prepareWebPlayer() const { platform::prepareWebPlayer(); }
bool App::closeWebPlayerMenu() const { return platform::closeWebPlayerMenu(); }

bool App::setOrientation(const QString &mode) const { return platform::setOrientation(mode); }
bool App::canTurn() const { return platform::canTurn(); }

void App::setBarIcons(bool darkScreen) const { platform::setBarIcons(darkScreen); }
void App::setSystemBars(bool shown) const { platform::setSystemBars(shown); }
void App::keepAwake(const QString &holder, bool on) const { keepAwake::hold(holder, on); }

void App::setVolumeKeys(bool on) const { platform::setVolumeKeys(on); }

bool App::profiling() const { return Profiler::enabled(); }

void App::profilePlace(const QString &place) const { Profiler::instance()->setPlace(place); }
void App::startFrameTimes() const { Profiler::instance()->startFrameTimes(); }
QVariantMap App::stopFrameTimes() const { return Profiler::instance()->stopFrameTimes(); }

bool App::shiftHeld() const
{
    return QGuiApplication::keyboardModifiers().testFlag(Qt::ShiftModifier);
}

bool App::offline() const {
    const auto *network = QNetworkInformation::instance();
    return network && (network->reachability() == QNetworkInformation::Reachability::Disconnected ||
                       network->reachability() == QNetworkInformation::Reachability::Local);
}

bool App::metered() const {
    if (qEnvironmentVariableIsSet("SCANCORE_METERED")) // (tests)
        return true;
    const auto *network = QNetworkInformation::instance();
    return network && (network->isMetered() || network->transportMedium() == QNetworkInformation::TransportMedium::Cellular);
}

void App::openFolder(const QString &path) const {
    QDir().mkpath(path);
    QDesktopServices::openUrl(QUrl::fromLocalFile(path));
}

double App::screenBrightness() const { return platform::brightness(); }
void App::setScreenBrightness(double level) const { platform::setBrightness(level); }
double App::mediaVolume() const { return platform::mediaVolume(); }
void App::setMediaVolume(double level) const { platform::setMediaVolume(level); }

void App::copy(const QString &text) const { QGuiApplication::clipboard()->setText(text); }

bool App::screenHasRates() const { return platform::screenHasRates(); }
void App::tick() const { platform::tick(); }

bool App::pipAllowed() const { return platform::pipAllowed(); }

void App::setPip(bool byItself, bool playing, double aspect, const QRectF &place, bool enter) {
#ifdef Q_OS_ANDROID
    const auto *screen = QGuiApplication::primaryScreen();
    const double ratio = screen ? screen->devicePixelRatio() : 1;
    platform::Pip pip;
    pip.byItself = byItself;
    pip.enter = enter;
    pip.playing = playing;
    pip.aspect = aspect > 0 ? aspect : 16.0 / 9;
    pip.place = QRectF(place.topLeft() * ratio, place.size() * ratio).toRect();
    m_pipReady = enter || (byItself && QNativeInterface::QAndroidApplication::sdkVersion() >= 31);
    platform::setPip(pip);
#else
    Q_UNUSED(byItself)
    Q_UNUSED(playing)
    Q_UNUSED(aspect)
    Q_UNUSED(place)
    Q_UNUSED(enter)
#endif
}

void App::pipOver() {
    if (!m_pip)
        return;
    m_pip = false;
    emit pipChanged();
    emit pipClosed();
}

void App::notify(const QString &title, const QString &body, const QString &link) {
#if !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
    if (!m_tray || !QSystemTrayIcon::supportsMessages())
        return;
    m_trayLink = link;
    m_tray->showMessage(title, body, QSystemTrayIcon::Information, 6000);
#else
    Q_UNUSED(title)
    Q_UNUSED(body)
    Q_UNUSED(link)
#endif
}

void App::setTrayIcon(QSystemTrayIcon *tray) {
    m_tray = tray;
#if !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
    connect(tray, &QSystemTrayIcon::messageClicked, this, [this] {
        emit activateRequested();
        if (!m_trayLink.isEmpty())
            emit openRequested(m_trayLink);
    });
#endif
}

QStringList App::chapterParts(const QStringList &titles) const {
    QStringList out;
    out.reserve(titles.size());
    for (const auto &title : titles)
        out.append(chapterPart(title));
    return out;
}

QString App::relativeTime(const QVariant &when) const {
    // Chapter lists ask for every row they show as they scroll: answers are
    // kept for a minute, as parsing a date and reading the local time zone
    // each time made rows slow to appear on phones.
    static QHash<QString, QString> cache;
    static qint64 cachedAt = 0;
    static QLocale spoken;
    const auto now = QDateTime::currentSecsSinceEpoch();
    if (now - cachedAt > 60 || cache.size() > 4000 || spoken != QLocale()) {
        cache.clear();
        cachedAt = now;
        spoken = QLocale();
    }
    const auto key = when.toString();
    if (const auto hit = cache.constFind(key); hit != cache.cend())
        return hit.value();
    QDateTime time;
    if (when.typeId() == QMetaType::QString)
        time = QDateTime::fromString(key, Qt::ISODate);
    else if (when.toLongLong() > 0)
        time = QDateTime::fromSecsSinceEpoch(when.toLongLong());
    const auto text = time.isValid() ? relativeText(time, now) : QString();
    cache.insert(key, text);
    return text;
}

QString App::relativeText(const QDateTime &time, qint64 now) {
    const auto secs = now - time.toSecsSinceEpoch();
    if (secs < 0) {
        const auto ahead = -secs;
        if (ahead < 3600)
            return QObject::tr("in %1m").arg(std::max<qint64>(1, ahead / 60));
        if (ahead < 86400)
            return QObject::tr("in %1h").arg(ahead / 3600);
        return QObject::tr("in %1d").arg(ahead / 86400);
    }
    if (secs < 60)
        return QObject::tr("just now");
    if (secs < 3600)
        return QObject::tr("%1m ago").arg(secs / 60);
    if (secs < 86400)
        return QObject::tr("%1h ago").arg(secs / 3600);
    if (secs < 7 * 86400)
        return QObject::tr("%1d ago").arg(secs / 86400);
    // "18 Nov", and "18 Nov 2023" once the year is another: a day written in
    // numbers reads as a code.
    const auto day = time.toLocalTime().date();
    return dayIn(day, day.year() != QDateTime::fromSecsSinceEpoch(now).date().year(), true);
}

// A day in the order its language has: "18 November", "November 18", "11月18日".
QString App::dayIn(const QDate &day, bool year, bool brief) {
    thread_local QString locale;
    thread_local std::array<QString, 4> formats;
    if (const auto name = QLocale().name(); name != locale) {
        locale = name;
        auto full = QLocale().dateFormat(QLocale::LongFormat);
        full.remove(QRegularExpression(QStringLiteral("d{3,4}[\\s,.\u060C]*")));
        full.remove(QRegularExpression(QStringLiteral("^[^dMy']+|[\\s,\u060C]+$")));
        auto sameYear = full;
        sameYear.remove(QRegularExpression(QStringLiteral("^y+[^Md'\\s]*[\\s,./-]*|[\\s,./-]*(?:'[^']*'\\s*)?y+.*$")));
        if (!sameYear.contains(QLatin1Char('d')) || !sameYear.contains(QLatin1Char('M')))
            sameYear = full;
        formats = {sameYear, full, QString(sameYear).replace(QStringLiteral("MMMM"), QStringLiteral("MMM")),
                   QString(full).replace(QStringLiteral("MMMM"), QStringLiteral("MMM"))};
    }
    return QLocale().toString(day, formats[(brief ? 2 : 0) + (year ? 1 : 0)]);
}

QString App::dayText(const QDateTime &when, const QString &shape) const {
    const auto day = when.toLocalTime().date();
    if (!day.isValid())
        return {};
    const auto text = dayIn(day, shape.contains(QLatin1Char('y')) || day.year() != QDate::currentDate().year(), shape.contains(QLatin1Char('s')));
    if (!shape.contains(QLatin1Char('w')))
        return text;
    const QLocale locale;
    const auto name = locale.dayName(day.dayOfWeek());
    switch (locale.language()) {
    case QLocale::Japanese:
    case QLocale::Korean:
    case QLocale::Chinese: return text + QLatin1Char(' ') + name;
    default: return name + QStringLiteral(", ") + text;
    }
}

QString App::formatBytes(qint64 bytes) const { return sizeText(bytes); }

bool App::saveWindowImage(QObject *window, const QString &path) const {
    auto *quick = qobject_cast<QQuickWindow *>(window);
    return quick && quick->grabWindow().save(path);
}

QVariantList App::licences() const {
    QFile list(QStringLiteral(":/licenses/components.json"));
    QVariantList out;
    if (list.open(QIODevice::ReadOnly))
        out = QJsonDocument::fromJson(list.readAll()).toVariant().toList();
    // licenses/<library>/<file>, copied from the libmpv build.
    QDirIterator it(QStringLiteral(":/licenses/mpv"), QDir::Files, QDirIterator::Subdirectories);
    QVariantList player;
    while (it.hasNext()) {
        const auto path = it.next();
        const auto relative = path.mid(QStringLiteral(":/licenses/").size());
        player.append(QVariantMap{{"name", relative.section(QLatin1Char('/'), 1, 1)},
                                  {"use", QStringLiteral("Video player library")},
                                  {"licence", relative.section(QLatin1Char('/'), -1)},
                                  {"file", relative}});
    }
    std::sort(player.begin(), player.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("file").toString() < b.toMap().value("file").toString();
    });
    return out + player;
}

QString App::licenceText(const QString &file) const {
    // Only the app's own licence files.
    if (file.contains(QLatin1String("..")))
        return {};
    QFile text(QStringLiteral(":/licenses/") + file);
    return text.open(QIODevice::ReadOnly) ? QString::fromUtf8(text.readAll()) : QString();
}

void App::stackAfter(QObject *item, QObject *sibling) const {
    auto *a = qobject_cast<QQuickItem *>(item);
    auto *b = qobject_cast<QQuickItem *>(sibling);
    if (a && b && a != b && a->parentItem() == b->parentItem())
        a->stackAfter(b);
}

void App::stackBefore(QObject *item, QObject *sibling) const {
    auto *a = qobject_cast<QQuickItem *>(item);
    auto *b = qobject_cast<QQuickItem *>(sibling);
    if (a && b && a != b && a->parentItem() == b->parentItem())
        a->stackBefore(b);
}

Task *App::checkForUpdate() {
    return Task::run([this]() -> QVariant {
        const auto doc = Http::getJson(QUrl(QStringLiteral("https://api.github.com/repos/medium-gh/scancore/releases/latest")),
                                       {{"Accept", "application/vnd.github+json"}});
        const auto release = doc.object();
        auto tag = release.value("tag_name").toString();
        if (tag.startsWith(QLatin1Char('v')))
            tag.remove(0, 1);
        const auto latest = QVersionNumber::fromString(tag);
        qsizetype suffix = 0;
        const auto running = QCoreApplication::applicationVersion();
        const auto current = QVersionNumber::fromString(running, &suffix);
        // A pre-release (2.0.0-beta.1) is older than its release.
        const bool available = !latest.isNull() && (latest > current || (latest == current && suffix < running.size()));
        const auto url = release.value("html_url").toString();
        if (available)
            QMetaObject::invokeMethod(this, [this, tag, url] { emit updateAvailable(tag, url); });
        return QVariantMap{{"available", available},
                           {"version", tag},
                           {"url", url},
                           {"notes", release.value("body").toString()}};
    });
}

Task *App::refreshSources() {
    return Task::run([this]() -> QVariant {
        const bool changed = Manifest::refresh();
        if (changed) {
            comics::Registry::rebuild();
            novels::Registry::rebuild();
            QMetaObject::invokeMethod(this, [this] { emit manifestChanged(); });
        }
        return QVariantMap{{"changed", changed}, {"version", Manifest::version()}};
    });
}

Task *App::cacheSize() {
    return Task::run([]() -> QVariant { return ImageCache::sizeOnDisk(); });
}

void App::clearCache() {
    runInBackground([] {
        ImageCache::clear();
        Database::exec(QStringLiteral("DELETE FROM cache"));
    });
}

namespace {
// Keep an existing backup or staged restore intact on interruption or ENOSPC.
void copyBackup(const QString &from, const QString &to) {
    QFile input(from);
    QSaveFile output(to);
    // Document providers on Android may only support writing the selected
    // document itself. The complete snapshot exists before this copy starts.
    output.setDirectWriteFallback(to.startsWith(QLatin1String("content://")));
    if (!input.open(QIODevice::ReadOnly) || !output.open(QIODevice::WriteOnly))
        throw Error(QObject::tr("Could not open the backup file."));
    QByteArray block(1024 * 1024, Qt::Uninitialized);
    for (;;) {
        const auto n = input.read(block.data(), block.size());
        if (n < 0 || output.write(block.constData(), n) != n)
            throw Error(QObject::tr("Could not copy the backup. Check free space."));
        if (!n)
            break;
    }
    if (!output.commit())
        throw Error(QObject::tr("Could not save the backup."));
}

// A Google session opens more than music: it stays on the device it was made
// on, and no trace of it is left in the file.
void leaveOutSignIns(const QString &path) {
    const auto name = QUuid::createUuid().toString();
    const auto cleanup = qScopeGuard([&] { QSqlDatabase::removeDatabase(name); });
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), name);
    db.setDatabaseName(path);
    bool ok = db.open();
    if (ok) {
        QSqlQuery q(db);
        ok = q.exec(QStringLiteral("PRAGMA journal_mode=DELETE")) && q.exec(QStringLiteral("PRAGMA secure_delete=ON"))
             && q.exec(QStringLiteral("DELETE FROM prefs WHERE key='ytm.account'"));
    }
    db.close();
    if (!ok)
        throw Error(QStringLiteral("Could not create a temporary backup."));
}

QVariantMap validateBackup(const QString &path) {
    const auto version = Database::scalar(QStringLiteral("PRAGMA user_version")).toInt();
    const auto name = QUuid::createUuid().toString();
    const auto cleanup = qScopeGuard([&] { QSqlDatabase::removeDatabase(name); });
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), name);
    db.setConnectOptions(QStringLiteral("QSQLITE_OPEN_READONLY"));
    db.setDatabaseName(path);
    if (!db.open())
        throw Error(QObject::tr("Could not open this backup."));
    QSqlQuery check(db);
    if (!check.exec(QStringLiteral("PRAGMA trusted_schema=OFF")) ||
        !check.exec(QStringLiteral("PRAGMA quick_check(1)")) || !check.next() || check.value(0).toString() != "ok")
        throw Error(QObject::tr("This backup is damaged. Choose another copy."));
    if (!check.exec(QStringLiteral("PRAGMA user_version")) || !check.next() || check.value(0).toInt() < 1)
        throw Error(QObject::tr("This is not a SCANCORE backup."));
    if (check.value(0).toInt() > version)
        throw Error(QObject::tr("Update SCANCORE before restoring this newer backup."));
    if (!check.exec(QStringLiteral("SELECT s.id, s.source, s.source_url, l.category, p.position, u.unit_key, d.status "
                                   "FROM series s, library l, progress p, units u, downloads d LIMIT 0")))
        throw Error(QStringLiteral("This backup is missing required library data."));
    if (!check.exec(QStringLiteral("SELECT (SELECT count(*) FROM library), (SELECT count(*) FROM progress)")) || !check.next())
        throw Error(QStringLiteral("Could not read the library contents."));
    return {{"entries", check.value(0)}, {"progress", check.value(1)}};
}
} // namespace

QString App::fileName(const QUrl &url) const {
    return url.isLocalFile() ? QFileInfo(url.toLocalFile()).fileName() : local::nameOf(url.toString(QUrl::FullyEncoded));
}

Task *App::prepareDocument(const QUrl &url) const {
    return Task::run([url]() -> QVariant {
#ifdef Q_OS_ANDROID
        if (url.scheme() == QLatin1String("content")) {
            const auto address = url.toString(QUrl::FullyEncoded);
            const auto name = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "epubName",
                                                                "(Landroid/content/Context;Ljava/lang/String;)Ljava/lang/String;",
                                                                QNativeInterface::QAndroidApplication::context().object(),
                                                                QJniObject::fromString(address).object<jstring>());
            if (name.isValid()) {
                QFile input(address);
                if (!input.open(QIODevice::ReadOnly))
                    throw Error(tr("Could not open the selected book. Choose it again."));
                const auto dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/books");
                return local::importEpub(input, name.toString(), dir);
            }
        }
#endif
        return url.toString();
    });
}

namespace {
QString recoveryKey() {
    const auto owner = Database::pref("account.dataOwner").toString();
    return QStringLiteral("recovery.") + QString::fromLatin1(QCryptographicHash::hash(
        (Database::path() + QChar(0) + owner).toUtf8(), QCryptographicHash::Sha256).toHex().left(20));
}

QDir recoveryDirectory(const QString &key) {
    const auto folder = Database::pref(key + ".folder").toString();
    return QDir(folder.isEmpty() ? QFileInfo(Database::path()).absolutePath() + "/recovery" : folder);
}

bool recoveryName(const QString &file) {
    static const QRegularExpression pattern(QStringLiteral(R"(^recovery[.][0-9a-f]{20}-[0-9]{8}-[0-9]{9}[.]scancore$)"));
    return pattern.match(file).hasMatch();
}

// Copy only reading data and the extensions it needs. Construct an empty schema rather than writing a
// whole database (including credentials) into the user's chosen directory.
void writeRecovery(const QString &path) {
    const auto name = QUuid::createUuid().toString();
    const auto cleanup = qScopeGuard([&] { QSqlDatabase::removeDatabase(name); });
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), name);
    db.setDatabaseName(path);
    if (!db.open()) throw Error(QStringLiteral("Could not create a recovery copy."));
    QSqlQuery query(db);
    auto execute = [&](const QString &sql) {
        if (!query.exec(sql)) throw Error(QStringLiteral("Could not copy library data."));
    };
    query.prepare(QStringLiteral("ATTACH DATABASE ? AS original"));
    query.addBindValue(Database::path());
    if (!query.exec()) throw Error(QStringLiteral("Could not read the library."));
    execute(QStringLiteral("PRAGMA trusted_schema=OFF"));
    execute(QStringLiteral("BEGIN"));
    execute(QStringLiteral("SELECT sql FROM original.sqlite_master WHERE type IN ('table','index') "
                           "AND name NOT LIKE 'sqlite_%' AND sql IS NOT NULL ORDER BY type DESC"));
    QStringList schema;
    while (query.next()) schema.append(query.value(0).toString());
    for (const auto &statement : schema) execute(statement);
    execute(QStringLiteral("PRAGMA main.user_version=%1").arg(Database::scalar(QStringLiteral("PRAGMA user_version")).toInt()));
    // Exclude transient links and opaque provider metadata.
    execute(QStringLiteral("INSERT INTO main.series (id,media,source,source_url,title,author,status,genres,updated_at) "
                           "SELECT id,media,source,source_url,title,author,status,genres,updated_at FROM original.series "
                           "WHERE id IN (SELECT series_id FROM original.library) AND "
                           "(source='local' OR (source_url NOT LIKE '%?%' AND source_url NOT LIKE '%@%' AND id NOT LIKE '%?%'))"));
    for (const auto &table : {"library", "progress", "units", "bookmarks"}) {
        auto sql = QStringLiteral("INSERT INTO main.%1 SELECT * FROM original.%1 WHERE series_id IN (SELECT id FROM main.series)").arg(QLatin1String(table));
        if (QLatin1String(table) != "library") sql += QStringLiteral(" AND unit_key NOT LIKE '%?%' AND unit_key NOT LIKE '%@%'");
        if (QLatin1String(table) == "units") sql += QStringLiteral(" AND COALESCE(url,'') NOT LIKE '%?%' AND COALESCE(url,'') NOT LIKE '%@%'");
        if (QLatin1String(table) == "progress") sql += QStringLiteral(" AND COALESCE(unit_url,'') NOT LIKE '%?%' AND COALESCE(unit_url,'') NOT LIKE '%@%'");
        execute(sql);
    }
    execute(QStringLiteral("INSERT INTO main.series_settings SELECT series_id, json_object('note',json_extract(value,'$.note'),'score',json_extract(value,'$.score'),"
                           "'pageMarks',json((SELECT json_group_array(json(m.value)) FROM json_each(s.value,'$.pageMarks') m "
                           "WHERE m.type='object' AND json_extract(m.value,'$.unitKey') NOT LIKE '%?%' "
                           "AND json_extract(m.value,'$.unitKey') NOT LIKE '%@%' AND m.value NOT LIKE '%://%'))),"
                           "changed_at FROM original.series_settings s "
                           "WHERE series_id IN (SELECT id FROM main.series) AND json_valid(value) AND "
                           "(json_extract(value,'$.note') IS NOT NULL OR json_extract(value,'$.score') IS NOT NULL OR json_extract(value,'$.pageMarks') IS NOT NULL)"));
    // Without its extensions a restored library could not be read.
    ext::Manager::copySetup(db);
    execute(QStringLiteral("COMMIT"));
}

// The copy into the reader's folder; the three newest stay there.
void copyOutside(const QString &tree, const QString &path) {
#ifdef Q_OS_ANDROID
    static const QRegularExpression own(QStringLiteral(R"(^scancore-copy-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}[.]scancore$)"));
    const auto context = QNativeInterface::QAndroidApplication::context();
    const auto name = QStringLiteral("scancore-copy-") + QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd-hhmmss")) + QStringLiteral(".scancore");
    const auto made = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "create",
        "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;", context.object(),
        QJniObject::fromString(tree).object(), QJniObject::fromString(name).object(), QJniObject::fromString(path).object());
    if (!made.isValid())
        throw Error(QObject::tr("Folder access denied."));
    const auto listed = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "list",
        "(Landroid/content/Context;Ljava/lang/String;)Ljava/lang/String;", context.object(), QJniObject::fromString(tree).object());
    // (Named by their time: sorted by name is sorted by age.)
    QMap<QString, QString> copies;
    if (listed.isValid())
        for (const auto &line : listed.toString().split(QLatin1Char('\n')))
            if (const auto parts = line.split(QLatin1Char('\t')); parts.size() > 2 && parts[1] == QLatin1String("0") && own.match(parts[0]).hasMatch())
                copies.insert(parts[0], parts[2]);
    while (copies.size() > 3)
        QJniObject::callStaticMethod<jboolean>("com/mediumdev/scancore/Folders", "remove", "(Landroid/content/Context;Ljava/lang/String;Z)Z",
                                               context.object(), QJniObject::fromString(copies.take(copies.firstKey())).object(), jboolean(false));
#else
    Q_UNUSED(tree)
    Q_UNUSED(path)
#endif
}
} // namespace

bool App::recoveryEnabled() const {
    return Database::pref(recoveryKey() + ".enabled").toBool();
}

QString App::recoveryOutside() const {
    return Database::pref(recoveryKey() + ".outside").toString();
}

void App::dropRecoveryOutside() {
    Database::setPref(recoveryKey() + ".outside", QVariant());
    emit settingsChanged();
}

void App::pickRecoveryOutside() {
#ifdef Q_OS_ANDROID
    const auto intent = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "downloadPicker",
        "(Landroid/content/Context;)Landroid/content/Intent;", QNativeInterface::QAndroidApplication::context().object());
    if (!intent.isValid())
        return;
    QtAndroidPrivate::startActivity(intent, 6402, [this](int, int result, const QJniObject &data) {
        if (result != -1 || !data.isValid())
            return;
        const auto tree = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "keepDownloadFolder",
            "(Landroid/content/Context;Landroid/content/Intent;)Ljava/lang/String;",
            QNativeInterface::QAndroidApplication::context().object(), data.object());
        if (!tree.isValid())
            return;
        QMetaObject::invokeMethod(this, [this, path = tree.toString()] {
            Database::setPref(recoveryKey() + ".outside", path);
            emit settingsChanged();
        }, Qt::QueuedConnection);
    });
#endif
}

void App::configureRecovery(const QUrl &folder, bool enabled) {
    const auto key = recoveryKey();
    if (enabled) Database::setPref(key + ".folder", folder.toLocalFile());
    Database::setPref(key + ".enabled", enabled);
    emit settingsChanged();
}

QVariantList App::recoveryFiles() const {
    const auto key = recoveryKey();
    const auto dir = recoveryDirectory(key);
    QVariantList result;
    for (const auto &file : dir.entryInfoList({key + "-*.scancore"}, QDir::Files | QDir::NoSymLinks, QDir::Name | QDir::Reversed)) {
        if (!recoveryName(file.fileName())) continue;
        result.append(QVariantMap{{"file", QUrl::fromLocalFile(file.absoluteFilePath())},
                                  {"date", file.lastModified().toString("yyyy-MM-dd hh:mm:ss")}});
    }
    if (const QFileInfo before(Database::path() + QStringLiteral(".before-update")); before.exists())
        result.append(QVariantMap{{"file", QUrl::fromLocalFile(before.absoluteFilePath())},
                                  {"date", tr("Before an update") + QStringLiteral(" · ") + before.lastModified().toString("yyyy-MM-dd hh:mm:ss")}});
    return result;
}

QVariantMap App::takeRescue() const {
    const auto key = QStringLiteral("library.rescued");
    const auto told = Database::pref(key).toMap();
    if (!told.isEmpty())
        Database::exec(QStringLiteral("DELETE FROM prefs WHERE key = ?"), {key});
    return told;
}

Task *App::saveRecovery() {
    const auto key = recoveryKey();
    const auto dir = recoveryDirectory(key);
    const bool busy = m_savingRecovery;
    m_savingRecovery = true;
    auto *task = Task::run([key, dir, busy]() -> QVariant {
        if (busy) throw Error(QStringLiteral("A backup is running."));
        if (!dir.mkpath(".")) throw Error(QStringLiteral("Backup folder unavailable."));
        QTemporaryDir temp;
        if (!temp.isValid()) throw Error(QStringLiteral("Temporary folder unavailable."));
        const auto path = temp.filePath("recovery.db");
        writeRecovery(path);
        const auto info = validateBackup(path);
        if (!info.value("entries").toInt()) throw Error(QStringLiteral("No eligible saved titles."));
        if (key != recoveryKey() || dir != recoveryDirectory(key) || !Database::pref(key + ".enabled").toBool())
            throw Error(QStringLiteral("Backup settings changed."));
        const auto dest = dir.filePath(key + "-" + QDateTime::currentDateTimeUtc().toString("yyyyMMdd-hhmmsszzz") + ".scancore");
        if (QFileInfo::exists(dest)) throw Error(QStringLiteral("A copy already exists."));
        copyBackup(path, dest);
        validateBackup(dest);
        int valid = 0;
        for (const auto &file : dir.entryInfoList({key + "-*.scancore"}, QDir::Files | QDir::NoSymLinks, QDir::Name | QDir::Reversed)) {
            if (!recoveryName(file.fileName())) continue;
            try { validateBackup(file.absoluteFilePath()); } catch (const Error &) { continue; }
            if (++valid > 3) QFile::remove(file.absoluteFilePath());
        }
        Database::setPref(key + ".last", Database::now());
        // (Last: a folder that is gone must not keep the copies here from
        // being tidied, or have a new one made at every look.)
        if (const auto outside = Database::pref(key + ".outside").toString(); !outside.isEmpty())
            copyOutside(outside, path);
        return info.value("entries");
    });
    if (!busy) {
        // Keep the worker alive if the user leaves Storage during a save.
        task->setParent(this);
        auto release = [this, task] {
            m_savingRecovery = false;
            task->setParent(nullptr);
        };
        connect(task, &Task::finished, this, release);
        connect(task, &Task::failed, this, release);
    }
    return task;
}

void App::checkRecovery() {
    if (!recoveryEnabled() || m_savingRecovery || m_settings.value("incognito").toBool()) return;
    if (Database::now() - Database::pref(recoveryKey() + ".last").toLongLong() < 86400) return;
    auto *task = saveRecovery();
    connect(task, &Task::finished, task, &QObject::deleteLater);
    connect(task, &Task::failed, task, &QObject::deleteLater);
}

Task *App::exportBackup(const QUrl &file) {
    return Task::run([file]() -> QVariant {
        const auto path = file.scheme() == "content" ? file.toString() : file.toLocalFile();
        if (path.isEmpty())
            throw Error(QStringLiteral("Choose a file to save the backup to."));
        if (QFileInfo(path) == QFileInfo(Database::path()))
            throw Error(QStringLiteral("Choose a different file from the active library."));
        QTemporaryDir temp;
        if (!temp.isValid())
            throw Error(QStringLiteral("Could not create a temporary backup."));
        const auto snapshot = temp.filePath(QStringLiteral("backup.db"));
        // VACUUM INTO writes a consistent copy while the app keeps running.
        auto escaped = snapshot;
        escaped.replace(QLatin1Char('\''), QStringLiteral("''"));
        Database::exec(QStringLiteral("VACUUM INTO '%1'").arg(escaped));
        leaveOutSignIns(snapshot);
        copyBackup(snapshot, path);
        return path;
    });
}

Task *App::importBackup(const QUrl &file, bool previewOnly, bool merge, bool missingOnly) {
    return Task::run([file, previewOnly, merge, missingOnly]() -> QVariant {
        const auto path = file.scheme() == "content" ? file.toString() : file.toLocalFile();
        QFile in(path);
        const auto head = in.open(QIODevice::ReadOnly) ? in.read(16) : QByteArray();
        in.close();
        // Synced data downloaded from an account: always added to what is
        // here, the latest change to each thing winning.
        const bool synced = head.startsWith('{');
        if (!synced && head != QByteArray("SQLite format 3\0", 16))
            throw Error(QObject::tr("That file is not a SCANCORE backup."));
        const auto pending = Database::path() + QStringLiteral(".restore");
        QTemporaryDir temp;
        if (!temp.isValid())
            throw Error(QStringLiteral("Could not stage the backup."));
        const auto snapshot = temp.filePath(QStringLiteral("backup.db"));
        copyBackup(path, snapshot);
        if (synced) {
            QFile file(snapshot);
            if (!file.open(QIODevice::ReadOnly))
                throw Error(QStringLiteral("Could not stage the backup."));
            if (previewOnly) {
                QSet<QString> saved, places;
                syncexport::each(file, [&](const QJsonObject &device) {
                    for (const auto &id : device.value("library").toObject().keys())
                        saved.insert(id);
                    const auto progress = device.value("progress").toObject();
                    for (auto it = progress.begin(); it != progress.end(); ++it)
                        for (const auto &unit : it.value().toObject().keys())
                            places.insert(it.key() + QLatin1Char('\n') + unit);
                });
                return QVariantMap{{"entries", saved.size()}, {"progress", places.size()}, {"synced", true}};
            }
            if (QFile::exists(pending)) throw Error(tr("Restart to finish the pending restore first."));
            int changes = 0;
            syncexport::each(file, [&](const QJsonObject &device) { changes += Sync::merge(device, true, missingOnly); });
            QMetaObject::invokeMethod(Library::instance(), [] { Library::instance()->notifyChanged(); }, Qt::QueuedConnection);
            return tr("Library merged. %1 changes.").arg(changes);
        }
        if (missingOnly)
            throw Error(tr("Choose a synced export to recover missing titles."));
        const auto info = validateBackup(snapshot);
        if (previewOnly)
            return info;
        if (merge) {
            if (QFile::exists(pending)) throw Error(tr("Restart to finish the pending restore first."));
            rescue::upgrade(snapshot);
            const int changes = Sync::mergeBackup(snapshot);
            QMetaObject::invokeMethod(Library::instance(), [] { Library::instance()->notifyChanged(); }, Qt::QueuedConnection);
            return tr("Library merged. %1 changes.").arg(changes);
        }
        copyBackup(snapshot, pending);
        return QObject::tr("Restart SCANCORE to finish restoring the backup.");
    });
}

void App::scheduleLibraryCheck() {
    const int hours = m_settings.value(QStringLiteral("libraryCheckHours")).toInt();
    // Android ends SCANCORE soon after it leaves the screen, and this timer
    // with it: the system's job checks from then on.
    platform::scheduleLibraryChecks(hours, m_settings.value(QStringLiteral("updateOnlyUnmetered")).toBool(),
                                    m_settings.value(QStringLiteral("updateOnlyCharging")).toBool());
    if (hours <= 0) {
        m_libraryTimer.stop();
        return;
    }
    // Give the first search priority. A recently completed system job
    // moves the next check to its due time when this timer fires.
    m_libraryTimer.start(mobile() ? 30000 : 10000);
}

void App::tidySoon() {
    if (g_windowless)
        return;
    if (!m_tidy) {
        m_tidy = new QTimer(this);
        m_tidy->setSingleShot(true);
        m_tidy->setInterval(1500);
        connect(m_tidy, &QTimer::timeout, this, &App::tidy);
        watchFrames();
    }
    m_tidy->start();
}

// When something last moved, from the thread that draws.
void App::watchFrames() {
    if (std::exchange(m_framesWatched, true))
        return;
    for (QWindow *window : QGuiApplication::topLevelWindows())
        if (auto *quick = qobject_cast<QQuickWindow *>(window))
            connect(quick, &QQuickWindow::frameSwapped, this, [this] { m_lastFrame = QDateTime::currentMSecsSinceEpoch(); }, Qt::DirectConnection);
}

void App::restSoon() {
    if (g_windowless)
        return;
    if (!m_rest) {
        m_rest = new QTimer(this);
        m_rest->setSingleShot(true);
        connect(m_rest, &QTimer::timeout, this, [this] {
            if (QDateTime::currentMSecsSinceEpoch() - m_lastFrame < 1000) {
                m_rest->start(1500);
                return;
            }
            QThreadPool::globalInstance()->start([] { platform::returnMemory(); });
        });
        watchFrames();
    }
    m_rest->start(5000);
}

void App::tidy() {
    // Not under a finger or an animation: it would be felt.
    if (QGuiApplication::applicationState() == Qt::ApplicationActive && QDateTime::currentMSecsSinceEpoch() - m_lastFrame < 1000) {
        m_tidy->start();
        return;
    }
    for (QWindow *window : QGuiApplication::topLevelWindows())
        if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
            if (auto *engine = qmlEngine(quick))
                engine->collectGarbage();
            quick->releaseResources();
        }
    QThreadPool::globalInstance()->start([] {
        Database::trim();
        platform::returnMemory();
    });
}

void App::startBackgroundWork() {
    // What starting up needed, and what is over once SCANCORE leaves the screen.
    QTimer::singleShot(5000, this, &App::tidySoon);
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        static QElapsedTimer away;
        if (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden) {
            tidySoon();
            away.start();
        } else if (state == Qt::ApplicationActive && away.isValid()) {
            if (away.elapsed() > 30000)
                renewConnections();
            away.invalidate();
        }
    });
    auto *recovery = new QTimer(this);
    connect(recovery, &QTimer::timeout, this, &App::checkRecovery);
    recovery->start(3600000);
    QTimer::singleShot(60000, this, &App::checkRecovery);
    QTimer::singleShot(25000, this, [] {
        Library::instance()->followOwnFiles();
        OwnVideos::instance()->look();
    });
    // New chapters reach the notification area (and the system's
    // notifications) from Library::checkUpdates itself; a new SCANCORE
    // from here.
    connect(this, &App::updateAvailable, this, [](const QString &version, const QString &url) {
        Notifications::post({QStringLiteral("app"), QStringLiteral("app:") + version, tr("SCANCORE %1 is available").arg(version),
                             tr("See what is new and update."), QVariantMap{{"url", url}}, true});
    });
    // Announcements from scancore.onl, live while online.
    QTimer::singleShot(6000, this, [] { Announcements::instance()->start(); });
    QTimer::singleShot(8000, this, [] { SiteNotifications::instance()->start(); });
    // Live progress with the account's other open apps.
    QTimer::singleShot(5000, this, [] { Live::instance()->update(); });
    scheduleLibraryCheck();
    // The system's job, come while SCANCORE runs: checked here, unless the
    // timer just did.
    platform::setLibraryCheck([this] {
        const qint64 hours = m_settings.value(QStringLiteral("libraryCheckHours")).toInt();
        const qint64 last = Database::pref(QStringLiteral("library.lastAutoCheck"), 0).toLongLong();
        if (hours <= 0 || Database::now() - last < hours * 3600 - 1800)
            return false;
        auto *task = Library::instance()->checkUpdates(true);
        connect(task, &Task::changed, this, [task] {
            if (!task->loading())
                platform::libraryCheckDone();
        });
        return true;
    });
    QTimer::singleShot(4000, this, [this] {
        refreshSources();
        runInBackground([] {
            ImageCache::trim();
            Database::cachePrune();
        });
        runInBackground([] { ext::Manager::restoreMissing(); });
    });
    // Repositories are read again twice a day (a conditional request each,
    // so usually a few bytes), and trusted updates installed.
    const auto checkExtensions = [this] {
        const bool install = m_settings.value(QStringLiteral("autoUpdateExtensions")).toBool();
        runInBackground([install] {
            ext::Manager::restoreMissing();
            ext::Manager::refreshAll();
            // Updated by themselves: said, so it is not a surprise.
            const auto updated = install ? ext::Manager::installTrustedUpdates() : QList<ext::Installed>();
            if (!updated.isEmpty()) {
                QStringList names;
                for (const auto &i : updated)
                    names.append(i.package.name);
                Notifications::post({QStringLiteral("extensions"), QStringLiteral("extensions:updated"),
                                     updated.size() == 1 ? tr("%1 was updated").arg(names.first())
                                                         : tr("%1 extensions were updated").arg(updated.size()),
                                     names.join(QStringLiteral(", ")), QVariantMap{{"page", "extensions"}}, false});
            }
            QMetaObject::invokeMethod(Extensions::instance(), [] { Extensions::instance()->notifyExtensionsChanged(); });
            // What is still waiting (new signing keys, or automatic
            // updates off).
            const int waiting = int(ext::Manager::updates().size());
            if (waiting > 0)
                Notifications::post({QStringLiteral("extensions"), QStringLiteral("extensions:updates"),
                                     waiting == 1 ? tr("An extension update is ready") : tr("%1 extension updates are ready").arg(waiting),
                                     tr("Open Extensions to update them."), QVariantMap{{"page", "extensions"}}, false});
        });
    };
    const auto elapsed = Database::now() - Database::pref(QStringLiteral("extensions.checkedAt"), 0).toLongLong();
    const int remaining = elapsed >= 0 && elapsed < 43200 ? int(43200 - elapsed) : 0;
    auto *extensionTimer = new QTimer(this);
    extensionTimer->setInterval(12 * 3600 * 1000);
    connect(extensionTimer, &QTimer::timeout, this, checkExtensions);
    QTimer::singleShot(std::max(20000, remaining * 1000), this, [checkExtensions, extensionTimer] {
        checkExtensions();
        extensionTimer->start();
    });
}

} // namespace sc

namespace sc {

QVariantList App::crashReports() const { return crashlog::reports(); }
QString App::crashReport(const QString &file) const { return crashlog::read(file); }
QStringList App::unseenCrashReports() const { return crashlog::unseen(); }
void App::markCrashReportSeen(const QString &file) { crashlog::markSeen(file); }
void App::removeCrashReport(const QString &file) { crashlog::remove(file); }
QString App::diagnostics() const { return crashlog::diagnostics(); }
QString App::sanitizeDiagnostics(const QString &text) const { return crashlog::sanitize(text); }
bool App::shareText(const QString &text, const QString &subject) const { return platform::shareText(text, subject); }
#ifndef Q_OS_IOS
bool App::readerMenu(QObject *, const QRectF &, const QStringList &) const { return false; }
#endif

void App::lookUp(const QString &text) const {
    // "word," and "“word" are asked as the word.
    static const QRegularExpression edges(QStringLiteral("^[\\s\\p{P}]+|[\\s\\p{P}]+$"));
    auto word = text.simplified();
    if (!word.contains(QLatin1Char(' ')))
        word.remove(edges);
    if (word.isEmpty() || platform::lookUp(word))
        return;
    QUrl url(QStringLiteral("https://en.wiktionary.org/w/index.php"));
    QUrlQuery query;
    query.addQueryItem(QStringLiteral("search"), QString::fromUtf8(QUrl::toPercentEncoding(word.left(200))));
    url.setQuery(query);
    openUrl(url.toString(QUrl::FullyEncoded));
}

Task *App::pageFile(const QString &url, const QString &referer) const {
    return Task::run([url, referer]() -> QVariant {
        auto bytes = ImageCache::fetch(url, referer);
        if (bytes.isEmpty())
            throw Error(tr("The page did not load."));
        QBuffer buffer(&bytes);
        buffer.open(QIODevice::ReadOnly);
        auto format = QString::fromLatin1(QImageReader::imageFormat(&buffer)).toLower();
        static const QHash<QString, QString> mimes{{"jpeg", "image/jpeg"}, {"jpg", "image/jpeg"}, {"png", "image/png"},
                                                   {"webp", "image/webp"}, {"gif", "image/gif"}};
        if (!mimes.contains(format)) {
            QBuffer png;
            png.open(QIODevice::WriteOnly);
            if (!decodeImage(bytes).save(&png, "PNG"))
                throw Error(tr("This page's picture could not be read."));
            bytes = png.data();
            format = QStringLiteral("png");
        }
        const auto suffix = format == QLatin1String("jpeg") ? QStringLiteral("jpg") : format;
        const auto path = instance()->sharedPath(QStringLiteral("page"), suffix);
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
            throw Error(tr("The page could not be saved for copying."));
        return QVariantMap{{"path", path}, {"suffix", suffix}, {"mime", mimes.value(format)}};
    });
}

bool App::copyImageFile(const QString &path, const QString &mime) const {
#ifdef Q_OS_ANDROID
    return platform::copyFile(path, mime);
#else
    Q_UNUSED(mime)
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return false;
    try {
        const auto image = decodeImage(file.readAll());
        QGuiApplication::clipboard()->setImage(image);
        return true;
    } catch (const Error &) {
        return false;
    }
#endif
}

bool App::saveFileTo(const QString &path, const QUrl &target) const {
    QFile in(path);
    // A content:// address on Android, a path elsewhere.
    QFile out(target.isLocalFile() ? target.toLocalFile() : target.toString());
    if (!in.open(QIODevice::ReadOnly) || !out.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const auto bytes = in.readAll();
    return out.write(bytes) == bytes.size();
}

bool App::saveText(const QString &text, const QUrl &target) const {
    QFile out(target.isLocalFile() ? target.toLocalFile() : target.toString());
    const auto bytes = (text + QLatin1Char('\n')).toUtf8();
    return out.open(QIODevice::WriteOnly | QIODevice::Truncate) && out.write(bytes) == bytes.size();
}

bool App::savePicture(const QVariant &image, const QUrl &target) const {
    QFile out(target.isLocalFile() ? target.toLocalFile() : target.toString());
    const auto picture = image.value<QImage>().convertToFormat(QImage::Format_RGB32);
    return !picture.isNull() && out.open(QIODevice::WriteOnly | QIODevice::Truncate) && picture.save(&out, "PNG");
}

Task *App::bubbleAt(const QVariant &picture, const QPointF &at, const QRectF &page, const QSizeF &view, double most) const {
    return Task::run([image = picture.value<QImage>(), at, page, view, most]() -> QVariant {
        if (image.isNull() || view.isEmpty())
            return QVariantMap{};
        const double k = image.width() / view.width();
        const auto shape = bubbles::find(image, (at * k).toPoint(), QRectF(page.topLeft() * k, page.size() * k).toRect(), most);
        if (!shape)
            return QVariantMap{};
        QByteArray png;
        QBuffer buffer(&png);
        buffer.open(QIODevice::WriteOnly);
        shape->mask.save(&buffer, "PNG", 80);
        const auto back = [k](const QRect &r) { return QRectF(r.x() / k, r.y() / k, r.width() / k, r.height() / k); };
        return QVariantMap{{"box", back(shape->box)}, {"frame", back(shape->frame)},
                           {"mask", QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.toBase64())}};
    });
}

QString App::sharedPath(const QString &name, const QString &suffix) const {
    const QDir dir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/shared"));
    dir.mkpath(QStringLiteral("."));
    const auto now = QDateTime::currentDateTime();
    // Those shared earlier than an hour ago go.
    for (const auto &old : dir.entryInfoList({name + QStringLiteral("-*")}, QDir::Files))
        if (old.lastModified().secsTo(now) > 3600)
            QFile::remove(old.absoluteFilePath());
    return dir.filePath(QStringLiteral("%1-%2.%3").arg(name).arg(now.toMSecsSinceEpoch()).arg(suffix));
}

bool App::shareFile(const QString &path, const QString &mime, const QString &subject) const {
    return platform::shareFile(path, mime, subject);
}

QString App::compactReport(const QString &text) {
    // "(?callInternal@QObjectMethod@QV4@@QEBAX…@Z 0x27e)" -> "(QV4::QObjectMethod::callInternal 0x27e)"
    static const QRegularExpression mangled(QStringLiteral(R"(\(\?(\w+)@((?:\w+@)*?\w+)@@[^\s)]*( 0x[0-9a-fA-F]+)?\))"));
    const auto shorten = [](const QString &line) {
        QString out;
        qsizetype at = 0;
        auto it = mangled.globalMatch(line);
        while (it.hasNext()) {
            const auto m = it.next();
            auto scopes = m.captured(2).split(QLatin1Char('@'));
            std::reverse(scopes.begin(), scopes.end());
            out += line.mid(at, m.capturedStart() - at) + QLatin1Char('(') + scopes.join(QStringLiteral("::")) +
                   QStringLiteral("::") + m.captured(1) + m.captured(3) + QLatin1Char(')');
            at = m.capturedEnd();
        }
        return out + line.mid(at);
    };
    static const QRegularExpression stamp(QStringLiteral(R"(^\d\d:\d\d:\d\d\.\d{3} )"));
    // Android's own housekeeping threads are left out of a hang report, and
    // threads that wait in the same place share one stack: the app's own and
    // the player's, which come last, then still fit in a link.
    static const QRegularExpression thread(QStringLiteral(R"(^Thread (\d+) \((.*)\):$)"));
    static const QRegularExpression housekeeping(QStringLiteral(
        "^(Signal Catcher|perfetto_hprof_|Jit thread pool|HeapTaskDaemon|ReferenceQueueD|Finalizer|Profile Saver|TracingMuxer|"
        "ProtoLog|hwuiTask|queued-work|ConscryptStats|MLHandler)"));
    static const QRegularExpression address(QStringLiteral("0x[0-9a-fA-F]{8,} "));
    QStringList lines;
    QHash<QString, qsizetype> stacks;
    const auto all = text.split(QLatin1Char('\n'));
    for (qsizetype i = 0; i < all.size(); ++i) {
        const auto m = thread.match(all[i]);
        if (!m.hasMatch()) {
            lines.append(all[i]);
            continue;
        }
        auto end = i + 1;
        while (end < all.size() && !all[end].trimmed().isEmpty())
            ++end;
        const auto stack = all.mid(i + 1, end - i - 1);
        const auto place = stack.join(QLatin1Char('\n')).remove(address);
        if (housekeeping.match(m.captured(2)).hasMatch()) {
            i = end;
        } else if (const auto same = stacks.constFind(place); same != stacks.cend()) {
            lines[*same].insert(lines[*same].size() - 1, QStringLiteral(", %1 (%2)").arg(m.captured(1), m.captured(2)));
            i = end;
        } else {
            stacks.insert(place, lines.size());
            lines += all.mid(i, end - i);
            i = end - 1;
        }
    }
    QStringList out;
    QSet<QString> seen;
    int repeated = 0;
    bool inLog = false;
    for (auto line : std::as_const(lines)) {
        line = shorten(line);
        if (line.startsWith(QLatin1String("Recent log:"))) {
            inLog = true;
        } else if (inLog && !line.trimmed().isEmpty()) {
            // The same warning many times over (one a frame) fills the
            // link before anything else can show.
            const auto key = QString(line).remove(stamp);
            if (seen.contains(key)) {
                ++repeated;
                continue;
            }
            seen.insert(key);
        }
        out.append(line);
    }
    if (repeated)
        out.append(QStringLiteral("(%1 repeated log lines left out)").arg(repeated));
    return out.join(QLatin1Char('\n'));
}

QString App::reportIssueUrl(const QString &text) const {
    // GitHub takes links of about 8 KB: the report's start (what happened
    // and the backtrace), shortened; the rest is pasted.
    const auto first = text.section(QLatin1Char('\n'), 0, 0);
    const auto what = text.section(QStringLiteral("What: "), 1).section(QLatin1Char('\n'), 0, 0);
    const auto title = first.contains(QLatin1String("crash"))  ? QStringLiteral("Crash: ") + what
                       : first.contains(QLatin1String("hang")) ? QStringLiteral("Hang: ") + what
                                                                : QStringLiteral("Problem report");
    const auto prompt = text.contains(QStringLiteral("Busy: mpv drawing"))
        ? QStringLiteral("What I was doing when the video froze (starting, seeking, switching episodes, resuming or other):\n\n"
                         "Device model and whether audio kept playing:\n\n")
        : QStringLiteral("What I was doing:\n\n\n");
    auto body = prompt + QStringLiteral("```\n%1\n```").arg(compactReport(text).left(5000));
    QUrl url(QStringLiteral("https://github.com/medium-gh/scancore/issues/new"));
    url.setQuery(QUrlQuery{{QStringLiteral("title"), title}, {QStringLiteral("body"), body}});
    return url.toString(QUrl::FullyEncoded);
}

} // namespace sc
