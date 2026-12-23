#pragma once

#include <QStringList>

#include <cstdlib>

namespace sc::lists {

// Every list id in the order shown: `stored` first (ids that no longer
// exist dropped), then any list it does not name yet (new ones, or from an
// older version) after the list before it in `all`, the default order.
inline QStringList ordered(const QStringList &all, const QStringList &stored) {
    QStringList out;
    for (const auto &id : stored)
        if (all.contains(id) && !out.contains(id))
            out.append(id);
    for (int i = 0; i < all.size(); ++i)
        if (!out.contains(all[i]))
            out.insert(i == 0 ? 0 : out.indexOf(all[i - 1]) + 1, all[i]);
    return out;
}

// `order` with `id` moved `by` places; with skipHidden, lists in `hidden`
// are passed over (they are not shown where it moves). Unchanged when it
// cannot move that far.
inline QStringList moved(QStringList order, const QStringList &hidden, const QString &id, int by, bool skipHidden) {
    const int at = order.indexOf(id);
    if (at < 0 || by == 0)
        return order;
    const int step = by > 0 ? 1 : -1;
    int to = at;
    for (int left = std::abs(by); left > 0;) {
        to += step;
        if (to < 0 || to >= order.size())
            return order;
        if (!(skipHidden && hidden.contains(order[to])))
            --left;
    }
    order.move(at, to);
    return order;
}

// The lists every library has; the others are the user's own.
inline const QStringList &builtin() {
    static const QStringList ids{QStringLiteral("reading"), QStringLiteral("planned"), QStringLiteral("paused"), QStringLiteral("completed"),
                                 QStringLiteral("dropped")};
    return ids;
}

// The lists a saved series is on. `main` is the built-in one it stands on, or
// without one the first of the user's own: the only list older versions, the
// website and the trackers know. `more` are the user's own besides.
struct Placed {
    QString main;
    QStringList more;

    QStringList all() const { return QStringList{main} + more; }
    bool on(const QString &id) const { return main == id || more.contains(id); }
    bool operator==(const Placed &) const = default;
};

// library.lists: ",c-1,c-2,", so one is found with LIKE '%,c-1,%'.
inline QStringList unpacked(const QString &text) { return text.split(QLatin1Char(','), Qt::SkipEmptyParts); }
// (Empty, not null: the column takes no null.)
inline QString packed(const QStringList &ids) {
    QString out = QStringLiteral("");
    for (const auto &id : ids)
        if (!id.isEmpty() && !id.contains(QLatin1Char(',')) && !builtin().contains(id) && !unpacked(out).contains(id))
            out += (out.isEmpty() ? QStringLiteral(",") : QString()) + id + QLatin1Char(',');
    return out;
}

inline Placed placed(const QString &category, const QString &lists) {
    Placed at{category.isEmpty() ? QStringLiteral("reading") : category, unpacked(lists)};
    at.more.removeAll(at.main);
    return at;
}

// From every list it is said to be on (another app's backup): of the built-in
// ones the first.
inline Placed gathered(const QStringList &ids) {
    Placed at;
    for (const auto &id : ids)
        if (builtin().contains(id)) {
            at.main = id;
            break;
        }
    for (const auto &id : ids)
        if (!id.isEmpty() && !builtin().contains(id) && !at.on(id))
            at.main.isEmpty() ? void(at.main = id) : at.more.append(id);
    if (at.main.isEmpty())
        at.main = QStringLiteral("reading");
    return at;
}

// Onto a list, or off it. The built-in ones take each other's place; the
// user's own stay beside them. Off the last one, it is on Reading.
inline Placed put(Placed at, const QString &id, bool on) {
    if (id.isEmpty() || at.on(id) == on)
        return at;
    if (!on) {
        if (at.main != id)
            at.more.removeAll(id);
        else
            at.main = at.more.isEmpty() ? QStringLiteral("reading") : at.more.takeFirst();
    } else if (builtin().contains(id)) {
        if (!builtin().contains(at.main))
            at.more.prepend(at.main);
        at.main = id;
    } else {
        at.more.append(id);
    }
    return at;
}

} // namespace sc::lists
