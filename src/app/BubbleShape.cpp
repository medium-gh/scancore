#include "BubbleShape.h"

#include <QMargins>

#include <algorithm>
#include <array>
#include <climits>
#include <cmath>
#include <functional>
#include <numbers>
#include <vector>

namespace sc::bubbles {

namespace {

// How far a pixel may be from the bubble's colour and still belong to it.
constexpr int kSame = 46;
// The same beside a pale background, which the first would run into.
constexpr int kStrict = 24;
// Paper is one colour, cloth and skin are painted.
constexpr int kFlat = 14;
constexpr int kNear = 10;
constexpr int kRoom = 4;
constexpr int kShade = 16;

int distance(QRgb a, QRgb b) {
    return std::max({std::abs(qRed(a) - qRed(b)), std::abs(qGreen(a) - qGreen(b)), std::abs(qBlue(a) - qBlue(b))});
}

struct Grid {
    int w = 0;
    int h = 0;
    std::vector<quint8> on;
    Grid(int width, int height, quint8 value = 0) : w(width), h(height), on(size_t(width) * size_t(height), value) {}
    quint8 &at(int x, int y) { return on[size_t(y) * size_t(w) + size_t(x)]; }
    quint8 at(int x, int y) const { return on[size_t(y) * size_t(w) + size_t(x)]; }
    qsizetype count() const { return std::count_if(on.begin(), on.end(), [](quint8 v) { return v != 0; }); }
};

// Everything the outside cannot reach without crossing `in`.
Grid filled(const Grid &in) {
    Grid out(in.w, in.h, 1);
    std::vector<int> stack;
    const auto reach = [&](int x, int y) {
        if (x < 0 || y < 0 || x >= in.w || y >= in.h || in.at(x, y) || !out.at(x, y))
            return;
        out.at(x, y) = 0;
        stack.push_back(y * in.w + x);
    };
    for (int x = 0; x < in.w; ++x) {
        reach(x, 0);
        reach(x, in.h - 1);
    }
    for (int y = 0; y < in.h; ++y) {
        reach(0, y);
        reach(in.w - 1, y);
    }
    while (!stack.empty()) {
        const int i = stack.back(), x = i % in.w, y = i / in.w;
        stack.pop_back();
        reach(x - 1, y);
        reach(x + 1, y);
        reach(x, y - 1);
        reach(x, y + 1);
    }
    return out;
}

// Larger by `r` on every side (a square brush), one way after the other.
Grid grown(const Grid &in, int r) {
    Grid across(in.w, in.h), out(in.w, in.h);
    for (int y = 0; y < in.h; ++y)
        for (int x = 0, last = -r - 1; x < in.w + r; ++x) {
            if (x < in.w && in.at(x, y))
                last = x;
            if (x - r >= 0 && last >= x - 2 * r && last >= 0)
                across.at(x - r, y) = 1;
        }
    for (int x = 0; x < in.w; ++x)
        for (int y = 0, last = -r - 1; y < in.h + r; ++y) {
            if (y < in.h && across.at(x, y))
                last = y;
            if (y - r >= 0 && last >= y - 2 * r && last >= 0)
                out.at(x, y - r) = 1;
        }
    return out;
}

Grid turnedOver(Grid in) {
    for (auto &v : in.on)
        v = !v;
    return in;
}

// Values 0 to 255, each the middle of the (2r+1)² around it.
void blur(Grid &grid, int r) {
    std::vector<int> sums;
    const auto line = [&](int n, auto &&get, auto &&set) {
        sums.assign(size_t(n) + 1, 0);
        for (int i = 0; i < n; ++i)
            sums[size_t(i) + 1] = sums[size_t(i)] + get(i);
        for (int i = 0; i < n; ++i)
            set(i, quint8((sums[size_t(std::min(n, i + r + 1))] - sums[size_t(std::max(0, i - r))]) / (2 * r + 1)));
    };
    for (int y = 0; y < grid.h; ++y)
        line(grid.w, [&](int x) { return int(grid.at(x, y)); }, [&](int x, quint8 v) { grid.at(x, y) = v; });
    for (int x = 0; x < grid.w; ++x)
        line(grid.h, [&](int y) { return int(grid.at(x, y)); }, [&](int y, quint8 v) { grid.at(x, y) = v; });
}

struct Mark {
    int size = 0;
    QRect box;
};

// What is drawn inside: the pieces of `shape` that are not paper.
std::vector<Mark> marksIn(const Grid &shape, const Grid &paper) {
    std::vector<Mark> out;
    Grid left(shape.w, shape.h);
    for (size_t i = 0; i < left.on.size(); ++i)
        left.on[i] = shape.on[i] && !paper.on[i];
    std::vector<int> stack;
    for (int sy = 0; sy < left.h; ++sy)
        for (int sx = 0; sx < left.w; ++sx) {
            if (!left.at(sx, sy))
                continue;
            int size = 0, x0 = sx, x1 = sx, y0 = sy, y1 = sy;
            left.at(sx, sy) = 0;
            stack.push_back(sy * left.w + sx);
            while (!stack.empty()) {
                const int i = stack.back(), x = i % left.w, y = i / left.w;
                stack.pop_back();
                ++size;
                x0 = std::min(x0, x);
                x1 = std::max(x1, x);
                y0 = std::min(y0, y);
                y1 = std::max(y1, y);
                for (int ny = std::max(0, y - 1); ny <= std::min(left.h - 1, y + 1); ++ny)
                    for (int nx = std::max(0, x - 1); nx <= std::min(left.w - 1, x + 1); ++nx)
                        if (left.at(nx, ny)) {
                            left.at(nx, ny) = 0;
                            stack.push_back(ny * left.w + nx);
                        }
            }
            out.push_back({size, QRect(QPoint(x0, y0), QPoint(x1, y1))});
        }
    return out;
}

// Whether the marks look like letters: most of the ink in pieces of about one
// size, `row` or more of them side by side (or below each other, as Japanese
// is set). Letters that touch are one wide piece, and count for as many as fit.
bool lettered(const std::vector<Mark> &marks, int row, double most) {
    std::vector<Mark> real;
    double ink = 0;
    for (const auto &m : marks) {
        ink += m.size;
        if (m.size >= 3)
            real.push_back(m);
    }
    if (real.size() < 3)
        return false;
    const auto lined = [&](auto &&tall, auto &&place, auto &&along) {
        std::vector<int> sizes;
        for (const auto &m : real)
            sizes.push_back(tall(m.box));
        std::nth_element(sizes.begin(), sizes.begin() + sizes.size() / 2, sizes.end());
        const double middle = sizes[sizes.size() / 2];
        // A letter fills a good part of its box, a drawn line does not.
        const auto alike = [&](const Mark &m) {
            return tall(m.box) >= middle * 0.5 && tall(m.box) <= middle * 1.8 && m.size * 5 >= m.box.width() * m.box.height();
        };
        double good = 0;
        for (const auto &a : real) {
            if (!alike(a))
                continue;
            int beside = 0;
            for (const auto &b : real)
                beside += alike(b) && std::abs(place(a.box) - place(b.box)) <= middle * 0.6 ? std::max(1, along(b.box) / tall(b.box)) : 0;
            if (beside >= row)
                good += a.size;
        }
        return good / ink;
    };
    return std::max(lined([](const QRect &r) { return r.height(); }, [](const QRect &r) { return r.center().y(); }, [](const QRect &r) { return r.width(); }),
                    lined([](const QRect &r) { return r.width(); }, [](const QRect &r) { return r.center().x(); }, [](const QRect &r) { return r.height(); })) >= most;
}

// How far each cell is from the nearest one that is off, a third of a cell at
// a time; with `label`, which numbered cell that nearest one is.
std::vector<int> away(int w, int h, const std::vector<int> &from, std::vector<int> *label = nullptr) {
    std::vector<int> out(from.size(), INT_MAX / 2);
    for (size_t i = 0; i < from.size(); ++i)
        if (from[i])
            out[i] = 0;
    if (label)
        *label = from;
    const auto step = [&](int i, int x, int y, int dx, int dy, int cost) {
        if (x + dx < 0 || y + dy < 0 || x + dx >= w || y + dy >= h)
            return;
        const int j = i + dy * w + dx;
        if (out[size_t(j)] + cost < out[size_t(i)]) {
            out[size_t(i)] = out[size_t(j)] + cost;
            if (label)
                (*label)[size_t(i)] = (*label)[size_t(j)];
        }
    };
    for (int y = 0, i = 0; y < h; ++y)
        for (int x = 0; x < w; ++x, ++i) {
            step(i, x, y, -1, 0, 3);
            step(i, x, y, -1, -1, 4);
            step(i, x, y, 0, -1, 3);
            step(i, x, y, 1, -1, 4);
        }
    for (int y = h - 1, i = w * h - 1; y >= 0; --y)
        for (int x = w - 1; x >= 0; --x, --i) {
            step(i, x, y, 1, 0, 3);
            step(i, x, y, 1, 1, 4);
            step(i, x, y, 0, 1, 3);
            step(i, x, y, -1, 1, 4);
        }
    return out;
}

double roundness(const Grid &shape) {
    qsizetype edges = 0;
    for (int y = 0; y + 1 < shape.h; ++y)
        for (int x = 0; x + 1 < shape.w; ++x)
            edges += (shape.at(x, y) != shape.at(x + 1, y)) + (shape.at(x, y) != shape.at(x, y + 1));
    return edges ? 64.0 * double(shape.count()) / (std::numbers::pi * double(edges) * double(edges)) : 0;
}

int gap(int a0, int a1, int b0, int b1) { return std::max({0, b0 - a1 - 1, a0 - b1 - 1}); }

// A bubble without an outline runs into the gutter, and one is joined to the
// next by a neck: `paper` is all of that, `box` around it. What is far from
// the words under the finger goes, then what is thin, step by step, until the
// part under the finger stands alone; that part is left in `paper`. Worked out
// on a coarse grid. `open`: the sides where the picture ends but the page goes
// on. `whole`: `paper` is one already, only necks are cut.
bool apart(Grid &paper, QRect &box, QPoint at, const QMargins &open, qsizetype limit, bool whole) {
    const int f = std::max(2, paper.w / 360);
    const QRect window = QRect(QPoint(at.x() - paper.w * 7 / 10, at.y() - paper.w * 6 / 10),
                               QPoint(at.x() + paper.w * 7 / 10, at.y() + paper.w * 6 / 10)).intersected(box);
    // One empty cell around everything.
    const int w = window.width() / f + 2, h = window.height() / f + 2;
    if (w < 8 || h < 8)
        return false;
    std::vector<int> off(size_t(w) * size_t(h), 1);
    for (int y = 1; y < h - 1; ++y)
        for (int x = 1; x < w - 1; ++x) {
            int n = 0;
            for (int py = 0; py < f; ++py)
                for (int px = 0; px < f; ++px)
                    n += paper.at(window.x() + (x - 1) * f + px, window.y() + (y - 1) * f + py);
            off[size_t(y * w + x)] = n * 2 < f * f;
        }
    // The words belong to it: small pieces with paper all around.
    std::vector<int> ink(off.size(), 0), stack, piece;
    std::vector<quint8> seen(off.size(), 0);
    std::vector<QRect> words(1);
    const int small = std::max(4, paper.w / f * 7 / 100);
    for (int start = 0; start < w * h; ++start) {
        if (!off[size_t(start)] || seen[size_t(start)])
            continue;
        piece.clear();
        stack.assign(1, start);
        seen[size_t(start)] = 1;
        int x0 = w, x1 = 0, y0 = h, y1 = 0;
        while (!stack.empty()) {
            const int i = stack.back(), x = i % w, y = i / w;
            stack.pop_back();
            piece.push_back(i);
            x0 = std::min(x0, x);
            x1 = std::max(x1, x);
            y0 = std::min(y0, y);
            y1 = std::max(y1, y);
            for (const auto &[dx, dy] : std::array<std::pair<int, int>, 4>{{{-1, 0}, {1, 0}, {0, -1}, {0, 1}}}) {
                const int nx = x + dx, ny = y + dy;
                if (nx < 0 || ny < 0 || nx >= w || ny >= h || !off[size_t(ny * w + nx)] || seen[size_t(ny * w + nx)])
                    continue;
                seen[size_t(ny * w + nx)] = 1;
                stack.push_back(ny * w + nx);
            }
        }
        if (x0 > 0 && y0 > 0 && x1 < w - 1 && y1 < h - 1 && std::min(x1 - x0, y1 - y0) < small && std::max(x1 - x0, y1 - y0) < small * 5) {
            words.push_back(QRect(QPoint(x0, y0), QPoint(x1, y1)));
            for (const int i : piece) {
                ink[size_t(i)] = int(words.size()) - 1;
                off[size_t(i)] = 0;
            }
        }
    }
    const QPoint finger(std::clamp((at.x() - window.x()) / f + 1, 1, w - 2), std::clamp((at.y() - window.y()) / f + 1, 1, h - 2));
    const size_t here = size_t(finger.y() * w + finger.x());
    if (!whole) {
        // The words the finger is on, and those that read on from them.
        const auto from = [&](const QRect &r) {
            return std::max(gap(r.left(), r.right(), finger.x(), finger.x()), gap(r.top(), r.bottom(), finger.y(), finger.y()));
        };
        std::vector<int> tall;
        for (size_t i = 1; i < words.size(); ++i)
            if (from(words[i]) <= paper.w / f / 7)
                tall.push_back(std::min(words[i].width(), words[i].height()));
        if (tall.empty())
            return false;
        // Dots and commas are small words too: not the middle one.
        const auto high = tall.begin() + qsizetype(tall.size()) * 7 / 10;
        std::nth_element(tall.begin(), high, tall.end());
        const int letter = std::max(3, *high);
        std::vector<quint8> ours(words.size(), 0);
        std::vector<size_t> next;
        for (size_t i = 1; i < words.size(); ++i)
            if (from(words[i]) <= letter * 5 / 2) {
                ours[i] = 1;
                next.push_back(i);
            }
        while (!next.empty()) {
            const QRect a = words[next.back()];
            next.pop_back();
            for (size_t i = 1; i < words.size(); ++i) {
                if (ours[i])
                    continue;
                const int across = gap(a.left(), a.right(), words[i].left(), words[i].right());
                const int down = gap(a.top(), a.bottom(), words[i].top(), words[i].bottom());
                if (across <= letter && down <= letter || across == 0 && down <= letter * 9 / 5) {
                    ours[i] = 1;
                    next.push_back(i);
                }
            }
        }
        std::vector<int> nearest;
        const auto far = away(w, h, ink, &nearest);
        for (size_t i = 0; i < off.size(); ++i)
            if (far[i] > letter * 7 || !ours[size_t(nearest[i])])
                off[i] = 1;
    }
    const auto depth = away(w, h, off);
    // Pieces must not reach these: there the picture ends, not the page.
    const bool cutLeft = open.left() && window.left() == 0 || window.left() > box.left();
    const bool cutTop = open.top() && window.top() == 0 || window.top() > box.top();
    const bool cutRight = open.right() && window.right() == paper.w - 1 || window.right() < box.right();
    const bool cutBottom = open.bottom() && window.bottom() == paper.h - 1 || window.bottom() < box.bottom();
    std::optional<Grid> best;
    int bestInk = 0;
    if (whole) {
        best = Grid(w, h);
        for (size_t i = 0; i < off.size(); ++i) {
            best->on[i] = !off[i];
            bestInk += ink[i] != 0;
        }
    }
    bool changed = false;
    for (const double part : {0.004, 0.007, 0.011, 0.016, 0.022, 0.029}) {
        const int r = std::max(4, int(std::lround(part * paper.w / f * 3)));
        // What is deeper than r, each piece with its number.
        std::vector<int> core(off.size(), 0);
        int pieces = 0;
        for (int start = 0; start < w * h; ++start) {
            if (core[size_t(start)] || depth[size_t(start)] <= r || (best && !best->on[size_t(start)]))
                continue;
            core[size_t(start)] = ++pieces;
            stack.assign(1, start);
            while (!stack.empty()) {
                const int i = stack.back();
                stack.pop_back();
                for (const int j : {i - 1, i + 1, i - w, i + w})
                    if (!core[size_t(j)] && depth[size_t(j)] > r && (!best || best->on[size_t(j)])) {
                        core[size_t(j)] = pieces;
                        stack.push_back(j);
                    }
            }
        }
        if (!pieces)
            break;
        std::vector<int> label;
        const auto back = away(w, h, core, &label);
        const int mine = back[here] <= r + 9 ? label[here] : 0;
        if (!mine)
            break;
        Grid now(w, h);
        std::vector<int> inks(size_t(pieces) + 1, 0);
        qsizetype size = 0;
        bool cut = false;
        for (int y = 1; y < h - 1; ++y)
            for (int x = 1; x < w - 1; ++x) {
                const size_t i = size_t(y * w + x);
                if (back[i] > r + 1 || off[i])
                    continue;
                inks[size_t(label[i])] += ink[i] != 0;
                if (label[i] != mine)
                    continue;
                now.on[i] = 1;
                ++size;
                cut = cut || (cutLeft && x == 1) || (cutTop && y == 1) || (cutRight && x == w - 2) || (cutBottom && y == h - 2);
            }
        const int own = inks[size_t(mine)];
        if (cut || size * f * f > limit || own * 50 < size || roundness(now) < 0.4)
            continue;
        if (best) {
            // Only where another bubble is let go, not to trim this one.
            int other = 0;
            for (int i = 1; i <= pieces; ++i)
                other = std::max(other, i == mine ? 0 : inks[size_t(i)]);
            if (other * 5 < bestInk || own * 5 < bestInk)
                continue;
        }
        best = std::move(now);
        bestInk = own;
        changed = true;
    }
    if (!changed)
        return false;
    // Back on the fine grid, the steps of the coarse one smoothed.
    int x0 = w, x1 = 0, y0 = h, y1 = 0;
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x)
            if (best->at(x, y)) {
                x0 = std::min(x0, x);
                x1 = std::max(x1, x);
                y0 = std::min(y0, y);
                y1 = std::max(y1, y);
            }
    x0 = std::max(1, x0 - 1);
    y0 = std::max(1, y0 - 1);
    x1 = std::min(w - 2, x1 + 1);
    y1 = std::min(h - 2, y1 + 1);
    Grid fine((x1 - x0 + 1) * f, (y1 - y0 + 1) * f);
    for (int y = 0; y < fine.h; ++y)
        for (int x = 0; x < fine.w; ++x)
            fine.at(x, y) = best->at(x0 + x / f, y0 + y / f) ? 255 : 0;
    blur(fine, f);
    const QRect now(window.x() + (x0 - 1) * f, window.y() + (y0 - 1) * f, fine.w, fine.h);
    for (int y = now.top(); y <= now.bottom(); ++y)
        for (int x = now.left(); x <= now.right(); ++x)
            paper.at(x, y) = paper.at(x, y) && fine.at(x - now.x(), y - now.y()) > 110;
    box = now;
    return true;
}

struct Outline {
    Grid shape;
    QPoint at;
};

// The paper's own shape, letters and all, if it is a bubble's.
std::optional<Outline> outlined(const Grid &paper, const QRect &box, qsizetype limit, bool light, bool alone) {
    int x0 = INT_MAX, y0 = INT_MAX, x1 = -1, y1 = -1;
    qsizetype size = 0;
    for (int y = box.top(); y <= box.bottom(); ++y)
        for (int x = box.left(); x <= box.right(); ++x)
            if (paper.at(x, y)) {
                ++size;
                x0 = std::min(x0, x);
                y0 = std::min(y0, y);
                x1 = std::max(x1, x);
                y1 = std::max(y1, y);
            }
    const int width = x1 - x0 + 1, height = y1 - y0 + 1;
    if (width < paper.w * 0.03 || height < std::min<double>(paper.h, paper.w * 1.5) * 0.02 || size < 200)
        return {};

    // On its own grid from here, with room to grow and for the shadow.
    const int room = kRoom + kShade;
    Grid words(width + 2 * room, height + 2 * room);
    for (int y = y0; y <= y1; ++y)
        for (int x = x0; x <= x1; ++x)
            words.at(x - x0 + room, y - y0 + room) = paper.at(x, y);
    Grid shape = filled(words);
    const double whole = double(shape.count());
    if (whole < 0.3 * width * height || whole > double(limit))
        return {};
    const auto marks = marksIn(shape, words);
    const double ink = whole - double(size);
    int largest = 0;
    for (const auto &m : marks)
        largest = std::max(largest, m.size);
    if (ink < whole * 0.015 || ink > whole * 0.45 || largest > whole * 0.2)
        return {};
    // Any plain colour with something on it (a face, a glove): it has to be
    // lettering. White is nearly always a bubble, with an "OH" in it too, if it
    // stands alone.
    if ((!light || !alone) && !lettered(marks, light ? 2 : 3, light ? 0.45 : 0.6))
        return {};
    // Letters that touch the outline leave notches: closed.
    shape = filled(turnedOver(grown(turnedOver(grown(shape, 3)), 3)));
    if (roundness(shape) < 0.33)
        return {};
    return Outline{std::move(shape), QPoint(x0 - room, y0 - room)};
}

} // namespace

std::optional<Shape> find(const QImage &picture, QPoint at, const QRect &pageAt, double most) {
    if (picture.isNull())
        return {};
    const QImage image = picture.format() == QImage::Format_RGB32 || picture.format() == QImage::Format_ARGB32_Premultiplied
        ? picture : picture.convertToFormat(QImage::Format_RGB32);
    const QRect page = pageAt.intersected(image.rect());
    if (!page.contains(at))
        return {};
    const auto *first = reinterpret_cast<const QRgb *>(image.constBits());
    const auto row = image.bytesPerLine() / qsizetype(sizeof(QRgb));
    const auto pixel = [=](int x, int y) { return first[y * row + x]; };

    // The paper: the commonest colour around the finger, which may be on a letter.
    // The second commonest is tried too: the finger may cover a thick letter.
    struct Pot { int n = 0, r = 0, g = 0, b = 0; };
    std::vector<Pot> pots(16 * 16 * 16);
    const QRect around = QRect(at.x() - kNear, at.y() - kNear, 2 * kNear + 1, 2 * kNear + 1).intersected(page);
    std::vector<QPoint> spots;
    for (int y = around.top(); y <= around.bottom(); ++y)
        for (int x = around.left(); x <= around.right(); ++x) {
            const QRgb c = pixel(x, y);
            auto &pot = pots[size_t(qRed(c) >> 4) << 8 | size_t(qGreen(c) >> 4) << 4 | size_t(qBlue(c) >> 4)];
            ++pot.n;
            pot.r += qRed(c);
            pot.g += qGreen(c);
            pot.b += qBlue(c);
            spots.push_back({x, y});
        }
    std::ranges::partial_sort(pots, pots.begin() + 2, std::greater(), &Pot::n);
    // The nearest first.
    std::ranges::stable_sort(spots, {}, [&](QPoint p) { return QPoint::dotProduct(p - at, p - at); });

    const double area = double(page.width()) * page.height();
    const auto limit = qsizetype(area * most);
    const QMargins open(pageAt.left() < page.left(), pageAt.top() < page.top(), pageAt.right() > page.right(), pageAt.bottom() > page.bottom());
    const auto on = [&](QRgb paper, int same) -> std::optional<Outline> {
        const auto isPaper = [&](int x, int y) { return distance(pixel(x, y), paper) <= same; };
        const bool light = std::min({qRed(paper), qGreen(paper), qBlue(paper)}) >= 225;
        Grid seen(page.width(), page.height());
        std::vector<int> stack;
        for (const QPoint spot : spots) {
            const QPoint seed = spot - page.topLeft();
            if (seen.at(seed.x(), seed.y()) || !isPaper(spot.x(), spot.y()))
                continue;
            // All of it from there.
            stack.assign(1, seed.y() * seen.w + seed.x());
            seen.at(seed.x(), seed.y()) = 1;
            qsizetype size = 0, flat = 0;
            int x0 = INT_MAX, y0 = INT_MAX, x1 = -1, y1 = -1;
            while (!stack.empty()) {
                const int i = stack.back(), x = i % seen.w, y = i / seen.w;
                stack.pop_back();
                ++size;
                flat += distance(pixel(page.x() + x, page.y() + y), paper) <= kFlat;
                x0 = std::min(x0, x);
                y0 = std::min(y0, y);
                x1 = std::max(x1, x);
                y1 = std::max(y1, y);
                for (const auto &[dx, dy] : std::array<std::pair<int, int>, 4>{{{-1, 0}, {1, 0}, {0, -1}, {0, 1}}}) {
                    const int nx = x + dx, ny = y + dy;
                    if (nx < 0 || ny < 0 || nx >= seen.w || ny >= seen.h || seen.at(nx, ny) || !isPaper(page.x() + nx, page.y() + ny))
                        continue;
                    seen.at(nx, ny) = 1;
                    stack.push_back(ny * seen.w + nx);
                }
            }
            // The inside of an "o": the paper is around it.
            if (x1 - x0 + 1 < page.width() * 0.03 || size < 200)
                continue;
            if (!light && flat * 10 < size * 7)
                return {};
            // All of it, when it stands alone; else the part under the finger.
            QRect box(QPoint(x0, y0), QPoint(x1, y1));
            const bool edge = x0 == 0 || y0 == 0 || x1 == seen.w - 1 || y1 == seen.h - 1;
            std::optional<Outline> shape;
            if (!edge && size <= limit)
                shape = outlined(seen, box, limit, light, true);
            if ((shape || same == kStrict) && apart(seen, box, seed, open, limit, shape.has_value()))
                if (auto part = outlined(seen, box, limit, light, false))
                    return part;
            return shape;
        }
        return {};
    };
    std::optional<Outline> shape;
    for (const Pot &pot : {pots[0], pots[1]})
        for (const int same : {kSame, kStrict})
            if (!shape && pot.n * 12 > int(spots.size()))
                shape = on(qRgb(pot.r / pot.n, pot.g / pot.n, pot.b / pot.n), same);
    if (!shape)
        return {};

    // With its outline, its edge soft; and its shadow.
    const int room = kRoom + kShade;
    Grid body = grown(shape->shape, 2);
    for (auto &v : body.on)
        v = v ? 255 : 0;
    Grid shade = body;
    blur(body, 2);
    blur(body, 2);
    blur(shade, kShade / 2 - 1);
    blur(shade, kShade / 2 - 1);
    Shape out;
    out.frame = QRect(page.topLeft() + shape->at, QSize(body.w, body.h));
    out.box = out.frame.adjusted(room - 2, room - 2, 2 - room, 2 - room);
    out.mask = QImage(body.w, body.h, QImage::Format_RGB32);
    for (int y = 0; y < body.h; ++y) {
        auto *line = reinterpret_cast<QRgb *>(out.mask.scanLine(y));
        for (int x = 0; x < body.w; ++x)
            line[x] = qRgb(body.at(x, y), shade.at(x, y), 0);
    }
    return out;
}

} // namespace sc::bubbles
