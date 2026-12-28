#include "Platform.h"

#include "SignInPages.h"
#include "Touch.h"

#ifdef Q_OS_ANDROID
#include "core/Cookies.h"
#include "core/Http.h"
#include "core/Task.h"
#include "extensions/ExtensionSource.h"
#include "extensions/LineHost.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QFile>
#include <QGuiApplication>
#include <QJniEnvironment>
#include <QJniObject>
#include <QNetworkCookie>
#include <QScreen>
#include <QStyleHints>
#include <QUrl>

#include <link.h>
#include <malloc.h>
#include <sys/mman.h>
#include <unistd.h>
#elif defined(Q_OS_WIN)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#elif defined(Q_OS_APPLE)
#include <QDesktopServices>
#include <QUrl>
#include <malloc/malloc.h>
#elif __has_include(<malloc.h>)
#include <malloc.h>
#endif
#ifdef Q_OS_IOS
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QGuiApplication>

#include <objc/message.h>
#include <objc/runtime.h>
#endif

namespace sc::platform {

namespace {

std::function<void(const QString &)> g_siteCheckDone;
std::function<void()> g_webPlayerPrepared;
std::function<void(bool)> g_volumeKey;
std::function<void(int)> g_soundTaken;

#ifdef Q_OS_ANDROID
constexpr auto kBrowserCheckClass = "com/mediumdev/scancore/BrowserCheck";
constexpr auto kPowerClass = "com/mediumdev/scancore/Power";
constexpr auto kNotifyClass = "com/mediumdev/scancore/Notify";
constexpr auto kWebPlayerClass = "com/mediumdev/scancore/WebPlayer";
constexpr auto kScreenClass = "com/mediumdev/scancore/Screen";
constexpr auto kAppIconClass = "com/mediumdev/scancore/AppIcon";
constexpr auto kVolumeKeysClass = "com/mediumdev/scancore/VolumeKeys";
constexpr auto kImagesClass = "com/mediumdev/scancore/Images";
constexpr auto kExternalPlayerClass = "com/mediumdev/scancore/ExternalPlayer";
constexpr auto kMulticastClass = "com/mediumdev/scancore/Multicast";
constexpr auto kSoundClass = "com/mediumdev/scancore/Sound";
constexpr auto kShareClass = "com/mediumdev/scancore/Share";
constexpr auto kLibraryCheckClass = "com/mediumdev/scancore/LibraryCheckJob";

std::function<bool()> g_libraryCheck;

constexpr auto kDownloadWorkClass = "com/mediumdev/scancore/DownloadWork";
std::function<void()> g_downloadsPaused;

jboolean jniDownloadsRunning(JNIEnv *, jclass) { return QCoreApplication::instance() && !QCoreApplication::closingDown(); }

void jniDownloadsPause(JNIEnv *, jclass) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [] {
            if (g_downloadsPaused)
                g_downloadsPaused();
        },
        Qt::QueuedConnection);
}

constexpr auto kNoticeActionClass = "com/mediumdev/scancore/NoticeAction";
std::function<void()> g_noticeTapped;

// On Android's main thread: whether this SCANCORE does what was tapped.
jboolean jniNoticeTapped(JNIEnv *, jclass) {
    auto *app = QCoreApplication::instance();
    if (!app || QCoreApplication::closingDown() || !g_noticeTapped)
        return false;
    QMetaObject::invokeMethod(app, [] { g_noticeTapped(); }, Qt::QueuedConnection);
    return true;
}

// On Android's main thread: whether this SCANCORE takes the check.
jboolean jniLibraryCheck(JNIEnv *, jclass) {
    auto *app = QCoreApplication::instance();
    if (!app || QCoreApplication::closingDown() || !g_libraryCheck)
        return false;
    QMetaObject::invokeMethod(
        app,
        [] {
            if (!g_libraryCheck || !g_libraryCheck())
                libraryCheckDone();
        },
        Qt::QueuedConnection);
    return true;
}

void jniSoundTaken(JNIEnv *, jclass, jint what) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [what] {
            if (g_soundTaken)
                g_soundTaken(what);
        },
        Qt::QueuedConnection);
}

void jniVolumeKey(JNIEnv *, jclass, jboolean down) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [down] {
            if (g_volumeKey)
                g_volumeKey(down);
        },
        Qt::QueuedConnection);
}

constexpr auto kPipClass = "com/mediumdev/scancore/Pip";
std::function<void(bool)> g_pipShown;
std::function<void(int)> g_pipPressed;

void jniPipShown(JNIEnv *, jclass, jboolean on) {
    QMetaObject::invokeMethod(QCoreApplication::instance(), [on] { if (g_pipShown) g_pipShown(on); }, Qt::QueuedConnection);
}

void jniPipPressed(JNIEnv *, jclass, jint seconds) {
    QMetaObject::invokeMethod(QCoreApplication::instance(), [seconds] { if (g_pipPressed) g_pipPressed(seconds); }, Qt::QueuedConnection);
}

constexpr auto kBackSwipeClass = "com/mediumdev/scancore/BackSwipe";
std::function<void(int, double, bool)> g_backSwiped;

void jniBackSwipe(JNIEnv *, jclass, jint state, jfloat progress, jboolean fromRight) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [=] {
            if (g_backSwiped)
                g_backSwiped(state, progress, fromRight);
        },
        Qt::QueuedConnection);
}

bool registerVolumeKeys() {
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeKey", "(Z)V", reinterpret_cast<void *>(jniVolumeKey)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kVolumeKeysClass, methods, 1);
    }();
    return registered;
}

QString javaString(JNIEnv *env, jstring s) {
    if (!s)
        return {};
    const jchar *chars = env->GetStringChars(s, nullptr);
    QString out(reinterpret_cast<const QChar *>(chars), env->GetStringLength(s));
    env->ReleaseStringChars(s, chars);
    return out;
}

constexpr auto kDiscordClass = "com/mediumdev/scancore/DiscordLink";
std::function<void(const QByteArray &)> g_discordSaid;

void jniDiscordSaid(JNIEnv *env, jclass, jstring message) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(), [said = javaString(env, message).toUtf8()] { if (g_discordSaid) g_discordSaid(said); }, Qt::QueuedConnection);
}

// "a=1; b=2" from Android's cookie store, for the site's host.
void jniSiteCheckDone(JNIEnv *env, jclass, jstring jurl, jstring jcookies) {
    const auto url = javaString(env, jurl);
    const auto header = javaString(env, jcookies);
    const QUrl site(url);
    QList<QNetworkCookie> cookies;
    // The web view keeps the real expiry; a month here is enough to carry
    // a check's pass (they last hours to days).
    const auto expires = QDateTime::currentDateTimeUtc().addDays(30);
    for (const auto &part : header.split(QLatin1Char(';'), Qt::SkipEmptyParts)) {
        const auto eq = part.indexOf(QLatin1Char('='));
        if (eq <= 0)
            continue;
        QNetworkCookie cookie(part.left(eq).trimmed().toUtf8(), part.mid(eq + 1).trimmed().toUtf8());
        cookie.setDomain(QLatin1Char('.') + site.host());
        cookie.setPath(QStringLiteral("/"));
        cookie.setExpirationDate(expires);
        cookies.append(cookie);
    }
    if (!cookies.isEmpty()) {
        CookieJar::shared().setCookiesFromUrl(cookies, site);
        CookieJar::shared().save();
    }
    // Pages try again once extensions have the cookies too.
    runInBackground([url] {
        try {
            if (!signInPage(url))
                ext::ExtensionSource::shareCookies(url);
        } catch (const Error &) {
            // The extension asks again if it still needs the check.
        }
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [url] {
                if (g_siteCheckDone)
                    g_siteCheckDone(url);
            },
            Qt::QueuedConnection);
    });
}

void jniWebPlayerPrepared(JNIEnv *, jclass) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [] {
            if (g_webPlayerPrepared)
                g_webPlayerPrepared();
        },
        Qt::QueuedConnection);
}

bool registerWebPlayer() {
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativePrepared", "()V", reinterpret_cast<void *>(jniWebPlayerPrepared)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kWebPlayerClass, methods, 1);
    }();
    return registered;
}

constexpr auto kSignInClass = "com/mediumdev/scancore/SignIn";
std::function<void(const QString &, const QString &)> g_signInDone;

void jniSignInDone(JNIEnv *env, jclass, jstring jpage, jstring jcookies) {
    QMetaObject::invokeMethod(
        QCoreApplication::instance(),
        [page = javaString(env, jpage), cookies = javaString(env, jcookies)] {
            if (const auto done = std::exchange(g_signInDone, {}))
                done(page, cookies);
        },
        Qt::QueuedConnection);
}

bool registerBrowserCheck() {
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeDone", "(Ljava/lang/String;Ljava/lang/String;)V", reinterpret_cast<void *>(jniSiteCheckDone)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kBrowserCheckClass, methods, 1);
    }();
    return registered;
}
#endif

} // namespace

QByteArray webViewAgent() {
#ifdef Q_OS_ANDROID
    // (Asked of the package: the web view itself takes a moment to load.)
    const auto package = QJniObject::callStaticObjectMethod("android/webkit/WebView", "getCurrentWebViewPackage", "()Landroid/content/pm/PackageInfo;");
    int major = package.isValid() ? package.getObjectField<jstring>("versionName").toString().section(QLatin1Char('.'), 0, 0).toInt() : 0;
    if (major < 60) { // a maker's own numbering
        const auto agent = QJniObject::callStaticObjectMethod("android/webkit/WebSettings", "getDefaultUserAgent", "(Landroid/content/Context;)Ljava/lang/String;",
                                                              QNativeInterface::QAndroidApplication::context().object());
        major = agent.isValid() ? agent.toString().section(QStringLiteral("Chrome/"), 1).section(QLatin1Char('.'), 0, 0).toInt() : 0;
    }
    if (major > 0)
        return "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + QByteArray::number(major) + ".0.0.0 Mobile Safari/537.36";
#endif
    return {};
}

void setSiteCheckDone(std::function<void(const QString &)> done) { g_siteCheckDone = std::move(done); }

void setVolumeKeyPressed(std::function<void(bool)> pressed) { g_volumeKey = std::move(pressed); }

void downloadState(int left, const QString &title, const QString &text, int permille) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kDownloadWorkClass, "state",
                                       "(Landroid/content/Context;ILjava/lang/String;Ljava/lang/String;ILjava/lang/String;Ljava/lang/String;)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jint(left),
                                       QJniObject::fromString(title).object<jstring>(), QJniObject::fromString(text).object<jstring>(), jint(permille),
                                       QJniObject::fromString(QCoreApplication::translate("DownloadsPage", "Downloads")).object<jstring>(),
                                       QJniObject::fromString(QCoreApplication::translate("DownloadsPage", "Pause")).object<jstring>());
#else
    Q_UNUSED(left)
    Q_UNUSED(title)
    Q_UNUSED(text)
    Q_UNUSED(permille)
#endif
}

void setDownloadsPaused(std::function<void()> paused) {
#ifdef Q_OS_ANDROID
    g_downloadsPaused = std::move(paused);
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeRunning", "()Z", reinterpret_cast<void *>(jniDownloadsRunning)},
            {"nativePause", "()V", reinterpret_cast<void *>(jniDownloadsPause)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kDownloadWorkClass, methods, 2);
    }();
    Q_UNUSED(registered)
#else
    Q_UNUSED(paused)
#endif
}

bool takeOverDownloads(bool check) {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kDownloadWorkClass, "takeOver", "(Landroid/content/Context;Z)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(), jboolean(check));
#else
    Q_UNUSED(check)
    return false;
#endif
}

void scheduleLibraryChecks(int hours, bool unmetered, bool charging) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kLibraryCheckClass, "schedule", "(Landroid/content/Context;IZZ)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jint(hours), jboolean(unmetered),
                                       jboolean(charging));
#else
    Q_UNUSED(hours)
    Q_UNUSED(unmetered)
    Q_UNUSED(charging)
#endif
}

void setLibraryCheck(std::function<bool()> check) {
#ifdef Q_OS_ANDROID
    g_libraryCheck = std::move(check);
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeCheck", "()Z", reinterpret_cast<void *>(jniLibraryCheck)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kLibraryCheckClass, methods, 1);
    }();
    Q_UNUSED(registered)
#else
    Q_UNUSED(check)
#endif
}

void libraryCheckDone() {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kLibraryCheckClass, "finished", "()V");
#endif
}

QImage decodeImage(const QByteArray &data) {
#ifdef Q_OS_ANDROID
    QJniEnvironment env;
    jbyteArray bytes = env->NewByteArray(jsize(data.size()));
    if (!bytes)
        return {};
    env->SetByteArrayRegion(bytes, 0, jsize(data.size()), reinterpret_cast<const jbyte *>(data.constData()));
    // [width, height, then ARGB pixels] or null.
    const auto answer = QJniObject::callStaticObjectMethod(kImagesClass, "decode", "([B)[I", bytes);
    env->DeleteLocalRef(bytes);
    const auto result = answer.object<jintArray>();
    if (env.checkAndClearExceptions() || !result)
        return {};
    const jsize length = env->GetArrayLength(result);
    if (length < 2)
        return {};
    jint size[2];
    env->GetIntArrayRegion(result, 0, 2, size);
    QImage image;
    if (size[0] > 0 && size[1] > 0 && qint64(size[0]) * size[1] == length - 2) {
        // Android's ARGB ints are QImage's ARGB32 in memory.
        image = QImage(size[0], size[1], QImage::Format_ARGB32);
        if (!image.isNull())
            for (int y = 0; y < size[1]; ++y)
                env->GetIntArrayRegion(result, 2 + y * size[0], size[0], reinterpret_cast<jint *>(image.scanLine(y)));
    }
    return image;
#else
    Q_UNUSED(data)
    return {};
#endif
}

bool pipAllowed() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kPipClass, "allowed", "(Landroid/content/Context;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object());
#else
    return false;
#endif
}

void setPip(const Pip &pip) {
#ifdef Q_OS_ANDROID
    const auto text = [](const char *s) { return QJniObject::fromString(QCoreApplication::translate("NativePlayer", s)); };
    const auto back = text(QT_TRANSLATE_NOOP("NativePlayer", "Back 10 seconds")), play = text(QT_TRANSLATE_NOOP("NativePlayer", "Play or pause")),
               forward = text(QT_TRANSLATE_NOOP("NativePlayer", "Forward 10 seconds"));
    QJniObject::callStaticMethod<void>(kPipClass, "set",
                                       "(Landroid/app/Activity;ZZZDIIIILjava/lang/String;Ljava/lang/String;Ljava/lang/String;)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jboolean(pip.byItself), jboolean(pip.enter),
                                       jboolean(pip.playing), jdouble(pip.aspect), jint(pip.place.left()), jint(pip.place.top()),
                                       jint(pip.place.x() + pip.place.width()), jint(pip.place.y() + pip.place.height()), back.object<jstring>(),
                                       play.object<jstring>(), forward.object<jstring>());
#else
    Q_UNUSED(pip)
#endif
}

void setPipHeard(std::function<void(bool)> shown, std::function<void(int)> pressed) {
#ifdef Q_OS_ANDROID
    g_pipShown = std::move(shown);
    g_pipPressed = std::move(pressed);
    const JNINativeMethod methods[] = {
        {"nativeShown", "(Z)V", reinterpret_cast<void *>(jniPipShown)},
        {"nativePressed", "(I)V", reinterpret_cast<void *>(jniPipPressed)},
    };
    QJniEnvironment env;
    env.registerNativeMethods(kPipClass, methods, 2);
#else
    Q_UNUSED(shown)
    Q_UNUSED(pressed)
#endif
}

bool discordInstalled() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kDiscordClass, "installed", "(Landroid/content/Context;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object());
#else
    return false;
#endif
}

void openDiscord(qint64 application, std::function<void(const QByteArray &)> said) {
#ifdef Q_OS_ANDROID
    g_discordSaid = std::move(said);
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeSaid", "(Ljava/lang/String;)V", reinterpret_cast<void *>(jniDiscordSaid)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kDiscordClass, methods, 1);
    }();
    if (registered)
        QJniObject::callStaticMethod<void>(kDiscordClass, "open", "(Landroid/content/Context;J)V",
                                           QNativeInterface::QAndroidApplication::context().object(), jlong(application));
#else
    Q_UNUSED(application)
    Q_UNUSED(said)
#endif
}

void sendDiscord(const QByteArray &message) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kDiscordClass, "send", "(Ljava/lang/String;)V",
                                       QJniObject::fromString(QString::fromUtf8(message)).object<jstring>());
#else
    Q_UNUSED(message)
#endif
}

void closeDiscord() {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kDiscordClass, "close", "()V");
#endif
}

void closeDiscordLater(int milliseconds) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kDiscordClass, "closeLater", "(Landroid/content/Context;J)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jlong(milliseconds));
#else
    Q_UNUSED(milliseconds)
#endif
}

void setBackSwiped(std::function<void(int, double, bool)> moved) {
#ifdef Q_OS_ANDROID
    if (QNativeInterface::QAndroidApplication::sdkVersion() < 34)
        return;
    g_backSwiped = std::move(moved);
    const JNINativeMethod methods[] = {
        {"nativeMoved", "(IFZ)V", reinterpret_cast<void *>(jniBackSwipe)},
    };
    QJniEnvironment env;
    if (env.registerNativeMethods(kBackSwipeClass, methods, 1))
        QJniObject::callStaticMethod<void>(kBackSwipeClass, "setReady", "()V");
#else
    Q_UNUSED(moved)
#endif
}

void setVolumeKeys(bool on) {
#ifdef Q_OS_ANDROID
    if (!registerVolumeKeys())
        return;
    QJniObject::callStaticMethod<void>(kVolumeKeysClass, "setCapture", "(Landroid/app/Activity;Z)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jboolean(on));
#else
    Q_UNUSED(on)
#endif
}

bool openSignIn(const QString &url, const QString &home, const QString &script, const QString &title, const QString &close,
                std::function<void(const QString &, const QString &)> done) {
#ifdef Q_OS_ANDROID
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeDone", "(Ljava/lang/String;Ljava/lang/String;)V", reinterpret_cast<void *>(jniSignInDone)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kSignInClass, methods, 1);
    }();
    if (!registered)
        return false;
    g_signInDone = std::move(done);
    QJniObject::callStaticMethod<void>(
        kSignInClass, "start",
        "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)V",
        QNativeInterface::QAndroidApplication::context().object(), QJniObject::fromString(url).object<jstring>(),
        QJniObject::fromString(home).object<jstring>(), QJniObject::fromString(script).object<jstring>(),
        QJniObject::fromString(title).object<jstring>(), QJniObject::fromString(close).object<jstring>());
    return true;
#else
    Q_UNUSED(url)
    Q_UNUSED(home)
    Q_UNUSED(script)
    Q_UNUSED(title)
    Q_UNUSED(close)
    Q_UNUSED(done)
    return false;
#endif
}

bool openSiteCheck(const QString &url, const QString &title, const QString &doneLabel, bool browsing) {
#ifdef Q_OS_ANDROID
    if (!registerBrowserCheck())
        return false;
    // AniList's sign-in only hands back a token in its address, and nothing
    // uses its cookies afterwards, so it keeps the web view's own user agent
    // (empty: BrowserCheck leaves it as it is). SCANCORE's desktop Chrome
    // agent on a TV box's older web view did not match what the page saw,
    // and Cloudflare refused the check.
    const QUrl address(url);
    const bool signInOnly = (address.host() == QLatin1String("anilist.co") && address.path().startsWith(QLatin1String("/api/v2/oauth/"))) ||
                            signInPage(url);
    QJniObject::callStaticMethod<void>(
        kBrowserCheckClass, "start", "(Landroid/content/Context;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;Z)V",
        QNativeInterface::QAndroidApplication::context().object(), QJniObject::fromString(url).object<jstring>(),
        QJniObject::fromString(signInOnly ? QString() : ext::ExtensionSource::checkAgent(url)).object<jstring>(),
        QJniObject::fromString(title).object<jstring>(), QJniObject::fromString(doneLabel).object<jstring>(), jboolean(browsing));
    return true;
#else
    Q_UNUSED(url)
    Q_UNUSED(title)
    Q_UNUSED(doneLabel)
    Q_UNUSED(browsing)
    return false;
#endif
}

QRectF keyboardRect() {
#ifdef Q_OS_ANDROID
    const QJniObject measured = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Keyboard", "measure", "(Landroid/app/Activity;)[I",
                                                                  QNativeInterface::QAndroidApplication::context().object());
    if (!measured.isValid())
        return {};
    QJniEnvironment env;
    const auto array = measured.object<jintArray>();
    if (env->GetArrayLength(array) < 2)
        return {};
    jint values[2];
    env->GetIntArrayRegion(array, 0, 2, values);
    if (values[1] <= 0)
        return {};
    qreal width = 0;
    if (auto *screen = QGuiApplication::primaryScreen())
        width = screen->geometry().width() * screen->devicePixelRatio();
    return QRectF(0, values[0], width, values[1]);
#else
    return {};
#endif
}

bool batteryRestricted() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kPowerClass, "restricted", "(Landroid/content/Context;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object());
#else
    return false;
#endif
}

bool charging() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kPowerClass, "charging", "(Landroid/content/Context;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object());
#else
    return true;
#endif
}

void askBatteryUnrestricted() {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kPowerClass, "ask", "(Landroid/content/Context;)V",
                                       QNativeInterface::QAndroidApplication::context().object());
#endif
}

bool shareText(const QString &text, const QString &subject) {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kShareClass, "text", "(Landroid/app/Activity;Ljava/lang/String;Ljava/lang/String;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(),
                                                  QJniObject::fromString(text).object<jstring>(), QJniObject::fromString(subject).object<jstring>());
#else
    Q_UNUSED(text)
    Q_UNUSED(subject)
    return false;
#endif
}

bool lookUp(const QString &text) {
#if defined(Q_OS_ANDROID)
    return QJniObject::callStaticMethod<jboolean>(kShareClass, "lookUp", "(Landroid/app/Activity;Ljava/lang/String;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(),
                                                  QJniObject::fromString(text).object<jstring>());
#elif defined(Q_OS_MACOS)
    return QDesktopServices::openUrl(QUrl(QStringLiteral("dict://") + QString::fromUtf8(QUrl::toPercentEncoding(text))));
#else
    Q_UNUSED(text)
    return false;
#endif
}

bool shareFile(const QString &path, const QString &mime, const QString &subject) {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kShareClass, "file",
                                                  "(Landroid/app/Activity;Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(),
                                                  QJniObject::fromString(path).object<jstring>(), QJniObject::fromString(mime).object<jstring>(),
                                                  QJniObject::fromString(subject).object<jstring>());
#else
    Q_UNUSED(path)
    Q_UNUSED(mime)
    Q_UNUSED(subject)
    return false;
#endif
}

bool copyFile(const QString &path, const QString &mime) {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kShareClass, "copy", "(Landroid/app/Activity;Ljava/lang/String;Ljava/lang/String;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(),
                                                  QJniObject::fromString(path).object<jstring>(), QJniObject::fromString(mime).object<jstring>());
#else
    Q_UNUSED(path)
    Q_UNUSED(mime)
    return false;
#endif
}

void holdMulticast(bool on) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kMulticastClass, "hold", "(Landroid/content/Context;Z)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jboolean(on));
#else
    Q_UNUSED(on)
#endif
}

void wantSound(bool on) {
#ifdef Q_OS_ANDROID
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeTaken", "(I)V", reinterpret_cast<void *>(jniSoundTaken)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kSoundClass, methods, 1);
    }();
    if (registered)
        QJniObject::callStaticMethod<void>(kSoundClass, "want", "(Landroid/content/Context;Z)V",
                                           QNativeInterface::QAndroidApplication::context().object(), jboolean(on));
#else
    Q_UNUSED(on)
#endif
}

void setSoundTaken(std::function<void(int)> taken) { g_soundTaken = std::move(taken); }

bool androidPackageInstalled(const QString &packageName) {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(
        kExternalPlayerClass, "installed", "(Landroid/app/Activity;Ljava/lang/String;)Z",
        QNativeInterface::QAndroidApplication::context().object(), QJniObject::fromString(packageName).object<jstring>());
#else
    Q_UNUSED(packageName)
    return false;
#endif
}

bool openExternalPlayer(const QString &url, const QString &title, const QStringList &headers, int positionMs,
                        const QStringList &subtitles, const QStringList &subtitleNames, const QString &packageName) {
#ifdef Q_OS_ANDROID
    QJniEnvironment env;
    const auto strings = [&](const QStringList &list) {
        auto *array = env->NewObjectArray(jsize(list.size()), env.findClass("java/lang/String"), nullptr);
        for (int i = 0; i < list.size(); ++i)
            env->SetObjectArrayElement(array, i, QJniObject::fromString(list[i]).object<jstring>());
        return array;
    };
    auto *headerArray = strings(headers);
    auto *subtitleArray = strings(subtitles);
    auto *nameArray = strings(subtitleNames);
    const bool ok = QJniObject::callStaticMethod<jboolean>(
        kExternalPlayerClass, "open",
        "(Landroid/app/Activity;Ljava/lang/String;Ljava/lang/String;[Ljava/lang/String;I[Ljava/lang/String;[Ljava/lang/String;Ljava/lang/String;)Z",
        QNativeInterface::QAndroidApplication::context().object(), QJniObject::fromString(url).object<jstring>(),
        QJniObject::fromString(title).object<jstring>(), headerArray, jint(positionMs), subtitleArray, nameArray,
        QJniObject::fromString(packageName).object<jstring>());
    env->DeleteLocalRef(headerArray);
    env->DeleteLocalRef(subtitleArray);
    env->DeleteLocalRef(nameArray);
    return ok;
#else
    Q_UNUSED(url)
    Q_UNUSED(title)
    Q_UNUSED(headers)
    Q_UNUSED(positionMs)
    Q_UNUSED(subtitles)
    Q_UNUSED(subtitleNames)
    Q_UNUSED(packageName)
    return false;
#endif
}

static std::function<bool(const Notice &)> g_notifier;

bool notify(const Notice &notice) {
#ifdef Q_OS_ANDROID
    QJsonArray buttons;
    for (const auto &[label, act] : notice.buttons)
        buttons.append(QJsonObject{{"label", label}, {"act", act}});
    const QJsonObject all{{"title", notice.title}, {"body", notice.body},       {"tag", notice.tag},
                          {"link", notice.link},   {"picture", notice.picture}, {"buttons", buttons},
                          {"channel", QCoreApplication::translate("Notifications", "Updates and announcements")}};
    QJniObject::callStaticMethod<void>(kNotifyClass, "show", "(Landroid/content/Context;Ljava/lang/String;)V",
                                       QNativeInterface::QAndroidApplication::context().object(),
                                       QJniObject::fromString(QString::fromUtf8(QJsonDocument(all).toJson(QJsonDocument::Compact))).object<jstring>());
    return true;
#else
    return g_notifier && g_notifier(notice);
#endif
}

void setNotifier(std::function<bool(const Notice &)> shown) { g_notifier = std::move(shown); }

void setNoticeTapped(std::function<void()> tapped) {
#ifdef Q_OS_ANDROID
    g_noticeTapped = std::move(tapped);
    static const bool registered = [] {
        const JNINativeMethod methods[] = {
            {"nativeTapped", "()Z", reinterpret_cast<void *>(jniNoticeTapped)},
        };
        QJniEnvironment env;
        return env.registerNativeMethods(kNoticeActionClass, methods, 1);
    }();
    Q_UNUSED(registered)
#else
    Q_UNUSED(tapped)
#endif
}

void askNotificationPermission() {
#ifdef Q_OS_ANDROID
    QNativeInterface::QAndroidApplication::runOnAndroidMainThread([] {
        QJniObject::callStaticMethod<void>(kNotifyClass, "ask", "(Landroid/content/Context;)V",
                                           QNativeInterface::QAndroidApplication::context().object());
    });
#endif
}

bool notificationsAllowed() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kNotifyClass, "allowed", "(Landroid/content/Context;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object());
#else
    return true;
#endif
}

void setWebPlayerPrepared(std::function<void()> prepared) { g_webPlayerPrepared = std::move(prepared); }

void prepareWebPlayer() {
#ifdef Q_OS_ANDROID
    if (!registerWebPlayer()) {
        if (g_webPlayerPrepared)
            g_webPlayerPrepared();
        return;
    }
    QJniObject::callStaticMethod<void>(kWebPlayerClass, "prepare", "(Landroid/app/Activity;)V",
                                       QNativeInterface::QAndroidApplication::context().object());
#endif
}

bool closeWebPlayerMenu() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kWebPlayerClass, "closeMenu", "(Landroid/app/Activity;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object());
#else
    return false;
#endif
}

bool setOrientation(const QString &mode) {
#if defined(Q_OS_ANDROID)
    QJniObject::callStaticMethod<void>(kScreenClass, "orient", "(Landroid/app/Activity;Ljava/lang/String;)V",
                                       QNativeInterface::QAndroidApplication::context().object(),
                                       QJniObject::fromString(mode).object<jstring>());
    return true;
#elif defined(Q_OS_IOS)
    // iOS 16 and later turn the window's scene when asked.
    const auto call = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend);
    const auto type = reinterpret_cast<id>(objc_getClass("UIWindowSceneGeometryPreferencesIOS"));
    const auto application = reinterpret_cast<id>(objc_getClass("UIApplication"));
    if (!type || !application)
        return false;
    const auto scenes = call(call(application, sel_registerName("sharedApplication")), sel_registerName("connectedScenes"));
    const auto scene = scenes ? call(scenes, sel_registerName("anyObject")) : nullptr;
    if (!scene)
        return false;
    // It turns once, and a wish that already holds changes nothing: a screen
    // that was upright before is asked to be so again, or it would stay on
    // its side.
    static bool asked = false, upright = false, before = false;
    static QElapsedTimer freed;
    const bool landscape = mode == QLatin1String("landscape");
    if (landscape && !asked) {
        const auto now = reinterpret_cast<long (*)(id, SEL)>(objc_msgSend)(scene, sel_registerName("interfaceOrientation"));
        // Upright or upside down; or one page closes as the next opens, and
        // the screen is still on its way back.
        upright = now == 1 || now == 2 || (before && freed.isValid() && freed.elapsed() < 2000);
    }
    // UIInterfaceOrientationMask: on its side either way, upright, or any
    // but upside down.
    const unsigned long mask = landscape ? 24 : (upright || mode == QLatin1String("portrait")) ? 2 : 26;
    if (mode.isEmpty()) {
        before = upright;
        freed.start();
    }
    asked = landscape;
    upright = upright && landscape;
    const auto wish = reinterpret_cast<id (*)(id, SEL, unsigned long)>(objc_msgSend)(
        call(type, sel_registerName("alloc")), sel_registerName("initWithInterfaceOrientations:"), mask);
    reinterpret_cast<void (*)(id, SEL, id, id)>(objc_msgSend)(scene, sel_registerName("requestGeometryUpdateWithPreferences:errorHandler:"), wish,
                                                              nullptr);
    call(wish, sel_registerName("release"));
    return true;
#else
    Q_UNUSED(mode)
    return false;
#endif
}

bool canTurn() {
#if defined(Q_OS_ANDROID)
    if (QNativeInterface::QAndroidApplication::sdkVersion() < 36)
        return true;
    const auto configuration = QJniObject(QNativeInterface::QAndroidApplication::context())
                                   .callObjectMethod("getResources", "()Landroid/content/res/Resources;")
                                   .callObjectMethod("getConfiguration", "()Landroid/content/res/Configuration;");
    return !configuration.isValid() || configuration.getField<jint>("smallestScreenWidthDp") < 600;
#elif defined(Q_OS_IOS)
    const auto device = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend)(reinterpret_cast<id>(objc_getClass("UIDevice")),
                                                                      sel_registerName("currentDevice"));
    // UIUserInterfaceIdiomPhone is 0.
    return device && reinterpret_cast<long (*)(id, SEL)>(objc_msgSend)(device, sel_registerName("userInterfaceIdiom")) == 0;
#else
    return false;
#endif
}

double brightness() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jfloat>(kScreenClass, "brightness", "(Landroid/app/Activity;)F",
                                                QNativeInterface::QAndroidApplication::context().object());
#else
    return -1;
#endif
}

void tick() {
#if defined(Q_OS_ANDROID)
    QJniObject::callStaticMethod<void>(kScreenClass, "tick", "(Landroid/app/Activity;)V", QNativeInterface::QAndroidApplication::context().object());
#elif defined(Q_OS_IOS)
    // Kept: made ready once, it answers at once.
    static const auto generator = [] {
        const auto make = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend);
        const auto type = reinterpret_cast<id>(objc_getClass("UISelectionFeedbackGenerator"));
        return type ? make(make(type, sel_registerName("alloc")), sel_registerName("init")) : nullptr;
    }();
    if (generator)
        reinterpret_cast<void (*)(id, SEL)>(objc_msgSend)(generator, sel_registerName("selectionChanged"));
#endif
}

QString appIcon() {
#if defined(Q_OS_ANDROID)
    return QJniObject::callStaticObjectMethod(kAppIconClass, "current", "(Landroid/content/Context;)Ljava/lang/String;",
                                              QNativeInterface::QAndroidApplication::context().object()).toString();
#elif defined(Q_OS_IOS)
    // UIApplication's alternate icons, named in Info.plist by the same keys.
    const auto app = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend)(reinterpret_cast<id>(objc_getClass("UIApplication")), sel_registerName("sharedApplication"));
    if (!app || !reinterpret_cast<BOOL (*)(id, SEL)>(objc_msgSend)(app, sel_registerName("supportsAlternateIcons")))
        return {};
    const auto name = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend)(app, sel_registerName("alternateIconName"));
    return name ? QString::fromUtf8(reinterpret_cast<const char *(*)(id, SEL)>(objc_msgSend)(name, sel_registerName("UTF8String"))) : QStringLiteral("black");
#else
    return {};
#endif
}

bool setAppIcon(const QString &key) {
#if defined(Q_OS_ANDROID)
    return QJniObject::callStaticMethod<jboolean>(kAppIconClass, "use", "(Landroid/content/Context;Ljava/lang/String;)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(), QJniObject::fromString(key).object<jstring>());
#elif defined(Q_OS_IOS)
    if (appIcon().isEmpty())
        return false;
    const auto app = reinterpret_cast<id (*)(id, SEL)>(objc_msgSend)(reinterpret_cast<id>(objc_getClass("UIApplication")), sel_registerName("sharedApplication"));
    const id name = key == QLatin1String("black") ? nullptr
        : reinterpret_cast<id (*)(id, SEL, const char *)>(objc_msgSend)(reinterpret_cast<id>(objc_getClass("NSString")), sel_registerName("stringWithUTF8String:"), key.toUtf8().constData());
    reinterpret_cast<void (*)(id, SEL, id, id)>(objc_msgSend)(app, sel_registerName("setAlternateIconName:completionHandler:"), name, nullptr);
    return true;
#else
    Q_UNUSED(key)
    return false;
#endif
}

void setBrightness(double level) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kScreenClass, "setBrightness", "(Landroid/app/Activity;F)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jfloat(level));
#else
    Q_UNUSED(level)
#endif
}

double mediaVolume() {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jfloat>(kScreenClass, "mediaVolume", "(Landroid/app/Activity;)F",
                                                QNativeInterface::QAndroidApplication::context().object());
#else
    return -1;
#endif
}

void setMediaVolume(double level) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kScreenClass, "setMediaVolume", "(Landroid/app/Activity;F)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jfloat(level));
#else
    Q_UNUSED(level)
#endif
}

void setFastestRefresh(bool on) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kScreenClass, "fastestRefresh", "(Landroid/app/Activity;Z)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jboolean(on));
#else
    Q_UNUSED(on)
#endif
}

bool screenHasRates() {
#ifdef Q_OS_ANDROID
    static const bool has = QJniObject::callStaticMethod<jboolean>(kScreenClass, "hasRates", "(Landroid/app/Activity;)Z",
                                                                   QNativeInterface::QAndroidApplication::context().object());
    return has;
#else
    return false;
#endif
}

bool matchVideo(double framesPerSecond) {
#ifdef Q_OS_ANDROID
    return QJniObject::callStaticMethod<jboolean>(kScreenClass, "matchVideo", "(Landroid/app/Activity;F)Z",
                                                  QNativeInterface::QAndroidApplication::context().object(), jfloat(framesPerSecond));
#else
    Q_UNUSED(framesPerSecond)
    return false;
#endif
}

void setUpTouch() {
#ifdef Q_OS_ANDROID
    const auto configuration = QJniObject::callStaticObjectMethod(
        "android/view/ViewConfiguration", "get", "(Landroid/content/Context;)Landroid/view/ViewConfiguration;",
        QNativeInterface::QAndroidApplication::context().object());
    const auto *screen = QGuiApplication::primaryScreen();
    if (configuration.isValid() && screen && screen->devicePixelRatio() > 0) {
        const int slop = configuration.callMethod<jint>("getScaledTouchSlop");
        if (const int distance = qRound(slop / screen->devicePixelRatio()); distance > 0)
            QGuiApplication::styleHints()->setStartDragDistance(distance);
    }
#endif
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    touch::install(qApp);
#endif
}

void scaleForTv() {
#ifdef Q_OS_ANDROID
    // Before the application exists (QT_SCALE_FACTOR is read as it starts);
    // the activity's context is there already. Set by hand, it stays.
    if (!qEnvironmentVariableIsEmpty("QT_SCALE_FACTOR"))
        return;
    const auto context = QNativeInterface::QAndroidApplication::context();
    if (!context.isValid())
        return;
    const float scale = QJniObject::callStaticMethod<jfloat>(kScreenClass, "tvScale", "(Landroid/content/Context;)F", context.object());
    if (scale > 0.4f && scale < 0.99f)
        qputenv("QT_SCALE_FACTOR", QByteArray::number(scale, 'f', 3));
#endif
}

bool isTv() {
#ifdef Q_OS_ANDROID
    static const bool tv = QJniObject::callStaticMethod<jboolean>(kScreenClass, "isTv", "(Landroid/content/Context;)Z",
                                                                  QNativeInterface::QAndroidApplication::context().object());
    return tv;
#else
    // SCANCORE_TV=1 tries the TV's remote navigation on a computer.
    return qEnvironmentVariableIsSet("SCANCORE_TV");
#endif
}

bool relaunch() {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>("com/mediumdev/scancore/Relaunch", "start", "(Landroid/content/Context;)V",
                                       QNativeInterface::QAndroidApplication::context().object());
    return true;
#else
    return false;
#endif
}

#ifdef Q_OS_ANDROID
namespace {

// Our own program code, as mapped from the package: [start, end) of each
// range that is only ever read from the file.
QList<std::pair<quintptr, quintptr>> packageCode() {
    QList<std::pair<quintptr, quintptr>> mapped;
    QFile maps(QStringLiteral("/proc/self/maps"));
    if (!maps.open(QIODevice::ReadOnly))
        return mapped;
    const auto lines = maps.readAll().split('\n');
    for (const auto &line : lines) {
        // 7f…-7f… r-xp 00000000 fe:2c 1234   /data/app/…/base.apk
        if (!line.contains(" /data/app/") || !line.contains("/com.mediumdev.scancore"))
            continue;
        const auto dash = line.indexOf('-');
        const auto space = line.indexOf(' ');
        if (dash < 0 || space < dash || line.size() < space + 5 || line[space + 1] != 'r' || line[space + 2] != '-' || line[space + 4] != 'p')
            continue;
        mapped.append({quintptr(line.left(dash).toULongLong(nullptr, 16)), quintptr(line.mid(dash + 1, space - dash - 1).toULongLong(nullptr, 16))});
    }
    return mapped;
}

} // namespace
#endif

void returnMemory() {
#if defined(Q_OS_ANDROID)
    // The allocator keeps what is freed for the next request.
    if (mallopt(M_PURGE_ALL, 0) == 0)
        mallopt(M_PURGE, 0);
    // Program code that ran once (starting up, a page since closed) stays in
    // memory and counts as SCANCORE's. Let go of here, what still runs comes
    // back from the system's file cache as it does. Only parts no one can
    // have written to: not the libraries' relocated tables, and nothing the
    // linker copied into memory of its own (a 16 KB page phone loading a
    // library made for 4 KB pages).
    const auto mapped = packageCode();
    dl_iterate_phdr([](dl_phdr_info *info, size_t, void *data) {
        const auto &mapped = *static_cast<const QList<std::pair<quintptr, quintptr>> *>(data);
        const quintptr page = quintptr(sysconf(_SC_PAGESIZE));
        for (int i = 0; i < info->dlpi_phnum; ++i) {
            const auto &part = info->dlpi_phdr[i];
            if (part.p_type != PT_LOAD || (part.p_flags & PF_W))
                continue;
            const quintptr start = (info->dlpi_addr + part.p_vaddr) & ~(page - 1);
            const quintptr end = (info->dlpi_addr + part.p_vaddr + part.p_filesz + page - 1) & ~(page - 1);
            for (const auto &[from, to] : mapped)
                if (from <= start && end <= to)
                    madvise(reinterpret_cast<void *>(start), end - start, MADV_DONTNEED);
        }
        return 0;
    }, const_cast<QList<std::pair<quintptr, quintptr>> *>(&mapped));
#elif defined(Q_OS_APPLE)
    malloc_zone_pressure_relief(nullptr, 0);
#elif defined(Q_OS_WIN)
    HEAP_OPTIMIZE_RESOURCES_INFORMATION all{HEAP_OPTIMIZE_RESOURCES_CURRENT_VERSION, 0};
    HeapSetInformation(nullptr, HeapOptimizeResources, &all, sizeof(all));
#elif defined(__GLIBC__)
    malloc_trim(0);
#endif
}

void setSystemBars(bool shown) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kScreenClass, "systemBars", "(Landroid/app/Activity;Z)V",
                                       QNativeInterface::QAndroidApplication::context().object(), jboolean(shown));
#else
    Q_UNUSED(shown)
#endif
}

void setBarIcons(bool darkScreen) {
#ifdef Q_OS_ANDROID
    QJniObject::callStaticMethod<void>(kScreenClass, "barIcons", "(Landroid/app/Activity;Z)V",
                                       QNativeInterface::QAndroidApplication::context().object(),
                                       jboolean(darkScreen));
#else
    Q_UNUSED(darkScreen)
#endif
}

} // namespace sc::platform
