#include "Shows.h"

#include "core/Parallel.h"
#include "sources/catalogue/Tmdb.h"

#include <QDate>
#include <algorithm>

#ifndef SCANCORE_TMDB_API_KEY
#define SCANCORE_TMDB_API_KEY ""
#endif

namespace sc {

namespace {
const QString kKey = QStringLiteral(SCANCORE_TMDB_API_KEY);
}

bool Shows::available() const { return !kKey.isEmpty(); }

Task *Shows::search(const QString &kind, const QString &query, int page) {
    return Task::run([kind, query, page]() -> QVariant { return catalogue::tmdb::search(kKey, kind, query, page); });
}

Task *Shows::list(const QString &kind, const QString &list, int page) {
    return Task::run([kind, list, page]() -> QVariant { return catalogue::tmdb::list(kKey, kind, list, page); });
}

Task *Shows::details(const QString &kind, int tmdbId) {
    return Task::run([kind, tmdbId]() -> QVariant { return catalogue::tmdb::details(kKey, kind, tmdbId); });
}

Task *Shows::season(int tmdbId, int number) {
    return Task::run([tmdbId, number]() -> QVariant { return catalogue::tmdb::season(kKey, tmdbId, number); });
}

Task *Shows::collection(int collectionId) {
    return Task::run([collectionId]() -> QVariant { return catalogue::tmdb::collection(kKey, collectionId); });
}

Task *Shows::upcoming(const QVariantList &shows) {
    return Task::run([shows]() -> QVariant {
        QList<std::function<QVariantMap()>> jobs;
        QVariantList wanted;
        QSet<int> seen;
        for (const auto &value : shows) {
            const auto show = value.toMap();
            const int id = show.value("tmdbId").toInt();
            if (id <= 0 || seen.contains(id) || jobs.size() >= 120)
                continue;
            seen.insert(id);
            wanted.append(show);
            jobs.append([id] { return catalogue::tmdb::details(kKey, QStringLiteral("tv"), id); });
        }
        const auto results = parallel(jobs);
        const auto today = QDate::currentDate();
        QVariantList out;
        for (int i = 0; i < results.size(); ++i) {
            if (!results[i].ok())
                continue;
            const auto &details = *results[i].value;
            for (const char *field : {"lastEpisode", "nextEpisode"}) {
                const auto e = details.value(QLatin1String(field)).toMap();
                const auto date = QDate::fromString(e.value("airDate").toString(), Qt::ISODate);
                if (!date.isValid() || date < today.addDays(-7) || date > today.addDays(60))
                    continue;
                auto row = wanted[i].toMap();
                row.insert("season", e.value("season"));
                row.insert("number", e.value("number"));
                row.insert("episodeTitle", e.value("title"));
                row.insert("airDate", date.toString(Qt::ISODate));
                row.insert("aired", date <= today);
                if (row.value("cover").toString().isEmpty())
                    row.insert("cover", details.value("cover"));
                out.append(row);
            }
        }
        std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value("airDate").toString() < b.toMap().value("airDate").toString();
        });
        return out;
    });
}

QString Shows::pageUrl(const QString &kind, int tmdbId) const {
    if ((kind != QLatin1String("tv") && kind != QLatin1String("movie")) || tmdbId <= 0)
        return {};
    return QStringLiteral("https://www.themoviedb.org/%1/%2").arg(kind).arg(tmdbId);
}

} // namespace sc
