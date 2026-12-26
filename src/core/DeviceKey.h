#pragma once

#include <QByteArray>
#include <QByteArrayView>
#include <QList>
#include <QString>

namespace sc {

// This device's own RSA key and the certificate it signed itself: what a TV
// remembers of the devices that may control it (AtvRemote). Qt loads such a
// pair but cannot make one. The bytes are written here; only the key and
// its signature come from the system.
struct DeviceKey {
    QByteArray key;         // PKCS#1, DER
    QByteArray certificate; // X.509, DER

    bool valid() const { return !key.isEmpty() && !certificate.isEmpty(); }

    // Not on a Linux without OpenSSL.
    static bool possible();
    // 2048 bits: up to a second or two on a phone, so never on the interface
    // thread. Not valid() when the system cannot.
    static DeviceKey make(const QString &name);
    // Another one on every device: a TV keeps one paired device for each name.
    static QString randomName();
};

// The two numbers of a certificate's RSA key, without leading zeros.
struct RsaNumbers {
    QByteArray modulus, exponent;
    bool valid() const { return !modulus.isEmpty() && !exponent.isEmpty(); }
    static RsaNumbers of(const QByteArray &certificate);
};

// Just enough DER for the above.
namespace der {
QByteArray element(char tag, const QByteArray &content);
QByteArray sequence(const QList<QByteArray> &parts);
QByteArray number(QByteArray value);
// The next element's content, moving `rest` past it; nothing when it is cut
// off or of another kind.
QByteArrayView take(QByteArrayView &rest, char tag);
} // namespace der

// A new key, and RSA-SHA256 of `message` with it, by the system.
namespace rsa {
QByteArray newKey();
QByteArray sign(const QByteArray &key, const QByteArray &message);
} // namespace rsa

} // namespace sc
