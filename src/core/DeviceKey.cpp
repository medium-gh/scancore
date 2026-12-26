#include "DeviceKey.h"

#include <QCryptographicHash>
#include <QRandomGenerator>

#include <algorithm>
#include <cstring>
#include <initializer_list>
#include <utility>
#include <vector>

#if defined(Q_OS_WIN) && !defined(SCANCORE_KEY_OPENSSL)
#include <qt_windows.h>
#include <bcrypt.h>
#elif defined(Q_OS_DARWIN)
#include <CoreFoundation/CoreFoundation.h>
#include <Security/Security.h>
#else
#include <QLibrary>
#endif

namespace sc {

namespace der {

QByteArray element(char tag, const QByteArray &content) {
    QByteArray out(1, tag);
    const auto size = content.size();
    if (size < 0x80) {
        out.append(char(size));
    } else {
        QByteArray length;
        for (auto left = size; left > 0; left >>= 8)
            length.prepend(char(left & 0xff));
        out.append(char(0x80 | length.size()));
        out.append(length);
    }
    return out + content;
}

QByteArray sequence(const QList<QByteArray> &parts) { return element(0x30, parts.join()); }

// Never negative: a first byte with its top bit set gets a zero in front.
QByteArray number(QByteArray value) {
    while (value.size() > 1 && value.at(0) == 0)
        value.remove(0, 1);
    if (value.isEmpty() || uchar(value.at(0)) & 0x80)
        value.prepend('\0');
    return element(0x02, value);
}

QByteArrayView take(QByteArrayView &rest, char tag) {
    const auto none = [&] {
        rest = {};
        return QByteArrayView();
    };
    if (rest.size() < 2 || rest[0] != tag)
        return none();
    qsizetype at = 2, size = uchar(rest[1]);
    if (size & 0x80) {
        const int bytes = int(size & 0x7f);
        if (bytes < 1 || bytes > 3 || rest.size() < 2 + bytes)
            return none();
        size = 0;
        for (int i = 0; i < bytes; ++i)
            size = size << 8 | uchar(rest[at++]);
    }
    if (size > rest.size() - at)
        return none();
    const auto content = rest.sliced(at, size);
    rest = rest.sliced(at + size);
    return content;
}

} // namespace der

namespace {

QByteArray plain(QByteArrayView number) {
    while (number.size() > 1 && number[0] == 0)
        number = number.sliced(1);
    return number.toByteArray();
}

// n, e, d, p, q, d mod p-1, d mod q-1, 1/q mod p (PKCS#1).
std::vector<QByteArray> numbersOf(const QByteArray &key) {
    QByteArrayView rest(key);
    auto inside = der::take(rest, 0x30);
    der::take(inside, 0x02); // its version
    std::vector<QByteArray> out;
    while (!inside.isEmpty() && out.size() < 8)
        out.push_back(plain(der::take(inside, 0x02)));
    if (out.size() < 8 || std::any_of(out.begin(), out.end(), [](const QByteArray &n) { return n.isEmpty(); }))
        return {};
    return out;
}

} // namespace

RsaNumbers RsaNumbers::of(const QByteArray &certificate) {
    QByteArrayView rest(certificate);
    auto whole = der::take(rest, 0x30);
    auto body = der::take(whole, 0x30);
    if (!body.isEmpty() && uchar(body[0]) == 0xa0)
        der::take(body, char(0xa0)); // the version
    der::take(body, 0x02);           // its number
    for (int i = 0; i < 4; ++i)      // signature, issuer, dates, subject
        der::take(body, 0x30);
    auto key = der::take(body, 0x30);
    der::take(key, 0x30); // the kind of key
    auto bits = der::take(key, 0x03);
    if (bits.size() < 2 || bits[0] != 0)
        return {};
    bits = bits.sliced(1);
    auto numbers = der::take(bits, 0x30);
    RsaNumbers out;
    out.modulus = plain(der::take(numbers, 0x02));
    out.exponent = plain(der::take(numbers, 0x02));
    return out.valid() ? out : RsaNumbers();
}

QString DeviceKey::randomName() {
    static const char letters[] = "abcdefghijkmnpqrstuvwxyz23456789";
    auto name = QStringLiteral("scancore-");
    for (int i = 0; i < 8; ++i)
        name += QLatin1Char(letters[QRandomGenerator::system()->bounded(int(sizeof letters) - 1)]);
    return name;
}

DeviceKey DeviceKey::make(const QString &name) {
    const auto key = rsa::newKey();
    const auto numbers = numbersOf(key);
    if (numbers.empty())
        return {};
    const auto oid = [](const char *bytes, int size) { return der::element(0x06, QByteArray(bytes, size)); };
    const QByteArray null("\x05\x00", 2), yes("\x01\x01\xff", 3);
    const auto text = name.toUtf8();
    const auto kind = der::sequence({oid("\x2a\x86\x48\x86\xf7\x0d\x01\x01\x0b", 9), null}); // sha256WithRSAEncryption
    const auto who = der::sequence({der::element(0x31, der::sequence({oid("\x55\x04\x03", 3), der::element(0x0c, text)}))}); // CN
    const auto bits = [](const QByteArray &bytes) { return der::element(0x03, QByteArray(1, '\0') + bytes); };
    const auto publicKey = der::sequence({der::sequence({oid("\x2a\x86\x48\x86\xf7\x0d\x01\x01\x01", 9), null}),
                                          bits(der::sequence({der::number(numbers[0]), der::number(numbers[1])}))});
    // Its own authority, and its name a second time, as some TVs expect.
    const auto extra = der::sequence({der::sequence({oid("\x55\x1d\x13", 3), yes, der::element(0x04, der::sequence({yes}))}),
                                      der::sequence({oid("\x55\x1d\x11", 3), der::element(0x04, der::sequence({der::element(char(0x82), text)}))})});
    QByteArray serial(8, '\0');
    for (auto &byte : serial)
        byte = char(QRandomGenerator::system()->bounded(1, 128));
    const auto body = der::sequence({
        der::element(char(0xa0), der::number(QByteArray(1, '\x02'))),
        der::number(serial),
        kind,
        who,
        // (Clocks are often wrong; it ends with the short form of dates.)
        der::sequence({der::element(0x17, "200101000000Z"), der::element(0x17, "491231235959Z")}),
        who,
        publicKey,
        der::element(char(0xa3), extra),
    });
    const auto signature = rsa::sign(key, body);
    if (signature.isEmpty())
        return {};
    return {key, der::sequence({body, kind, bits(signature)})};
}

namespace rsa {

constexpr int kBits = 2048;

#if defined(Q_OS_WIN) && !defined(SCANCORE_KEY_OPENSSL)

struct Provider {
    BCRYPT_ALG_HANDLE rsa = nullptr;
    BCRYPT_KEY_HANDLE key = nullptr;
    Provider() { BCryptOpenAlgorithmProvider(&rsa, BCRYPT_RSA_ALGORITHM, nullptr, 0); }
    ~Provider() {
        if (key)
            BCryptDestroyKey(key);
        if (rsa)
            BCryptCloseAlgorithmProvider(rsa, 0);
    }
    Q_DISABLE_COPY_MOVE(Provider)
};

QByteArray newKey() {
    Provider with;
    if (!with.rsa || BCryptGenerateKeyPair(with.rsa, &with.key, kBits, 0) < 0 || BCryptFinalizeKeyPair(with.key, 0) < 0)
        return {};
    ULONG size = 0;
    if (BCryptExportKey(with.key, nullptr, BCRYPT_RSAFULLPRIVATE_BLOB, nullptr, 0, &size, 0) < 0)
        return {};
    QByteArray blob(qsizetype(size), '\0');
    if (BCryptExportKey(with.key, nullptr, BCRYPT_RSAFULLPRIVATE_BLOB, PUCHAR(blob.data()), size, &size, 0) < 0)
        return {};
    BCRYPT_RSAKEY_BLOB head;
    memcpy(&head, blob.constData(), sizeof head);
    qsizetype at = sizeof head;
    const auto next = [&](ULONG length) {
        at += length;
        return blob.mid(at - length, length);
    };
    const auto e = next(head.cbPublicExp), n = next(head.cbModulus), p = next(head.cbPrime1), q = next(head.cbPrime2);
    const auto dp = next(head.cbPrime1), dq = next(head.cbPrime2), qi = next(head.cbPrime1), d = next(head.cbModulus);
    QList<QByteArray> parts{der::number(QByteArray(1, '\0'))};
    for (const auto &number : {n, e, d, p, q, dp, dq, qi})
        parts.append(der::number(number));
    return der::sequence(parts);
}

QByteArray sign(const QByteArray &key, const QByteArray &message) {
    const auto numbers = numbersOf(key);
    if (numbers.empty())
        return {};
    const auto &n = numbers[0], &e = numbers[1], &p = numbers[3], &q = numbers[4];
    BCRYPT_RSAKEY_BLOB head{BCRYPT_RSAPRIVATE_MAGIC, ULONG(n.size() * 8), ULONG(e.size()), ULONG(n.size()), ULONG(p.size()), ULONG(q.size())};
    auto blob = QByteArray(reinterpret_cast<const char *>(&head), sizeof head) + e + n + p + q;
    Provider with;
    if (!with.rsa || BCryptImportKeyPair(with.rsa, nullptr, BCRYPT_RSAPRIVATE_BLOB, &with.key, PUCHAR(blob.data()), ULONG(blob.size()), 0) < 0)
        return {};
    auto hash = QCryptographicHash::hash(message, QCryptographicHash::Sha256);
    BCRYPT_PKCS1_PADDING_INFO padding{BCRYPT_SHA256_ALGORITHM};
    QByteArray out(n.size(), '\0');
    ULONG size = 0;
    if (BCryptSignHash(with.key, &padding, PUCHAR(hash.data()), ULONG(hash.size()), PUCHAR(out.data()), ULONG(out.size()), &size, BCRYPT_PAD_PKCS1) < 0)
        return {};
    return out.left(size);
}

bool available() { return true; }

#elif defined(Q_OS_DARWIN)

template <typename T>
struct Kept {
    T ref;
    ~Kept() {
        if (ref)
            CFRelease(ref);
    }
};

CFDictionaryRef describe(CFStringRef kind) {
    const int bits = kBits;
    const Kept<CFNumberRef> size{CFNumberCreate(nullptr, kCFNumberIntType, &bits)};
    const void *names[] = {kSecAttrKeyType, kSecAttrKeySizeInBits, kSecAttrKeyClass};
    const void *values[] = {kSecAttrKeyTypeRSA, size.ref, kind};
    return CFDictionaryCreate(nullptr, names, values, kind ? 3 : 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
}

QByteArray newKey() {
    const Kept<CFDictionaryRef> wanted{describe(nullptr)};
    const Kept<SecKeyRef> key{SecKeyCreateRandomKey(wanted.ref, nullptr)};
    if (!key.ref)
        return {};
    // (PKCS#1, for an RSA key.)
    const Kept<CFDataRef> bytes{SecKeyCopyExternalRepresentation(key.ref, nullptr)};
    return bytes.ref ? QByteArray::fromCFData(bytes.ref) : QByteArray();
}

QByteArray sign(const QByteArray &key, const QByteArray &message) {
    const Kept<CFDictionaryRef> kind{describe(kSecAttrKeyClassPrivate)};
    const Kept<CFDataRef> bytes{key.toCFData()}, text{message.toCFData()};
    const Kept<SecKeyRef> with{SecKeyCreateWithData(bytes.ref, kind.ref, nullptr)};
    if (!with.ref)
        return {};
    const Kept<CFDataRef> out{SecKeyCreateSignature(with.ref, kSecKeyAlgorithmRSASignatureMessagePKCS1v15SHA256, text.ref, nullptr)};
    return out.ref ? QByteArray::fromCFData(out.ref) : QByteArray();
}

bool available() { return true; }

#else

// OpenSSL: Android's app brings one (Qt needs it), Linux has it nearly
// always. The same calls in 1.1 and 3.
struct OpenSsl {
    struct Rsa;
    struct Big;
    Big *(*bigNew)() = nullptr;
    int (*bigSet)(Big *, unsigned long) = nullptr;
    void (*bigFree)(Big *) = nullptr;
    Rsa *(*rsaNew)() = nullptr;
    void (*rsaFree)(Rsa *) = nullptr;
    int (*rsaMake)(Rsa *, int, Big *, void *) = nullptr;
    int (*rsaWrite)(const Rsa *, unsigned char **) = nullptr;
    Rsa *(*rsaRead)(Rsa **, const unsigned char **, long) = nullptr;
    int (*rsaSize)(const Rsa *) = nullptr;
    int (*rsaSign)(int, const unsigned char *, unsigned int, unsigned char *, unsigned int *, Rsa *) = nullptr;
    bool ready = false;

    OpenSsl() {
        QLibrary library;
        for (const auto &[name, version] : std::initializer_list<std::pair<const char *, const char *>>{
#ifdef Q_OS_ANDROID
                 {"crypto_3", ""}, {"crypto_1_1", ""}
#else
                 {"crypto", "3"}, {"crypto", "1.1"}, {"crypto_3", ""}
#endif
             }) {
            if (*version)
                library.setFileNameAndVersion(QLatin1String(name), QLatin1String(version));
            else
                library.setFileName(QLatin1String(name));
            if (library.load())
                break;
        }
        if (!library.isLoaded())
            return;
        ready = find(library, bigNew, "BN_new") && find(library, bigSet, "BN_set_word") && find(library, bigFree, "BN_free") &&
                find(library, rsaNew, "RSA_new") && find(library, rsaFree, "RSA_free") && find(library, rsaMake, "RSA_generate_key_ex") &&
                find(library, rsaWrite, "i2d_RSAPrivateKey") && find(library, rsaRead, "d2i_RSAPrivateKey") &&
                find(library, rsaSize, "RSA_size") && find(library, rsaSign, "RSA_sign");
    }
    template <typename F>
    static bool find(QLibrary &library, F &function, const char *name) {
        function = reinterpret_cast<F>(library.resolve(name));
        return function != nullptr;
    }
    static const OpenSsl &get() {
        static const OpenSsl one;
        return one;
    }
};

QByteArray newKey() {
    const auto &ssl = OpenSsl::get();
    if (!ssl.ready)
        return {};
    auto *key = ssl.rsaNew();
    auto *exponent = ssl.bigNew();
    QByteArray out;
    if (key && exponent && ssl.bigSet(exponent, 65537) == 1 && ssl.rsaMake(key, kBits, exponent, nullptr) == 1) {
        out.resize(std::max(0, ssl.rsaWrite(key, nullptr)));
        auto *at = reinterpret_cast<unsigned char *>(out.data());
        if (!out.isEmpty())
            ssl.rsaWrite(key, &at);
    }
    ssl.bigFree(exponent);
    ssl.rsaFree(key);
    return out;
}

QByteArray sign(const QByteArray &key, const QByteArray &message) {
    const auto &ssl = OpenSsl::get();
    if (!ssl.ready)
        return {};
    const auto *at = reinterpret_cast<const unsigned char *>(key.constData());
    auto *with = ssl.rsaRead(nullptr, &at, long(key.size()));
    if (!with)
        return {};
    const auto hash = QCryptographicHash::hash(message, QCryptographicHash::Sha256);
    QByteArray out(ssl.rsaSize(with), '\0');
    unsigned int size = 0;
    constexpr int kSha256 = 672; // NID_sha256
    if (ssl.rsaSign(kSha256, reinterpret_cast<const unsigned char *>(hash.constData()), unsigned(hash.size()),
                    reinterpret_cast<unsigned char *>(out.data()), &size, with) != 1)
        size = 0;
    ssl.rsaFree(with);
    return out.left(size);
}

bool available() { return OpenSsl::get().ready; }

#endif

} // namespace rsa

bool DeviceKey::possible() { return rsa::available(); }

} // namespace sc
