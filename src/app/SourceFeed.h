#pragma once

#include "core/Parallel.h"
#include <QObject>
#include <QVariant>

#include <QSet>
#include <algorithm>
#include <utility>

namespace sc {

// Extension latest/popular listings return titles, not chapter dates. Rotate
// through their results equally and preserve each site's own order.
inline QVariantMap sourceFeed(const QStringList &sources, const QString &scope, int limit,
                              const std::function<QVariantMap(const QString &, int)> &browse,
                              const std::function<void(const QVariant &)> &report = {}) {
    const auto picked = scope.startsWith("pick:") ? scope.mid(5).split(',', Qt::SkipEmptyParts) : QStringList{scope};
    QStringList keys;
    for (const auto &key : sources)
        if (key != "local" && (scope == "all" || picked.contains(key)) && !keys.contains(key))
            keys.append(key);
    limit = std::clamp(limit, 1, 360);
    // A large installation shouldn't launch hundreds of requests on entry.
    // Show more widens the pool as well as paging individual providers.
    const int count = std::min<int>(keys.size(), 8 * ((limit + 35) / 36));
    QList<QVariantList> rows(count);
    QList<int> pending;
    for (int i = 0; i < count; ++i) pending.append(i);
    QSet<QString> seen;
    int failures = 0;
    const auto snapshot = [&](bool more) {
        QVariantList items;
        for (int n = 0; items.size() < limit; ++n) {
            const auto before = items.size();
            for (const auto &row : rows)
                if (row.size() > n && items.size() < limit) items.append(row.at(n));
            if (before == items.size()) break;
        }
        return QVariantMap{{"items", items}, {"more", limit < 360 && (more || seen.size() > limit || keys.size() > count)},
                           {"failed", failures}, {"sources", count}};
    };
    for (int page = 1; !pending.isEmpty() && seen.size() < limit && page <= (limit + 35) / 36; ++page) {
        if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
        const auto indices = std::exchange(pending, QList<int>());
        QList<std::function<QVariantMap()>> jobs;
        for (const auto index : indices)
            jobs.append([browse, key = keys.at(index), page] { return browse(key, page); });
        parallelEach<QVariantMap>(jobs, 20000, [&](int job, const Outcome<QVariantMap> &result) {
            if (!result.ok()) {
                ++failures;
                return;
            }
            const int i = indices.at(job);
            const auto before = rows[i].size();
            for (const auto &entry : result.value->value("items").toList()) {
                const auto id = entry.toMap().value("id").toString();
                if (id.isEmpty() || seen.contains(id)) continue;
                seen.insert(id);
                rows[i].append(entry);
                if (rows[i].size() >= limit) break;
            }
            if (before == rows[i].size()) return;
            if (result.value->value("hasNextPage").toBool()) pending.append(i);
            if (report) report(snapshot(true));
        });
    }
    if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
    if (seen.isEmpty() && failures == count && count > 0 && keys.size() == count)
        throw Error(QObject::tr("The sources did not respond. Try again."));
    return snapshot(!pending.isEmpty());
}

} // namespace sc
