#pragma once

#include "core/AtvRemote.h"

#include <QObject>
#include <QQmlEngine>
#include <QTimer>
#include <QVariantMap>

namespace sc {

// A remote control for the TVs Cast finds: Android TV and Google TV. One TV
// at a time, while its sheet is open (TvRemoteSheet). A TV is paired once,
// with the code on its screen; from then on it is known by its certificate,
// wherever it is on the network.
//
// tv-remote.json in the data folder: this device's key and the paired TVs,
// for all profiles. Neither backups nor sync take it.
class TvRemote : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Not on a TV, nor where no key can be made.
    Q_PROPERTY(bool offered READ isOffered CONSTANT)
    // TVs paired before that Cast has not found, as in its `devices`.
    Q_PROPERTY(QVariantList others READ others NOTIFY othersChanged)
    Q_PROPERTY(QString name READ name NOTIFY stateChanged)
    // asking (for a code), code (the TV shows it), checking (the code);
    // connecting, ready, lost (trying again); failed (pairing did not work);
    // empty without a TV
    Q_PROPERTY(QString state READ state NOTIFY stateChanged)
    // Tried in vain since the TV was last there.
    Q_PROPERTY(int tries READ tries NOTIFY stateChanged)
    // Its code was on the screen before it failed.
    Q_PROPERTY(bool expired READ expired NOTIFY stateChanged)
    Q_PROPERTY(bool on READ on NOTIFY powerChanged)
    // 0 to its own most; -1 when it does not say.
    Q_PROPERTY(int volume READ volume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted NOTIFY volumeChanged)
    Q_PROPERTY(bool canType READ canType NOTIFY stateChanged)
    // The field that is open on the TV: its text, and what it asks for.
    Q_PROPERTY(bool field READ field NOTIFY fieldChanged)
    Q_PROPERTY(QString text READ text NOTIFY fieldChanged)
    Q_PROPERTY(QString hint READ hint NOTIFY fieldChanged)
    Q_PROPERTY(bool secret READ secret NOTIFY fieldChanged)
    // The TV shows its keyboard.
    Q_PROPERTY(bool keyboard READ keyboard NOTIFY keyboardChanged)
    // SCANCORE has been seen on this TV: it opens our links there.
    Q_PROPERTY(bool scancore READ scancore NOTIFY scancoreChanged)

public:
    static TvRemote *instance();
    static TvRemote *create(QQmlEngine *, QJSEngine *) { return instance(); }

    static bool offered();
    bool isOffered() const { return offered(); }
    QVariantList others() const;
    QString name() const { return m_tv.name; }
    QString state() const { return m_state; }
    int tries() const { return m_remote.tries(); }
    bool expired() const { return m_expired; }
    bool on() const { return m_remote.on(); }
    int volume() const { return m_remote.volume(); }
    bool muted() const { return m_remote.muted(); }
    bool canType() const { return m_remote.canType(); }
    bool field() const { return m_remote.field().open(); }
    QString text() const { return m_remote.field().text; }
    QString hint() const { return m_remote.field().hint; }
    bool secret() const { return m_remote.field().secret(); }
    bool keyboard() const { return m_remote.keyboard(); }
    bool scancore() const { return !m_tv.package.isEmpty(); }

    // A device of Cast's (address, remote, name, service): connects, or asks
    // the TV for a code.
    Q_INVOKABLE void use(const QVariantMap &device);
    // The sheet is closed. The connection stays a moment, for the next time.
    Q_INVOKABLE void leave();
    // The TV shows another code, or is tried again.
    Q_INVOKABLE void again();
    // The code on the TV; wrongCode() when it cannot be that one.
    Q_INVOKABLE void enterCode(const QString &code);
    // The TV in use is paired no more.
    Q_INVOKABLE void forget();

    // up, down, left, right, ok, back, home, play, volumeUp, volumeDown,
    // mute, power
    Q_INVOKABLE void press(const QString &key);
    // Kept down, until release().
    Q_INVOKABLE void hold(const QString &key);
    Q_INVOKABLE void release(const QString &key);
    Q_INVOKABLE void startTyping() { m_remote.typeAnew(); }
    Q_INVOKABLE void type(const QString &text) { m_remote.type(text); }
    Q_INVOKABLE void enter() { m_remote.enter(); }
    // One of SCANCORE's own links, in SCANCORE there.
    Q_INVOKABLE void open(const QString &link);

signals:
    void othersChanged();
    void stateChanged();
    void powerChanged();
    void volumeChanged();
    void fieldChanged();
    void keyboardChanged();
    void scancoreChanged();
    void wrongCode();

private:
    struct Tv {
        QString name, address, certificate, service, package;
        int port = atv::kRemotePort;
    };
    explicit TvRemote(QObject *parent = nullptr);
    void load();
    void save();
    void begin();
    void pair();
    void stopPairing();
    bool pairedHere() const;
    void setState(const QString &state);
    void remoteChanged();
    void look();
    Tv *known(const QString &certificate);

    atv::Remote m_remote;
    atv::Pairing *m_pairing = nullptr;
    DeviceKey m_key;
    bool m_loaded = false, m_making = false, m_away = false, m_open = false, m_expired = false;
    QList<Tv> m_tvs;
    Tv m_tv; // the one in use; its certificate is empty until it is known
    QString m_state;
    QTimer m_leave, m_look;
};

} // namespace sc
