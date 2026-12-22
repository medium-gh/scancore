#pragma once

#include <QBuffer>
#include <QByteArray>
#include <QImage>
#include <QList>
#include <QString>
#include <array>

namespace sc {

// A web address as a QR code (byte mode, level L, mask 0) for a phone to
// read off a TV: a data: URL, or nothing when there is no text or too much
// for a code that is still read from the sofa.
inline QString signInQr(const QString &url) {
    // Parity bytes in a block, and blocks, of versions 1 to 22.
    static constexpr std::array<int, 23> parityOf{0, 7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28};
    static constexpr std::array<int, 23> blocksOf{0, 1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9};
    // All the bytes a version holds, parity too.
    const auto room = [](int v) {
        int bits = (16 * v + 128) * v + 64;
        if (v >= 2) {
            const int marks = v / 7 + 2;
            bits -= (25 * marks - 10) * marks - 55;
            if (v >= 7) bits -= 36;
        }
        return bits / 8;
    };
    const auto bytes = url.toUtf8();
    if (bytes.isEmpty())
        return {};
    int version = 5;
    const auto fits = [&](int v) { return bytes.size() + (v < 10 ? 2 : 3) <= room(v) - parityOf[v] * blocksOf[v]; };
    while (version < 23 && !fits(version))
        ++version;
    if (version > 22)
        return {};

    // The mode, how many bytes, the bytes, then padding.
    QByteArray data;
    int held = 0, count = 0;
    const auto push = [&](int value, int bits) {
        for (int i = bits - 1; i >= 0; --i) {
            held = held << 1 | (value >> i & 1);
            if (++count == 8) { data.append(char(held)); held = count = 0; }
        }
    };
    push(4, 4);
    push(int(bytes.size()), version < 10 ? 8 : 16);
    for (uchar b : bytes)
        push(b, 8);
    push(0, 4);
    const int blocks = blocksOf[version], parityLength = parityOf[version], total = room(version);
    for (int pad = 0xec; data.size() < total - blocks * parityLength; pad ^= 0xec ^ 0x11)
        data.append(char(pad));

    // Reed-Solomon generator and remainders over GF(256).
    const auto multiply = [](int a, int b) {
        int product = 0;
        for (; b; b >>= 1) {
            if (b & 1) product ^= a;
            a = (a << 1) ^ (a & 128 ? 0x11d : 0);
        }
        return product;
    };
    QList<int> generator(parityLength, 0);
    generator.last() = 1;
    for (int i = 0, root = 1; i < parityLength; ++i) {
        for (int j = 0; j < parityLength; ++j)
            generator[j] = multiply(generator[j], root) ^ (j + 1 < parityLength ? generator[j + 1] : 0);
        root = multiply(root, 2);
    }
    // In blocks, the last ones a byte longer, then read across them.
    QList<QByteArray> parts, parities;
    const int longer = total % blocks, small = total / blocks - parityLength;
    for (int b = 0, at = 0; b < blocks; ++b) {
        const int length = small + (b < blocks - longer ? 0 : 1);
        parts.append(data.mid(at, length));
        at += length;
        QList<int> rest(parityLength, 0);
        for (uchar c : parts.last()) {
            const int factor = c ^ rest[0];
            for (int j = 0; j < parityLength; ++j)
                rest[j] = (j + 1 < parityLength ? rest[j + 1] : 0) ^ multiply(generator[j], factor);
        }
        QByteArray parity;
        for (int p : rest) parity.append(char(p));
        parities.append(parity);
    }
    QByteArray all;
    for (int i = 0; i <= small; ++i)
        for (const auto &p : parts)
            if (i < p.size()) all.append(p[i]);
    for (int i = 0; i < parityLength; ++i)
        for (const auto &p : parities) all.append(p[i]);

    // The code: a dot a module with a margin of four, drawn larger where it shows.
    const int n = version * 4 + 17;
    QByteArray taken(n * n, 0);
    QImage image(n + 8, n + 8, QImage::Format_RGB32);
    image.fill(Qt::white);
    const auto put = [&](int x, int y, bool dark) {
        if (x < 0 || y < 0 || x >= n || y >= n) return;
        taken[y * n + x] = 1;
        image.setPixel(x + 4, y + 4, dark ? 0xff000000u : 0xffffffffu);
    };
    for (int i = 0; i < n; ++i) {
        put(6, i, !(i % 2));
        put(i, 6, !(i % 2));
    }
    const auto square = [&](int cx, int cy, bool alignment) {
        const int radius = alignment ? 2 : 4;
        for (int y = -radius; y <= radius; ++y)
            for (int x = -radius; x <= radius; ++x) {
                const int d = qMax(qAbs(x), qAbs(y));
                put(cx + x, cy + y, alignment ? d != 1 : d != 2 && d != 4);
            }
    };
    square(3, 3, false);
    square(n - 4, 3, false);
    square(3, n - 4, false);
    if (version >= 2) {
        const int marks = version / 7 + 2, step = (version * 8 + marks * 3 + 5) / (marks * 4 - 4) * 2;
        QList<int> places{6};
        for (int i = marks - 2; i >= 0; --i)
            places.append(n - 7 - i * step);
        for (int i = 0; i < marks; ++i)
            for (int j = 0; j < marks; ++j)
                if (!(i == 0 && j == 0) && !(i == 0 && j == marks - 1) && !(i == marks - 1 && j == 0))
                    square(places[i], places[j], true);
    }
    for (int i = 0; i < 15; ++i) {
        const bool bit = (0x77c4 >> i) & 1;
        if (i < 8) {
            put(8, i < 6 ? i : i + 1, bit);
            put(n - 1 - i, 8, bit);
        } else {
            put(i == 8 ? 7 : 14 - i, 8, bit);
            put(8, n - 15 + i, bit);
        }
    }
    put(8, n - 8, true);
    if (version >= 7) {
        int rest = version;
        for (int i = 0; i < 12; ++i)
            rest = (rest << 1) ^ ((rest >> 11) * 0x1f25);
        const int bits = version << 12 | rest;
        for (int i = 0; i < 18; ++i) {
            const bool bit = (bits >> i) & 1;
            put(n - 11 + i % 3, i / 3, bit);
            put(i / 3, n - 11 + i % 3, bit);
        }
    }
    int bit = 0;
    bool up = true;
    for (int right = n - 1; right >= 1; right -= 2) {
        if (right == 6) --right;
        for (int row = 0; row < n; ++row) {
            const int y = up ? n - 1 - row : row;
            for (int x = right; x >= right - 1; --x) {
                if (taken[y * n + x]) continue;
                const bool dark = bit / 8 < all.size() && ((uchar(all[bit / 8]) >> (7 - bit % 8)) & 1);
                put(x, y, dark != ((x + y) % 2 == 0));
                ++bit;
            }
        }
        up = !up;
    }
    image = image.scaled(image.size() * 8, Qt::IgnoreAspectRatio, Qt::FastTransformation);
    QBuffer png;
    png.open(QIODevice::WriteOnly);
    image.save(&png, "PNG");
    return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.data().toBase64());
}

} // namespace sc
