#pragma once

#include "core/Task.h"

#include <QJsonArray>
#include <QObject>
#include <QQmlEngine>
#include <QRectF>
#include <QTimer>
#include <QVariantMap>

#include <atomic>

class QSystemTrayIcon;

namespace sc {

// App-wide state for QML: settings, image/icon URLs, update checks,
// notifications, backups and maintenance.
class App : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QString version READ version CONSTANT)
    Q_PROPERTY(QString platform READ platform CONSTANT)
    // A phone or tablet (Android, iOS): touch layouts, no windows of its
    // own, no folders to show. `platform` stays for what only one system has.
    Q_PROPERTY(bool mobile READ mobile CONSTANT)
    Q_PROPERTY(QSize androidLaunchSize READ androidLaunchSize CONSTANT)
    // On a television: driven by a remote's D-pad (spatial focus, a focus
    // ring, Select presses).
    Q_PROPERTY(bool tv READ tv CONSTANT)
    // One property per setting, each with its own change: a binding on
    // App.settings.theme runs again when the theme changes and at no other
    // time. The signal is for a setting that did not exist until now.
    Q_PROPERTY(QObject *settings READ settingsForQml NOTIFY settingKeysChanged)
    // Goes up with every change, for what depends on all of them.
    Q_PROPERTY(int settingsRevision READ settingsRevision NOTIFY settingsChanged)
    Q_PROPERTY(QString dataFolder READ dataFolder CONSTANT)
    // The system's fixed-width font (Courier New, Menlo, Android's
    // monospace): "monospace" is no family on Windows or macOS, and looking
    // for it went through the installed fonts as the app started.
    Q_PROPERTY(QString monoFont READ monoFont CONSTANT)
    Q_PROPERTY(int manifestVersion READ manifestVersion NOTIFY manifestChanged)
    Q_PROPERTY(bool webEngine READ webEngine CONSTANT)
    // Browser checks and sign-ins open in a page inside SCANCORE: Qt
    // WebEngine's (Linux), or the system's browser engine (nativeBrowser:
    // Windows, macOS and iOS, NativeWebView.qml).
    Q_PROPERTY(bool embeddedBrowser READ embeddedBrowser CONSTANT)
    Q_PROPERTY(bool nativeBrowser READ nativeBrowser CONSTANT)
    // Android: battery optimisation is on for SCANCORE, so the system stops
    // it soon after it leaves the screen. Checked again on every return.
    // On mobile data, or a network that counts what goes over it.
    Q_PROPERTY(bool metered READ metered NOTIFY meteredChanged)
    Q_PROPERTY(bool batteryRestricted READ batteryRestricted NOTIFY batteryChanged)
    // SCANCORE's icon, one of appIcons (resources/branding/icons): on the
    // home screen of a phone, on the window and in the tray of a computer.
    // Empty where it cannot be changed.
    Q_PROPERTY(QString appIcon READ appIcon WRITE setAppIcon NOTIFY appIconChanged)
    Q_PROPERTY(QStringList appIcons READ appIcons CONSTANT)
    // The on-screen keyboard, a moment after the system reports it: QML
    // bound to Qt.inputMethod runs inside Qt's Android keyboard callback,
    // where a frame drawn meanwhile aborts the app (QTBUG-141579).
    // keyboardRect is in the units Qt.inputMethod.keyboardRectangle uses.
    Q_PROPERTY(bool keyboardVisible READ keyboardVisible NOTIFY keyboardChanged)
    Q_PROPERTY(QRectF keyboardRect READ keyboardRect NOTIFY keyboardChanged)
    // Several fingers are on the glass, or have been since the first came
    // down (none of them taps), and one that only rests beside another
    // (no pinch: FingerZoom.qml). Android and iOS; see Touch.h.
    Q_PROPERTY(bool severalFingers READ severalFingers NOTIFY fingersChanged)
    Q_PROPERTY(bool idleFinger READ idleFinger NOTIFY fingersChanged)
    // The episode is in a small window over other apps (Android): all of
    // SCANCORE is, so the player shows its picture and nothing else.
    Q_PROPERTY(bool pip READ pip NOTIFY pipChanged)

    // Development hook: SCANCORE_START='{"open": {...}, "autoResume": true}'
    // opens a page at startup for smoke tests and screenshots.
    Q_PROPERTY(QVariantMap startAction READ startAction CONSTANT)

public:

    static App *instance();
    static App *create(QQmlEngine *, QJSEngine *) { return instance(); }
    // Android's library check while SCANCORE is closed (main.cpp): no
    // window, no interface, and it ends when the check does.
    static void setWindowless(bool on);
    static bool windowless();

    QString version() const;
    QString platform() const;
    bool mobile() const;
    QSize androidLaunchSize() const;
    bool embeddedBrowser() const;
    bool nativeBrowser() const;
    QVariantMap settings() const { return m_settings; }
    Q_INVOKABLE QVariantMap allSettings() const { return m_settings; }
    QObject *settingsForQml() const { return m_live; }
    int settingsRevision() const { return m_settingsRevision; }
    // Sources the user pinned (setting pinnedSources: their keys) go first
    // in a list of sources, marked "pinned"; the rest keep their order.
    static void pinnedFirst(QVariantList &sources);
    // Incognito mode (setting "incognito"): no progress, history, activity,
    // tracker updates or Discord status.
    bool incognito() const { return m_settings.value(QStringLiteral("incognito")).toBool(); }
    QString dataFolder() const;
    QString monoFont() const;
    Q_INVOKABLE static QString bundledFont(const QString &family);
    int manifestVersion() const;
    bool webEngine() const;
    bool batteryRestricted() const { return m_batteryRestricted; }
    QString appIcon() const;
    void setAppIcon(const QString &key);
    static QStringList appIcons();
    bool keyboardVisible() const { return m_keyboardVisible; }
    static bool severalFingers();
    static bool idleFinger();
    QRectF keyboardRect() const { return m_keyboardRect; }
    bool tv() const;
    QVariantMap startAction() const;

    Q_INVOKABLE void setSetting(const QString &key, const QVariant &value);
    // A TV's remote: every D-pad and Select press goes first to
    // spatialFocus.windowKey(key), which moves the focus inside an open
    // menu, sheet or dialog (a popup's keys never reach the shell's own
    // handler) and brings a lost focus back.
    Q_INVOKABLE void routeTvKeys(QObject *window, QObject *spatialFocus);
    // Keyboard focus back to the app window from a native view inside it
    // (WebView2 keeps it once its page loads). Windows only; elsewhere a
    // request to activate the window.
    Q_INVOKABLE void reclaimFocus(QObject *window);
    // Stored and kept in `settings`, without a change signal: for what only
    // matters the next time it is read (a place to come back to).
    Q_INVOKABLE void rememberSetting(const QString &key, const QVariant &value);
    // The look (theme, Glass or Retro, accent, roundness, greeting) is the
    // same on every synced device: its stored settings and when one last
    // changed here, for the sync snapshot; and a newer one from another
    // device, applied on the interface thread. Both from any thread.
    static QJsonArray lookForSync();
    static bool mergeLook(const QJsonArray &look);
    // A value QML handed to a QVariant parameter, as plain data: JS arrays
    // and objects arrive as QJSValue, which JSON (the database, sync) turns
    // into null.
    static QVariant plain(const QVariant &value);
    Q_INVOKABLE QString image(const QString &url, const QString &referer = QString()) const;
    // The same picture small and well blurred, to stretch behind a page or a
    // card: blurred once, off the interface, instead of on every frame.
    Q_INVOKABLE QString softImage(const QString &url, const QString &referer = QString()) const;
    Q_INVOKABLE Task *cachedAnimation(const QString &url) const;
    // The covers behind the TV's opening, painted once into one picture: a
    // hundred of them are too much for a TV that is still starting. Its
    // address, or "" (none yet).
    Q_INVOKABLE QString coversPicture() const;
    // Paints it anew out of `covers`, those of them already on the disk,
    // unless it was today.
    Q_INVOKABLE void paintCovers(const QStringList &covers) const;
    Q_INVOKABLE QString icon(const QString &name, const QString &color) const;
    Q_INVOKABLE bool openBrowser(const QString &url) const;
    Q_INVOKABLE void openUrl(const QString &url) const;
    // Hands an account's key (otpauth://) to an authenticator app; false
    // when there is none.
    Q_INVOKABLE bool openAuthenticator(const QString &uri) const;
    // Before an embedded browser view loads anything (see WebBridge.h).
    Q_INVOKABLE void prepareWeb() const;
    // Android: send the app to the background, as Back on the first screen
    // does. Does nothing elsewhere.
    Q_INVOKABLE void moveToBackground() const;
    // Android: a site's browser check in the system web view (see
    // Platform.h); siteChecked(url) follows. False where there is none.
    Q_INVOKABLE bool openSiteCheck(const QString &url, const QString &title, const QString &doneLabel, bool browsing = false);
    // SCANCORE's own site or the sync server: no browser checks there.
    Q_INVOKABLE bool protectedSite(const QString &url) const;
    // The user agent to pass a site's check with: the extension's own when
    // one met the check, else SCANCORE's (Cloudflare ties the clearance to it).
    // Phones: what is open (Main's shell), kept as SCANCORE leaves the
    // screen; and given back, once, when the system closed it there and the
    // person returns to it (not after they closed it themselves, a few
    // hours, an update, or with incognito or the app lock on).
    Q_INVOKABLE void keepPlace(const QVariantMap &place);
    Q_INVOKABLE QVariantMap keptPlace();
    Q_INVOKABLE QString siteAgent(const QString &url) const;
    // A video track's language ("eng", "pt-BR") by its own name, or the
    // code when it is not known.
    Q_INVOKABLE QString languageName(const QString &code) const;
    // An audio or subtitle track as the player lists it, its language in the
    // app's own: "Japanese", "English · Signs & Songs", "Track 2".
    Q_INVOKABLE QString trackName(const QVariantMap &track) const;
    // What a title is about, from whatever markup its source wrote it in:
    // as styled text, and as words alone.
    Q_INVOKABLE static QString styled(const QString &text);
    Q_INVOKABLE static QString plain(const QString &text);
    // A site's check window: open (ad networks blocked meanwhile) or
    // closed, and whether an address is on the checked site.
    // A chapter's number as every source shares it (sc::chapterNumber).
    Q_INVOKABLE QString chapterNumber(const QString &number, const QString &title) const;
    Q_INVOKABLE void setSiteCheckOpen(bool open) const;
    Q_INVOKABLE bool sameSite(const QString &home, const QString &url) const;
    Q_INVOKABLE QString defaultAgent() const;
    // The reader passed a check in the window (desktop): extensions get the
    // site's cookies, then siteChecked(url) tells pages to try again.
    Q_INVOKABLE void finishSiteCheck(const QString &url);
    // The check window closed without the check being passed.
    Q_INVOKABLE void cancelSiteCheck(const QString &url);
    Q_INVOKABLE void askBatteryUnrestricted() const;
    // Android: the anime player's web view, and turning the phone for its
    // full screen (see Platform.h). Nothing elsewhere.
    Q_INVOKABLE void prepareWebPlayer() const;
    // Back: the player's own menu closes first (true if one was open).
    Q_INVOKABLE bool closeWebPlayerMenu() const;
    // False when nothing turns this screen (a computer; iOS before 16).
    Q_INVOKABLE bool setOrientation(const QString &mode) const;
    Q_INVOKABLE bool canTurn() const;
    // The player's swipes on phones (see platform::brightness).
    Q_INVOKABLE double screenBrightness() const;
    Q_INVOKABLE void setScreenBrightness(double level) const;
    Q_INVOKABLE double mediaVolume() const;
    Q_INVOKABLE void setMediaVolume(double level) const;
    Q_INVOKABLE void setBarIcons(bool darkScreen) const;
    // Android: the system bars shown or hidden (readers on full screen).
    Q_INVOKABLE void setSystemBars(bool shown) const;
    // Keeps the screen on while `holder` wants it (a playing video).
    Q_INVOKABLE void keepAwake(const QString &holder, bool on) const;
    // Android: volume keys come as volumeKey() instead of changing the
    // volume while on (the comic reader turns pages with them).
    Q_INVOKABLE void setVolumeKeys(bool on) const;
    // SCANCORE_PROFILE: the page now on screen, for the profiler's log.
    Q_PROPERTY(bool profiling READ profiling CONSTANT)
    bool profiling() const;
    Q_INVOKABLE void profilePlace(const QString &place) const;
    // With SCANCORE_PROFILE: frame times from start to stop (Profiler).
    Q_INVOKABLE void startFrameTimes() const;
    Q_INVOKABLE QVariantMap stopFrameTimes() const;
    // While a list is being picked from: everything up to the one clicked.
    Q_INVOKABLE bool shiftHeld() const;
    // The system knows of no way out (false where it does not say).
    Q_INVOKABLE bool offline() const;
    bool metered() const;
    Q_INVOKABLE void openFolder(const QString &path) const;
    // A file dialog's address as a path to show or store.
    Q_INVOKABLE QString localPath(const QUrl &url) const { return url.isLocalFile() ? url.toLocalFile() : url.toString(QUrl::FullyEncoded); }
    // The file's own name, asked of Android where the address does not say it.
    Q_INVOKABLE QString fileName(const QUrl &url) const;
    Q_INVOKABLE Task *prepareDocument(const QUrl &url) const;
    Q_INVOKABLE void copy(const QString &text) const;
    // Crash reports and diagnostics (see CrashLog): [{file, when, summary,
    // seen}], one report's text, the unseen ones, and sharing a text (the
    // system's share sheet on Android; false elsewhere).
    Q_INVOKABLE QVariantList crashReports() const;
    Q_INVOKABLE QString crashReport(const QString &file) const;
    Q_INVOKABLE QStringList unseenCrashReports() const;
    Q_INVOKABLE void markCrashReportSeen(const QString &file);
    Q_INVOKABLE void removeCrashReport(const QString &file);
    Q_INVOKABLE QString diagnostics() const;
    Q_INVOKABLE QString sanitizeDiagnostics(const QString &text) const;
    Q_INVOKABLE bool shareText(const QString &text, const QString &subject) const;
    // A word or passage from a novel: the device's dictionary or translator,
    // or Wiktionary where it has none.
    Q_INVOKABLE void lookUp(const QString &text) const;
    Q_INVOKABLE bool readerMenu(QObject *owner, const QRectF &selection, const QStringList &labels) const;
    // A comic page as a file of its own, to copy, save or share:
    // {path, suffix, mime}. Its own bytes (a JPEG stays one), or a PNG for
    // AVIF, which few other apps open.
    Q_INVOKABLE sc::Task *pageFile(const QString &url, const QString &referer) const;
    // That file: the picture onto the clipboard, a copy where the user
    // picked (a path or Android's content:// address), or the share sheet
    // (Android).
    Q_INVOKABLE bool copyImageFile(const QString &path, const QString &mime) const;
    Q_INVOKABLE bool saveFileTo(const QString &path, const QUrl &target) const;
    // A text as a file of its own, where the user picked.
    Q_INVOKABLE bool saveText(const QString &text, const QUrl &target) const;
    // A grabbed picture (ItemGrabResult.image), as a PNG.
    Q_INVOKABLE bool savePicture(const QVariant &image, const QUrl &target) const;
    // The speech bubble at `at` of a picture taken of `view` (its size), on
    // which the page lies at `page`: {box, frame, mask}, all in the view's
    // measure; empty when there is none (BubbleShape.h).
    Q_INVOKABLE sc::Task *bubbleAt(const QVariant &picture, const QPointF &at, const QRectF &page, const QSizeF &view, double most) const;
    // Where to put a file to share: under the app's files, which Android's
    // share sheet and clipboard can hand to other apps.
    Q_INVOKABLE QString sharedPath(const QString &name, const QString &suffix) const;
    Q_INVOKABLE bool shareFile(const QString &path, const QString &mime, const QString &subject) const;
    // A new GitHub issue for a report, its first part filled in.
    Q_INVOKABLE QString reportIssueUrl(const QString &text) const;
    // A report shortened for that link: Windows' mangled names read as
    // Class::function, and log lines already there once are left out.
    static QString compactReport(const QString &text);
    bool pip() const { return m_pip; }
    // Leaving SCANCORE now keeps its window (the small one).
    bool pipReady() const { return m_pip || m_pipReady; }
    Q_INVOKABLE bool pipAllowed() const;
    // While an episode plays: `byItself` when SCANCORE is left; `place` where
    // the video is in the window.
    Q_INVOKABLE void setPip(bool byItself, bool playing, double aspect, const QRectF &place, bool enter = false);
    // SCANCORE left the screen altogether: the small window was closed.
    void pipOver();
    // A light tick under the finger, where the device has one and its owner
    // left it on.
    Q_INVOKABLE void tick() const;
    // A TV that can change its rate to a video's.
    Q_INVOKABLE bool screenHasRates() const;
    // From the tray; `link` is opened when it is clicked.
    Q_INVOKABLE void notify(const QString &title, const QString &body, const QString &link = {});
    Q_INVOKABLE QString relativeTime(const QVariant &when) const;
    static QString relativeText(const QDateTime &time, qint64 now);
    // A day in words, in the app's language: "18 November", with the year
    // once it is another. `shape`: "w" puts the weekday to it, "y" the year
    // always, "s" the month in short.
    Q_INVOKABLE QString dayText(const QDateTime &when, const QString &shape = {}) const;
    static QString dayIn(const QDate &day, bool year, bool brief);
    // The part each chapter title names ("volume", "chapter", "extra"; see
    // chapterPart in core/Text.h), for the Volumes / Chapters / Extras tabs.
    Q_INVOKABLE QStringList chapterParts(const QStringList &titles) const;
    Q_INVOKABLE QString formatBytes(qint64 bytes) const;
    // Makes a binding depend on values it does not use, as in
    // `{ App.dependOn(Library.revision); return Library.isSaved(id) }`. The
    // QML compiler drops a bare `Library.revision;` statement, and with it
    // the dependency, so the binding would never update.
    Q_INVOKABLE void dependOn(const QVariant &, const QVariant & = {}, const QVariant & = {}) const {}
    // Development hook used by SCANCORE_START screenshots.
    Q_INVOKABLE bool saveWindowImage(QObject *window, const QString &path) const;
    // Moves `item` right after (or before) its sibling in stacking order,
    // which is also the order Column and Row lay children out in (page
    // sections, PageArranger.qml).
    // The open-source software in the app ({name, use, licence, file}),
    // then each video-player library's own notices when the build has them.
    Q_INVOKABLE QVariantList licences() const;
    // A licence text listed by licences().
    Q_INVOKABLE QString licenceText(const QString &file) const;
    Q_INVOKABLE void stackAfter(QObject *item, QObject *sibling) const;
    Q_INVOKABLE void stackBefore(QObject *item, QObject *sibling) const;

    // {available, version, url, notes}
    Q_INVOKABLE sc::Task *checkForUpdate();
    Q_INVOKABLE sc::Task *refreshSources();
    Q_INVOKABLE sc::Task *cacheSize();
    Q_INVOKABLE void clearCache();
    Q_INVOKABLE sc::Task *saveRecovery();
    Q_INVOKABLE QVariantList recoveryFiles() const;
    // The library was damaged and put together again at this start, said once:
    // {titles, copied, kept}, or empty (core/Rescue.h).
    Q_INVOKABLE QVariantMap takeRescue() const;
    Q_INVOKABLE void configureRecovery(const QUrl &folder, bool enabled);
    Q_INVOKABLE bool recoveryEnabled() const;
    // Android: a folder of the reader's own gets every copy too, as the
    // app's own are gone when it is uninstalled. "" when there is none.
    Q_INVOKABLE QString recoveryOutside() const;
    Q_INVOKABLE void pickRecoveryOutside();
    Q_INVOKABLE void dropRecoveryOutside();
    Q_INVOKABLE sc::Task *exportBackup(const QUrl &file);
    Q_INVOKABLE sc::Task *importBackup(const QUrl &file, bool previewOnly = false, bool merge = false, bool missingOnly = false);

    void startBackgroundWork();
    // Something big was just put away: once nothing moves, its memory goes
    // back to the system.
    Q_INVOKABLE void tidySoon();
    // Phones: another tab was opened. After a few seconds of rest, what it
    // needed to start goes back too (nothing on the thread that draws).
    Q_INVOKABLE void restSoon();
    void setTrayIcon(QSystemTrayIcon *tray);
    // A computer's windows and tray in the chosen icon.
    void showAppIcon();

signals:
    void meteredChanged();
    void settingsChanged();
    void settingKeysChanged();
    void manifestChanged();
    void updateAvailable(const QString &version, const QString &url);
    void activateRequested();
    // A file or link to open, given on the command line or by a later launch.
    void openRequested(const QString &target);
    void siteChecked(const QString &url);
    // The embedded browser received a site's Cloudflare clearance.
    void siteCleared(const QString &domain);
    // An extension met a check the hidden browser could not pass: open the
    // site's check now (Main.qml); its request waits for it.
    void browserCheckWanted(const QString &url);
    void batteryChanged();
    void appIconChanged();
    void keyboardChanged();
    void fingersChanged();
    // Android: the player's web view is ready to load (see prepareWebPlayer).
    void webPlayerPrepared();
    void volumeKey(bool down);
    // Android's back swipe as it goes (platform::setBackSwiped).
    void backSwiped(int state, double progress, bool fromRight);
    void pipChanged();
    // A button on the small window: seconds to skip, 0 to play or pause.
    void pipPressed(int seconds);
    void pipClosed();

private:
    // Extension requests waiting on the reader's browser check, by site.
    void askReader(const QString &url, std::function<void(const QJsonValue &)> answer);
    void answerReader(const QString &url, bool passed);
    QHash<QString, QList<std::function<void(const QJsonValue &)>>> m_readerChecks;
    // Private so QML uses create(): Qt builds its own instance of a
    // singleton it can default-construct, and C++ and QML would then
    // work on different objects.
    explicit App(QObject *parent = nullptr);

    void scheduleLibraryCheck();

    void keepSetting(const QString &key, const QVariant &value);
    QVariantMap m_settings;
    QObject *m_live = nullptr; // m_settings for the interface (QQmlPropertyMap)
    int m_settingsRevision = 0;
    void checkRecovery();
    bool m_savingRecovery = false;
    QTimer m_libraryTimer;
    void tidy();
    void watchFrames();
    QTimer *m_tidy = nullptr;
    QTimer *m_rest = nullptr;
    bool m_framesWatched = false;
    std::atomic<qint64> m_lastFrame{0};
    bool m_batteryRestricted = false;
    bool m_keyboardVisible = false;
    QRectF m_keyboardRect;
    bool m_running = false;
    bool m_applyingLook = false;
    QSystemTrayIcon *m_tray = nullptr;
    mutable QString m_appIcon;
    QString m_trayLink;
    bool m_pip = false;
    bool m_pipReady = false;
};

} // namespace sc
