#include "AtvRemote.h"

#include "Proto.h"

#include <QCryptographicHash>
#include <QNetworkProxy>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSslCertificate>
#include <QSslKey>

#include <algorithm>
#include <utility>

namespace sc::atv {

namespace {

// What this remote uses of what a TV offers: signs of life, keys, typing,
// power, volume and links.
constexpr int kKeys = 1 << 1, kTyping = 1 << 2, kLinks = 1 << 9;
constexpr int kWanted = 1 << 0 | kKeys | kTyping | 1 << 5 | 1 << 6 | kLinks;

constexpr int kEnter = 66, kDelete = 67;

template <typename Build>
QByteArray made(Build build) {
    ProtoWriter out;
    build(out);
    return out.data();
}

} // namespace

QByteArray framed(const QByteArray &message) {
    QByteArray out;
    auto left = quint64(message.size());
    do {
        const auto byte = char(left & 0x7f);
        left >>= 7;
        out.append(left ? char(byte | 0x80) : byte);
    } while (left);
    return out + message;
}

std::optional<QByteArray> Frames::next() {
    quint64 size = 0;
    for (qsizetype at = 0; !m_broken && at < m_bytes.size(); ++at) {
        const auto byte = uchar(m_bytes.at(at));
        size |= quint64(byte & 0x7f) << (7 * at);
        if (size > kLargest || at > 3) {
            m_broken = true;
            break;
        }
        if (byte & 0x80)
            continue;
        if (m_bytes.size() - at - 1 < qsizetype(size))
            return std::nullopt;
        const auto message = m_bytes.mid(at + 1, qsizetype(size));
        m_bytes.remove(0, at + 1 + qsizetype(size));
        return message;
    }
    return std::nullopt;
}

// ----------------------------------------------------------------- pairing

namespace pairing {

namespace {
constexpr int kOk = 200;

// Every message says the version and that all is well.
QByteArray outer(int field, const QByteArray &inner) {
    return made([&](ProtoWriter &out) {
        out.varint(1, 2);
        out.varint(2, kOk);
        out.bytes(field, inner);
    });
}
// Six hexadecimal characters.
QByteArray encoding() {
    return made([](ProtoWriter &out) {
        out.varint(1, 3);
        out.varint(2, 6);
    });
}
} // namespace

QByteArray request(const QString &name) {
    return outer(10, made([&](ProtoWriter &out) {
        out.text(1, QStringLiteral("atvremote"));
        out.text(2, name);
    }));
}

QByteArray options() {
    return outer(20, made([](ProtoWriter &out) {
        out.bytes(1, encoding());
        out.varint(3, 1); // typed on this side
    }));
}

QByteArray configuration() {
    return outer(30, made([](ProtoWriter &out) {
        out.bytes(1, encoding());
        out.varint(2, 1);
    }));
}

QByteArray secret(const QByteArray &secret) {
    return outer(40, made([&](ProtoWriter &out) { out.bytes(1, secret); }));
}

QByteArray secretFor(const RsaNumbers &ours, const RsaNumbers &theirs, const QString &code) {
    static const QRegularExpression six(QStringLiteral("^[0-9A-Fa-f]{6}$"));
    if (!ours.valid() || !theirs.valid() || !six.match(code).hasMatch())
        return {};
    const auto bytes = QByteArray::fromHex(code.toLatin1());
    QCryptographicHash hash(QCryptographicHash::Sha256);
    for (const auto &number : {ours.modulus, ours.exponent, theirs.modulus, theirs.exponent, bytes.mid(1)})
        hash.addData(number);
    const auto out = hash.result();
    return out.at(0) == bytes.at(0) ? out : QByteArray();
}

} // namespace pairing

// -------------------------------------------------------------------- line

Line::Line(const DeviceKey &key, QObject *parent) : QObject(parent) {
    m_socket.setProxy(QNetworkProxy::NoProxy);
    m_socket.setProtocol(QSsl::TlsV1_2OrLater);
    m_socket.setLocalCertificate(QSslCertificate(key.certificate, QSsl::Der));
    m_socket.setPrivateKey(QSslKey(key.key, QSsl::Rsa, QSsl::Der));
    // TVs sign their own too: the code proves which one it is, and later
    // its certificate must be the same.
    m_socket.setPeerVerifyMode(QSslSocket::VerifyNone);
    connect(&m_socket, &QSslSocket::encrypted, this, [this] {
        m_socket.setSocketOption(QAbstractSocket::LowDelayOption, 1);
        emit secured();
    });
    connect(&m_socket, &QSslSocket::readyRead, this, &Line::read);
    connect(&m_socket, &QSslSocket::alertReceived, this, [this](QSsl::AlertLevel, QSsl::AlertType type, const QString &) {
        m_alert = m_alert || type != QSsl::AlertType::CloseNotify;
    });
    connect(&m_socket, &QSslSocket::errorOccurred, this, [this](QAbstractSocket::SocketError error) {
        read();
        end(m_alert || error == QAbstractSocket::SslHandshakeFailedError || error == QAbstractSocket::SslInternalError ||
            error == QAbstractSocket::SslInvalidUserDataError);
    });
    connect(&m_socket, &QSslSocket::disconnected, this, [this] { end(m_alert); });
}

Line::~Line() {
    // The last key still goes out.
    m_socket.disconnect(this);
    m_socket.flush();
    m_socket.disconnectFromHost();
}

void Line::open(const QString &host, quint16 port) { m_socket.connectToHostEncrypted(host, port); }

void Line::send(const QByteArray &message) {
    if (!m_over)
        m_socket.write(framed(message));
}

QByteArray Line::certificate() const { return m_socket.peerCertificate().toDer(); }

void Line::read() {
    if (m_over)
        return;
    m_frames.add(m_socket.readAll());
    while (const auto message = m_frames.next()) {
        emit received(*message);
        if (m_over)
            return;
    }
    if (m_frames.broken())
        end(false);
}

void Line::end(bool refused) {
    if (std::exchange(m_over, true))
        return;
    emit ended(refused);
}

Pairing::Pairing(const DeviceKey &key, const QString &name, QObject *parent) : QObject(parent), m_key(key), m_name(name), m_line(key) {
    m_limit.setSingleShot(true);
    connect(&m_limit, &QTimer::timeout, this, &Pairing::fail);
    connect(&m_line, &Line::secured, this, [this] {
        m_answered = true;
        say(pairing::request(m_name), Request);
    });
    connect(&m_line, &Line::received, this, &Pairing::next);
    connect(&m_line, &Line::ended, this, &Pairing::fail);
}

void Pairing::start(const QString &host, quint16 port) {
    m_step = Request;
    m_limit.start(waits.connect);
    m_line.open(host, port);
}

void Pairing::say(const QByteArray &message, Step then) {
    m_step = then;
    m_limit.start(waits.connect);
    m_line.send(message);
}

void Pairing::fail() {
    if (std::exchange(m_step, Closed) == Closed)
        return;
    m_limit.stop();
    emit failed(m_answered);
}

bool Pairing::enter(const QString &code) {
    if (m_step != Code)
        return false;
    // (Of the certificate this connection used, on both sides.)
    const auto secret = pairing::secretFor(RsaNumbers::of(m_key.certificate), RsaNumbers::of(m_line.certificate()), code);
    if (secret.isEmpty())
        return false;
    say(pairing::secret(secret), Secret);
    return true;
}

void Pairing::next(const QByteArray &message) {
    int status = 0, kind = 0;
    for (Proto in(message); in.next();) {
        if (in.field() == 2 && in.wire() == 0) {
            status = int(in.varint());
            continue;
        }
        if (in.wire() == 2)
            kind = in.field();
        in.skip();
    }
    if (m_step == Closed)
        return;
    if (status != pairing::kOk)
        return fail();
    if (m_step == Request && kind == 11)
        return say(pairing::options(), Options);
    if (m_step == Options && kind == 20)
        return say(pairing::configuration(), Configuration);
    if (m_step == Configuration && kind == 31) {
        m_step = Code;
        m_limit.stop();
        emit codeShown();
        return;
    }
    if (m_step == Secret && kind == 41) {
        m_step = Closed;
        m_limit.stop();
        emit paired(m_line.certificate());
        return;
    }
    fail();
}

// ------------------------------------------------------------------ remote

bool Remote::Field::secret() const {
    // android.text.InputType: a password as text (hidden, on the web, shown)
    // or as a number.
    const int variation = type & 0xff0;
    return (type & 0xf) == 1 ? variation == 0x80 || variation == 0xe0 || variation == 0x90 : (type & 0xf) == 2 && variation == 0x10;
}

Remote::Remote(QObject *parent) : QObject(parent) {
    for (auto *timer : {&m_limit, &m_again, &m_settle, &m_echo})
        timer->setSingleShot(true);
    connect(&m_limit, &QTimer::timeout, this, [this] { lost(); });
    connect(&m_again, &QTimer::timeout, this, &Remote::connectNow);
    connect(&m_settle, &QTimer::timeout, this, &Remote::ready);
    connect(&m_echo, &QTimer::timeout, this, [this] { push(); });
    connect(&m_watch, &QTimer::timeout, this, [this] {
        const auto heard = m_heard.elapsed();
        if (heard > waits.deaf || std::min(heard, m_said.elapsed()) > waits.silence)
            lost();
    });
}

void Remote::start(const QString &host, quint16 port) {
    stop();
    m_host = host;
    m_port = port;
    m_on = true;
    connectNow();
}

void Remote::stop() {
    drop();
    m_again.stop();
    m_waiting.clear();
    m_failed = 0;
    setState(Off);
}

void Remote::wake() {
    if (m_state == Lost && !m_line)
        connectNow();
}

void Remote::drop() {
    for (auto *timer : {&m_limit, &m_settle, &m_echo, &m_watch})
        timer->stop();
    m_started = false;
    m_want.reset();
    m_sent.clear();
    m_blind.clear();
    if (auto *line = std::exchange(m_line, nullptr)) {
        line->disconnect(this);
        line->deleteLater();
    }
    if (m_field.open()) {
        m_field = {};
        emit fieldChanged();
    }
    if (std::exchange(m_keyboard, false))
        emit keyboardChanged();
}

void Remote::connectNow() {
    drop();
    m_again.stop();
    m_since.invalidate();
    m_line = new Line(m_key, this);
    connect(m_line, &Line::secured, this, [this] {
        if (known && !known(m_line->certificate()))
            lost(true);
    });
    connect(m_line, &Line::received, this, &Remote::take);
    connect(m_line, &Line::ended, this, [this](bool refused) { lost(refused); });
    m_limit.start(waits.connect);
    if (m_state != Lost)
        setState(Connecting);
    if (m_line) // (nobody stopped it meanwhile)
        m_line->open(m_host, m_port);
}

void Remote::lost(bool refused) {
    // Once it had started, an alert is a fault like any other.
    refused = refused && !m_started;
    if (m_since.isValid() && m_since.elapsed() >= waits.stable)
        m_failed = 0;
    drop();
    if (refused) {
        m_again.stop();
        m_waiting.clear();
        return setState(Refused);
    }
    const int wait = waits.again.at(std::min(m_failed, int(waits.again.size()) - 1));
    ++m_failed;
    // (Not all at the same moment after the network was away.)
    m_again.start(wait - (wait > 0 ? QRandomGenerator::global()->bounded(wait / 5 + 1) : 0));
    setState(Lost);
}

void Remote::setState(State state) {
    if (std::exchange(m_state, state) != state || state == Lost)
        emit stateChanged();
}

void Remote::send(const QByteArray &message) {
    if (!m_line)
        return;
    m_said.start();
    m_line->send(message);
}

void Remote::ready() {
    m_since.start();
    setState(Ready);
    for (const auto &one : std::exchange(m_waiting, {}))
        if (one.since.elapsed() <= waits.fresh)
            send(one.message);
}

void Remote::key(int code, Press press) {
    if (m_state == Off || m_state == Refused)
        return;
    const auto message = made([&](ProtoWriter &out) {
        out.bytes(10, made([&](ProtoWriter &in) {
            in.varint(1, quint64(code));
            in.varint(2, quint64(press));
        }));
    });
    if (m_state == Ready)
        return send(message);
    QElapsedTimer now;
    now.start();
    m_waiting.append({message, now});
    if (m_waiting.size() > 8)
        m_waiting.removeFirst();
}

void Remote::open(const QString &link) {
    if (m_state != Ready)
        return;
    send(made([&](ProtoWriter &out) { out.bytes(90, made([&](ProtoWriter &in) { in.text(1, link); })); }));
}

bool Remote::canType() const { return m_features & kTyping; }

void Remote::sendEdit(const QByteArray &edit) {
    send(made([&](ProtoWriter &out) {
        out.bytes(21, made([&](ProtoWriter &in) {
            in.varint(1, quint64(m_field.id));
            in.varint(2, quint64(m_field.textId));
            in.bytes(3, edit);
        }));
    }));
}

void Remote::type(const QString &text) {
    if (m_state != Ready || !canType())
        return;
    if (m_field.open()) {
        m_want = text;
        return push();
    }
    // No field the TV told of: what changed, as keys.
    qsizetype same = 0;
    while (same < text.size() && same < m_blind.size() && text.at(same) == m_blind.at(same))
        ++same;
    if (same > 0 && text.at(same - 1).isHighSurrogate())
        --same;
    for (auto left = m_blind.mid(same).toUcs4().size(); left > 0; --left)
        send(made([](ProtoWriter &out) { out.bytes(20, made([](ProtoWriter &in) { in.varint(1, kDelete); })); }));
    if (same < text.size())
        sendEdit(made([&](ProtoWriter &out) { out.bytes(2, made([&](ProtoWriter &in) { in.text(3, text.mid(same)); })); }));
    m_blind = text;
}

// The whole text in place of the old one, which works in every field (some
// replace, some append). One at a time: how long the old one is counts.
void Remote::push(bool now) {
    if (!m_want || !m_field.open() || (m_echo.isActive() && !now))
        return;
    const auto text = *std::exchange(m_want, std::nullopt);
    if (text == m_field.text && text == m_sent)
        return;
    // (A password's dots are not to be counted; too many do no harm.)
    const auto old = m_field.secret() ? std::max(m_field.text.size(), m_sent.size()) + 64 : m_field.text.size();
    sendEdit(made([&](ProtoWriter &out) {
        out.bytes(2, made([&](ProtoWriter &in) {
            in.varint(1, 0);
            in.varint(2, quint64(old));
            in.requiredText(3, text);
        }));
    }));
    m_field.text = m_sent = text;
    m_echo.start(waits.echo);
}

void Remote::enter() {
    if (m_state != Ready)
        return;
    m_blind.clear();
    const int action = m_field.action ? m_field.action : m_field.options & 0xff;
    constexpr int kNoAction = 0x40000000;
    if (!m_field.open() || action <= 1 || m_field.options & kNoAction) {
        push(true);
        return key(kEnter);
    }
    push(true);
    sendEdit(made([&](ProtoWriter &out) { out.bytes(5, made([&](ProtoWriter &in) { in.varint(1, quint64(action)); })); }));
}

void Remote::take(const QByteArray &message) {
    m_heard.start();
    int kind = 0;
    QByteArrayView inside;
    Proto all(message);
    while (all.next()) {
        if (all.wire() == 2) {
            kind = all.field();
            inside = all.bytes();
        } else {
            all.skip();
        }
    }
    if (all.bad() || kind == 0)
        return;
    // The text of a field, as the TV has it: its number and all of it.
    const auto readText = [](QByteArrayView bytes, Field &field) {
        field.text.clear();
        for (Proto in(bytes); in.next();) {
            switch (in.wire() == 2 ? -in.field() : in.field()) {
            case 1: field.textId = int(in.varint()); break;
            case -2: field.text = in.text(); break;
            case -6: field.hint = in.text(); break;
            default: in.skip();
            }
        }
    };
    Proto in(inside);
    switch (kind) {
    case 1: { // what it offers
        int offered = kWanted;
        while (in.next()) {
            if (in.field() == 1 && in.wire() == 0)
                offered = int(in.varint());
            else
                in.skip();
        }
        m_features = kWanted & offered;
        send(made([&](ProtoWriter &out) {
            out.bytes(1, made([&](ProtoWriter &answer) {
                answer.varint(1, quint64(m_features));
                answer.bytes(2, made([](ProtoWriter &about) {
                    about.varint(3, 1);
                    about.text(4, QStringLiteral("1"));
                    about.text(5, QStringLiteral("com.mediumdev.scancore"));
                    about.text(6, QStringLiteral(SCANCORE_VERSION));
                }));
            }));
        }));
        break;
    }
    case 2: // taken
        send(made([&](ProtoWriter &out) { out.bytes(2, made([&](ProtoWriter &answer) { answer.varint(1, quint64(m_features)); })); }));
        break;
    case 3: { // it ends the connection after most of these
        int code = 0;
        while (in.next()) {
            if (in.field() == 1 && in.wire() == 0)
                code = int(in.varint());
            else
                in.skip();
        }
        qWarning("TV remote: the TV reported error %d", code);
        break;
    }
    case 8: { // still there?
        quint64 number = 0;
        while (in.next()) {
            if (in.field() == 1 && in.wire() == 0)
                number = in.varint();
            else
                in.skip();
        }
        send(made([&](ProtoWriter &out) { out.bytes(9, made([&](ProtoWriter &answer) { answer.varint(1, number); })); }));
        break;
    }
    case 20: { // a field took the focus, or let it go
        Field field;
        QString app;
        while (in.next()) {
            if (in.wire() != 2) {
                in.skip();
            } else if (in.field() == 1) {
                for (Proto about(in.bytes()); about.next();) {
                    switch (about.wire() == 2 ? -about.field() : about.field()) {
                    case 1: field.id = int(about.varint()); break;
                    case 2: field.type = int(about.varint()); break;
                    case 3: field.options = int(about.varint()); break;
                    case 6: field.action = int(about.varint()); break;
                    case -10: field.hint = about.text(); break;
                    case -12: app = about.text(); break;
                    default: about.skip();
                    }
                }
            } else if (in.field() == 2) {
                const auto hint = std::exchange(field.hint, QString());
                readText(in.bytes(), field);
                if (!hint.isEmpty())
                    field.hint = hint;
            } else {
                in.skip();
            }
        }
        // (The TV's own keyboard, not an app somebody opened.)
        if (!app.isEmpty() && app != QLatin1String("com.google.android.tv.remote.service") && app != m_app) {
            m_app = app;
            emit appChanged();
        }
        if (!field.open())
            field = {};
        const bool same = field.id == m_field.id;
        if (!same) {
            m_echo.stop();
            m_want.reset();
            m_sent.clear();
            m_blind.clear();
        }
        if (same && !field.open())
            break;
        const bool ours = same && field.text == m_sent;
        m_field = field;
        if (!ours)
            emit fieldChanged();
        break;
    }
    case 21: { // its keyboard
        bool shown = false;
        while (in.next()) {
            if (in.field() == 1 && in.wire() == 0)
                shown = in.varint() != 0;
            else
                in.skip();
        }
        if (std::exchange(m_keyboard, shown) != shown)
            emit keyboardChanged();
        break;
    }
    case 22: { // the text changed, here or there
        bool echo = false;
        Field field = m_field;
        while (in.next()) {
            if (in.field() == 1 && in.wire() == 0)
                echo = in.varint() != 0;
            else if (in.field() == 2 && in.wire() == 2)
                readText(in.bytes(), field);
            else
                in.skip();
        }
        if (!m_field.open())
            break;
        echo = echo || (m_echo.isActive() && field.text == m_sent);
        const bool changed = !echo && field.text != m_field.text;
        m_field = field;
        if (echo) {
            m_echo.stop();
            push();
        } else if (changed && !m_want) {
            emit fieldChanged();
        }
        break;
    }
    case 40: { // on or off; the first one means it is ready
        bool on = false;
        while (in.next()) {
            if (in.field() == 1 && in.wire() == 0)
                on = in.varint() != 0;
            else
                in.skip();
        }
        if (std::exchange(m_on, on) != on)
            emit powerChanged();
        if (!std::exchange(m_started, true)) {
            m_limit.stop();
            m_said.start();
            m_watch.start(std::clamp(waits.silence / 8, 10, 1000));
            m_settle.start(waits.settle);
        }
        break;
    }
    case 50: {
        int control = 2, most = 0, level = 0;
        bool muted = false;
        while (in.next()) {
            switch (in.wire() == 0 ? in.field() : 0) {
            case 4: control = int(in.varint()); break;
            case 6: most = int(in.varint()); break;
            case 7: level = int(in.varint()); break;
            case 8: muted = in.varint() != 0; break;
            default: in.skip();
            }
        }
        // (A receiver takes louder and quieter only, and says no level.)
        m_volume = control == 2 && most > 0 ? level : -1;
        m_muted = muted;
        emit volumeChanged();
        break;
    }
    default: break;
    }
}

} // namespace sc::atv
