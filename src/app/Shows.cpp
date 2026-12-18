#include "Shows.h"

#include "sources/catalogue/Tmdb.h"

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

Task *Shows::details(const QString &kind, int tmdbId) {
    return Task::run([kind, tmdbId]() -> QVariant { return catalogue::tmdb::details(kKey, kind, tmdbId); });
}

QString Shows::pageUrl(const QString &kind, int tmdbId) const {
    if ((kind != QLatin1String("tv") && kind != QLatin1String("movie")) || tmdbId <= 0)
        return {};
    return QStringLiteral("https://www.themoviedb.org/%1/%2").arg(kind).arg(tmdbId);
}

} // namespace sc
