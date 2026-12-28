#include "Cipher.h"

#include "core/Http.h"

#include <QCryptographicHash>
#include <QMessageAuthenticationCode>
#include <QtEndian>

#include <algorithm>
#include <array>
#include <cstdint>

namespace sc::mana {

namespace {

// AES with a key of 16, 24 or 32 bytes, by tables: whole pages of a chapter
// go through it.
struct Tables {
    uint8_t sbox[256], inverse[256];
    uint32_t encrypt[4][256], decrypt[4][256];
    Tables() {
        uint8_t p = 1, q = 1;
        const auto turned = [](uint8_t x, int by) { return uint8_t((x << by) | (x >> (8 - by))); };
        do {
            p = uint8_t(p ^ (p << 1) ^ ((p & 0x80) ? 0x1b : 0));
            q = uint8_t(q ^ (q << 1));
            q = uint8_t(q ^ (q << 2));
            q = uint8_t(q ^ (q << 4));
            if (q & 0x80)
                q ^= 0x09;
            sbox[p] = uint8_t(q ^ turned(q, 1) ^ turned(q, 2) ^ turned(q, 3) ^ turned(q, 4) ^ 0x63);
        } while (p != 1);
        sbox[0] = 0x63;
        for (int i = 0; i < 256; ++i)
            inverse[sbox[i]] = uint8_t(i);
        for (int i = 0; i < 256; ++i) {
            const uint8_t s = sbox[i], v = inverse[i];
            const uint32_t e = uint32_t(times(s, 2)) << 24 | uint32_t(s) << 16 | uint32_t(s) << 8 | times(s, 3);
            const uint32_t d = uint32_t(times(v, 14)) << 24 | uint32_t(times(v, 9)) << 16 | uint32_t(times(v, 13)) << 8 | times(v, 11);
            for (int t = 0; t < 4; ++t) {
                encrypt[t][i] = t ? (e >> (8 * t) | e << (32 - 8 * t)) : e;
                decrypt[t][i] = t ? (d >> (8 * t) | d << (32 - 8 * t)) : d;
            }
        }
    }
    static uint8_t times(uint8_t x, int by) {
        uint8_t out = 0;
        for (; by; by >>= 1, x = uint8_t((x << 1) ^ ((x & 0x80) ? 0x1b : 0)))
            if (by & 1)
                out ^= x;
        return out;
    }
};

const Tables &tables() {
    static const Tables t;
    return t;
}

using Block = std::array<uint8_t, 16>;

class Aes {
public:
    explicit Aes(const QByteArray &key, bool backwards = false) : m_t(tables()) {
        const int words = int(key.size() / 4);
        m_rounds = words + 6;
        const int total = 4 * (m_rounds + 1);
        for (int i = 0; i < words; ++i)
            m_keys[i] = qFromBigEndian<quint32>(key.constData() + i * 4);
        uint32_t rcon = 1;
        for (int i = words; i < total; ++i) {
            uint32_t t = m_keys[i - 1];
            if (i % words == 0) {
                t = substituted(t << 8 | t >> 24) ^ (rcon << 24);
                rcon = Tables::times(uint8_t(rcon), 2);
            } else if (words > 6 && i % words == 4) {
                t = substituted(t);
            }
            m_keys[i] = m_keys[i - words] ^ t;
        }
        if (!backwards)
            return;
        // The same rounds the other way round, for decryption.
        for (int a = 0, b = m_rounds; a < b; ++a, --b)
            for (int i = 0; i < 4; ++i)
                std::swap(m_keys[a * 4 + i], m_keys[b * 4 + i]);
        for (int i = 4; i < m_rounds * 4; ++i) {
            const uint32_t w = m_keys[i];
            m_keys[i] = m_t.decrypt[0][m_t.sbox[w >> 24]] ^ m_t.decrypt[1][m_t.sbox[(w >> 16) & 255]] ^ m_t.decrypt[2][m_t.sbox[(w >> 8) & 255]] ^
                        m_t.decrypt[3][m_t.sbox[w & 255]];
        }
    }

    void encrypt(const uint8_t *in, uint8_t *out) const { run(in, out, m_t.encrypt, m_t.sbox, 1); }
    void decrypt(const uint8_t *in, uint8_t *out) const { run(in, out, m_t.decrypt, m_t.inverse, 3); }

private:
    uint32_t substituted(uint32_t w) const {
        return uint32_t(m_t.sbox[w >> 24]) << 24 | uint32_t(m_t.sbox[(w >> 16) & 255]) << 16 | uint32_t(m_t.sbox[(w >> 8) & 255]) << 8 | m_t.sbox[w & 255];
    }
    // `step`: which way the rows shift.
    void run(const uint8_t *in, uint8_t *out, const uint32_t (&t)[4][256], const uint8_t (&last)[256], int step) const {
        uint32_t s[4], n[4];
        for (int i = 0; i < 4; ++i)
            s[i] = qFromBigEndian<quint32>(in + i * 4) ^ m_keys[i];
        for (int round = 1; round < m_rounds; ++round) {
            for (int i = 0; i < 4; ++i)
                n[i] = t[0][s[i] >> 24] ^ t[1][(s[(i + step) & 3] >> 16) & 255] ^ t[2][(s[(i + 2) & 3] >> 8) & 255] ^ t[3][s[(i + 4 - step) & 3] & 255] ^
                       m_keys[round * 4 + i];
            std::copy(n, n + 4, s);
        }
        for (int i = 0; i < 4; ++i) {
            const uint32_t w = uint32_t(last[s[i] >> 24]) << 24 | uint32_t(last[(s[(i + step) & 3] >> 16) & 255]) << 16 |
                               uint32_t(last[(s[(i + 2) & 3] >> 8) & 255]) << 8 | last[s[(i + 4 - step) & 3] & 255];
            qToBigEndian<quint32>(w ^ m_keys[m_rounds * 4 + i], out + i * 4);
        }
    }

    const Tables &m_t;
    int m_rounds = 0;
    uint32_t m_keys[60] = {};
};

[[noreturn]] void refuse() { throw Error(QStringLiteral("The source's data could not be decrypted.")); }

QByteArray bytes(const QJsonObject &spec, const char *name) { return QByteArray::fromBase64(spec.value(QLatin1String(name)).toString().toLatin1()); }

QByteArray keyOf(const QJsonObject &spec) {
    const auto key = bytes(spec, "key");
    if (key.size() != 16 && key.size() != 24 && key.size() != 32)
        refuse();
    return key;
}

// The low `bits` of the counter count blocks, and wrap within themselves.
void raise(Block &counter, int bits) {
    for (int at = 15; at >= 0 && bits > 0; --at, bits -= 8) {
        const uint8_t mask = bits >= 8 ? 0xff : uint8_t((1 << bits) - 1);
        const auto next = uint8_t(counter[at] + 1);
        counter[at] = uint8_t((counter[at] & ~mask) | (next & mask));
        if (counter[at] & mask)
            return;
    }
}

void ctr(QByteArray &data, const Aes &aes, Block counter, int bits) {
    auto *p = reinterpret_cast<uint8_t *>(data.data());
    Block pad;
    for (qsizetype at = 0; at < data.size(); at += 16) {
        aes.encrypt(counter.data(), pad.data());
        const auto n = std::min<qsizetype>(16, data.size() - at);
        for (qsizetype i = 0; i < n; ++i)
            p[at + i] ^= pad[i];
        raise(counter, bits);
    }
}

QByteArray cbc(const QByteArray &data, const Aes &aes, const QByteArray &iv, int padding) {
    if (iv.size() != 16 || data.isEmpty() || data.size() % 16)
        refuse();
    QByteArray out(data.size(), Qt::Uninitialized);
    const auto *in = reinterpret_cast<const uint8_t *>(data.constData());
    const auto *before = reinterpret_cast<const uint8_t *>(iv.constData());
    auto *to = reinterpret_cast<uint8_t *>(out.data());
    for (qsizetype at = 0; at < data.size(); at += 16) {
        aes.decrypt(in + at, to + at);
        for (int i = 0; i < 16; ++i)
            to[at + i] ^= before[i];
        before = in + at;
    }
    if (padding == 1) {
        while (out.endsWith('\0'))
            out.chop(1);
    } else if (padding == 0) {
        const int n = uint8_t(out.back());
        if (n < 1 || n > 16 || !std::all_of(out.end() - n, out.end(), [n](char c) { return uint8_t(c) == n; }))
            refuse();
        out.chop(n);
    }
    return out;
}

// GHASH, four bits at a time.
class Ghash {
public:
    explicit Ghash(const Block &h) {
        quint64 hi = qFromBigEndian<quint64>(h.data()), lo = qFromBigEndian<quint64>(h.data() + 8);
        m_hi[8] = hi;
        m_lo[8] = lo;
        for (int i = 4; i > 0; i >>= 1) {
            const bool odd = lo & 1;
            lo = lo >> 1 | hi << 63;
            hi = hi >> 1 ^ (odd ? 0xe100000000000000ULL : 0);
            m_hi[i] = hi;
            m_lo[i] = lo;
        }
        for (int i = 2; i < 16; i <<= 1)
            for (int j = 1; j < i; ++j) {
                m_hi[i + j] = m_hi[i] ^ m_hi[j];
                m_lo[i + j] = m_lo[i] ^ m_lo[j];
            }
    }
    void add(const QByteArray &data) {
        for (qsizetype at = 0; at < data.size(); at += 16) {
            Block b{};
            std::copy_n(data.constData() + at, std::min<qsizetype>(16, data.size() - at), b.begin());
            add(qFromBigEndian<quint64>(b.data()), qFromBigEndian<quint64>(b.data() + 8));
        }
    }
    void add(quint64 hi, quint64 lo) {
        m_yhi ^= hi;
        m_ylo ^= lo;
        quint64 zhi = 0, zlo = 0;
        for (int i = 0; i < 32; ++i) {
            const int nibble = int((i < 16 ? m_ylo >> (4 * i) : m_yhi >> (4 * (i - 16))) & 15);
            if (i) {
                const auto over = zlo & 15;
                zlo = zlo >> 4 | zhi << 60;
                zhi = zhi >> 4 ^ quint64(kReduce[over]) << 48;
            }
            zhi ^= m_hi[nibble];
            zlo ^= m_lo[nibble];
        }
        m_yhi = zhi;
        m_ylo = zlo;
    }
    Block value() const {
        Block out;
        qToBigEndian(m_yhi, out.data());
        qToBigEndian(m_ylo, out.data() + 8);
        return out;
    }

private:
    static constexpr quint16 kReduce[16] = {0x0000, 0x1c20, 0x3840, 0x2460, 0x7080, 0x6ca0, 0x48c0, 0x54e0,
                                            0xe100, 0xfd20, 0xd940, 0xc560, 0x9180, 0x8da0, 0xa9c0, 0xb5e0};
    quint64 m_hi[16] = {}, m_lo[16] = {}, m_yhi = 0, m_ylo = 0;
};

QByteArray gcm(QByteArray data, const Aes &aes, const QByteArray &iv, const QByteArray &extra) {
    if (data.size() < 16 || iv.isEmpty())
        refuse();
    const auto tag = data.right(16);
    data.chop(16);
    Block zero{}, h;
    aes.encrypt(zero.data(), h.data());
    Block counter{};
    if (iv.size() == 12) {
        std::copy(iv.begin(), iv.end(), counter.begin());
        counter[15] = 1;
    } else {
        Ghash hash(h);
        hash.add(iv);
        hash.add(0, quint64(iv.size()) * 8);
        counter = hash.value();
    }
    Ghash hash(h);
    hash.add(extra);
    hash.add(data);
    hash.add(quint64(extra.size()) * 8, quint64(data.size()) * 8);
    auto check = hash.value();
    Block first;
    aes.encrypt(counter.data(), first.data());
    uint8_t wrong = 0;
    for (int i = 0; i < 16; ++i)
        wrong |= uint8_t(check[i] ^ first[i] ^ uint8_t(tag[i]));
    if (wrong)
        refuse();
    raise(counter, 32);
    ctr(data, aes, counter, 32);
    return data;
}

} // namespace

QByteArray decrypt(const QJsonObject &spec, QByteArray data) {
    switch (spec.value("algorithm").toInt(-1)) {
    case 0: {
        const auto start = bytes(spec, "counter");
        if (start.size() != 16)
            refuse();
        Block counter;
        std::copy(start.begin(), start.end(), counter.begin());
        ctr(data, Aes(keyOf(spec)), counter, std::clamp(spec.value("length").toInt(64), 1, 128));
        return data;
    }
    case 1: return cbc(data, Aes(keyOf(spec), true), bytes(spec, "iv"), spec.value("padding").toInt());
    case 2: return gcm(data, Aes(keyOf(spec)), bytes(spec, "iv"), bytes(spec, "additionalData"));
    case 3: {
        const auto key = bytes(spec, "key");
        if (key.isEmpty())
            refuse();
        const auto from = std::min<qint64>(data.size(), qint64(spec.value("offset").toDouble()));
        const auto end = spec.contains("limit") ? std::min<qint64>(data.size(), from + qint64(spec.value("limit").toDouble())) : data.size();
        auto *p = data.data();
        for (auto i = from; i < end; ++i)
            p[i] ^= key[(i - from) % key.size()];
        return data;
    }
    }
    throw Error(QStringLiteral("The source uses a cipher SCANCORE does not know."));
}

QByteArray deriveKey(const QJsonObject &spec) {
    const auto password = bytes(spec, "password"), salt = bytes(spec, "salt");
    if (spec.value("algorithm").toInt() == 4) {
        const int size = spec.value("keySize").toInt(32) + spec.value("ivSize").toInt(16);
        QByteArray out, last;
        while (out.size() < size) {
            last = QCryptographicHash::hash(last + password + salt, QCryptographicHash::Md5);
            out += last;
        }
        return out.left(size);
    }
    const auto hash = std::array{QCryptographicHash::Sha1, QCryptographicHash::Sha256, QCryptographicHash::Sha512}[std::clamp(spec.value("hash").toInt(), 0, 2)];
    const int size = spec.value("length").toInt(32), rounds = spec.value("iterations").toInt(1);
    QByteArray out;
    for (quint32 block = 1; out.size() < size; ++block) {
        QMessageAuthenticationCode mac(hash, password);
        mac.addData(salt);
        const quint32 number = qToBigEndian(block);
        mac.addData(QByteArrayView(reinterpret_cast<const char *>(&number), 4));
        auto u = mac.result();
        auto sum = u;
        for (int i = 1; i < rounds; ++i) {
            mac.reset();
            mac.addData(u);
            u = mac.result();
            for (qsizetype k = 0; k < sum.size(); ++k)
                sum[k] = char(sum[k] ^ u[k]);
        }
        out += sum;
    }
    return out.left(size);
}

} // namespace sc::mana
