#include "NovelUpdates.h"

#include "Html.h"
#include "Task.h"

#include <QDateTime>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>

namespace sc::novelupdates {

namespace {

constexpr qint64 kPageKept = 10 * 60, kReleasesKept = 6 * 3600;

qint64 now() { return QDateTime::currentSecsSinceEpoch(); }

// Which of two places is further on.
bool before(const Place &a, const Place &b, bool byVolume) {
    if (byVolume && a.volume != b.volume)
        return a.volume < b.volume;
    return a.to != b.to ? a.to < b.to : a.part < b.part;
}

bool planned(int list, const QString &name) {
    return name.isEmpty() ? list == 2 : name.contains(QLatin1String("plan"), Qt::CaseInsensitive);
}

} // namespace

Place placeOf(const QString &name) {
    static const QRegularExpression volume(QStringLiteral("(?:^|[^a-z])v(?:ol(?:ume)?)?\\.?\\s*(\\d+)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression chapter(QStringLiteral("(?:^|[^a-z])c(?:h(?:apter)?)?\\.?\\s*(\\d+(?:\\.\\d+)?)(?:\\s*-\\s*(?:c(?:h(?:apter)?)?\\.?\\s*)?(\\d+(?:\\.\\d+)?))?"),
                                            QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression part(QStringLiteral("\\bpart\\s*(\\d+)"), QRegularExpression::CaseInsensitiveOption);
    Place out;
    if (const auto match = volume.match(name); match.hasMatch())
        out.volume = match.captured(1).toInt();
    if (const auto match = chapter.match(name); match.hasMatch()) {
        out.from = out.to = match.captured(1).toDouble();
        if (match.hasCaptured(2))
            out.to = std::max(out.from, match.captured(2).toDouble());
        if (const auto of = part.match(name, match.capturedEnd()); of.hasMatch())
            out.part = of.captured(1).toInt();
    }
    return out;
}

QList<Release> releasesIn(const QByteArray &html) {
    static const QRegularExpression release(QStringLiteral("/extnu/(\\d+)"));
    QList<Release> out;
    HtmlDocument doc(html);
    for (const auto &row : doc.select(QStringLiteral("li.sp_li_chp")))
        for (const auto &link : row.select(QStringLiteral("a"))) {
            const auto match = release.match(link.attr("href"));
            if (!match.hasMatch())
                continue;
            const auto name = link.textTrim();
            out.append({match.captured(1).toLongLong(), name, placeOf(name)});
            break;
        }
    return out;
}

bool restarts(const QList<Release> &all) {
    QMap<int, QPair<double, double>> volumes; // first and last chapter
    for (const auto &r : all) {
        if (!r.place.valid() || r.place.volume <= 0)
            continue;
        const auto it = volumes.find(r.place.volume);
        if (it == volumes.end())
            volumes.insert(r.place.volume, {r.place.from, r.place.to});
        else
            *it = {std::min(it->first, r.place.from), std::max(it->second, r.place.to)};
    }
    double last = 0;
    for (const auto &[first, end] : std::as_const(volumes)) {
        if (first <= 1 && last > 1)
            return true;
        last = std::max(last, end);
    }
    return false;
}

std::optional<Release> releaseFor(const QList<Release> &all, int progress) {
    const bool byVolume = restarts(all);
    std::optional<Release> out;
    if (!byVolume) {
        for (const auto &r : all)
            if (r.place.valid() && r.place.to <= progress && (!out || before(out->place, r.place, false)))
                out = r;
        return out;
    }
    // Its chapters in order, each once (parts and other groups' releases of
    // one count as it).
    QMap<QPair<int, double>, Release> chapters;
    for (const auto &r : all) {
        if (!r.place.valid())
            continue;
        const auto it = chapters.find({r.place.volume, r.place.to});
        if (it == chapters.end())
            chapters.insert({r.place.volume, r.place.to}, r);
        else if (r.place.part > it->place.part)
            *it = r;
    }
    if (progress < 1 || chapters.isEmpty())
        return out;
    return *std::next(chapters.cbegin(), std::min<qsizetype>(progress, chapters.size()) - 1);
}

ListPage listPageIn(const QByteArray &html) {
    static const QRegularExpression listed(QStringLiteral("[?&]list=(\\d+)"));
    static const QRegularExpression sid(QStringLiteral("(?:data-sid|\\bsid)\\W{0,6}(\\d+)"), QRegularExpression::CaseInsensitiveOption);
    ListPage out;
    HtmlDocument doc(html);
    out.signedIn = !html.contains("must be logged in");
    for (const auto &link : doc.select(QStringLiteral("#cssmenu li a")))
        if (const auto match = listed.match(link.attr("href")); match.hasMatch())
            out.lists.insert(match.captured(1).toInt(), link.textTrim());
    for (const auto &row : doc.select(QStringLiteral(".rl_links"))) {
        // Its cells: a box to tick, the novel, the release read, the newest.
        QList<HtmlNode> cells;
        for (const auto &node : row.childNodes())
            if (node.isElement())
                cells.append(node);
        auto id = row.attr("data-sid").toLongLong();
        if (id <= 0)
            id = sid.match(row.outerHtml()).captured(1).toLongLong();
        if (id <= 0 || cells.size() < 3)
            continue;
        const auto name = [](const HtmlNode &cell) {
            const auto link = cell.first(QStringLiteral("a"));
            const auto text = link ? link.textTrim() : QString();
            return text.isEmpty() ? cell.textTrim() : text;
        };
        out.rows.insert(id, {name(cells[2]), cells.size() > 3 ? name(cells[3]) : QString()});
    }
    return out;
}

QString nameIn(const QByteArray &cookie) {
    return QString::fromUtf8(QByteArray::fromPercentEncoding(cookie)).section(QLatin1Char('|'), 0, 0).trimmed();
}

QByteArray Account::ask(const QString &path, const Form &form) { return m_fetch(path, form); }

void Account::change(const QString &path) {
    try {
        ask(path);
    } catch (const Error &) {
        // It can send on to a page apps are refused, the change made all the
        // same: the list, read again, says what became of it.
    }
    m_pages.clear();
}

const ListPage &Account::page(int list) {
    auto &kept = m_pages[list];
    if (now() - kept.at > kPageKept) {
        kept.value = listPageIn(ask(QStringLiteral("/reading-list/?list=%1").arg(list)));
        kept.at = now();
        if (!kept.value.signedIn) {
            kept.at = 0;
            throw Error(QStringLiteral("Novel Updates signed SCANCORE out."), 401);
        }
    }
    return kept.value;
}

std::optional<Account::Found> Account::find(qint64 series) {
    const auto in = [&](int list) -> std::optional<Found> {
        const auto &rows = page(list).rows;
        const auto it = rows.constFind(series);
        return it == rows.cend() ? std::nullopt : std::optional<Found>({list, *it});
    };
    if (auto here = in(0))
        return here;
    const auto lists = page(0).lists;
    for (auto it = lists.cbegin(); it != lists.cend(); ++it)
        if (it.key() != 0)
            if (auto here = in(it.key()))
                return here;
    return std::nullopt;
}

const QList<Release> &Account::releases(qint64 series, int progress) {
    auto &kept = m_releases[series];
    const auto age = now() - kept.at;
    // Read past the newest one known: there may be more by now.
    const bool past = std::none_of(kept.value.cbegin(), kept.value.cend(), [progress](const Release &r) { return r.place.to >= progress; });
    if (age > kReleasesKept || (past && age > kPageKept)) {
        const auto html = ask(QStringLiteral("/wp-admin/admin-ajax.php"),
                              {{"action", "nd_getchapters"}, {"mygrr", "0"}, {"mypostid", QString::number(series)}});
        // What WordPress says to someone not signed in.
        if (html.trimmed() == "0")
            throw Error(QStringLiteral("Novel Updates signed SCANCORE out."), 401);
        kept.value = releasesIn(html);
        kept.at = now();
    }
    return kept.value;
}

void Account::read(qint64 series, int progress) {
    if (series <= 0 || progress <= 0)
        return;
    const auto all = releases(series, progress);
    const auto next = releaseFor(all, progress);
    const auto here = find(series);
    if (!here || planned(here->list, page(0).lists.value(here->list))) {
        change(QStringLiteral("/updatelist.php?sid=%1&lid=0&act=move").arg(series));
    }
    if (!next)
        return;
    if (const auto was = here ? placeOf(here->row.read) : Place(); was.valid() && !before(was, next->place, restarts(all)))
        return;
    change(QStringLiteral("/readinglist_update.php?sid=%1&rid=%2&checked=yes").arg(series).arg(next->id));
    const auto after = find(series);
    if (!after || (after->row.read != next->name && placeOf(after->row.read) != next->place))
        throw Error(QStringLiteral("Novel Updates did not keep %1 as read.").arg(next->name));
}

QHash<qint64, int> Account::standings(const QList<qint64> &series) {
    QHash<qint64, int> out;
    const QSet<qint64> wanted(series.cbegin(), series.cend());
    auto lists = page(0).lists.keys();
    if (!lists.contains(0))
        lists.prepend(0);
    for (const int list : std::as_const(lists)) {
        const auto &rows = page(list).rows;
        for (auto it = rows.cbegin(); it != rows.cend(); ++it)
            if (const auto place = placeOf(it->read); wanted.contains(it.key()) && place.valid() && place.volume == 0)
                out.insert(it.key(), int(place.part > 0 ? place.to - 1 : place.to));
    }
    return out;
}

} // namespace sc::novelupdates
