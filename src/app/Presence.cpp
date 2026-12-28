#include "Presence.h"

#include "App.h"
#include "Platform.h"
#include "../core/DiscordActivity.h"
#include "../core/Task.h"
#include "../sources/catalogue/Catalogue.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUuid>
#include <QtEndian>

#ifndef SCANCORE_DISCORD_APP_ID
#define SCANCORE_DISCORD_APP_ID ""
#endif

namespace sc {

namespace {

const QString kAppId = QStringLiteral(SCANCORE_DISCORD_APP_ID);

// Where the Discord app listens: a named pipe on Windows, a socket in the
// runtime or temporary folder elsewhere (also inside Flatpak and Snap).
QStringList discordSockets() {
    QStringList out;
    // The tests' own Discord.
    if (const auto own = qEnvironmentVariable("SCANCORE_DISCORD_SOCKET"); !own.isEmpty())
        return {own};
#ifdef Q_OS_WIN
    for (int i = 0; i < 10; ++i)
        out.append(QStringLiteral("discord-ipc-%1").arg(i));
#else
    QStringList bases;
    for (const auto *name : {"XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"})
        if (const auto value = qEnvironmentVariable(name); !value.isEmpty())
            bases.append(value);
    bases.append(QStringLiteral("/tmp"));
    for (const auto &base : std::as_const(bases))
        for (const auto &sub : {QString(), QStringLiteral("/app/com.discordapp.Discord"), QStringLiteral("/snap.discord"),
                                QStringLiteral("/.flatpak/dev.vencord.Vesktop/xdg-run")})
            for (int i = 0; i < 10; ++i) {
                const auto path = base + sub + QStringLiteral("/discord-ipc-%1").arg(i);
                if (QFileInfo::exists(path) && !out.contains(path))
                    out.append(path);
            }
#endif
    return out;
}

} // namespace

Presence::Presence(QObject *parent) : QObject(parent) {
    m_retry.setSingleShot(true);
#ifdef Q_OS_ANDROID
    // (Each try wakes Discord, and coming back to SCANCORE tries at once.)
    m_retry.setInterval(120000);
#else
    m_retry.setInterval(30000);
#endif
    connect(&m_retry, &QTimer::timeout, this, &Presence::connectToDiscord);
    // Discord takes a few changes in 20 seconds: several at once go as one.
    m_soon.setSingleShot(true);
    m_soon.setInterval(1200);
    connect(&m_soon, &QTimer::timeout, this, &Presence::say);
    connect(&m_socket, &QLocalSocket::connected, this, [this] {
        send(0, QJsonObject{{"v", 1}, {"client_id", kAppId}});
    });
    connect(&m_socket, &QLocalSocket::readyRead, this, [this] {
        m_buffer += m_socket.readAll();
        while (m_buffer.size() >= 8) {
            const auto opcode = qFromLittleEndian<qint32>(m_buffer.constData());
            const auto length = qFromLittleEndian<qint32>(m_buffer.constData() + 4);
            if (length < 0 || length > 1 << 20) {
                m_socket.abort();
                return;
            }
            if (m_buffer.size() < 8 + length)
                break;
            const auto message = QJsonDocument::fromJson(m_buffer.mid(8, length)).object();
            m_buffer.remove(0, 8 + length);
            // Asked whether anyone is there.
            if (opcode == 3)
                send(4, message);
            else
                heard(message);
        }
    });
    connect(&m_socket, &QLocalSocket::disconnected, this, [this] {
        m_ready = false;
        m_buffer.clear();
        emit changed();
        if (enabled())
            m_retry.start();
    });
    connect(&m_socket, &QLocalSocket::errorOccurred, this, [this] {
        // The next place Discord might listen, then a pause before trying again.
        if (!m_candidates.isEmpty()) {
            m_socket.connectToServer(m_candidates.takeFirst());
            return;
        }
        if (enabled())
            m_retry.start();
    });
    connect(App::instance(), &App::settingsChanged, this, [this] {
        if (enabled() && !linked())
            connectToDiscord();
        else if (!enabled() && linked())
            unlink();
        else
            publish();
    });
#ifdef Q_OS_ANDROID
    // Out of sight Android puts SCANCORE to sleep, and what was read would
    // stand on Discord for hours: it stays for five minutes (long enough to
    // look at it there), and what still plays as long as it plays.
    m_leave.setSingleShot(true);
    m_leave.setInterval(1500);
    connect(&m_leave, &QTimer::timeout, this, [this] {
        if (!linked() || playing())
            return;
        if (m_current.isEmpty() && m_song.isEmpty())
            unlink();
        else
            platform::closeDiscordLater(5 * 60 * 1000);
    });
    connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
        if (state == Qt::ApplicationActive) {
            m_leave.stop();
            platform::closeDiscordLater(0);
            emit changed();
            connectToDiscord();
        } else if (state != Qt::ApplicationInactive)
            m_leave.start();
    });
#endif
    if (enabled())
        QTimer::singleShot(3000, this, &Presence::connectToDiscord);
}

Presence *Presence::instance() {
    static auto *presence = [] {
        auto *created = new Presence;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return presence;
}

bool Presence::available() const {
#if defined(Q_OS_IOS)
    return false; // Discord on an iPhone has nothing to talk to
#elif defined(Q_OS_ANDROID)
    return !kAppId.isEmpty() && !platform::isTv(); // (nor is there one for televisions)
#else
    return !kAppId.isEmpty();
#endif
}

bool Presence::missing() const {
#ifdef Q_OS_ANDROID
    return !platform::discordInstalled();
#else
    return false;
#endif
}

bool Presence::linked() const {
#ifdef Q_OS_ANDROID
    return m_linked;
#else
    return m_socket.state() != QLocalSocket::UnconnectedState;
#endif
}

// Discord takes the status off with it.
void Presence::unlink() {
#ifdef Q_OS_ANDROID
    m_linked = m_ready = false;
    platform::closeDiscord();
    emit changed();
#else
    m_socket.disconnectFromServer();
#endif
}

bool Presence::playing() const {
    return !m_song.isEmpty() || (m_current.value("media").toString() == QLatin1String("anime") && m_current.value("start").toLongLong() > 0);
}

void Presence::heard(const QJsonObject &message) {
    if (message.value("evt").toString() != QLatin1String("READY"))
        return;
    m_ready = true;
    m_told = false;
    emit changed();
    publish();
}

bool Presence::enabled() const {
    return available() && App::instance()->settings().value(QStringLiteral("discordPresence")).toBool();
}

void Presence::connectToDiscord() {
    if (!enabled() || linked())
        return;
#ifdef Q_OS_ANDROID
    if (QGuiApplication::applicationState() != Qt::ApplicationActive && !playing())
        return;
    m_linked = true;
    platform::openDiscord(kAppId.toLongLong(), [this](const QByteArray &message) {
        if (!m_linked)
            return;
        if (!message.isEmpty()) {
            heard(QJsonDocument::fromJson(message).object());
            return;
        }
        // Not there, or gone.
        m_linked = m_ready = false;
        emit changed();
        if (enabled())
            m_retry.start();
    });
    return;
#endif
    m_candidates = discordSockets();
    if (m_candidates.isEmpty()) {
        m_retry.start();
        return;
    }
    m_socket.connectToServer(m_candidates.takeFirst());
}

void Presence::send(int opcode, const QJsonObject &payload) {
    const auto body = QJsonDocument(payload).toJson(QJsonDocument::Compact);
#ifdef Q_OS_ANDROID
    platform::sendDiscord(body);
    return;
#endif
    QByteArray frame(8, Qt::Uninitialized);
    qToLittleEndian<qint32>(opcode, frame.data());
    qToLittleEndian<qint32>(qint32(body.size()), frame.data() + 4);
    m_socket.write(frame + body);
}

void Presence::show(const QString &media, const QString &title, const QString &unit, const QVariantMap &more) {
    // Incognito: nothing shows on Discord either.
    if (App::instance()->incognito()) {
        clear();
        return;
    }
    const bool same = m_current.value("title").toString() == title && m_current.value("media").toString() == media;
    // Reading counts on over the chapters; a video says its own time (at).
    const auto start = same && media != QLatin1String("anime") ? m_current.value("start").toLongLong()
                       : media == QLatin1String("anime")       ? 0
                                                                : QDateTime::currentMSecsSinceEpoch();
    m_current = {{"media", media}, {"title", title}, {"unit", unit}, {"start", start}, {"cover", more.value("cover")}, {"anilist", more.value("anilist")}};
    lookUp();
    publish();
}

void Presence::setTimes(QVariantMap &what, bool playing, double position, double duration) {
    // (Not known yet how long: it is still opening.)
    what.insert("paused", !playing && duration > 0);
    const auto start = QDateTime::currentMSecsSinceEpoch() - qint64(position * 1000);
    // The same run still, give or take: no news for Discord.
    const auto before = what.value("start").toLongLong();
    if (!playing || before <= 0 || qAbs(start - before) > 2500)
        what.insert("start", playing ? start : 0);
    what.insert("end", playing && duration > 0 ? what.value("start").toLongLong() + qint64(duration) * 1000 : 0);
}

void Presence::at(bool playing, double position, double duration) {
    if (m_current.isEmpty())
        return;
    setTimes(m_current, playing, position, duration);
    publish();
}

void Presence::listen(const QVariantMap &song, bool playing, double position, double duration) {
    // Paused songs leave, as they do with other players.
    if (song.isEmpty() || !playing || App::instance()->incognito()) {
        m_song.clear();
        publish();
        return;
    }
    const auto title = song.value("title").toString();
    const auto artists = song.value("artists").toStringList().join(QStringLiteral(", "));
    if (m_song.value("title").toString() != title || m_song.value("unit").toString() != artists)
        m_song = {{"media", "music"}, {"title", title}, {"unit", artists}};
    const auto album = song.value("album").toString();
    m_song.insert("album", album.isEmpty() ? song.value("anime").toString() : album);
    m_song.insert("cover", song.value("cover"));
    const auto id = song.value("raw").toMap().value("videoId").toString();
    if (song.value("source").toString() == QLatin1String(":ytm") && !id.isEmpty())
        m_song.insert("link", QString(QStringLiteral("https://music.youtube.com/watch?v=") + id));
    setTimes(m_song, true, position, duration);
    publish();
}

void Presence::clear() {
    m_current.clear();
    publish();
}

// A comic or novel read from a source has the source's own cover: AniList's
// is shown on Discord, with its page there.
void Presence::lookUp() {
    if (!enabled() || App::instance()->settings().value(QStringLiteral("discordHideTitles")).toBool())
        return;
    const auto media = m_current.value("media").toString(), title = m_current.value("title").toString();
    const int id = m_current.value("anilist").toInt();
    const QString key = media + QLatin1Char('\n') + title;
    if (title.isEmpty() || m_known.contains(key))
        return;
    m_known.insert(key, {});
    runInBackground([this, media, title, id, key] {
        const auto found = catalogue::openCard(media, id, title);
        QMetaObject::invokeMethod(this, [this, key, found] {
            m_known.insert(key, found);
            publish();
        });
    });
}

void Presence::publish() {
    if (m_ready && !m_soon.isActive())
        m_soon.start();
#ifdef Q_OS_ANDROID
    // (Paused out of sight, or going on there.)
    const auto state = QGuiApplication::applicationState();
    if (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden) {
        if (playing())
            platform::closeDiscordLater(0);
        m_leave.start();
    }
#endif
}

void Presence::say() {
    if (!m_ready)
        return;
    QJsonObject activity;
    auto what = m_current.isEmpty() ? m_song : m_current;
    if (!what.isEmpty()) {
        const auto known = m_known.value(what.value("media").toString() + QLatin1Char('\n') + what.value("title").toString());
        if (discord::publicCover(what.value("cover").toString()).isEmpty())
            what.insert("cover", known.value("cover"));
        if (!what.contains("link"))
            what.insert("link", known.value("link"));
        const bool hide = App::instance()->settings().value(QStringLiteral("discordHideTitles")).toBool();
        activity = discord::activity(what, hide);
#ifdef Q_OS_ANDROID
        activity = discord::forAndroid(activity);
#endif
    }
    if (m_told && activity == m_said)
        return;
    m_told = true;
    m_said = activity;
    send(1, QJsonObject{{"cmd", "SET_ACTIVITY"},
                        {"args", QJsonObject{{"pid", qint64(QCoreApplication::applicationPid())},
                                             {"activity", activity.isEmpty() ? QJsonValue(QJsonValue::Null) : QJsonValue(activity)}}},
                        {"nonce", QUuid::createUuid().toString(QUuid::WithoutBraces)}});
}

} // namespace sc
