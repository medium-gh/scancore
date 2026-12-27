#pragma once

#include <QHash>
#include <QJsonObject>
#include <QLocalSocket>
#include <QObject>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantMap>

namespace sc {

// Discord Rich Presence: the title, chapter or episode, or the song with its
// cover and time on the user's Discord profile, through the Discord app's
// local socket, on Android its service (what is said: DiscordActivity;
// DiscordLink.java). Off unless turned
// on in Settings → Connections, and titles can stay private. Needs the
// SCANCORE application id on Discord (SCANCORE_DISCORD_APP_ID at build time).
class Presence : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    // Android: no Discord app on this phone.
    Q_PROPERTY(bool missing READ missing NOTIFY changed)

public:
    static Presence *instance();
    static Presence *create(QQmlEngine *, QJSEngine *) { return instance(); }

    bool available() const;
    bool connected() const { return m_ready; }
    bool missing() const;

    // media: "comic", "novel" or "anime"; title and unit ("Chapter 12").
    // `more`: {cover, anilist (its id there, when known)}.
    Q_INVOKABLE void show(const QString &media, const QString &title, const QString &unit, const QVariantMap &more = {});
    // How far the video shown is, in seconds, and whether it runs.
    Q_INVOKABLE void at(bool playing, double position, double duration);
    // The song of the queue; shown while nothing is read or watched.
    Q_INVOKABLE void listen(const QVariantMap &song, bool playing, double position, double duration);
    Q_INVOKABLE void clear();

signals:
    void changed();

private:
    explicit Presence(QObject *parent = nullptr);
    bool enabled() const;
    // There is a line to Discord, or one is being opened.
    bool linked() const;
    void unlink();
    // A song or a video runs.
    bool playing() const;
    void heard(const QJsonObject &message);
    void connectToDiscord();
    void send(int opcode, const QJsonObject &payload);
    void publish();
    void say();
    void lookUp();
    static void setTimes(QVariantMap &what, bool playing, double position, double duration);

    QLocalSocket m_socket;
    QStringList m_candidates;
    bool m_ready = false;
    QByteArray m_buffer;
    QVariantMap m_current, m_song;
    // Titles asked for on AniList: {cover, link}.
    QHash<QString, QVariantMap> m_known;
    QJsonObject m_said;
    bool m_told = false;
    QTimer m_retry, m_soon;
#ifdef Q_OS_ANDROID
    bool m_linked = false;
    QTimer m_leave;
#endif
};

} // namespace sc
