#include "BubbleShape.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <numbers>
#include <vector>

namespace sc::bubbles {

namespace {

// How far a pixel may be from the bubble's colour and still belong to it.
constexpr int kSame = 46;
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

// Whether the marks look like letters: several of about one size, three of
// them side by side (or below each other, as Japanese is set).
bool lettered(const std::vector<Mark> &marks) {
    std::vector<QRect> real;
    std::vector<int> heights;
    for (const auto &m : marks)
        if (m.size >= 3) {
            real.push_back(m.box);
            heights.push_back(std::max(m.box.width(), m.box.height()));
        }
    if (real.size() < 3)
        return false;
    std::nth_element(heights.begin(), heights.begin() + heights.size() / 2, heights.end());
    const double middle = heights[heights.size() / 2];
    size_t alike = 0;
    for (const auto &box : real) {
        const double h = std::max(box.width(), box.height());
        alike += h >= middle * 0.5 && h <= middle * 1.7;
    }
    if (alike * 2 < real.size())
        return false;
    for (const auto &a : real) {
        int row = 0, column = 0;
        for (const auto &b : real) {
            row += std::abs(a.center().y() - b.center().y()) <= middle * 0.6;
            column += std::abs(a.center().x() - b.center().x()) <= middle * 0.6;
        }
        if (row >= 3 || column >= 3)
            return true;
    }
    return false;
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
    struct Pot { int n = 0, r = 0, g = 0, b = 0; };
    std::vector<Pot> pots(16 * 16 * 16);
    const QRect around = QRect(at.x() - kNear, at.y() - kNear, 2 * kNear + 1, 2 * kNear + 1).intersected(page);
    for (int y = around.top(); y <= around.bottom(); ++y)
        for (int x = around.left(); x <= around.right(); ++x) {
            const QRgb c = pixel(x, y);
            auto &pot = pots[size_t(qRed(c) >> 4) << 8 | size_t(qGreen(c) >> 4) << 4 | size_t(qBlue(c) >> 4)];
            ++pot.n;
            pot.r += qRed(c);
            pot.g += qGreen(c);
            pot.b += qBlue(c);
        }
    const auto &pot = *std::max_element(pots.begin(), pots.end(), [](const Pot &a, const Pot &b) { return a.n < b.n; });
    if (!pot.n)
        return {};
    const QRgb paper = qRgb(pot.r / pot.n, pot.g / pot.n, pot.b / pot.n);
    const auto isPaper = [&](int x, int y) { return distance(pixel(x, y), paper) <= kSame; };

    // Its pixel nearest to the finger, and all of it from there.
    QPoint seed(-1, -1);
    int nearest = INT_MAX;
    for (int y = around.top(); y <= around.bottom(); ++y)
        for (int x = around.left(); x <= around.right(); ++x)
            if (const int d = (x - at.x()) * (x - at.x()) + (y - at.y()) * (y - at.y()); d < nearest && isPaper(x, y)) {
                nearest = d;
                seed = {x, y};
            }
    if (seed.x() < 0)
        return {};
    const double area = double(page.width()) * page.height();
    const auto limit = qsizetype(area * most);
    Grid seen(page.width(), page.height());
    std::vector<int> stack;
    qsizetype size = 0;
    int x0 = INT_MAX, y0 = INT_MAX, x1 = -1, y1 = -1;
    seen.at(seed.x() - page.x(), seed.y() - page.y()) = 1;
    stack.push_back((seed.y() - page.y()) * seen.w + seed.x() - page.x());
    while (!stack.empty()) {
        const int i = stack.back(), x = i % seen.w, y = i / seen.w;
        stack.pop_back();
        // The gutter, or cut off, or too large for one.
        if (x == 0 || y == 0 || x == seen.w - 1 || y == seen.h - 1 || ++size > limit)
            return {};
        x0 = std::min(x0, x);
        y0 = std::min(y0, y);
        x1 = std::max(x1, x);
        y1 = std::max(y1, y);
        for (const auto &[dx, dy] : std::array<std::pair<int, int>, 4>{{{-1, 0}, {1, 0}, {0, -1}, {0, 1}}})
            if (auto &s = seen.at(x + dx, y + dy); !s && isPaper(page.x() + x + dx, page.y() + y + dy)) {
                s = 1;
                stack.push_back((y + dy) * seen.w + x + dx);
            }
    }
    const int width = x1 - x0 + 1, height = y1 - y0 + 1;
    if (width < page.width() * 0.03 || height < std::min<double>(page.height(), page.width() * 1.5) * 0.02 || size < 200)
        return {};

    // On its own grid from here, with room to grow and for the shadow.
    const int room = kRoom + kShade;
    Grid words(width + 2 * room, height + 2 * room);
    for (int y = y0; y <= y1; ++y)
        for (int x = x0; x <= x1; ++x)
            words.at(x - x0 + room, y - y0 + room) = seen.at(x, y);
    Grid shape = filled(words);
    const double whole = double(shape.count());
    if (whole < 0.3 * width * height || whole > limit)
        return {};
    const auto marks = marksIn(shape, words);
    const double ink = whole - double(size);
    int largest = 0;
    for (const auto &m : marks)
        largest = std::max(largest, m.size);
    if (ink < whole * 0.015 || ink > whole * 0.45 || largest > whole * 0.2)
        return {};
    // Any plain colour with something on it (a face, a glove): it has to be
    // lettering. White is nearly always a bubble, with an "OH" in it too.
    if (std::min({qRed(paper), qGreen(paper), qBlue(paper)}) < 225 && !lettered(marks))
        return {};
    // Letters that touch the outline leave notches: closed.
    shape = filled(turnedOver(grown(turnedOver(grown(shape, 3)), 3)));
    qsizetype edges = 0;
    for (int y = 0; y + 1 < shape.h; ++y)
        for (int x = 0; x + 1 < shape.w; ++x)
            edges += (shape.at(x, y) != shape.at(x + 1, y)) + (shape.at(x, y) != shape.at(x, y + 1));
    if (!edges || 64.0 * double(shape.count()) / (std::numbers::pi * double(edges) * double(edges)) < 0.33)
        return {};

    // With its outline, its edge soft; and its shadow.
    Grid body = grown(shape, 2);
    for (auto &v : body.on)
        v = v ? 255 : 0;
    Grid shade = body;
    blur(body, 2);
    blur(body, 2);
    blur(shade, kShade / 2 - 1);
    blur(shade, kShade / 2 - 1);
    Shape out;
    out.frame = QRect(page.x() + x0 - room, page.y() + y0 - room, body.w, body.h);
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
