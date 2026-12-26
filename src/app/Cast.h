#pragma once

#include <QHash>
#include <QHostAddress>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantMap>

#include <memory>

class QNetworkAccessManager;
class QUdpSocket;

namespace sc {

class CastProxy;
class CastSession;

// What goes to a device, with the address it can fetch it from.
struct CastMedia {
    QString url;
    QString type; // its MIME type
    QString title;
    QString artist, album; // a song's
    QString cover;
    bool music = false;
    QString segments; // a song in HLS: how its parts come (soundSegments)
    double startAt = 0;
    QVariantList subtitles; // [{url, lang}]
};

// A song for a speaker or TV, as AudioPlayer has it.
struct CastSong {
    QString url;
    QVariantMap headers;
    QString title, artist, album, cover;
};

// Casting an episode to a TV, or songs to a speaker or TV: Chromecasts (found over mDNS, played by
// Google's Default Media Receiver over the Cast protocol), DLNA renderers
// (smart TVs, found over SSDP, driven with UPnP AVTransport) and Roku TVs
// (found over SSDP as roku:ecp, played with Play on Roku over ECP). The
// device fetches the video through CastProxy, which adds the headers it
// needs. The player shows the device's position and controls it while
// casting. One thing plays there at a time: an episode (the player's page)
// or songs (AudioPlayer, which asks for them one by one).
class Cast : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // [{id, name, kind: chromecast|dlna|roku|remote, address, remote,
    // service}]: those with a screen. `remote` is the port of its remote
    // service, 0 without one (TvRemote); of the kind "remote" are those that
    // have nothing else.
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    // The same and the ones that only play sound; `screen` tells them apart.
    Q_PROPERTY(QVariantList speakers READ speakers NOTIFY devicesChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY devicesChanged)
    // Casting (connecting, playing, paused, …) to `deviceName`.
    Q_PROPERTY(bool active READ active NOTIFY stateChanged)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY stateChanged)
    // The same as in `devices`; empty while nothing is cast.
    Q_PROPERTY(QVariantMap device READ device NOTIFY deviceChanged)
    // Songs play there, not an episode.
    Q_PROPERTY(bool music READ music NOTIFY stateChanged)
    // The device's volume, 0 to 100; -1 when it does not say (a Roku only
    // knows louder and quieter).
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    // connecting, buffering, playing, paused, ended, error
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged)
    // Why a manual IP probe failed; empty while idle or after a hit.
    Q_PROPERTY(QString probeError READ probeError NOTIFY devicesChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY positionChanged)
    Q_PROPERTY(bool subtitlesSent READ subtitlesSent NOTIFY stateChanged)

public:
    static Cast *instance();
    static Cast *create(QQmlEngine *, QJSEngine *) { return instance(); }
    ~Cast() override;

    QVariantList devices() const;
    QVariantList speakers() const;
    bool searching() const { return m_searchEnds.isActive(); }
    bool active() const;
    QString deviceName() const;
    QVariantMap device() const;
    bool music() const { return m_music; }
    double volume() const { return m_volume; }
    void setVolume(double level);
    Q_INVOKABLE void stepVolume(int direction);
    QString state() const { return m_state; }
    QString error() const { return m_error; }
    QString probeError() const { return m_probeError; }
    double position() const { return m_position; }
    double duration() const { return m_duration; }
    // The device itself said so, not counted on from what it said last.
    bool exact() const { return m_exact; }
    // The last error was the device going away, not what it was given.
    bool lost() const { return m_lost; }
    bool subtitlesSent() const { return m_subtitlesSent; }

    // Looks for devices on the network for a few seconds (the list keeps
    // what it found before).
    Q_INVOKABLE void search();
    // Plays `video` (url, headers, subtitles) on a device from `startAt`.
    Q_INVOKABLE void play(const QString &deviceId, const QVariantMap &video, const QString &title, const QString &cover, double startAt);
    // A song. The session stays for the next one.
    void playSong(const QString &deviceId, const CastSong &song, double startAt);
    Q_INVOKABLE void pause();
    Q_INVOKABLE void resume();
    Q_INVOKABLE void seek(double seconds);
    // Stops it on the device and ends casting.
    Q_INVOKABLE void stop();

    // Where the TV with this remote service is now; empty when unknown.
    QString remoteAddress(const QString &service) const;

    // For tests: a device at a known address ("chromecast", "dlna", "roku"
    // or "remote"; for DLNA, `address` is its description's URL; for Roku, the
    // IP or host, port 8060 unless given).
    Q_INVOKABLE void addDevice(const QString &kind, const QString &name, const QString &address, int port = 8009);
    // Manual fallback when discovery is blocked: asks `address` whether it
    // is a Roku (ECP on port 8060) or a Chromecast.
    Q_INVOKABLE void addByAddress(const QString &address);

    // Session callbacks.
    void sessionState(const QString &state, const QString &error = {}, bool lost = false);
    void sessionPosition(double position, double duration, bool exact = false);
    void sessionVolume(double level);

    struct Device {
        QString id;
        QString name;
        QString kind;
        QHostAddress host;
        int port = 0;
        QUrl description; // DLNA: the device description; Roku: ECP base
        QUrl control;     // DLNA: AVTransport's control address
        QUrl rendering;   // DLNA: RenderingControl's (its volume)
        bool screen = true;
    };
    // A TV's remote service: `service` stays the same at another address.
    struct Remote {
        QString service;
        QString name;
        QHostAddress host;
        int port = 0;
    };

signals:
    void devicesChanged();
    void stateChanged();
    void deviceChanged();
    void positionChanged();
    void volumeChanged();

private:
    explicit Cast(QObject *parent = nullptr);
    void readSsdp();
    void sendSsdpSearches();
    void readMdns();
    void describe(const QUrl &location);
    void describeRoku(const QUrl &location, bool manual = false);
    // A Chromecast by its address, when nothing else answered there.
    void describeChromecast(const QString &host);
    void found(const Device &device);
    void foundRemote(const Remote &remote);
    // Some TVs do not announce it: asked at the address itself.
    void probeRemote(const QHostAddress &host, const QString &name);
    QVariantMap describeDevice(const Device &device) const;
    void probeAddress(const QString &address);
    const Device *known(const QString &id) const;
    void start(const Device &device, const CastMedia &media);
    void endSession();
    void fail(const QString &error, bool lost = false);
    // What the system shows and keeps going while a device plays from here.
    void tellSystem();

    QNetworkAccessManager *m_network = nullptr;
    CastProxy *m_proxy = nullptr;
    QUdpSocket *m_ssdp = nullptr;
    QUdpSocket *m_mdns = nullptr;
    QTimer m_searchEnds;
    QTimer m_searchPulse;
    QList<Device> m_devices;
    QList<Remote> m_remotes;
    QSet<QHostAddress> m_asked;
    QSet<QString> m_described;
    std::unique_ptr<CastSession> m_session;
    QString m_state;
    QString m_error;
    bool m_music = false;
    bool m_lost = false;
    bool m_exact = false;
    int m_turn = 0;
    double m_volume = -1;
    double m_volumeSent = -1;
    QTimer m_volumeSend; // a slider moves many times a second
    QTimer m_slow;   // a song that never starts there
    QTimer m_letGo;  // the wake lock, a little after it stops
    double m_position = 0;
    double m_duration = 0;
    // Last play, so a Roku seek can re-launch Play on Roku at a new offset.
    QString m_playId;
    QVariantMap m_playVideo;
    QString m_playTitle;
    QString m_playCover;
    bool m_playHls = false;
    bool m_subtitlesSent = false;
    QString m_probeError;
};

// One device being cast to (Cast.cpp has the three kinds).
class CastSession : public QObject {
    Q_OBJECT
public:
    explicit CastSession(const Cast::Device &device) : m_device(device) {}
    const Cast::Device &device() const { return m_device; }
    virtual void load(const CastMedia &media) = 0;
    // The next can go to it as it is.
    virtual bool usable() const { return true; }
    virtual void pause() = 0;
    virtual void resume() = 0;
    virtual void seek(double seconds) = 0;
    virtual void stop() = 0;
    virtual void setVolume(double level) { Q_UNUSED(level) }
    virtual void stepVolume(int direction) { Q_UNUSED(direction) }

protected:
    Cast::Device m_device;
};

} // namespace sc
