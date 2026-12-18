#include "Tmdb.h"

#include "core/Database.h"
#include "core/Http.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>
#include <cmath>

namespace sc::catalogue::tmdb {

namespace {

const QString kBase = QStringLiteral("https://api.themoviedb.org/3");
const QString kImages = QStringLiteral("https://image.tmdb.org/t/p/");

bool validKind(const QString &kind) { return kind == QLatin1String("tv") || kind == QLatin1String("movie"); }

QString image(const QJsonValue &path, const char *size) {
    const auto p = path.toString();
    return p.startsWith(QLatin1Char('/')) ? kImages + QLatin1String(size) + p : QString();
}

int yearOf(const QString &date) {
    bool ok = false;
    const int year = date.left(4).toInt(&ok);
    return ok && year > 1800 ? year : 0;
}

// TMDB's answer to a path, cached by everything but the key.
QJsonObject get(const QString &apiKey, const QString &path, const QList<QPair<QString, QString>> &params, qint64 ttl) {
    if (apiKey.isEmpty())
        throw Error(QStringLiteral("Shows and movies are not available in this build."), 503);
    QUrlQuery query;
    for (const auto &[k, v] : params)
        query.addQueryItem(k, v);
    const auto cacheKey = QStringLiteral("tmdb:%1?%2").arg(path, query.toString(QUrl::FullyEncoded));
    if (auto cached = Database::cacheGet(cacheKey))
        return QJsonDocument::fromJson(*cached).object();
    query.addQueryItem(QStringLiteral("api_key"), apiKey);
    QUrl url(kBase + path);
    url.setQuery(query);
    Response response;
    try {
        response = Http::get(url, {{"Accept", "application/json"}}, 15000);
    } catch (const Error &) {
        if (auto stale = Database::cacheGet(cacheKey, true))
            return QJsonDocument::fromJson(*stale).object();
        throw;
    }
    if (!response.ok()) {
        if (auto stale = Database::cacheGet(cacheKey, true))
            return QJsonDocument::fromJson(*stale).object();
        throw Error(response.status == 404 ? QStringLiteral("Title not found.")
                                           : QStringLiteral("TMDB is unavailable right now (%1).").arg(response.status),
                    response.status == 404 ? 404 : 502);
    }
    Database::cachePut(cacheKey, response.body, ttl);
    return QJsonDocument::fromJson(response.body).object();
}

} // namespace

QVariantMap titleOf(const QJsonObject &r, const QString &kind) {
    const bool tv = kind == QLatin1String("tv");
    const double vote = r.value("vote_average").toDouble();
    return {{"kind", kind},
            {"tmdbId", r.value("id").toInt()},
            {"title", r.value(tv ? "name" : "title").toString()},
            {"originalTitle", r.value(tv ? "original_name" : "original_title").toString()},
            {"year", yearOf(r.value(tv ? "first_air_date" : "release_date").toString())},
            {"overview", r.value("overview").toString()},
            {"cover", image(r.value("poster_path"), "w342")},
            {"backdrop", image(r.value("backdrop_path"), "w780")},
            {"score", vote > 0 ? int(std::lround(vote * 10)) : 0}};
}

QVariantMap searchOf(const QJsonObject &page, const QString &kind) {
    QVariantList results;
    for (const auto &value : page.value("results").toArray()) {
        const auto r = value.toObject();
        // Trending mixes kinds when asked for "all"; people never belong.
        const auto type = r.value("media_type").toString(kind);
        if (type != kind || r.value("adult").toBool() || r.value("id").toInt() <= 0)
            continue;
        results.append(titleOf(r, kind));
    }
    return {{"results", results}, {"hasNextPage", page.value("page").toInt() < page.value("total_pages").toInt()}};
}

QVariantMap detailsOf(const QJsonObject &o, const QString &kind) {
    auto out = titleOf(o, kind);
    QStringList genres;
    for (const auto &g : o.value("genres").toArray())
        genres.append(g.toObject().value("name").toString());
    out.insert("genres", genres);
    out.insert("status", o.value("status").toString());
    auto imdb = o.value("external_ids").toObject().value("imdb_id").toString();
    if (imdb.isEmpty())
        imdb = o.value("imdb_id").toString();
    out.insert("imdbId", imdb.startsWith(QLatin1String("tt")) ? imdb : QString());
    if (const int tvdb = o.value("external_ids").toObject().value("tvdb_id").toInt(); tvdb > 0)
        out.insert("tvdbId", tvdb);
    int runtime = o.value("runtime").toInt();
    if (!runtime && !o.value("episode_run_time").toArray().isEmpty())
        runtime = o.value("episode_run_time").toArray().first().toInt();
    out.insert("runtime", runtime);
    QVariantList seasons, specials;
    for (const auto &value : o.value("seasons").toArray()) {
        const auto s = value.toObject();
        const int number = s.value("season_number").toInt();
        const QVariantMap season{{"number", number},
                                 {"name", s.value("name").toString()},
                                 {"episodes", s.value("episode_count").toInt()},
                                 {"year", yearOf(s.value("air_date").toString())},
                                 {"cover", image(s.value("poster_path"), "w185")}};
        (number > 0 ? seasons : specials).append(season);
    }
    out.insert("seasons", seasons + specials);
    // TV: the episode airing next and the latest one aired, {season, number,
    // title, airDate (yyyy-MM-dd)}.
    for (const auto &[field, name] : {std::pair{"next_episode_to_air", "nextEpisode"}, std::pair{"last_episode_to_air", "lastEpisode"}}) {
        const auto e = o.value(QLatin1String(field)).toObject();
        if (e.value("air_date").toString().isEmpty() || e.value("episode_number").toInt() <= 0)
            continue;
        out.insert(QLatin1String(name), QVariantMap{{"season", e.value("season_number").toInt()},
                                                    {"number", e.value("episode_number").toInt()},
                                                    {"title", e.value("name").toString()},
                                                    {"airDate", e.value("air_date").toString()}});
    }
    return out;
}

QVariantMap search(const QString &apiKey, const QString &kind, const QString &query, int page) {
    if (!validKind(kind))
        throw Error(QStringLiteral("Unknown kind of title."), 400);
    const auto q = query.simplified().left(100);
    const auto p = QString::number(std::clamp(page, 1, 500));
    if (q.isEmpty())
        return searchOf(get(apiKey, QStringLiteral("/trending/%1/week").arg(kind), {{"page", p}}, 6 * 3600), kind);
    return searchOf(get(apiKey, QStringLiteral("/search/%1").arg(kind),
                        {{"query", q}, {"page", p}, {"include_adult", "false"}}, 24 * 3600), kind);
}

QVariantMap details(const QString &apiKey, const QString &kind, int tmdbId) {
    if (!validKind(kind) || tmdbId <= 0)
        throw Error(QStringLiteral("Title not found."), 404);
    return detailsOf(get(apiKey, QStringLiteral("/%1/%2").arg(kind).arg(tmdbId),
                         {{"append_to_response", "external_ids"}}, 24 * 3600), kind);
}

int seasonInTitle(const QString &title) {
    static const QList<QRegularExpression> patterns{
        QRegularExpression(QStringLiteral(R"(\bseason\s*(\d{1,2})\b)"), QRegularExpression::CaseInsensitiveOption),
        QRegularExpression(QStringLiteral(R"(\b(\d{1,2})(?:st|nd|rd|th)\s+season\b)"), QRegularExpression::CaseInsensitiveOption),
        QRegularExpression(QStringLiteral(R"(\bS(\d{1,2})(?:E\d+)?\b)")),
    };
    for (const auto &pattern : patterns)
        if (const auto match = pattern.match(title); match.hasMatch())
            if (const int n = match.captured(1).toInt(); n > 0)
                return n;
    return 0;
}

QString titleWithoutSeason(const QString &title) {
    static const QRegularExpression pattern(
        QStringLiteral(R"([\s:\-(]*\b(?:season\s*\d{1,2}|\d{1,2}(?:st|nd|rd|th)\s+season|S\d{1,2}(?:E\d+)?)\b\)?\s*$)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto stripped = QString(title).remove(pattern).trimmed();
    return stripped.isEmpty() ? title : stripped;
}

} // namespace sc::catalogue::tmdb
