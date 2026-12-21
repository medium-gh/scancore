#pragma once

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

// Casting an episode to a TV: Chromecasts (found over mDNS, played by
// Google's Default Media Receiver over the Cast protocol), DLNA renderers
// (smart TVs, found over SSDP, driven with UPnP AVTransport) and Roku TVs
// (found over SSDP as roku:ecp, played with Play on Roku over ECP). The
// device fetches the video through CastProxy, which adds the headers it
// needs. The player shows the device's position and controls it while
// casting.
class Cast : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // [{id, name, kind: chromecast|dlna|roku}]
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged)
    Q_PROPERTY(bool searching READ searching NOTIFY devicesChanged)
    // Casting (connecting, playing, paused, …) to `deviceName`.
    Q_PROPERTY(bool active READ active NOTIFY stateChanged)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY stateChanged)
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
    bool searching() const { return m_searchEnds.isActive(); }
    bool active() const;
    QString deviceName() const;
    QString state() const { return m_state; }
    QString error() const { return m_error; }
    QString probeError() const { return m_probeError; }
    double position() const { return m_position; }
    double duration() const { return m_duration; }
    bool subtitlesSent() const { return m_subtitlesSent; }

    // Looks for devices on the network for a few seconds (the list keeps
    // what it found before).
    Q_INVOKABLE void search();
    // Plays `video` (url, headers, subtitles) on a device from `startAt`.
    Q_INVOKABLE void play(const QString &deviceId, const QVariantMap &video, const QString &title, const QString &cover, double startAt);
    Q_INVOKABLE void pause();
    Q_INVOKABLE void resume();
    Q_INVOKABLE void seek(double seconds);
    // Stops the video on the device and ends casting.
    Q_INVOKABLE void stop();

    // For tests: a device at a known address ("chromecast", "dlna" or
    // "roku"; for DLNA, `address` is its description's URL; for Roku, the
    // IP or host, port 8060 unless given).
    Q_INVOKABLE void addDevice(const QString &kind, const QString &name, const QString &address, int port = 8009);
    // Manual fallback when discovery is blocked: probe `address` as a Roku
    // (ECP on port 8060) and, if that fails, as a DLNA description URL.
    Q_INVOKABLE void addByAddress(const QString &address);

    // Session callbacks.
    void sessionState(const QString &state, const QString &error = {});
    void sessionPosition(double position, double duration);

    struct Device {
        QString id;
        QString name;
        QString kind;
        QHostAddress host;
        int port = 0;
        QUrl description; // DLNA: the device description; Roku: ECP base
        QUrl control;     // DLNA: AVTransport's control address
    };

signals:
    void devicesChanged();
    void stateChanged();
    void positionChanged();

private:
    explicit Cast(QObject *parent = nullptr);
    void readSsdp();
    void sendSsdpSearches();
    void readMdns();
    void describe(const QUrl &location);
    void describeRoku(const QUrl &location, bool manual = false);
    void found(const Device &device);
    void probeAddress(const QString &address);

    QNetworkAccessManager *m_network = nullptr;
    CastProxy *m_proxy = nullptr;
    QUdpSocket *m_ssdp = nullptr;
    QUdpSocket *m_mdns = nullptr;
    QTimer m_searchEnds;
    QTimer m_searchPulse;
    QList<Device> m_devices;
    QSet<QString> m_described;
    std::unique_ptr<CastSession> m_session;
    QString m_state;
    QString m_error;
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

// One device being cast to (Cast.cpp has the two kinds).
class CastSession : public QObject {
    Q_OBJECT
public:
    explicit CastSession(const Cast::Device &device) : m_device(device) {}
    const Cast::Device &device() const { return m_device; }
    virtual void load(const QString &url, const QString &type, const QString &title, const QString &cover, double startAt,
                      const QVariantList &subtitles) = 0;
    virtual void pause() = 0;
    virtual void resume() = 0;
    virtual void seek(double seconds) = 0;
    virtual void stop() = 0;

protected:
    Cast::Device m_device;
};

} // namespace sc
