#pragma once

#include <QBuffer>
#include <QImage>
#include <QPainter>
#include <array>

namespace sc {

// The sign-in URL fits a version 5 QR symbol (byte mode, level L).
// One block of 108 data bytes and 26 parity bytes, mask 0.
inline QString signInQr(const QString &url) {
    const auto bytes = url.toUtf8();
    if (bytes.isEmpty() || bytes.size() > 106)
        return {};
    QByteArray data;
    data.append(char(0x40 | (bytes.size() >> 4)));
    int carry = int(bytes.size()) << 4;
    for (uchar b : bytes) {
        data.append(char(carry | (b >> 4)));
        carry = b << 4;
    }
    data.append(char(carry));
    for (int pad = 0xec; data.size() < 108; pad ^= 0xec ^ 0x11)
        data.append(char(pad));

    // Reed-Solomon generator and remainder over GF(256).
    const auto multiply = [](int a, int b) {
        int product = 0;
        for (; b; b >>= 1) {
            if (b & 1) product ^= a;
            a = (a << 1) ^ (a & 128 ? 0x11d : 0);
        }
        return product;
    };
    std::array<int, 26> generator{}, parity{};
    generator.back() = 1;
    int root = 1;
    for (int i = 0; i < 26; ++i) {
        for (int j = 0; j < 26; ++j)
            generator[j] = multiply(generator[j], root) ^ (j < 25 ? generator[j + 1] : 0);
        root = multiply(root, 2);
    }
    for (uchar b : data) {
        const int factor = b ^ parity[0];
        for (int j = 0; j < 26; ++j)
            parity[j] = (j < 25 ? parity[j + 1] : 0) ^ multiply(generator[j], factor);
    }
    for (int b : parity) data.append(char(b));

    constexpr int n = 37;
    bool reserved[n][n]{};
    QImage image((n + 8) * 8, (n + 8) * 8, QImage::Format_RGB32);
    image.fill(Qt::white);
    QPainter painter(&image);
    auto put = [&](int x, int y, bool dark) {
        if (x < 0 || y < 0 || x >= n || y >= n) return;
        reserved[y][x] = true;
        painter.fillRect(32 + x * 8, 32 + y * 8, 8, 8, dark ? Qt::black : Qt::white);
    };
    for (int i = 0; i < n; ++i) {
        put(6, i, !(i % 2));
        put(i, 6, !(i % 2));
    }
    for (auto center : {QPoint(3, 3), QPoint(n - 4, 3), QPoint(3, n - 4), QPoint(30, 30)}) {
        const bool alignment = center == QPoint(30, 30);
        const int radius = alignment ? 2 : 4;
        for (int y = -radius; y <= radius; ++y)
            for (int x = -radius; x <= radius; ++x) {
                const int d = qMax(qAbs(x), qAbs(y));
                put(center.x() + x, center.y() + y, alignment ? d != 1 : d != 2 && d != 4);
            }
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
    int bit = 0;
    bool up = true;
    for (int right = n - 1; right >= 1; right -= 2) {
        if (right == 6) --right;
        for (int row = 0; row < n; ++row) {
            const int y = up ? n - 1 - row : row;
            for (int x = right; x >= right - 1; --x) {
                if (reserved[y][x]) continue;
                const bool dark = bit / 8 < data.size() && ((uchar(data[bit / 8]) >> (7 - bit % 8)) & 1);
                put(x, y, dark != ((x + y) % 2 == 0));
                ++bit;
            }
        }
        up = !up;
    }
    painter.end();
    QBuffer png;
    png.open(QIODevice::WriteOnly);
    image.save(&png, "PNG");
    return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.data().toBase64());
}

} // namespace sc
