// The remote for Android TV and Google TV: this device's key, what is said
// while pairing, and a small simulated TV that pairs, takes keys and text,
// goes silent and refuses.
#include "core/AtvRemote.h"
#include "core/DeviceKey.h"
#include "core/Proto.h"

#include <QCryptographicHash>
#include <QFile>
#include <QPointer>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QSslCertificate>
#include <QSslKey>
#include <QSslServer>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTest>

#include <memory>

using namespace sc;
using namespace sc::atv;

namespace {

template <typename Build>
QByteArray made(Build build) {
    ProtoWriter out;
    build(out);
    return out.data();
}

struct Got {
    int kind = 0;
    QByteArray inside;
};
Got outermost(const QByteArray &message) {
    Got got;
    for (Proto in(message); in.next();) {
        if (in.wire() == 2)
            got = {in.field(), in.bytes().toByteArray()};
        else
            in.skip();
    }
    return got;
}
// Its numbers by field, and what is inside the last field with bytes.
QMap<int, int> numbers(const QByteArray &message) {
    QMap<int, int> out;
    for (Proto in(message); in.next();) {
        if (in.wire() == 0)
            out[in.field()] = int(in.varint());
        else
            in.skip();
    }
    return out;
}
QByteArray inner(const QByteArray &message, int field) {
    for (Proto in(message); in.next();) {
        if (in.wire() == 2 && in.field() == field)
            return in.bytes().toByteArray();
        in.skip();
    }
    return {};
}

const DeviceKey &phoneKey() {
    static const auto key = DeviceKey::make(QStringLiteral("scancore-testtest"));
    return key;
}
const DeviceKey &tvKey() {
    static const auto key = DeviceKey::make(QStringLiteral("a TV"));
    return key;
}

// Both of a TV's services at once (which one, `pairs` says).
class FakeTv : public QObject {
    Q_OBJECT
public:
    explicit FakeTv(bool pairs) : m_pairs(pairs) {
        QSslConfiguration ssl;
        ssl.setLocalCertificate(QSslCertificate(tvKey().certificate, QSsl::Der));
        ssl.setPrivateKey(QSslKey(tvKey().key, QSsl::Rsa, QSsl::Der));
        // (Windows' own TLS asks for the other side's certificate only when it
        // has to be a good one.)
        ssl.setPeerVerifyMode(QSslSocket::VerifyPeer);
        ssl.setCaCertificates({QSslCertificate(phoneKey().certificate, QSsl::Der)});
        ssl.setProtocol(protocol);
        m_server.setSslConfiguration(ssl);
        connect(&m_server, &QTcpServer::pendingConnectionAvailable, this, [this] {
            auto *socket = qobject_cast<QSslSocket *>(m_server.nextPendingConnection());
            ++met;
            line = socket;
            frames = {};
            connect(socket, &QSslSocket::readyRead, this, [this, socket] {
                frames.add(socket->readAll());
                while (const auto message = frames.next())
                    m_pairs ? pairing(*message) : remote(*message);
            });
            if (!m_pairs)
                offer();
        });
        listen();
    }
    void listen() { QVERIFY(m_server.listen(QHostAddress::LocalHost, m_port)); m_port = m_server.serverPort(); }
    void leave() {
        m_server.close();
        hangUp();
    }
    void hangUp() {
        if (line)
            line->abort();
    }
    quint16 port() const { return m_port; }
    void say(const QByteArray &message) { line->write(framed(message)); }
    void say(int field, const QByteArray &inside) {
        say(made([&](ProtoWriter &out) { out.bytes(field, inside); }));
    }

    static inline QSsl::SslProtocol protocol = QSsl::TlsV1_2OrLater;
    int met = 0;
    QPointer<QSslSocket> line;
    Frames frames;

    // --- pairing
    QByteArray heard; // everything, for the exact bytes
    QString name, code;
    bool right = false;
    int answer = 200; // to the secret

    // --- the remote
    int offers = 0x26f;
    bool starts = true, silent = false, echoes = true, marksEchoes = true;
    int agreed = -1;
    struct Key {
        int code, press;
        bool operator==(const Key &) const = default;
    };
    QList<Key> keys;
    QList<int> typedKeys, pings;
    QStringList edits; // "start-end:text", or "enter:action"
    QStringList links;
    QString text;
    int field = 0, textId = 0, type = 1, options = 3;

    void focus(int id, const QString &value, const QString &hint = {}) {
        field = id;
        textId = id * 10;
        text = value;
        say(20, made([&](ProtoWriter &out) {
            out.bytes(1, made([&](ProtoWriter &about) {
                about.varint(1, quint64(id));
                about.varint(2, quint64(id ? type : 0));
                about.varint(3, quint64(options));
                about.text(11, QStringLiteral("a label"));
                about.text(12, QStringLiteral("com.example.app"));
            }));
            out.bytes(2, state(hint));
        }));
    }
    QByteArray state(const QString &hint = {}) {
        return made([&](ProtoWriter &out) {
            out.varint(1, quint64(textId));
            out.text(2, text);
            out.varint(3, quint64(text.size()));
            out.varint(4, quint64(text.size()));
            out.text(6, hint);
        });
    }
    void tellText(bool echo) {
        ++textId;
        say(22, made([&](ProtoWriter &out) {
            if (echo)
                out.varint(1, 1);
            out.bytes(2, state());
        }));
    }
    void volume(int control, int most, int level, bool muted) {
        say(50, made([&](ProtoWriter &out) {
            out.varint(1, 1);
            out.varint(4, quint64(control));
            out.varint(6, quint64(most));
            out.varint(7, quint64(level));
            out.varint(8, muted);
        }));
    }
    void power(bool on) {
        say(40, made([&](ProtoWriter &out) { out.varint(1, on); }));
    }
    void ping(int number) {
        say(8, made([&](ProtoWriter &out) { out.varint(1, quint64(number)); }));
    }

private:
    void offer() {
        say(1, made([&](ProtoWriter &out) {
            out.varint(1, quint64(offers));
            out.bytes(2, made([](ProtoWriter &about) { about.text(1, QStringLiteral("A TV")); }));
        }));
    }
    void remote(const QByteArray &message) {
        if (silent)
            return;
        const auto [kind, inside] = outermost(message);
        const auto n = numbers(inside);
        switch (kind) {
        case 1:
            agreed = n.value(1);
            say(2, {});
            break;
        case 2:
            if (starts)
                power(true);
            break;
        case 9: pings.append(n.value(1)); break;
        case 10: keys.append({n.value(1), n.value(2)}); break;
        case 20: typedKeys.append(n.value(1)); break;
        case 90: links.append(QString::fromUtf8(inner(inside, 1)) + QLatin1Char('|') + QString::fromUtf8(inner(inside, 2))); break;
        case 21: {
            const auto edit = inner(inside, 3);
            if (const auto action = inner(edit, 5); !action.isEmpty()) {
                edits.append(QStringLiteral("enter:%1").arg(numbers(action).value(1)));
                break;
            }
            const auto change = inner(edit, 2);
            const auto at = numbers(change);
            const auto now = QString::fromUtf8(inner(change, 3));
            edits.append(QStringLiteral("%1-%2:%3").arg(at.value(1)).arg(at.value(2)).arg(now));
            if (!field)
                break;
            text = text.left(at.value(1)) + now + text.mid(at.value(2));
            if (echoes)
                tellText(marksEchoes);
            break;
        }
        default: break;
        }
    }
    void agree(int kind, const QByteArray &inside = {}, int status = 200) {
        say(made([&](ProtoWriter &out) {
            out.varint(1, 2);
            out.varint(2, quint64(status));
            if (status == 200)
                out.bytes(kind, inside);
        }));
    }
    void pairing(const QByteArray &message) {
        heard += framed(message);
        if (silent)
            return;
        const auto [kind, inside] = outermost(message);
        switch (kind) {
        case 10:
            name = QString::fromUtf8(inner(inside, 2));
            agree(11, made([](ProtoWriter &out) { out.text(1, QStringLiteral("A TV")); }));
            break;
        case 20: agree(20, made([](ProtoWriter &out) {
                     out.bytes(1, made([](ProtoWriter &in) { in.varint(1, 3); in.varint(2, 6); }));
                     out.varint(3, 2);
                 }));
            break;
        case 30: {
            const auto of = [](const QSslCertificate &one) {
                const auto numbers = RsaNumbers::of(one.toDer());
                return numbers.modulus + numbers.exponent;
            };
            const auto nonce = QByteArray::fromHex("5a0f");
            m_secret = QCryptographicHash::hash(of(line->peerCertificate()) + of(line->localCertificate()) + nonce, QCryptographicHash::Sha256);
            code = QString::fromLatin1((m_secret.left(1) + nonce).toHex().toUpper());
            agree(31);
            break;
        }
        case 40:
            right = inner(inside, 1) == m_secret;
            agree(41, {}, right ? answer : 402);
            break;
        default: break;
        }
    }

    QSslServer m_server;
    quint16 m_port = 0;
    bool m_pairs;
    QByteArray m_secret;
};

Waits quick() {
    Waits waits;
    waits.connect = 1500;
    waits.silence = 400;
    // (Well over what silent()'s keys take on a slow computer.)
    waits.deaf = 4000;
    waits.settle = 60;
    waits.echo = 150;
    waits.again = {0, 30, 60, 120};
    return waits;
}

// A remote that knows the simulated TV.
struct Phone : Remote {
    Phone() {
        setKey(phoneKey());
        waits = quick();
        known = [](const QByteArray &certificate) { return certificate == tvKey().certificate; };
    }
};

constexpr auto kHere = "127.0.0.1";

} // namespace

class TvRemoteTests : public QObject {
    Q_OBJECT

private slots:
    void initTestCase() {
        if (!DeviceKey::possible())
            QSKIP("No OpenSSL on this computer");
        const auto wanted = qEnvironmentVariable("SCANCORE_TLS");
        if (!wanted.isEmpty())
            QVERIFY(QSslSocket::setActiveBackend(wanted));
        qInfo() << "TLS by" << QSslSocket::activeBackend();
        QVERIFY(phoneKey().valid());
        QVERIFY(tvKey().valid());
    }

    void key() {
        const QSslCertificate certificate(phoneKey().certificate, QSsl::Der);
        QVERIFY(!certificate.isNull());
        QCOMPARE(certificate.toDer(), phoneKey().certificate);
        QCOMPARE(certificate.subjectInfo(QSslCertificate::CommonName), QStringList{QStringLiteral("scancore-testtest")});
        QCOMPARE(certificate.issuerInfo(QSslCertificate::CommonName), QStringList{QStringLiteral("scancore-testtest")});
        QVERIFY(certificate.effectiveDate() < QDateTime::currentDateTimeUtc().addYears(-5));
        QVERIFY(certificate.expiryDate() > QDateTime::currentDateTimeUtc().addYears(20));
        QCOMPARE(certificate.publicKey().length(), 2048);
        const QSslKey key(phoneKey().key, QSsl::Rsa, QSsl::Der);
        QVERIFY(!key.isNull());
        QCOMPARE(key.length(), 2048);
        const auto numbers = RsaNumbers::of(phoneKey().certificate);
        QCOMPARE(numbers.modulus.size(), 256);
        QCOMPARE(numbers.exponent, QByteArray::fromHex("010001"));
        QVERIFY(phoneKey().key.contains(numbers.modulus));
        QVERIFY(tvKey().key != phoneKey().key);
        // (For openssl by hand.)
        if (const auto folder = qEnvironmentVariable("SCANCORE_KEEP_KEY"); !folder.isEmpty()) {
            QFile file(folder + QStringLiteral("/device.der"));
            QVERIFY(file.open(QIODevice::WriteOnly));
            file.write(phoneKey().certificate);
            QFile secret(folder + QStringLiteral("/device-key.der"));
            QVERIFY(secret.open(QIODevice::WriteOnly));
            secret.write(phoneKey().key);
        }
    }

    void names() {
        const auto one = DeviceKey::randomName(), other = DeviceKey::randomName();
        static const QRegularExpression shape(QStringLiteral("^scancore-[a-z2-9]{8}$"));
        QVERIFY2(shape.match(one).hasMatch(), qPrintable(one));
        QVERIFY(one != other);
    }

    void numbersInDer() {
        QCOMPARE(der::number(QByteArray::fromHex("01")), QByteArray::fromHex("020101"));
        QCOMPARE(der::number(QByteArray::fromHex("80")), QByteArray::fromHex("02020080"));
        QCOMPARE(der::number(QByteArray::fromHex("000080")), QByteArray::fromHex("02020080"));
        QCOMPARE(der::number(QByteArray::fromHex("0000")), QByteArray::fromHex("020100"));
        QCOMPARE(der::element(0x04, QByteArray(127, 'a')).left(2), QByteArray::fromHex("047f"));
        QCOMPARE(der::element(0x04, QByteArray(128, 'a')).left(3), QByteArray::fromHex("048180"));
        QCOMPARE(der::element(0x04, QByteArray(300, 'a')).left(4), QByteArray::fromHex("0482012c"));
    }

    // The zero in front of a modulus is not part of it, one inside is; an
    // old certificate has no version.
    void leadingZeros_data() {
        QTest::addColumn<QByteArray>("modulus");
        QTest::addColumn<bool>("version");
        QTest::newRow("top bit set") << QByteArray::fromHex("c1020300") << true;
        QTest::newRow("no zero in front") << QByteArray::fromHex("41000203") << true;
        QTest::newRow("no version") << QByteArray::fromHex("ff000001") << false;
    }
    void leadingZeros() {
        QFETCH(QByteArray, modulus);
        QFETCH(bool, version);
        const auto any = der::sequence({});
        const auto numbers = der::sequence({der::number(modulus), der::number(QByteArray::fromHex("010001"))});
        const auto key = der::sequence({any, der::element(0x03, QByteArray(1, '\0') + numbers)});
        const auto body = der::sequence({version ? der::element(char(0xa0), der::number("\2")) : QByteArray(), der::number("\1"), any, any, any,
                                         any, key});
        const auto certificate = der::sequence({body, any, der::element(0x03, "\0")});
        const auto got = RsaNumbers::of(certificate);
        QCOMPARE(got.modulus, modulus);
        QCOMPARE(got.exponent, QByteArray::fromHex("010001"));
        // Cut off anywhere: nothing, and no reading past the end.
        for (int size = 0; size < certificate.size(); ++size)
            QVERIFY(!RsaNumbers::of(certificate.left(size)).valid());
    }

    void pairingMessages() {
        QCOMPARE(framed(pairing::request(QStringLiteral("My Remote"))),
                 QByteArray::fromHex("1d080210c80152160a09") + "atvremote" + QByteArray::fromHex("1209") + "My Remote");
        QCOMPARE(framed(pairing::options()), QByteArray::fromHex("10080210c801a201080a04080310061801"));
        QCOMPARE(framed(pairing::configuration()), QByteArray::fromHex("10080210c801f201080a04080310061001"));
        const QByteArray secret(32, 'x');
        QCOMPARE(framed(pairing::secret(secret)), QByteArray::fromHex("2a080210c801c202220a20") + secret);
    }

    void secret() {
        const RsaNumbers ours{QByteArray::fromHex("c10203"), QByteArray::fromHex("010001")};
        const RsaNumbers theirs{QByteArray::fromHex("d4050607"), QByteArray::fromHex("010001")};
        const auto right = QByteArray::fromHex("0296017f5d64f2e2d6ae241d2b8c71759e6ed24d6fa4e3594c3dbcf30ce40ff4");
        QCOMPARE(pairing::secretFor(ours, theirs, QStringLiteral("02ABCD")), right);
        QCOMPARE(pairing::secretFor(ours, theirs, QStringLiteral("02abcd")), right);
        // Mistakes, and what is no code at all.
        for (const char *wrong : {"02ABCE", "03ABCD", "02ABC", "02ABCDE", "02ABCG", "", "02 BCD"})
            QVERIFY2(pairing::secretFor(ours, theirs, QLatin1String(wrong)).isEmpty(), wrong);
        QVERIFY(pairing::secretFor({}, theirs, QStringLiteral("02ABCD")).isEmpty());
    }

    void messagesCutAnywhere() {
        const QList<QByteArray> sent{QByteArray(1, 'a'), QByteArray(), QByteArray(127, 'b'), QByteArray(128, 'c'), QByteArray(20000, 'd')};
        QByteArray all;
        for (const auto &one : sent)
            all += framed(one);
        for (const int step : {1, 2, 3, 7, 129, 5000, 100000}) {
            Frames frames;
            QList<QByteArray> got;
            for (int at = 0; at < all.size(); at += step) {
                frames.add(all.mid(at, step));
                while (const auto one = frames.next())
                    got.append(*one);
            }
            QCOMPARE(got, sent);
            QVERIFY(!frames.broken());
        }
    }

    void tooLarge() {
        const auto tries = [](const QByteArray &bytes) {
            Frames frames;
            frames.add(bytes);
            const bool any = frames.next().has_value();
            return std::pair(any, frames.broken());
        };
        QCOMPARE(tries(framed(QByteArray(256 * 1024, 'x'))), std::pair(true, false));
        QCOMPARE(tries(framed(QByteArray(256 * 1024 + 1, 'x')).left(3)), std::pair(false, true));
        // A length that does not end.
        QCOMPARE(tries(QByteArray(5, char(0x80))), std::pair(false, true));
        QCOMPARE(tries(QByteArray(10, char(0xff))), std::pair(false, true));
        QCOMPARE(tries(QByteArray(1, char(0x80))), std::pair(false, false));
    }

    // -------------------------------------------------- the simulated TV

    void pairs() {
        FakeTv tv(true);
        Pairing pairing(phoneKey(), QStringLiteral("My Remote"));
        QSignalSpy shown(&pairing, &Pairing::codeShown), done(&pairing, &Pairing::paired), failed(&pairing, &Pairing::failed);
        QVERIFY(!pairing.enter(QStringLiteral("123456")));
        pairing.start(kHere, tv.port());
        QTRY_COMPARE(shown.size(), 1);
        QCOMPARE(tv.name, QStringLiteral("My Remote"));
        QCOMPARE(tv.heard, framed(pairing::request(QStringLiteral("My Remote"))) + framed(pairing::options()) + framed(pairing::configuration()));
        // A typing mistake stays here: the TV would end it.
        auto wrong = tv.code;
        wrong[5] = wrong.at(5) == QLatin1Char('0') ? QLatin1Char('1') : QLatin1Char('0');
        QVERIFY(!pairing.enter(wrong));
        QVERIFY(pairing.waitsForCode());
        QVERIFY(pairing.enter(tv.code.toLower()));
        QTRY_COMPARE(done.size(), 1);
        QVERIFY(tv.right);
        QCOMPARE(done.at(0).at(0).toByteArray(), tvKey().certificate);
        tv.hangUp();
        QTest::qWait(50);
        QCOMPARE(failed.size(), 0);
    }

    void pairingFails() {
        {
            FakeTv tv(true);
            tv.answer = 402;
            Pairing pairing(phoneKey(), QStringLiteral("x"));
            QSignalSpy shown(&pairing, &Pairing::codeShown), failed(&pairing, &Pairing::failed);
            pairing.start(kHere, tv.port());
            QTRY_COMPARE(shown.size(), 1);
            QVERIFY(pairing.enter(tv.code));
            QTRY_COMPARE(failed.size(), 1);
            QCOMPARE(failed.at(0).at(0).toBool(), true);
        }
        { // The code went off its screen.
            FakeTv tv(true);
            Pairing pairing(phoneKey(), QStringLiteral("x"));
            QSignalSpy shown(&pairing, &Pairing::codeShown), failed(&pairing, &Pairing::failed);
            pairing.start(kHere, tv.port());
            QTRY_COMPARE(shown.size(), 1);
            tv.hangUp();
            QTRY_COMPARE(failed.size(), 1);
            QVERIFY(!pairing.enter(tv.code));
        }
        { // It never answers.
            FakeTv tv(true);
            tv.silent = true;
            Pairing pairing(phoneKey(), QStringLiteral("x"));
            pairing.waits.connect = 300;
            QSignalSpy failed(&pairing, &Pairing::failed);
            pairing.start(kHere, tv.port());
            QTRY_COMPARE(failed.size(), 1);
        }
        { // Nobody there.
            QTcpServer closed;
            QVERIFY(closed.listen(QHostAddress::LocalHost));
            const auto port = closed.serverPort();
            closed.close();
            Pairing pairing(phoneKey(), QStringLiteral("x"));
            pairing.waits.connect = 5000;
            QSignalSpy failed(&pairing, &Pairing::failed);
            pairing.start(kHere, port);
            QTRY_COMPARE_WITH_TIMEOUT(failed.size(), 1, 6000);
            QCOMPARE(failed.at(0).at(0).toBool(), false);
        }
    }

    void keysVolumeAndPower() {
        FakeTv tv(false);
        Phone phone;
        QSignalSpy volume(&phone, &Remote::volumeChanged), power(&phone, &Remote::powerChanged);
        phone.start(kHere, tv.port());
        QCOMPARE(phone.state(), Remote::Connecting);
        // Pressed before the TV is there: it goes out as soon as it is.
        phone.key(19);
        QTRY_COMPARE(phone.state(), Remote::Ready);
        QCOMPARE(tv.agreed, 0x267); // of what it offers, without the microphone
        phone.key(23, Press::Down);
        phone.key(23, Press::Up);
        const QList<FakeTv::Key> all{{19, 3}, {23, 1}, {23, 2}};
        QTRY_COMPARE(tv.keys, all);
        tv.volume(2, 100, 20, false);
        QTRY_COMPARE(volume.size(), 1);
        QCOMPARE(phone.volume(), 20);
        tv.volume(2, 100, 20, true);
        QTRY_VERIFY(phone.muted());
        tv.volume(1, 0, 0, false);
        QTRY_COMPARE(phone.volume(), -1);
        QVERIFY(phone.on());
        tv.power(false);
        QTRY_COMPARE(power.size(), 1);
        QVERIFY(!phone.on());
        phone.open(QStringLiteral("scancore://friends"));
        QTRY_COMPARE(tv.links, QStringList{QStringLiteral("scancore://friends|")});
        phone.stop();
        QCOMPARE(phone.state(), Remote::Off);
        phone.key(20);
        QTest::qWait(50);
        QCOMPARE(tv.keys, all);
    }

    void keysWaitUntilItHasSettled() {
        FakeTv tv(false);
        Phone phone;
        phone.waits.settle = 300;
        QElapsedTimer since;
        connect(&phone, &Remote::stateChanged, this, [&] { phone.state() == Remote::Ready ? void() : since.start(); });
        phone.start(kHere, tv.port());
        phone.key(20);
        QTRY_VERIFY(tv.agreed >= 0);
        QTest::qWait(150);
        QVERIFY(tv.keys.isEmpty());
        QTRY_COMPARE(tv.keys.size(), 1);
        QVERIFY(since.elapsed() >= 280);
    }

    void typing() {
        FakeTv tv(false);
        Phone phone;
        QSignalSpy field(&phone, &Remote::fieldChanged);
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Ready);
        QVERIFY(phone.canType());
        tv.focus(5, QStringLiteral("old"));
        QTRY_COMPARE(field.size(), 1);
        QCOMPARE(phone.field().text, QStringLiteral("old"));
        QVERIFY(!phone.field().secret());
        // The whole text in place of the old one. While one is on its way,
        // only the last of the next ones counts.
        phone.type(QStringLiteral("a"));
        phone.type(QStringLiteral("ab"));
        phone.type(QStringLiteral("ab\U0001F600"));
        QTRY_COMPARE(tv.edits.size(), 2);
        QCOMPARE(tv.edits, (QStringList{QStringLiteral("0-3:a"), QStringLiteral("0-1:ab\U0001F600")}));
        // An emoji counts as two.
        QTest::qWait(50);
        phone.type(QStringLiteral("x"));
        QTRY_COMPARE(tv.edits.size(), 3);
        QCOMPARE(tv.edits.last(), QStringLiteral("0-4:x"));
        QTest::qWait(50);
        phone.type(QString());
        QTRY_COMPARE(tv.edits.size(), 4);
        QCOMPARE(tv.edits.last(), QStringLiteral("0-1:"));
        QCOMPARE(tv.text, QString());
        // Our own words coming back are no news; a change on the TV is.
        QCOMPARE(field.size(), 1);
        QTest::qWait(50);
        tv.text = QStringLiteral("there");
        tv.tellText(false);
        QTRY_COMPARE(field.size(), 2);
        QCOMPARE(phone.field().text, QStringLiteral("there"));
        // Its own enter: search.
        phone.enter();
        QTRY_COMPARE(tv.edits.last(), QStringLiteral("enter:3"));
        // Another field, a password; then none.
        tv.type = 0x81;
        tv.focus(6, QString());
        QTRY_VERIFY(phone.field().secret());
        phone.type(QStringLiteral("pass"));
        QTRY_COMPARE(tv.text, QStringLiteral("pass"));
        tv.focus(0, QString());
        QTRY_VERIFY(!phone.field().open());
        phone.enter();
        QTRY_COMPARE(tv.keys.size(), 1);
        QCOMPARE(tv.keys.last(), (FakeTv::Key{66, 3}));
    }

    // Some TVs do not say that a change is our own; some say nothing.
    void typingWithoutAnswers_data() {
        QTest::addColumn<bool>("echoes");
        QTest::newRow("unmarked") << true;
        QTest::newRow("none") << false;
    }
    void typingWithoutAnswers() {
        QFETCH(bool, echoes);
        FakeTv tv(false);
        tv.echoes = echoes;
        tv.marksEchoes = false;
        Phone phone;
        QSignalSpy field(&phone, &Remote::fieldChanged);
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Ready);
        tv.focus(5, QString());
        QTRY_COMPARE(field.size(), 1);
        phone.type(QStringLiteral("str"));
        phone.type(QStringLiteral("stranger"));
        QTRY_COMPARE(tv.text, QStringLiteral("stranger"));
        QCOMPARE(tv.edits, (QStringList{QStringLiteral("0-0:str"), QStringLiteral("0-3:stranger")}));
        QTest::qWait(200);
        QCOMPARE(field.size(), 1);
    }

    // No field the TV told of: only what changed, as keys.
    void typingBlind() {
        FakeTv tv(false);
        Phone phone;
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Ready);
        phone.type(QStringLiteral("ab"));
        phone.type(QStringLiteral("abc"));
        phone.type(QStringLiteral("ax"));
        QTRY_COMPARE(tv.edits.size(), 3);
        QCOMPARE(tv.edits, (QStringList{QStringLiteral("0-0:ab"), QStringLiteral("0-0:c"), QStringLiteral("0-0:x")}));
        QCOMPARE(tv.typedKeys, (QList<int>{67, 67}));
    }

    void answersPings() {
        FakeTv tv(false);
        Phone phone;
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Ready);
        QSignalSpy state(&phone, &Remote::stateChanged);
        // Asked again and again, it stays.
        for (int i = 1; i <= 8; ++i) {
            tv.ping(i);
            QTest::qWait(100);
        }
        QCOMPARE(tv.pings, (QList<int>{1, 2, 3, 4, 5, 6, 7, 8}));
        QCOMPARE(state.size(), 0);
    }

    void silent() {
        FakeTv tv(false);
        Phone phone;
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Ready);
        // It does not ask while keys come, so its silence means nothing.
        QSignalSpy state(&phone, &Remote::stateChanged);
        qint64 longest = 0;
        for (int i = 0; i < 6; ++i) {
            QElapsedTimer apart;
            apart.start();
            phone.key(19);
            QTest::qWait(100);
            longest = std::max(longest, apart.elapsed());
        }
        // (A computer too busy to press them makes a silence of its own.)
        if (longest > 250)
            QSKIP("This computer is too busy for it");
        QCOMPARE(state.size(), 0);
        // Nothing either way: gone, and found again.
        QTRY_COMPARE(phone.state(), Remote::Lost);
        QTRY_COMPARE(phone.state(), Remote::Ready);
        QCOMPARE(tv.met, 2);
    }

    void reconnects() {
        FakeTv tv(false);
        Phone phone;
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Ready);
        tv.hangUp();
        QTRY_COMPARE(phone.state(), Remote::Lost);
        phone.key(21); // pressed meanwhile
        QTRY_COMPARE(phone.state(), Remote::Ready);
        QTRY_COMPARE(tv.keys.size(), 1);
        QCOMPARE(tv.met, 2);
        // Away for longer: it keeps trying, and is there when the TV is.
        tv.leave();
        QTRY_VERIFY_WITH_TIMEOUT(phone.tries() >= 2, 10000);
        QCOMPARE(phone.state(), Remote::Lost);
        tv.listen();
        phone.wake();
        QTRY_COMPARE_WITH_TIMEOUT(phone.state(), Remote::Ready, 10000);
    }

    // It takes the connection but never says it is ready.
    void neverStarts() {
        FakeTv tv(false);
        tv.starts = false;
        Phone phone;
        phone.waits.connect = 400;
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Lost);
        QCOMPARE(phone.state() == Remote::Refused, false);
    }

    void anotherTv() {
        FakeTv tv(false);
        Phone phone;
        phone.known = [](const QByteArray &) { return false; };
        phone.start(kHere, tv.port());
        QTRY_COMPARE(phone.state(), Remote::Refused);
        QTest::qWait(150);
        QCOMPARE(phone.state(), Remote::Refused);
        QCOMPARE(tv.met, 1);
        QCOMPARE(tv.agreed, -1);
    }

    // An alert before it has started means "not paired"; a connection that
    // just ends does not.
    void refuses_data() {
        QTest::addColumn<QByteArray>("says");
        QTest::addColumn<int>("state");
        QTest::newRow("certificate unknown") << QByteArray::fromHex("1503030002022e") << int(Remote::Refused);
        QTest::newRow("hangs up") << QByteArray() << int(Remote::Lost);
    }
    void refuses() {
        QFETCH(QByteArray, says);
        QFETCH(int, state);
        QTcpServer tv;
        QVERIFY(tv.listen(QHostAddress::LocalHost));
        connect(&tv, &QTcpServer::newConnection, this, [&] {
            auto *line = tv.nextPendingConnection();
            connect(line, &QTcpSocket::readyRead, line, [=] {
                line->readAll();
                line->write(says);
                line->disconnectFromHost();
            });
        });
        Phone phone;
        phone.start(kHere, tv.serverPort());
        QTRY_COMPARE(int(phone.state()), state);
        QTest::qWait(100);
        QCOMPARE(int(phone.state()) == int(Remote::Refused), state == int(Remote::Refused));
    }

    // Goodbye while a message is still on its way.
    void stopsInTheMiddle() {
        FakeTv tv(false);
        auto phone = std::make_unique<Phone>();
        phone->start(kHere, tv.port());
        connect(phone.get(), &Remote::stateChanged, phone.get(), [&] {
            if (phone->state() == Remote::Ready)
                phone->stop();
        });
        QTRY_VERIFY(tv.agreed >= 0);
        QTRY_COMPARE(phone->state(), Remote::Off);
        phone->start(kHere, tv.port());
        phone.reset();
        QTest::qWait(50);
    }
};

QTEST_GUILESS_MAIN(TvRemoteTests)
#include "tst_tvremote.moc"
