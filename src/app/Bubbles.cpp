#include "Bubbles.h"

#include <QColor>
#include <QHash>

#include <algorithm>
#include <cmath>

namespace sc::translation {

namespace {

int luma(QRgb c) { return (qRed(c) * 299 + qGreen(c) * 587 + qBlue(c) * 114) / 1000; }

int distance(QRgb a, QRgb b) {
    return std::max({std::abs(qRed(a) - qRed(b)), std::abs(qGreen(a) - qGreen(b)), std::abs(qBlue(a) - qBlue(b))});
}

QString hex(QRgb c) { return QColor(c).name(QColor::HexRgb); }

// The colour of the pixels in a band just outside `box`: the most common
// one when the band is plain (a bubble, a caption), the average when it is
// textured (screentone, drawing), which is how it looks from afar.
struct Behind {
    QRgb colour = qRgb(255, 255, 255);
    bool plain = true;
};

Behind behind(const QImage &image, const QRect &box, int band) {
    const QRect outer = box.adjusted(-band, -band, band, band).intersected(image.rect());
    // Every other pixel is plenty.
    QList<QRgb> ring;
    for (int y = outer.top(); y <= outer.bottom(); y += 2) {
        const auto *row = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = outer.left(); x <= outer.right(); x += 2)
            if (!box.contains(x, y))
                ring.append(row[x]);
    }
    Behind out;
    if (ring.isEmpty())
        return out;
    // The most common colour, coarsely (32 levels a channel).
    QHash<int, int> counts;
    int best = 0, bestCount = 0;
    for (auto c : std::as_const(ring)) {
        const int k = (qRed(c) >> 3) << 10 | (qGreen(c) >> 3) << 5 | (qBlue(c) >> 3);
        const int n = ++counts[k];
        if (n > bestCount)
            best = k, bestCount = n;
    }
    long r = 0, g = 0, b = 0, n = 0;
    for (auto c : std::as_const(ring)) {
        const int k = (qRed(c) >> 3) << 10 | (qGreen(c) >> 3) << 5 | (qBlue(c) >> 3);
        if (k == best)
            r += qRed(c), g += qGreen(c), b += qBlue(c), ++n;
    }
    const QRgb common = qRgb(int(r / n), int(g / n), int(b / n));
    int near = 0;
    for (auto c : std::as_const(ring))
        near += distance(c, common) <= 40;
    out.plain = near >= ring.size() * 0.8;
    if (out.plain) {
        out.colour = common;
        return out;
    }
    r = g = b = 0;
    for (auto c : std::as_const(ring))
        r += qRed(c), g += qGreen(c), b += qBlue(c);
    out.colour = qRgb(int(r / ring.size()), int(g / ring.size()), int(b / ring.size()));
    return out;
}

// The text's own colour: of the pixels inside the box, those least like
// what is behind, their average; a plain dark or light one when there are
// too few to tell.
QRgb inkOf(const QImage &image, const QRect &box, QRgb fill) {
    QList<QRgb> unlike;
    for (int y = box.top(); y <= box.bottom(); ++y) {
        const auto *row = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = box.left(); x <= box.right(); ++x)
            if (distance(row[x], fill) > 110)
                unlike.append(row[x]);
    }
    const QRgb fallback = luma(fill) > 140 ? qRgb(17, 17, 17) : qRgb(245, 245, 245);
    if (unlike.size() < 12)
        return fallback;
    // The most unlike half: letters' cores, not their soft edges.
    std::sort(unlike.begin(), unlike.end(), [&](QRgb a, QRgb b) { return distance(a, fill) > distance(b, fill); });
    unlike.resize(std::max<qsizetype>(6, unlike.size() / 2));
    long r = 0, g = 0, b = 0;
    for (auto c : std::as_const(unlike))
        r += qRed(c), g += qGreen(c), b += qBlue(c);
    const QRgb ink = qRgb(int(r / unlike.size()), int(g / unlike.size()), int(b / unlike.size()));
    // Too close to the fill to read (anti-aliased thin letters): plain.
    return std::abs(luma(ink) - luma(fill)) < 90 ? fallback : ink;
}

// Whether a row or column of pixels is all (nearly) the fill: the inside of
// the bubble still, not its outline or the drawing.
bool open(const QImage &image, const QRect &strip, QRgb fill) {
    if (!image.rect().contains(strip))
        return false;
    int total = 0, unlike = 0;
    for (int y = strip.top(); y <= strip.bottom(); ++y) {
        const auto *row = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = strip.left(); x <= strip.right(); ++x) {
            ++total;
            unlike += distance(row[x], fill) > 60;
        }
    }
    return unlike <= total / 50;
}

} // namespace

void fitToPage(const QImage &page, QList<TextBlock> &blocks) {
    if (page.isNull())
        return;
    const auto image = page.format() == QImage::Format_RGB32 || page.format() == QImage::Format_ARGB32 ? page : page.convertToFormat(QImage::Format_RGB32);
    for (int i = 0; i < blocks.size(); ++i) {
        auto &block = blocks[i];
        const double size = block.size > 0 ? block.size : std::min(block.box.width(), block.box.height());
        const int band = std::max(3, int(size * 0.25));
        const QRect box = block.box.toAlignedRect().intersected(image.rect());
        if (box.isEmpty())
            continue;
        const auto back = behind(image, box, band);
        // Over the drawing (a sound effect on a busy panel) no colour of the
        // page's would pass for it: "none", and the reader shows a light
        // label there.
        block.fill = back.plain ? hex(back.colour) : QStringLiteral("none");
        block.ink = hex(back.plain ? inkOf(image, box, back.colour) : qRgb(17, 17, 17));
        // The text's box, a little bigger to cover its soft edges.
        QRect room = box.adjusted(-2, -2, 2, 2).intersected(image.rect());
        if (back.plain) {
            // Grown a pixel at a time on each side while what it takes in
            // is still the open inside of the bubble, as far as the text's
            // own size again each way, and never into another block.
            const int reachX = int(std::max(size * 3, box.width() * 0.6)), reachY = int(std::max(size * 2, box.height() * 0.5));
            const QRect limit = box.adjusted(-reachX, -reachY, reachX, reachY);
            bool grew = true;
            bool side[4] = {true, true, true, true};
            while (grew) {
                grew = false;
                const QRect tries[4] = {QRect(room.left() - 1, room.top(), 1, room.height()), QRect(room.right() + 1, room.top(), 1, room.height()),
                                        QRect(room.left(), room.top() - 1, room.width(), 1), QRect(room.left(), room.bottom() + 1, room.width(), 1)};
                for (int s = 0; s < 4; ++s) {
                    if (!side[s])
                        continue;
                    bool clear = limit.contains(tries[s]) && open(image, tries[s], back.colour);
                    // Never into another block, nor the room an earlier one
                    // took.
                    for (int j = 0; clear && j < blocks.size(); ++j)
                        clear = j == i || (!blocks[j].box.toAlignedRect().intersects(tries[s]) &&
                                           (j > i || !blocks[j].room.toAlignedRect().intersects(tries[s])));
                    if (!clear) {
                        side[s] = false;
                        continue;
                    }
                    room = room.united(tries[s]);
                    grew = true;
                }
            }
            // Clear of the outline by a little.
            const int margin = std::max(1, int(size * 0.15));
            const QRect inside = room.adjusted(margin, margin, -margin, -margin);
            if (inside.contains(box.adjusted(-1, -1, 1, 1)))
                room = inside;
        }
        block.room = QRectF(room);
    }
}

} // namespace sc::translation
