#include "WatchOrder.h"

#include <QDate>
#include <QSet>

#include <algorithm>

namespace sc::watchorder {

namespace {

// No family needs more; one that seems to has run into another's.
constexpr int kMostParts = 90;
constexpr int kMostTitles = 160;

bool isChain(const QString &type) { return type == QLatin1String("PREQUEL") || type == QLatin1String("SEQUEL"); }
bool isSide(const QString &type) {
    return type == QLatin1String("SIDE_STORY") || type == QLatin1String("SUMMARY") || type == QLatin1String("COMPILATION") ||
           type == QLatin1String("CONTAINS");
}
bool isLoose(const QString &type) { return type == QLatin1String("SPIN_OFF") || type == QLatin1String("ALTERNATIVE"); }

struct Edge {
    QString type;
    int id;
};

QList<Edge> edgesOf(const QJsonObject &title) {
    QList<Edge> out;
    const int own = title.value(QLatin1String("id")).toInt();
    for (const auto &value : title.value(QLatin1String("relations")).toObject().value(QLatin1String("edges")).toArray()) {
        const auto edge = value.toObject(), node = edge.value(QLatin1String("node")).toObject();
        const auto type = edge.value(QLatin1String("relationType")).toString();
        if (const int id = node.value(QLatin1String("id")).toInt();
            id > 0 && id != own && node.value(QLatin1String("type")).toString() == QLatin1String("ANIME") && (follows(type) || type == QLatin1String("PARENT")))
            out.append({type, id});
    }
    return out;
}

QString text(const QJsonObject &title, const char *key) { return title.value(QLatin1String(key)).toString(); }
int number(const QJsonObject &title, const char *key) { return title.value(QLatin1String(key)).toInt(); }

// Its day as a number that sorts; what is not known of it counts as late.
int dayOf(const QJsonObject &title) {
    const auto date = title.value(QLatin1String("startDate")).toObject();
    const int year = number(date, "year"), month = number(date, "month"), day = number(date, "day");
    if (year <= 0)
        return 99999999;
    return year * 10000 + (month > 0 ? month : 12) * 100 + (month > 0 && day > 0 ? day : 31);
}

// Days from one to the other; far apart when either is not known to the month.
int daysBetween(int from, int to) {
    const auto date = [](int day) {
        const QDate first(day / 10000, day / 100 % 100, 1);
        return first.isValid() ? first.addDays(std::min(day % 100, first.daysInMonth()) - 1) : QDate();
    };
    const auto a = date(from), b = date(to);
    return a.isValid() && b.isValid() && from < 99990000 && to < 99990000 ? int(a.daysTo(b)) : 100000;
}

// Clips and adverts a catalogue lists beside the shows.
bool tiny(const QJsonObject &title) {
    const int episodes = number(title, "episodes"), minutes = number(title, "duration");
    return episodes > 0 && minutes > 0 && episodes * minutes <= 3;
}

class Family {
public:
    Family(int seed, const Titles &titles, const std::function<bool(const QJsonObject &)> &shown)
        : m_seed(seed), m_titles(titles), m_shown(shown) {}

    Order arrange() {
        Order out;
        const int home = homeOf(m_seed);
        m_main = lineOf(home);
        for (const int id : std::as_const(m_main))
            m_kinds.insert(id, QString());
        findSides();
        findLoose();
        // One that belongs to nothing found (its parent's list does not name
        // it back).
        if (!m_kinds.contains(m_seed) && known(m_seed))
            m_kinds.insert(m_seed, QStringLiteral("SIDE_STORY"));
        out.missing = m_missing;

        const auto main = visible(m_main);
        QList<int> others;
        for (auto it = m_kinds.cbegin(); it != m_kinds.cend(); ++it)
            if (!it.value().isEmpty())
                others.append(it.key());
        others = byDay(visible(others));
        const auto released = inOrder(main, true), told = inOrder(main, false);
        out.release = places(woven(released, others));
        if (apart(released, told))
            out.story = places(beside(told, others));
        return out;
    }

private:
    const QJsonObject &at(int id) const {
        static const QJsonObject none;
        const auto it = m_titles.constFind(id);
        return it == m_titles.cend() ? none : it.value();
    }
    bool known(int id) const { return m_titles.contains(id); }
    // Wanted, and not here.
    bool need(int id) {
        if (known(id))
            return false;
        if (!m_missing.contains(id) && m_titles.size() + m_missing.size() < kMostTitles)
            m_missing.append(id);
        return true;
    }

    // The one after another: what sequels and prequels join.
    QList<int> lineOf(int from) {
        QList<int> line{from};
        QSet<int> seen{from};
        for (int i = 0; i < line.size() && line.size() < kMostParts; ++i) {
            if (need(line[i]))
                continue;
            for (const auto &edge : edgesOf(at(line[i])))
                if (isChain(edge.type) && !seen.contains(edge.id)) {
                    seen.insert(edge.id);
                    line.append(edge.id);
                }
        }
        return line;
    }

    bool isSeries(int id) const { return text(at(id), "format") == QLatin1String("TV"); }

    // Where a side story, a recap or a short belongs: its parent's line, and
    // that one's parent's. A series that goes on by itself stays its own.
    int homeOf(int from) {
        QSet<int> been;
        for (int step = 0; step < 5; ++step) {
            const auto line = lineOf(from);
            for (const int id : line)
                been.insert(id);
            const int series = int(std::count_if(line.cbegin(), line.cend(), [this](int id) { return isSeries(id); }));
            int best = 0;
            for (const int id : line)
                for (const auto &edge : edgesOf(at(id))) {
                    if ((edge.type != QLatin1String("PARENT") && edge.type != QLatin1String("ALTERNATIVE")) || been.contains(edge.id))
                        continue;
                    // (What it is to its parent, only its parent knows.)
                    if (need(edge.id))
                        continue;
                    if (climbs(id, edge, line.size(), series) && (!best || number(at(edge.id), "popularity") > number(at(best), "popularity")))
                        best = edge.id;
                }
            if (!best)
                return from;
            from = best;
        }
        return from;
    }
    bool climbs(int id, const Edge &edge, qsizetype parts, int series) const {
        if (edge.type == QLatin1String("ALTERNATIVE"))
            return series == 0 && isSeries(edge.id);
        QString as;
        for (const auto &back : edgesOf(at(edge.id)))
            if (back.id == id && !isChain(back.type) && back.type != QLatin1String("PARENT"))
                as = isSide(back.type) || as.isEmpty() ? back.type : as;
        return isLoose(as) ? parts == 1 : parts == 1 || series == 0;
    }

    void findSides() {
        QList<int> due = m_main;
        QHash<int, int> depth;
        for (int i = 0; i < due.size() && m_kinds.size() < kMostTitles; ++i) {
            const int from = due[i];
            const auto own = m_kinds.value(from);
            if (!known(from) || depth.value(from) > 4)
                continue;
            for (const auto &edge : edgesOf(at(from))) {
                const auto kind = isSide(edge.type) ? edge.type : !own.isEmpty() && isChain(edge.type) ? own : QString();
                if (kind.isEmpty())
                    continue;
                if (m_kinds.contains(edge.id)) {
                    // A recap for one part and a side story to another is a recap.
                    if (kind == QLatin1String("SUMMARY") && m_kinds.value(edge.id) == QLatin1String("SIDE_STORY"))
                        m_kinds[edge.id] = kind;
                } else {
                    m_kinds.insert(edge.id, kind);
                    depth.insert(edge.id, depth.value(from) + 1);
                    due.append(edge.id);
                    need(edge.id);
                }
                if (own.isEmpty())
                    m_beside.insert(edge.id, from);
                else if (!m_beside.contains(edge.id))
                    m_beside.insert(edge.id, m_beside.value(from));
            }
        }
        // It goes after the last part it belongs to.
        for (const int from : std::as_const(m_main))
            for (const auto &edge : edgesOf(at(from)))
                if (isSide(edge.type) && !m_kinds.value(edge.id).isEmpty())
                    m_after[edge.id].append(from);
    }

    // Spin-offs and other versions: themselves, not all that follows them.
    void findLoose() {
        for (const int from : std::as_const(m_main))
            for (const auto &edge : edgesOf(at(from)))
                if (isLoose(edge.type) && !m_kinds.contains(edge.id)) {
                    m_kinds.insert(edge.id, edge.type);
                    need(edge.id);
                }
    }

    QList<int> visible(const QList<int> &ids) const {
        QList<int> out;
        for (const int id : ids) {
            const auto &title = at(id);
            const bool open = id == m_seed;
            if (title.isEmpty() || text(title, "format") == QLatin1String("MUSIC"))
                continue;
            if (!open && (tiny(title) || (text(title, "status") == QLatin1String("CANCELLED") && number(title, "episodes") == 0)))
                continue;
            if (!open && m_shown && !m_shown(title))
                continue;
            out.append(id);
        }
        return out;
    }

    QList<int> byDay(QList<int> ids) const {
        std::sort(ids.begin(), ids.end(), [this](int a, int b) {
            const int x = dayOf(at(a)), y = dayOf(at(b));
            return x != y ? x < y : a < b;
        });
        return ids;
    }

    // The parts by day, with a sequel after the part it follows: always, or
    // (`release`) only where the two came within three months.
    QList<int> inOrder(const QList<int> &parts, bool release) const {
        auto left = byDay(parts);
        const QSet<int> there(left.cbegin(), left.cend());
        QHash<int, QSet<int>> before;
        const auto link = [&](int first, int second) {
            if (!there.contains(first) || !there.contains(second))
                return;
            const int a = dayOf(at(first)), b = dayOf(at(second));
            if (!release || (b <= a && daysBetween(b, a) <= 92))
                before[second].insert(first);
        };
        for (const int id : std::as_const(left))
            for (const auto &edge : edgesOf(at(id))) {
                if (edge.type == QLatin1String("SEQUEL"))
                    link(id, edge.id);
                else if (edge.type == QLatin1String("PREQUEL"))
                    link(edge.id, id);
            }
        QList<int> out;
        while (!left.isEmpty()) {
            // (Each before the other: the earlier one goes first.)
            qsizetype next = 0;
            for (qsizetype i = 0; i < left.size(); ++i)
                if (before.value(left[i]).isEmpty()) {
                    next = i;
                    break;
                }
            const int id = left.takeAt(next);
            out.append(id);
            for (auto &waits : before)
                waits.remove(id);
        }
        return out;
    }

    // Whether two orders are worth choosing between: one of them turns around
    // titles that came out more than a year apart.
    bool apart(const QList<int> &one, const QList<int> &other) const {
        QHash<int, qsizetype> place;
        for (qsizetype i = 0; i < other.size(); ++i)
            place.insert(other[i], i);
        for (qsizetype i = 0; i < one.size(); ++i)
            for (qsizetype j = i + 1; j < one.size(); ++j)
                if (place.value(one[j]) < place.value(one[i]) && std::abs(daysBetween(dayOf(at(one[i])), dayOf(at(one[j])))) > 366)
                    return true;
        return false;
    }

    // Everything by day, the parts keeping their order.
    QList<int> woven(const QList<int> &parts, const QList<int> &others) const {
        QList<int> out;
        qsizetype next = 0;
        int day = 0;
        for (const int part : parts) {
            day = std::max(day, dayOf(at(part)));
            for (; next < others.size() && dayOf(at(others[next])) < day; ++next)
                out.append(others[next]);
            out.append(part);
        }
        return out + others.mid(next);
    }

    // Each side story after the last part it belongs to that was out by then,
    // or before the first when none was; what stands by itself at the end.
    QList<int> beside(const QList<int> &parts, const QList<int> &others) const {
        QHash<int, QList<int>> before, after;
        QList<int> apart;
        for (const int id : others) {
            auto homes = m_after.value(id);
            if (homes.isEmpty() && m_beside.contains(id))
                homes.append(m_beside.value(id));
            qsizetype last = -1, first = -1;
            for (const int home : std::as_const(homes)) {
                const auto place = parts.indexOf(home);
                if (place < 0)
                    continue;
                first = first < 0 ? place : std::min(first, place);
                if (dayOf(at(home)) <= dayOf(at(id)))
                    last = std::max(last, place);
            }
            if (last >= 0)
                after[parts[last]].append(id);
            else if (first >= 0)
                before[parts[first]].append(id);
            else
                apart.append(id);
        }
        QList<int> out;
        for (const int part : parts)
            out += before.value(part) + QList<int>{part} + after.value(part);
        return out + apart;
    }

    QList<Place> places(const QList<int> &ids) const {
        QList<Place> out;
        for (const int id : ids)
            out.append({id, m_kinds.value(id)});
        return out;
    }

    const int m_seed;
    const Titles &m_titles;
    const std::function<bool(const QJsonObject &)> &m_shown;
    QList<int> m_main, m_missing;
    QHash<int, QString> m_kinds;       // every title of the order: how it belongs
    QHash<int, int> m_beside;          // a side story: the part it was found beside
    QHash<int, QList<int>> m_after;    // and every part that names it
};

} // namespace

bool follows(const QString &type) { return isChain(type) || isSide(type) || isLoose(type); }

bool likely(const QJsonArray &edges, const std::function<bool(const QJsonObject &)> &shown) {
    for (const auto &value : edges) {
        const auto edge = value.toObject(), node = edge.value(QLatin1String("node")).toObject();
        const auto type = edge.value(QLatin1String("relationType")).toString();
        if (node.value(QLatin1String("type")).toString() == QLatin1String("ANIME") && text(node, "format") != QLatin1String("MUSIC") &&
            (follows(type) || type == QLatin1String("PARENT")) && !tiny(node) && (!shown || shown(node)))
            return true;
    }
    return false;
}

void add(Titles &titles, const QJsonArray &media) {
    const auto keep = [&](QJsonObject title) {
        const int id = number(title, "id");
        if (id <= 0 || !title.contains(QLatin1String("relations")))
            return;
        QJsonArray edges;
        for (const auto &edge : edgesOf(title))
            edges.append(QJsonObject{{"relationType", edge.type}, {"node", QJsonObject{{"id", edge.id}, {"type", "ANIME"}}}});
        title.insert("relations", QJsonObject{{"edges", edges}});
        titles.insert(id, title);
    };
    for (const auto &value : media) {
        const auto title = value.toObject();
        keep(title);
        for (const auto &edge : title.value(QLatin1String("relations")).toObject().value(QLatin1String("edges")).toArray()) {
            const auto node = edge.toObject().value(QLatin1String("node")).toObject();
            if (text(node, "type") == QLatin1String("ANIME"))
                keep(node);
        }
    }
}

Order arrange(int seed, const Titles &titles, const std::function<bool(const QJsonObject &)> &shown) {
    return Family(seed, titles, shown).arrange();
}

} // namespace sc::watchorder
