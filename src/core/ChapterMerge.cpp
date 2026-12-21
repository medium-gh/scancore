#include "ChapterMerge.h"
#include "Text.h"

#include <QMap>
#include <QRegularExpression>
#include <QSet>

namespace sc::chapters {

// A partial title can name a sequel. Even identical titles may belong to
// different works. Require a single distinct URL, never the first result.
QString uniqueMatch(const QVariantMap &series, const QVariantList &results) {
    const auto title = normalizedTitle(series.value("title").toString());
    const auto author = normalizedTitle(series.value("author").toString());
    if (title.isEmpty())
        return {};
    QSet<QString> matches;
    for (const auto &result : results) {
        const auto row = result.toMap();
        const auto url = row.value("url").toString();
        const auto writer = normalizedTitle(row.value("author").toString());
        if (url.isEmpty() || normalizedTitle(row.value("title").toString()) != title)
            continue;
        if (!author.isEmpty() && !writer.isEmpty() && author != writer)
            continue;
        matches.insert(url);
    }
    return matches.size() == 1 ? *matches.cbegin() : QString();
}

namespace {
using Id = QPair<QString, double>;

Id identity(const QVariantMap &unit) {
    static const QRegularExpression decimal(QStringLiteral(R"(^\d{1,6}(?:\.\d{1,6})?$)"));
    static const QRegularExpression volume(QStringLiteral(R"(\bvol(?:ume)?\.?\s*(\d+)|第?(\d+)\s*[卷巻册冊권])"),
                                           QRegularExpression::CaseInsensitiveOption);
    const auto number = unit.value("number").toString().trimmed();
    const auto title = unit.value("title").toString();
    if (unit.value("removed").toBool() || unit.value("url").toString().isEmpty() ||
        !decimal.match(number).hasMatch() || chapterPart(title) != QLatin1String("chapter"))
        return {{}, -1};
    auto vol = unit.value("volume").toString();
    const auto match = volume.match(title);
    if (vol.isEmpty() && match.hasMatch())
        vol = match.captured(1) + match.captured(2);
    const auto lang = unit.value("language", unit.value("lang")).toString().toLower();
    return {lang + QLatin1Char('|') + vol, number.toDouble()};
}
} // namespace

QVariantList merge(const QVariantList &lists) {
    const auto primary = lists.value(0).toMap().value("chapters").toList();
    if (lists.size() < 2 || primary.isEmpty())
        return primary;

    // Check order first. Numbering that restarts without a marked volume
    // cannot be mapped safely. Keep primary translations and extras intact.
    QMap<QString, double> last;
    QSet<Id> existing;
    QSet<QString> seen;
    QList<Id> ids;
    for (const auto &v : primary) {
        const auto u = v.toMap();
        const auto id = identity(u);
        ids.append(id);
        if (!u.value("removed").toBool())
            seen.insert(u.value("url").toString());
        if (id.second < 0)
            continue;
        if (id.second < last.value(id.first))
            return primary;
        last[id.first] = id.second;
        existing.insert(id);
    }
    QMap<Id, QVariantList> copies;
    for (qsizetype i = 1; i < lists.size(); ++i) {
        const auto provider = lists[i].toMap();
        const auto units = provider.value("chapters").toList();
        last.clear();
        bool overlap = false, ordered = true;
        QMap<Id, QVariantMap> rows;
        for (const auto &v : units) {
            auto u = v.toMap();
            const auto id = identity(u);
            if (id.second < 0)
                continue;
            if (id.second < last.value(id.first)) {
                ordered = false;
                break;
            }
            last[id.first] = id.second;
            overlap |= existing.contains(id);
            if (!rows.contains(id)) {
                u.insert("source", provider.value("source"));
                u.insert("sourceLabel", provider.value("label"));
                rows.insert(id, u);
            }
        }
        if (!ordered || !overlap)
            continue;
        for (auto it = rows.cbegin(); it != rows.cend(); ++it) {
            const auto url = it.value().value("url").toString();
            if (!seen.contains(url)) {
                copies[it.key()].append(it.value());
                seen.insert(url);
            }
        }
    }
    QVariantList out;
    Id previous{{}, -1};
    for (qsizetype i = 0; i < primary.size(); ++i) {
        const auto id = ids.at(i);
        auto u = primary.at(i).toMap();
        if (id.second >= 0) {
            if (previous.first == id.first && previous.second >= 1 && id.second - previous.second <= 20) {
                for (int n = int(previous.second) + 1; n < id.second; ++n) {
                    auto choices = copies.value({id.first, double(n)});
                    if (choices.isEmpty())
                        continue;
                    auto gap = choices.takeFirst().toMap();
                    gap.insert("alternates", choices);
                    gap.insert("supplemental", true);
                    out.append(gap);
                }
            }
            if (copies.contains(id))
                u.insert("alternates", copies.value(id));
            previous = id;
        }
        out.append(u);
    }
    return out;
}

} // namespace sc::chapters
