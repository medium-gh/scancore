#pragma once

#include <QList>

#include <algorithm>
#include <cmath>

// How a list glides on once a finger has thrown it, as the phone's own lists
// do. In pixels as laid out (dp) and seconds.
namespace sc::fling {

constexpr double kFastest = 8000; // Android's own limit
constexpr double kSlowest = 50;   // slower, it just stops there
constexpr double kFriction = 0.015;

struct Sample {
    double ms;
    double at;
};

// The finger's speed as it lifted at `now`: Android's VelocityTracker, a
// parabola through its last 100 ms, so one that was still speeding up counts
// as fast as it was at the end. 0 if it had been still for 40 ms.
inline double fingerSpeed(const QList<Sample> &samples, double now) {
    if (samples.isEmpty() || now - samples.last().ms > 40)
        return 0;
    const Sample end = samples.last();
    double n = 0, t1 = 0, t2 = 0, t3 = 0, t4 = 0, p0 = 0, p1 = 0, p2 = 0, before = end.ms;
    for (auto i = samples.size() - 1; i >= 0; --i) {
        const double t = (samples.at(i).ms - end.ms) / 1000, p = samples.at(i).at - end.at;
        if (t < -0.1 || before - samples.at(i).ms > 40)
            break;
        before = samples.at(i).ms;
        n += 1, t1 += t, t2 += t * t, t3 += t * t * t, t4 += t * t * t * t;
        p0 += p, p1 += p * t, p2 += p * t * t;
    }
    // Least squares for p = a + b t + c t²; b is the speed at the end.
    const double det = n * (t2 * t4 - t3 * t3) - t1 * (t1 * t4 - t2 * t3) + t2 * (t1 * t3 - t2 * t2);
    if (n >= 3 && std::abs(det) > 1e-15)
        return (n * (p1 * t4 - t3 * p2) - p0 * (t1 * t4 - t3 * t2) + t2 * (t1 * p2 - p1 * t2)) / det;
    const double flat = n * t2 - t1 * t1;
    return n >= 2 && flat > 1e-12 ? (n * p1 - t1 * p0) / flat : 0;
}

// `own` as reckoned here, or what the system says where the two are about
// the same thing (its answer could be another finger's).
inline double closer(double own, double system) {
    const bool fits = own * system > 0 && std::abs(system) < 2.5 * std::abs(own) && std::abs(own) < 2.5 * std::abs(system);
    return fits ? system : own;
}

class Throw {
public:
    Throw() = default;
    // `apple`: UIScrollView's glide (the speed falls by 0.998 a millisecond)
    // in place of Android's OverScroller, which Mihon and most apps use.
    Throw(double speed, double friction, bool apple)
        : m_speed(std::abs(speed)), m_way(speed < 0 ? -1 : 1), m_apple(apple) {
        if (m_speed <= 0)
            return;
        if (m_apple) {
            m_rate = -1000 * std::log(0.998) * friction / kFriction;
            m_seconds = std::max(0.0, std::log(m_speed / 10) / m_rate);
            m_distance = m_speed / m_rate * (1 - std::exp(-m_rate * m_seconds));
        } else {
            const double power = std::log(0.78) / std::log(0.9);
            const double pull = friction * 9.80665 * 39.37 * 160 * 0.84;
            const double l = std::log(0.35 * m_speed / pull);
            m_seconds = std::exp(l / (power - 1));
            m_distance = pull * std::exp(power / (power - 1) * l);
        }
    }

    double seconds() const { return m_seconds; }
    double distance() const { return m_distance; }

    // How far it has come after `t` seconds (negative: the other way).
    double at(double t) const {
        if (t <= 0 || m_seconds <= 0)
            return 0;
        if (t >= m_seconds)
            return m_way * m_distance;
        if (m_apple)
            return m_way * m_speed / m_rate * (1 - std::exp(-m_rate * t));
        const double x = along(t / m_seconds);
        return m_way * m_distance * (3 * x * (1 - x) * ((1 - x) * 0.5 + x) + x * x * x);
    }
    double speedAt(double t) const {
        if (t >= m_seconds || m_seconds <= 0)
            return 0;
        if (m_apple)
            return m_way * m_speed * std::exp(-m_rate * std::max(0.0, t));
        const double x = along(std::max(0.0, t) / m_seconds);
        const double time = 3 * (1 - x) * (1 - x) * 0.175 + 6 * (1 - x) * x * (0.35 - 0.175) + 3 * x * x * (1 - 0.35);
        const double way = 3 * (1 - x) * (1 - x) * 0.5 + 6 * (1 - x) * x * 0.5;
        return m_way * m_distance / m_seconds * way / time;
    }

private:
    // Android's curve is the Bézier (0.175, 0.5) (0.35, 1): where on it the
    // share `t` of the time lies.
    static double along(double t) {
        double low = 0, high = 1;
        for (int i = 0; i < 40; ++i) {
            const double x = (low + high) / 2;
            (3 * x * (1 - x) * ((1 - x) * 0.175 + x * 0.35) + x * x * x < t ? low : high) = x;
        }
        return (low + high) / 2;
    }

    double m_speed = 0, m_seconds = 0, m_distance = 0, m_rate = 1;
    int m_way = 1;
    bool m_apple = false;
};

} // namespace sc::fling
