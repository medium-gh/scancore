#pragma once

#include "DeviceKey.h"

#include <QByteArray>
#include <QElapsedTimer>
#include <QList>
#include <QObject>
#include <QSslSocket>
#include <QString>
#include <QTimer>

#include <functional>
#include <optional>

// Android TV and Google TV as a remote control sees them: the "Android TV
// Remote" service, version 2. Protobuf messages over TLS, both sides with a
// certificate: one port to pair (the TV shows six characters), one for keys,
// typing and links. Google does not describe it; the numbers here are what
// others found out.
namespace sc::atv {

constexpr quint16 kRemotePort = 6466;
constexpr quint16 kPairingPort = 6467;

// A message with its length in front, as it goes over the line.
QByteArray framed(const QByteArray &message);

// Takes bytes as they come (cut anywhere, several messages at once) and
// gives whole messages back.
class Frames {
public:
    static constexpr quint64 kLargest = 256 * 1024;
    void add(const QByteArray &bytes) { m_bytes += bytes; }
    std::optional<QByteArray> next();
    // Too large, or no length at all: nothing after it can be read.
    bool broken() const { return m_broken; }

private:
    QByteArray m_bytes;
    bool m_broken = false;
};

// What this side says while pairing, and the answer to the code.
namespace pairing {
QByteArray request(const QString &name);
QByteArray options();
QByteArray configuration();
QByteArray secret(const QByteArray &secret);
// From both certificates and the code's last four characters. Its first two
// check the rest: empty when they do not (a typing mistake).
QByteArray secretFor(const RsaNumbers &ours, const RsaNumbers &theirs, const QString &code);
} // namespace pairing

// In milliseconds (shorter in tests).
struct Waits {
    int connect = 10000; // until the TV is ready, or answers while pairing
    int silence = 16000; // it asks for a sign of life every five seconds…
    int deaf = 60000;    // …but only while nothing is sent to it
    int settle = 200;    // keys sent sooner are lost
    int echo = 400;      // for the TV to say what a field holds now
    int fresh = 1500;    // keys pressed while there was no connection
    int stable = 10000;  // a connection that held: the next tries start over
    QList<int> again = {0, 500, 1000, 2000, 4000, 5000};
};

// One TLS connection to a TV, in whole messages.
class Line : public QObject {
    Q_OBJECT
public:
    explicit Line(const DeviceKey &key, QObject *parent = nullptr);
    ~Line() override;
    void open(const QString &host, quint16 port);
    void send(const QByteArray &message);
    // The TV's own, as this connection saw it.
    QByteArray certificate() const;

signals:
    void secured();
    void received(const QByteArray &message);
    // Once. `refused`: the TV said no to this device (a TLS alert).
    void ended(bool refused);

private:
    void read();
    void end(bool refused);
    QSslSocket m_socket;
    Frames m_frames;
    bool m_alert = false;
    bool m_over = false;
};

// Pairing: the TV shows a code, which proves that the person here sees it.
class Pairing : public QObject {
    Q_OBJECT
public:
    // `name` is what the TV calls this device.
    Pairing(const DeviceKey &key, const QString &name, QObject *parent = nullptr);
    void start(const QString &host, quint16 port = kPairingPort);
    // False for a typing mistake: the same pairing takes another try.
    bool enter(const QString &code);
    bool waitsForCode() const { return m_step == Code; }
    Waits waits;

signals:
    void codeShown();
    void paired(const QByteArray &certificate);
    // `answered`: the TV was there, and ended it.
    void failed(bool answered);

private:
    enum Step { Closed, Request, Options, Configuration, Code, Secret };
    void next(const QByteArray &message);
    void say(const QByteArray &message, Step then);
    void fail();
    DeviceKey m_key;
    QString m_name;
    Line m_line;
    QTimer m_limit;
    Step m_step = Closed;
    bool m_answered = false;
};

enum class Press { Down = 1, Up = 2, Short = 3 };

// The remote itself. Stays connected, or tries to, from start() to stop().
class Remote : public QObject {
    Q_OBJECT
public:
    enum State {
        Off,
        Connecting,
        Ready,
        Lost,   // trying again
        Refused // not paired (any more): a code is needed
    };
    // The text field that is open on the TV.
    struct Field {
        int id = 0;
        int type = 0;
        int options = 0;
        int action = 0;
        int textId = 0;
        QString text;
        QString hint;
        bool open() const { return id != 0 && type != 0; }
        bool secret() const;
    };

    explicit Remote(QObject *parent = nullptr);
    void setKey(const DeviceKey &key) { m_key = key; }
    // Whether a TV with this certificate has been paired.
    std::function<bool(const QByteArray &certificate)> known;
    Waits waits;

    void start(const QString &host, quint16 port = kRemotePort);
    void stop();
    // Tries again at once (the device woke up).
    void wake();

    // An Android key code. One pressed just before the TV is there goes out
    // as soon as it is.
    void key(int code, Press press = Press::Short);
    // The field on the TV holds this text now. With none open, it is typed
    // as on a keyboard.
    void type(const QString &text);
    // What typing began with is no longer there.
    void typeAnew() { m_blind.clear(); }
    // The field's own enter: search, next, done.
    void enter();
    // In the app that answers it. (The TV's service can be told an app's
    // name too, but sees none that is not Google's: it says "not installed"
    // and opens nothing.)
    void open(const QString &link);

    State state() const { return m_state; }
    int tries() const { return m_failed; }
    bool on() const { return m_on; }
    bool canType() const;
    const Field &field() const { return m_field; }
    // Its keyboard is on the screen.
    bool keyboard() const { return m_keyboard; }
    // -1 where the TV does not say.
    int volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    // The app in front: its package.
    QString app() const { return m_app; }

signals:
    void stateChanged();
    void powerChanged();
    void volumeChanged();
    // Another field, or its text was changed on the TV.
    void fieldChanged();
    void keyboardChanged();
    void appChanged();

private:
    void connectNow();
    void lost(bool refused = false);
    void drop();
    void take(const QByteArray &message);
    void ready();
    void send(const QByteArray &message);
    void setState(State state);
    void push(bool now = false);
    void sendEdit(const QByteArray &edit);

    DeviceKey m_key;
    QString m_host;
    quint16 m_port = 0;
    Line *m_line = nullptr;
    State m_state = Off;
    QTimer m_limit, m_watch, m_again, m_settle, m_echo;
    QElapsedTimer m_heard, m_said, m_since;
    int m_failed = 0;
    int m_features = 0;
    bool m_started = false;
    struct Waiting {
        QByteArray message;
        QElapsedTimer since;
    };
    QList<Waiting> m_waiting;
    bool m_on = true;
    bool m_muted = false;
    int m_volume = -1;
    QString m_app;
    Field m_field;
    bool m_keyboard = false;
    std::optional<QString> m_want;
    QString m_sent, m_blind;
};

} // namespace sc::atv
