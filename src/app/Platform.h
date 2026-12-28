#pragma once

#include <QByteArray>
#include <QImage>
#include <QRect>
#include <QRectF>
#include <QString>
#include <QStringList>

#include <functional>

namespace sc::platform {

// Android only (everything here answers false or does nothing elsewhere).

// Opens `url` in a browser check screen of Android's web view, with
// SCANCORE's user agent. When the reader leaves it, the site's cookies go
// into SCANCORE's cookie jar and to extensions that read the site, and
// `done(url)` runs on the GUI thread. False when there is no such screen.
bool openSiteCheck(const QString &url, const QString &title, const QString &doneLabel, bool browsing = false);
// A sign-in page in Android's web view, in a window of its own: `done` gets
// what `script` says on `home` once signed in there and the site's cookies,
// or both empty when it was closed. Nothing else sees either. False where
// there is no such window.
bool openSignIn(const QString &url, const QString &home, const QString &script, const QString &title, const QString &close,
                std::function<void(const QString &page, const QString &cookies)> done);
// Chrome's own (reduced) user agent at the version of Android's web view, as
// the extension host sends it; empty elsewhere.
QByteArray webViewAgent();
void setSiteCheckDone(std::function<void(const QString &url)> done);

// Battery optimisation stops the app soon after it leaves the screen
// (library update checks, downloads, reading aloud).
bool batteryRestricted();
// Android: where the keyboard is, in the window's physical pixels (the
// window neither pans nor resizes for it); empty while it is down.
QRectF keyboardRect();
// The system's question to let SCANCORE run unrestricted.
void askBatteryUnrestricted();
// Whether the device is charging (Android); true where SCANCORE cannot
// tell, so nothing waits for it.
bool charging();

// Android: the system's job that checks the library every `hours` hours
// while SCANCORE is closed (LibraryCheckJob.java); 0 cancels it. When it
// comes while SCANCORE runs, `check` runs on the GUI thread and answers
// whether it started a check, then calls libraryCheckDone() when that is
// over (a SCANCORE closing leaves it to one of its own).
void scheduleLibraryChecks(int hours, bool unmetered, bool charging);
void setLibraryCheck(std::function<bool()> check);
void libraryCheckDone();

// Android: what is left to download, so it goes on when SCANCORE leaves the
// screen (DownloadWork.java). `left` 0: nothing, or paused; `permille`
// below 0: unknown. `paused` runs on the GUI thread when the reader pauses
// from the notification.
void downloadState(int left, const QString &title, const QString &text, int permille);
void setDownloadsPaused(std::function<void()> paused);
// As SCANCORE starts: ends one that downloads without a window (`check`: the
// library check, which went on with the queue), and answers whether the
// reader paused it.
bool takeOverDownloads(bool check);

// A system notification: Android's, or a computer's own (DesktopNotices,
// told of by setNotifier); false where there is none, so the caller can use
// the tray instead.
struct Notice {
    QString title;
    QString body;
    // Replaces an earlier one with it.
    QString tag;
    // Opened by a tap (scancore://…); empty: SCANCORE as it was left.
    QString link = {};
    // A small picture file.
    QString picture = {};
    // Label and what it does: on Android what Notifications::carryOut takes,
    // on computers a link (Notifications::pressed).
    QList<std::pair<QString, QString>> buttons = {};
};
bool notify(const Notice &notice);
void setNotifier(std::function<bool(const Notice &)> shown);
// Something was tapped on a notification while SCANCORE runs; on the GUI
// thread.
void setNoticeTapped(std::function<void()> tapped);
// Android 13 and later: ask once to allow notifications.
void askNotificationPermission();
// Gives memory SCANCORE is done with back to the system. Takes a while: never
// on the interface's thread.
void returnMemory();
// Whether the system shows SCANCORE's notifications (Android 13+ asks).
bool notificationsAllowed();

// The anime player's web view, just created: lets its video start with sound
// and the page go full screen (see WebPlayer.java). `prepared` runs on the GUI
// thread once that is done (or no web view turned up).
void prepareWebPlayer();
void setWebPlayerPrepared(std::function<void()> prepared);
// Back while the player's own menu (in its page) is open: closes that menu
// and answers true; false when none is open.
bool closeWebPlayerMenu();
// Volume keys go to `pressed` (true for volume down) instead of changing the
// volume, while on (the comic reader's page turning).
void setVolumeKeys(bool on);
// Android 14 and later: a back swipe as it goes (0 started, 1 moved, 2 taken
// back, 3 let go: the Back key follows), how far (0 to 1) and from which side.
void setBackSwiped(std::function<void(int state, double progress, bool fromRight)> moved);
void setVolumeKeyPressed(std::function<void(bool down)> pressed);

// Android: an episode in a small window over other apps (Pip.java).
struct Pip {
    // Becomes one when SCANCORE is left (Android 12 and later), or now.
    bool byItself = false;
    bool enter = false;
    bool playing = false;
    double aspect = 16.0 / 9;
    // The video's place, in the screen's own pixels.
    QRect place;
};
// Whether the device has them and its owner allows SCANCORE one.
bool pipAllowed();
void setPip(const Pip &pip);
// It became one or came back, and its buttons (seconds; 0: play or pause);
// on the GUI thread.
void setPipHeard(std::function<void(bool)> shown, std::function<void(int)> pressed);
// Android: the line to the Discord app on this phone (DiscordLink.java).
// `said` hears its messages, and an empty one when the line is gone.
bool discordInstalled();
void openDiscord(qint64 application, std::function<void(const QByteArray &message)> said);
void sendDiscord(const QByteArray &message);
void closeDiscord();
// The same in a while, also when Android has put SCANCORE to sleep (0: not after all).
void closeDiscordLater(int milliseconds);

// The system's share sheet for a text (Android); false elsewhere.
bool shareText(const QString &text, const QString &subject);
// A word or passage in the device's dictionary or translator (Android's
// installed apps, macOS's Dictionary); false with none.
bool lookUp(const QString &text);
// Android: the share sheet for a file in the app's storage.
bool shareFile(const QString &path, const QString &mime, const QString &subject);
// Android: a file SCANCORE made onto the clipboard, for other apps to paste.
bool copyFile(const QString &path, const QString &mime);

// Lets multicast packets in on Wi-Fi (Android drops them otherwise), while
// looking for cast devices.
void holdMulticast(bool on);
// Android: asks to be the app that plays sound, or gives it up (Sound.java,
// SoundFocus::Taken); `taken` runs on the GUI thread.
void wantSound(bool on);
void setSoundTaken(std::function<void(int what)> taken);

// Offers a video to the other player apps (the system's chooser), with its
// headers ("Name: value"), title, start and subtitles for those that read
// them. False where there is none (desktop) or it failed.
bool openExternalPlayer(const QString &url, const QString &title, const QStringList &headers, int positionMs,
                        const QStringList &subtitles, const QStringList &subtitleNames, const QString &packageName = {});
// Android: whether `packageName` is installed (package visibility queries).
bool androidPackageInstalled(const QString &packageName);

// Decodes an image Qt cannot (AVIF) with Android's own decoder (Android 12
// and later); a null image elsewhere or when it fails. Any thread.
QImage decodeImage(const QByteArray &data);

// The player's full screen on phones: "landscape", "portrait" (until the
// phone is held upright) or "" (the system's rotation setting).
// False when nothing turns this screen (a computer; iOS before 16).
bool setOrientation(const QString &mode);
// Whether this screen follows such a wish: large ones ignore it from Android
// 16 on, and so does an iPad.
bool canTurn();
// The player's swipes (Android; elsewhere brightness() is -1 and nothing
// changes): the window's brightness 0-1 (below 0: the system's again) and
// the media volume 0-1.
double brightness();
void setBrightness(double level);
// A light tick under the finger (Android, iOS), as the system's own setting
// for touch vibration allows.
void tick();
double mediaVolume();
void setMediaVolume(double level);
// Light status/navigation bar icons for a dark screen, dark ones for a light one.
void setBarIcons(bool darkScreen);
// A television (Android TV): a D-pad, no touch screen.
bool isTv();
// Android: SCANCORE ended and opened again (Relaunch.java). False where
// it cannot (the caller quits instead).
bool relaunch();
// A TV's interface at about 1280 wide (Screen.tvScale): call before the
// application is made.
void scaleForTv();
// Android: the status and navigation bars shown or hidden (readers).
void setSystemBars(bool shown);
// Android: the screen's fastest refresh rate for this window, or the system's choice.
void setFastestRefresh(bool on);
// Android TV: the screen at a video's frames per second, 0 to put it back.
// Whether it changes for it (its picture is gone for a moment then).
bool matchVideo(double framesPerSecond);
// The screen has other rates to change to.
bool screenHasRates();
// Android: touches as the system's own lists take them. A finger that has
// moved more than the touch slop (ViewConfiguration's, 8 dp; Qt's own is
// 10 of its pixels, a third more on most phones) is scrolling, not
// tapping: the list it is in takes the touch at once. Qt's lists take it
// one move later, and never while they cannot move that way (pulling down
// at the top), so a short swipe or a pull at the top tapped the row,
// switch or menu under the finger and the page did not move.
void setUpTouch();

// Phones: the icon on the home screen (resources/branding/icons), as the
// system has it, and another one; empty and false where there is none to
// choose (a computer's window takes the picture itself, App::setAppIcon).
QString appIcon();
bool setAppIcon(const QString &key);

} // namespace sc::platform
