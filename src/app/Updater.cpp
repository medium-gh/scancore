#include "Updater.h"

#include "App.h"
#include "StartProgram.h"
#include "core/Ed25519.h"
#include "core/Http.h"

#include <QObject>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QThreadPool>
#include <QVersionNumber>

#include <cstdio>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#include <QGuiApplication>
#include <QtCore/qnativeinterface.h>
#endif
#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#endif

namespace sc {

namespace {

// File work on the downloaded installer runs off the interface thread:
// Windows' virus scan holds the first open (and the close after writing)
// of a fresh program for seconds, and the signature reads all of it
// (3.4.8 stopped answering for 8 s once an update had downloaded).
// `done` runs back on `owner`'s thread, unless it has gone.
void offThread(QObject *owner, std::function<bool()> work, std::function<void(bool)> done) {
    QPointer<QObject> guard(owner);
    QThreadPool::globalInstance()->start([guard, work = std::move(work), done = std::move(done)] {
        const bool result = work();
        if (guard)
            QMetaObject::invokeMethod(guard, [done, result] { done(result); }, Qt::QueuedConnection);
    });
}

} // namespace

#ifdef Q_OS_WIN
namespace {
// The installer's record of SCANCORE, for everyone (HKLM) or for this user.
const wchar_t kUninstallKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\{6B0C7E9E-2D51-4C1B-9E1B-5C0A3E2D7F41}_is1";

// One of its values, read without creating the key: QSettings creates a
// key it opens, and 2.20 left an empty one for this user that way, which
// the installer counts as a second install (and asks which to update).
QString installValue(HKEY root, const wchar_t *name) {
    DWORD size = 0;
    if (RegGetValueW(root, kUninstallKey, name, RRF_RT_REG_SZ, nullptr, nullptr, &size) != ERROR_SUCCESS || size == 0)
        return {};
    std::wstring buffer(size / sizeof(wchar_t), L'\0');
    if (RegGetValueW(root, kUninstallKey, name, RRF_RT_REG_SZ, nullptr, buffer.data(), &size) != ERROR_SUCCESS)
        return {};
    return QString::fromWCharArray(buffer.c_str());
}

// That empty key, removed: it holds nothing (no values, no subkeys).
void removeEmptyRecord(HKEY root) {
    HKEY key = nullptr;
    if (RegOpenKeyExW(root, kUninstallKey, 0, KEY_READ, &key) != ERROR_SUCCESS)
        return;
    DWORD subkeys = 0, values = 0;
    const bool empty = RegQueryInfoKeyW(key, nullptr, nullptr, nullptr, &subkeys, nullptr, nullptr, &values, nullptr,
                                        nullptr, nullptr, nullptr) == ERROR_SUCCESS
        && subkeys == 0 && values == 0;
    RegCloseKey(key);
    if (empty)
        RegDeleteKeyW(root, kUninstallKey);
}

QString folderOf(const QString &location) {
    return QDir::cleanPath(QDir::fromNativeSeparators(location)).toLower();
}
} // namespace
#endif

namespace {
// Where the newest release is told, one after the other (tests: others). The
// second is for whom GitHub is blocked, down or has answered too often.
QStringList places() {
    if (const auto own = qEnvironmentVariable("SCANCORE_UPDATE_PLACES"); !own.isEmpty())
        return own.split(QLatin1Char(' '), Qt::SkipEmptyParts);
    return {QStringLiteral("https://api.github.com/repos/medium-gh/scancore/releases/latest"), QStringLiteral("https://scancore.onl/api/app/latest")};
}

QNetworkRequest requestFor(const QString &url) {
    QNetworkRequest request{QUrl(url)};
    request.setHeader(QNetworkRequest::UserAgentHeader, QByteArray("SCANCORE/") + QCoreApplication::applicationVersion().toUtf8());
    return request;
}

QString versionOf(const QJsonObject &release) {
    // Names a file and goes into the macOS install script: version
    // characters only.
    static const QRegularExpression unsafe(QStringLiteral("[^0-9A-Za-z.+-]"));
    auto tag = release.value("tag_name").toString();
    if (tag.startsWith(QLatin1Char('v')))
        tag.remove(0, 1);
    return tag.remove(unsafe);
}

// Releases are signed with this key (the Release workflow's
// RELEASE_SIGNING_KEY): an installer someone swapped wherever it came from,
// or one without a signature, is never run.
const QByteArray kReleaseKey = QByteArray::fromHex("79f296044adac851512ffa7657849d3386e8640990c56946bbd12f2667caf115");
} // namespace

Updater::Updater(QObject *parent) : QObject(parent), m_nam(appManager(this)) {
#ifdef Q_OS_ANDROID
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state != Qt::ApplicationActive || !m_waitingForSettings) return;
        m_waitingForSettings = false;
        if (m_state == QLatin1String("ready"))
            requestAndroidInstall(downloadPath(), true);
    });
#endif
    m_nam->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    connect(&m_timer, &QTimer::timeout, this, [this] { check(true); });
}

Updater *Updater::instance() {
    static auto *updater = [] {
        auto *created = new Updater;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return updater;
}

QString Updater::assetSuffix() const {
#if defined(Q_OS_ANDROID)
    // The APK built for this phone's processor (32-bit phones: issue #19).
#if defined(__aarch64__)
    return QStringLiteral("-android-arm64.apk");
#elif defined(__arm__)
    return QStringLiteral("-android-armv7.apk");
#else
    return QStringLiteral("-android-x86_64.apk");
#endif
#elif defined(Q_OS_WIN)
    // The processor this copy was built for, not the computer's: an x64
    // copy on an ARM computer keeps taking the x64 installer.
#if defined(Q_PROCESSOR_ARM_64)
    return QStringLiteral("-windows-arm64-setup.exe");
#else
    return QStringLiteral("-windows-x64-setup.exe");
#endif
#elif defined(Q_OS_MACOS)
    return QStringLiteral("-macos-universal.dmg");
#elif defined(Q_OS_IOS)
    // Unsigned: signed and installed by the user's own sideloading tool.
    return QStringLiteral("-ios-unsigned.ipa");
#else
    return QStringLiteral("-linux-x86_64.AppImage");
#endif
}

bool Updater::canInstall() const {
    if (managedByFlatpak())
        return false;
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // Only the AppImage can replace itself; the runtime sets $APPIMAGE.
    return !qEnvironmentVariableIsEmpty("APPIMAGE") && QFileInfo(qEnvironmentVariable("APPIMAGE")).isWritable();
#elif defined(Q_OS_WIN)
    // Portable zip builds have no installer to run.
    return QFileInfo::exists(QCoreApplication::applicationDirPath() + QStringLiteral("/unins000.exe"));
#elif defined(Q_OS_MACOS)
    return QCoreApplication::applicationDirPath().endsWith(QLatin1String(".app/Contents/MacOS"));
#elif defined(Q_OS_IOS)
    // An app cannot replace itself there: the new IPA is sideloaded.
    return false;
#else
    return true;
#endif
}

bool Updater::managedByFlatpak() const {
    return qEnvironmentVariableIsSet("FLATPAK_ID");
}

QString Updater::downloadPath() const {
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/updates");
    QDir().mkpath(dir);
    return dir + QStringLiteral("/SCANCORE-") + m_version + assetSuffix();
}

void Updater::setState(const QString &state, const QString &error) {
    m_state = state;
    m_error = error;
    emit changed();
    // Development hook: SCANCORE_START {"installUpdate": true} installs as soon
    // as the download is ready.
    if (state == QLatin1String("ready") && App::instance()->startAction().value(QStringLiteral("installUpdate")).toBool())
        QTimer::singleShot(0, this, &Updater::install);
}

QString Updater::attemptFile() const {
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/updates/attempt.txt");
}

void Updater::removeOldDownloads() const {
    const QDir dir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/updates"));
    if (!dir.exists())
        return;
    const auto running = QVersionNumber::fromString(QCoreApplication::applicationVersion());
    static const QRegularExpression named(QStringLiteral(R"(^SCANCORE-(\d+(?:\.\d+)*))"));
    for (const auto &info : dir.entryInfoList(QDir::Files)) {
        const auto m = named.match(info.fileName());
        if (!m.hasMatch())
            continue;
        // Kept: a newer installer, ready to run or still downloading.
        if (QVersionNumber::fromString(m.captured(1)) > running)
            continue;
        QFile::setPermissions(info.absoluteFilePath(), QFile::ReadOwner | QFile::WriteOwner);
        QFile::remove(info.absoluteFilePath());
    }
}

void Updater::findOtherInstall() {
#ifdef Q_OS_WIN
    // The installer's own records, for everyone and for this user: one
    // install each at most, in whichever folder it went to.
    removeEmptyRecord(HKEY_CURRENT_USER);
    const auto here = QDir::cleanPath(QCoreApplication::applicationDirPath()).toLower();
    const auto running = QVersionNumber::fromString(QCoreApplication::applicationVersion());
    QString best, bestVersion;
    for (const auto root : {HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER}) {
        const auto location = installValue(root, L"InstallLocation");
        if (location.isEmpty())
            continue;
        const auto folder = QDir::cleanPath(QDir::fromNativeSeparators(location));
        const auto version = installValue(root, L"DisplayVersion");
        const auto exe = folder + QStringLiteral("/scancore.exe");
        if (folder.toLower() == here || !QFileInfo::exists(exe))
            continue;
        const auto number = QVersionNumber::fromString(version);
        if (number > running && (bestVersion.isEmpty() || number > QVersionNumber::fromString(bestVersion))) {
            best = exe;
            bestVersion = version;
        }
    }
    if (best != m_otherInstall || bestVersion != m_otherVersion) {
        m_otherInstall = best;
        m_otherVersion = bestVersion;
        emit changed();
    }
#endif
}

void Updater::openOtherInstall() {
    if (m_otherInstall.isEmpty())
        return;
    startProgram(m_otherInstall, {}, [](bool started) {
        if (started)
            QCoreApplication::quit();
    });
}

void Updater::startAutomatic() {
    // Old installers are 150 MB each; an install in another folder is said
    // at once, before any check.
    removeOldDownloads();
    findOtherInstall();
    // Flatpak updates are delivered by the user's Flatpak remote/software center.
    if (managedByFlatpak())
        return;
    if (App::instance()->settings().value(QStringLiteral("checkAppUpdates"), true).toBool()) {
        QTimer::singleShot(5000, this, [this] { check(true); });
        m_timer.start(6 * 3600 * 1000);
    }
}

void Updater::check(bool quiet) {
    if (managedByFlatpak())
        return;
    if (m_state == QLatin1String("checking") || m_state == QLatin1String("downloading") ||
        m_state == QLatin1String("ready"))
        return;
    m_quiet = quiet;
    if (!quiet)
        setState(QStringLiteral("checking"));
    ask(0);
}

void Updater::take(const QJsonObject &release) {
    m_version = versionOf(release);
    m_notes = release.value("body").toString();
    m_pageUrl = release.value("html_url").toString();
    m_assetUrl.clear();
    m_signatureUrl.clear();
    for (const auto &value : release.value("assets").toArray()) {
        const auto asset = value.toObject();
        const auto name = asset.value("name").toString();
        if (name.endsWith(assetSuffix())) {
            m_assetUrl = asset.value("browser_download_url").toString();
            m_size = qint64(asset.value("size").toDouble());
        } else if (name.endsWith(assetSuffix() + QStringLiteral(".sig"))) {
            m_signatureUrl = asset.value("browser_download_url").toString();
        }
    }
}

void Updater::ask(int place) {
    auto request = requestFor(places().at(place));
    request.setRawHeader("Accept", "application/vnd.github+json");
    request.setTransferTimeout(20000);
    auto *reply = m_nam->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, place] {
        reply->deleteLater();
        const auto release = reply->error() == QNetworkReply::NoError ? QJsonDocument::fromJson(reply->readAll()).object() : QJsonObject();
        if (versionOf(release).isEmpty()) {
            if (place + 1 < places().size())
                return ask(place + 1);
            setState(m_quiet ? QStringLiteral("idle") : QStringLiteral("error"), QObject::tr("Could not check for updates."));
            return;
        }
        m_place = place;
        const auto latest = QVersionNumber::fromString(versionOf(release));
        qsizetype suffix = 0;
        const auto running = QCoreApplication::applicationVersion();
        const auto current = QVersionNumber::fromString(running, &suffix);
        // A pre-release (2.0.0-beta.1) is older than its release; GitHub's
        // latest release is never a pre-release.
        const bool prerelease = suffix < running.size();
        take(release);
        if (latest.isNull() || latest < current || (latest == current && !prerelease)) {
            QFile::remove(attemptFile());
            setState(m_quiet ? QStringLiteral("idle") : QStringLiteral("current"));
            return;
        }
#ifdef Q_OS_DARWIN
        // The Mac's and the iPhone's packages join a release later than the
        // others (mac-files.yml): until then there is nothing new for this one.
        if (m_assetUrl.isEmpty() || m_signatureUrl.isEmpty()) {
            setState(m_quiet ? QStringLiteral("idle") : QStringLiteral("current"));
            return;
        }
#endif
        // This version's installer ran before and this is still the old
        // copy: it did not install (the administrator prompt was refused or
        // went unseen, or a file was held open). Next time it opens.
        {
            QFile attempt(attemptFile());
            m_retrying = attempt.open(QIODevice::ReadOnly) && QString::fromUtf8(attempt.readAll()).trimmed() == m_version;
        }
        findOtherInstall();
        setState(QStringLiteral("available"));
        // Updates download in the background when automatic updates are on.
        if (canInstall() && !m_assetUrl.isEmpty() && App::instance()->settings().value(QStringLiteral("autoUpdate"), true).toBool())
            download();
    });
}

void Updater::tryElsewhere(const QString &error) {
    const int next = m_place + 1;
    if (next >= places().size())
        return setState(QStringLiteral("error"), error);
    auto request = requestFor(places().at(next));
    request.setTransferTimeout(20000);
    auto *reply = m_nam->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, next, error] {
        reply->deleteLater();
        const auto release = reply->error() == QNetworkReply::NoError ? QJsonDocument::fromJson(reply->readAll()).object() : QJsonObject();
        const auto before = m_assetUrl;
        if (versionOf(release) != m_version)
            return setState(QStringLiteral("error"), error);
        take(release);
        m_place = next;
        if (m_assetUrl.isEmpty() || m_signatureUrl.isEmpty() || m_assetUrl == before)
            return setState(QStringLiteral("error"), error);
        m_state = QStringLiteral("available");
        download();
    });
}

void Updater::download() {
    if (m_assetUrl.isEmpty() || m_state == QLatin1String("downloading"))
        return;
    const auto path = downloadPath();
    if (m_signatureUrl.isEmpty()) {
        setState(QStringLiteral("error"), QStringLiteral("This release is not signed, so SCANCORE will not install it. Download it from the release page."));
        return;
    }
    if (QFileInfo(path).size() == m_size && m_size > 0) {
        checkSignature(path, [this] {
            m_progress = 1;
            emit progressChanged();
            setState(QStringLiteral("ready"));
        });
        return;
    }
    m_file = new QFile(path + QStringLiteral(".part"));
    if (!m_file->open(QIODevice::WriteOnly)) {
        setState(QStringLiteral("error"), QObject::tr("Could not save the update."));
        return;
    }
    m_progress = 0;
    setState(QStringLiteral("downloading"));
    QNetworkRequest request{QUrl(m_assetUrl)};
    request.setHeader(QNetworkRequest::UserAgentHeader, QByteArray("SCANCORE/") + QCoreApplication::applicationVersion().toUtf8());
    m_reply = m_nam->get(request);
    connect(m_reply, &QNetworkReply::readyRead, this, [this] { m_file->write(m_reply->readAll()); });
    connect(m_reply, &QNetworkReply::downloadProgress, this, [this](qint64 received, qint64 total) {
        m_progress = total > 0 ? double(received) / double(total) : 0;
        emit progressChanged();
    });
    connect(m_reply, &QNetworkReply::finished, this, [this, path] {
        m_reply->deleteLater();
        m_file->write(m_reply->readAll());
        const bool received = m_reply->error() == QNetworkReply::NoError;
        // Closed, checked and renamed on a worker; nothing else touches it.
        QFile *file = m_file;
        m_file = nullptr;
        const qint64 size = m_size;
        offThread(this, [file, path, received, size] {
            file->close();
            bool ok = received && (size <= 0 || file->size() == size);
            if (ok) {
                QFile::remove(path);
                ok = file->rename(path);
            } else
                file->remove();
            delete file;
            return ok;
        }, [this, path](bool ok) {
            if (!ok)
                return tryElsewhere(QObject::tr("The update download did not finish. It will be retried later."));
            checkSignature(path, [this] { setState(QStringLiteral("ready")); });
        });
    });
}

void Updater::checkSignature(const QString &path, const std::function<void()> &ready) {
    QNetworkRequest request{QUrl(m_signatureUrl)};
    request.setHeader(QNetworkRequest::UserAgentHeader, QByteArray("SCANCORE/") + QCoreApplication::applicationVersion().toUtf8());
    auto *reply = m_nam->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, path, ready] {
        reply->deleteLater();
        const bool fetched = reply->error() == QNetworkReply::NoError;
        const auto raw = reply->readAll();
        const auto signature = raw.trimmed().size() == 88 ? QByteArray::fromBase64(raw.trimmed()) : raw;
        offThread(this, [fetched, signature, path] {
            QFile file(path);
            const bool good = fetched && file.open(QIODevice::ReadOnly) && ed25519::verify(signature, kReleaseKey, file);
            file.close();
            // (What only could not be checked is kept until it can be.)
            if (!good && fetched)
                QFile::remove(path);
            return good;
        }, [this, fetched, ready](bool good) {
            if (!good && !fetched)
                return tryElsewhere(QStringLiteral("Could not check the update's signature. It will be retried later."));
            if (!good)
                return setState(QStringLiteral("error"), QObject::tr("The update's signature does not match, so it was not installed."));
            ready();
        });
    });
}

void Updater::install() {
    const auto path = downloadPath();
    if (!QFileInfo::exists(path) || m_state != QLatin1String("ready")) {
        download();
        return;
    }
#if defined(Q_OS_ANDROID)
    if (m_checkingPackage) return;
    m_checkingPackage = true;
    offThread(this, [path] {
        return bool(QJniObject::callStaticMethod<jboolean>("com/mediumdev/scancore/UpdateInstall", "compatible",
            "(Landroid/content/Context;Ljava/lang/String;)Z", QNativeInterface::QAndroidApplication::context().object(),
            QJniObject::fromString(path).object<jstring>()));
    }, [this, path](bool compatible) {
        m_checkingPackage = false;
        if (m_state != QLatin1String("ready") || path != downloadPath()) return;
        if (!compatible) {
            m_error = tr("Incompatible app signature. Keep this copy and back up your library.");
            emit changed();
            return;
        }
        requestAndroidInstall(path, false);
    });
#elif defined(Q_OS_WIN)
    // The installer closes this app, upgrades it and starts it again.
    // Once, however often Install is pressed while it starts.
    static bool starting = false;
    if (starting)
        return;
    starting = true;
    {
        QFile attempt(attemptFile());
        if (attempt.open(QIODevice::WriteOnly | QIODevice::Truncate))
            attempt.write(m_version.toUtf8());
    }
    // Silent the first time. When that did not take, the installer shows
    // itself, so its prompts and any error are seen.
    QStringList arguments = m_retrying
        ? QStringList{QStringLiteral("/CLOSEAPPLICATIONS"), QStringLiteral("/NORESTART")}
        : QStringList{QStringLiteral("/SILENT"), QStringLiteral("/SUPPRESSMSGBOXES"), QStringLiteral("/NORESTART"),
                      QStringLiteral("/CLOSEAPPLICATIONS")};
    // The copy that is running is the one updated: installed for everyone or
    // for this user, as the installer's records say of this folder. Left to
    // itself the installer guesses, or asks, when both are recorded.
    const auto here = folderOf(QCoreApplication::applicationDirPath());
    if (folderOf(installValue(HKEY_LOCAL_MACHINE, L"InstallLocation")) == here)
        arguments << QStringLiteral("/ALLUSERS");
    else if (folderOf(installValue(HKEY_CURRENT_USER, L"InstallLocation")) == here)
        arguments << QStringLiteral("/CURRENTUSER");
    startProgram(path, arguments,
                 [this](bool started) {
                     starting = false;
                     if (started)
                         QCoreApplication::quit();
                     else
                         setState(QStringLiteral("error"), QObject::tr("Could not start the installer."));
                 });
#elif defined(Q_OS_MACOS)
    // Replace the bundle once this process has exited, then reopen it.
    auto bundle = QDir(QCoreApplication::applicationDirPath() + QStringLiteral("/../..")).absolutePath();
    const auto script = QStringLiteral(
        "while kill -0 %1 2>/dev/null; do sleep 0.5; done; "
        "mnt=$(hdiutil attach -nobrowse -noverify -noautoopen \"%2\" | tail -1 | awk -F'\\t' '{print $NF}'); "
        "app=$(ls -d \"$mnt\"/*.app | head -1); "
        "[ -n \"$app\" ] && rm -rf \"%3\" && ditto \"$app\" \"%3\"; "
        "hdiutil detach \"$mnt\" -quiet; open \"%3\"")
                            .arg(QCoreApplication::applicationPid())
                            .arg(path, bundle);
    startProgram(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), script}, [this](bool started) {
        if (started)
            QCoreApplication::quit();
        else
            setState(QStringLiteral("error"), QStringLiteral("Could not start the update."));
    });
#elif defined(Q_OS_IOS)
    setState(QStringLiteral("error"), QStringLiteral("Sideload the new IPA to update."));
#else
    // AppImage: swap the file in place (the running copy stays mounted) and restart.
    const auto target = qEnvironmentVariable("APPIMAGE");
    const auto staged = target + QStringLiteral(".new");
    QFile::remove(staged);
    if (!QFile::copy(path, staged)) {
        setState(QStringLiteral("error"), QStringLiteral("Could not write next to %1.").arg(target));
        return;
    }
    QFile::setPermissions(staged, QFile::permissions(staged) | QFileDevice::ExeOwner | QFileDevice::ExeGroup | QFileDevice::ExeOther);
    if (::rename(staged.toLocal8Bit().constData(), target.toLocal8Bit().constData()) != 0) {
        QFile::remove(staged);
        setState(QStringLiteral("error"), QStringLiteral("Could not replace %1.").arg(target));
        return;
    }
    QFile::remove(path);
    startProgram(target, {}, [](bool) { QCoreApplication::quit(); });
#endif
}

#ifdef Q_OS_ANDROID
void Updater::requestAndroidInstall(const QString &path, bool afterSettings) {
    const auto context = QNativeInterface::QAndroidApplication::context();
    const auto helper = "com/mediumdev/scancore/UpdateInstall";
    if (QJniObject::callStaticMethod<jboolean>(helper, "allowed", "(Landroid/content/Context;)Z", context.object())) {
        m_error.clear();
        emit changed();
        installAndroid(path);
        return;
    }
    if (!afterSettings) {
        m_waitingForSettings = QJniObject::callStaticMethod<jboolean>(helper, "settings", "(Landroid/content/Context;)Z", context.object());
        if (m_waitingForSettings) return;
    }
    m_error = tr("Allow SCANCORE to install apps on the active profile, then retry.");
    emit changed();
}
#endif

void Updater::installAndroid(const QString &apk) {
#ifdef Q_OS_ANDROID
    // Hand the APK to the system installer through Qt's FileProvider.
    QJniObject context = QNativeInterface::QAndroidApplication::context();
    const auto authority = context.callObjectMethod<jstring>("getPackageName").toString() + QStringLiteral(".qtprovider");
    QJniObject file("java/io/File", "(Ljava/lang/String;)V", QJniObject::fromString(apk).object<jstring>());
    QJniObject uri = QJniObject::callStaticObjectMethod(
        "androidx/core/content/FileProvider", "getUriForFile",
        "(Landroid/content/Context;Ljava/lang/String;Ljava/io/File;)Landroid/net/Uri;", context.object(),
        QJniObject::fromString(authority).object<jstring>(), file.object());
    if (!uri.isValid()) {
        setState(QStringLiteral("error"), QStringLiteral("Could not open the installer."));
        return;
    }
    QJniObject intent("android/content/Intent", "(Ljava/lang/String;)V",
                      QJniObject::fromString(QStringLiteral("android.intent.action.VIEW")).object<jstring>());
    intent.callObjectMethod("setDataAndType", "(Landroid/net/Uri;Ljava/lang/String;)Landroid/content/Intent;", uri.object(),
                            QJniObject::fromString(QStringLiteral("application/vnd.android.package-archive")).object<jstring>());
    // FLAG_GRANT_READ_URI_PERMISSION | FLAG_ACTIVITY_NEW_TASK
    intent.callObjectMethod("addFlags", "(I)Landroid/content/Intent;", jint(0x00000001 | 0x10000000));
    context.callMethod<void>("startActivity", "(Landroid/content/Intent;)V", intent.object());
#else
    Q_UNUSED(apk)
#endif
}

void Updater::dismiss() {
    if (m_state != QLatin1String("downloading"))
        setState(QStringLiteral("idle"));
}

} // namespace sc
