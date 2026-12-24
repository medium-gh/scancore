#include "Tmdb.h"

#include "core/Database.h"
#include "core/Http.h"
#include "core/KeptAnswers.h"
#include "core/Parallel.h"

#include <QObject>
#include <QDate>
#include <QJsonArray>
#include <QLocale>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>
#include <atomic>
#include <cmath>

namespace sc::catalogue::tmdb {

namespace {

const QString kBase = QStringLiteral("https://api.themoviedb.org/3");
const QString kImages = QStringLiteral("https://image.tmdb.org/t/p/");

bool validKind(const QString &kind) { return kind == QLatin1String("tv") || kind == QLatin1String("movie"); }
bool validListKind(const QString &kind) { return validKind(kind) || kind == QLatin1String("all"); }

QString image(const QJsonValue &path, const char *size) {
    const auto p = path.toString();
    return p.startsWith(QLatin1Char('/')) ? kImages + QLatin1String(size) + p : QString();
}

int yearOf(const QString &date) {
    bool ok = false;
    const int year = date.left(4).toInt(&ok);
    return ok && year > 1800 ? year : 0;
}

// The reader's country (age ratings), else the US.
QString region() {
    const auto code = QLocale::territoryToCode(QLocale::system().territory());
    return code.size() == 2 ? code : QStringLiteral("US");
}

// TMDB's answer to a path, cached by everything but the key.
QJsonObject get(const QString &apiKey, const QString &path, const QList<QPair<QString, QString>> &params, qint64 ttl) {
    if (apiKey.isEmpty())
        throw Error(QObject::tr("Shows and movies are not available in this build."), 503);
    QUrlQuery query;
    for (const auto &[k, v] : params)
        query.addQueryItem(k, v);
    const auto cacheKey = QStringLiteral("tmdb:%1?%2").arg(path, query.toString(QUrl::FullyEncoded));
    if (auto cached = keptAnswer(cacheKey))
        return QJsonDocument::fromJson(*cached).object();
    query.addQueryItem(QStringLiteral("api_key"), apiKey);
    QUrl url(kBase + path);
    url.setQuery(query);
    Http::expectPictures(QStringLiteral("image.tmdb.org"));
    Response response;
    try {
        response = Http::get(url, {{"Accept", "application/json"}}, 15000, true);
    } catch (const Error &) {
        if (auto stale = Database::cacheGet(cacheKey, true))
            return QJsonDocument::fromJson(*stale).object();
        throw;
    }
    if (!response.ok()) {
        if (auto stale = Database::cacheGet(cacheKey, true))
            return QJsonDocument::fromJson(*stale).object();
        throw Error(response.status == 404 ? QStringLiteral("Title not found.")
                                           : QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("TMDB")).arg(response.status),
                    response.status == 404 ? 404 : 502);
    }
    Database::cachePut(cacheKey, response.body, ttl);
    return QJsonDocument::fromJson(response.body).object();
}

} // namespace

namespace {
std::atomic_bool g_family{false};
} // namespace

void setFamilyOnly(bool on) { g_family = on; }
bool familyOnly() { return g_family; }

bool familySafe(const QJsonObject &result) {
    // Animation, family, kids; horror, crime, thriller, war (and TV's war and
    // politics), news, talk, soap.
    static const QList<int> family{16, 10751, 10762};
    static const QList<int> kept{27, 80, 53, 10752, 10768, 10763, 10767, 10766};
    bool any = false;
    for (const auto &g : result.value("genre_ids").toArray()) {
        const int id = g.toInt();
        if (kept.contains(id))
            return false;
        any = any || family.contains(id);
    }
    return any;
}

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
        // Trending and search mix kinds when asked for "all"; people never
        // belong.
        const auto type = r.value("media_type").toString(kind);
        if ((kind == QLatin1String("all") ? !validKind(type) : type != kind) || r.value("adult").toBool()
            || r.value("id").toInt() <= 0 || (g_family && !familySafe(r)))
            continue;
        results.append(titleOf(r, type));
    }
    return {{"results", results}, {"hasNextPage", page.value("page").toInt() < page.value("total_pages").toInt()}};
}

QVariantMap detailsOf(const QJsonObject &o, const QString &kind) {
    auto out = titleOf(o, kind);
    // Across its own page.
    out.insert("coverLarge", image(o.value("poster_path"), "w780"));
    out.insert("banner", image(o.value("backdrop_path"), "w1280"));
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
    const bool tv = kind == QLatin1String("tv");
    // The cast: a show's across its seasons, a film's own.
    QVariantList cast;
    for (const auto &value : o.value(tv ? "aggregate_credits" : "credits").toObject().value("cast").toArray()) {
        const auto c = value.toObject();
        auto role = c.value("character").toString();
        if (tv && role.isEmpty() && !c.value("roles").toArray().isEmpty())
            role = c.value("roles").toArray().first().toObject().value("character").toString();
        cast.append(QVariantMap{{"personId", c.value("id").toInt()}, {"title", c.value("name").toString()},
                                {"role", role}, {"cover", image(c.value("profile_path"), "w185")}});
        if (cast.size() >= 20)
            break;
    }
    out.insert("cast", cast);
    QVariantList recommended;
    for (const auto &value : o.value("recommendations").toObject().value("results").toArray()) {
        const auto r = value.toObject();
        if (r.value("adult").toBool() || r.value("id").toInt() <= 0)
            continue;
        recommended.append(titleOf(r, kind));
        if (recommended.size() >= 20)
            break;
    }
    out.insert("recommendations", recommended);
    // The age rating where the reader is, else the US one.
    QString rating;
    for (const auto &wanted : {region(), QStringLiteral("US")}) {
        for (const auto &value : o.value(tv ? "content_ratings" : "release_dates").toObject().value("results").toArray()) {
            const auto r = value.toObject();
            if (r.value("iso_3166_1").toString() != wanted)
                continue;
            if (tv)
                rating = r.value("rating").toString();
            else
                for (const auto &d : r.value("release_dates").toArray())
                    if (rating.isEmpty())
                        rating = d.toObject().value("certification").toString();
        }
        if (!rating.isEmpty())
            break;
    }
    if (!rating.isEmpty())
        out.insert("rating", rating);
    // An official YouTube trailer first, then any trailer or teaser.
    QString trailer;
    for (int pass = 0; pass < 2 && trailer.isEmpty(); ++pass)
        for (const auto &value : o.value("videos").toObject().value("results").toArray()) {
            const auto v = value.toObject();
            const auto type = v.value("type").toString();
            if (v.value("site").toString() != QLatin1String("YouTube") || v.value("key").toString().isEmpty())
                continue;
            if (pass == 0 ? (type == QLatin1String("Trailer") && v.value("official").toBool())
                          : (type == QLatin1String("Trailer") || type == QLatin1String("Teaser"))) {
                trailer = v.value("key").toString();
                break;
            }
        }
    if (!trailer.isEmpty())
        out.insert("trailer", QStringLiteral("https://www.youtube.com/watch?v=") + trailer);
    QStringList makers;
    for (const auto &value : o.value(tv ? "networks" : "production_companies").toArray())
        if (makers.size() < 3)
            makers.append(value.toObject().value("name").toString());
    makers.removeAll(QString());
    out.insert("makers", makers);
    if (const auto c = o.value("belongs_to_collection").toObject(); c.value("id").toInt() > 0)
        out.insert("collection", QVariantMap{{"id", c.value("id").toInt()}, {"name", c.value("name").toString()}});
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

// Films and series by turns.
static QVariantMap byTurns(const QVariantMap &films, const QVariantMap &series) {
    const auto a = films.value("results").toList(), b = series.value("results").toList();
    QVariantList mixed;
    for (qsizetype i = 0; i < std::max(a.size(), b.size()); ++i) {
        if (i < b.size())
            mixed.append(b[i]);
        if (i < a.size())
            mixed.append(a[i]);
    }
    return {{"results", mixed}, {"hasNextPage", films.value("hasNextPage").toBool() || series.value("hasNextPage").toBool()}};
}

// A kids' profile's lists: TMDB's discover kept to family titles.
static QVariantMap familyList(const QString &apiKey, const QString &kind, const QString &list, int page) {
    if (kind == QLatin1String("all"))
        return byTurns(familyList(apiKey, QStringLiteral("movie"), list, page), familyList(apiKey, QStringLiteral("tv"), list, page));
    if (!validKind(kind))
        throw Error(QStringLiteral("Unknown kind of title."), 400);
    const bool tv = kind == QLatin1String("tv");
    int genre = 0;
    if (list.startsWith(QLatin1String("genre:"))) {
        bool ok = false;
        genre = list.mid(6).toInt(&ok);
        if (!ok || genre <= 0)
            throw Error(QStringLiteral("Unknown list."), 400);
    }
    const auto today = QDate::currentDate().toString(Qt::ISODate);
    QList<QPair<QString, QString>> params{
        qMakePair(QStringLiteral("page"), QString::number(std::clamp(page, 1, 500))),
        qMakePair(QStringLiteral("include_adult"), QStringLiteral("false")),
        qMakePair(QStringLiteral("with_genres"), genre > 0 ? QString::number(genre) : tv ? QStringLiteral("10762|10751|16") : QStringLiteral("16|10751")),
        qMakePair(QStringLiteral("without_genres"), tv ? QStringLiteral("27,80,10768,10763,10767,10766") : QStringLiteral("27,80,53,10752"))};
    if (!tv) {
        params.append(qMakePair(QStringLiteral("certification_country"), QStringLiteral("US")));
        params.append(qMakePair(QStringLiteral("certification.lte"), QStringLiteral("PG")));
    }
    const auto dateKey = tv ? QStringLiteral("first_air_date") : QStringLiteral("primary_release_date");
    if (list == QLatin1String("top")) {
        params.append(qMakePair(QStringLiteral("sort_by"), QStringLiteral("vote_average.desc")));
        params.append(qMakePair(QStringLiteral("vote_count.gte"), QStringLiteral("200")));
    } else if (list == QLatin1String("now")) {
        params.append(qMakePair(QStringLiteral("sort_by"), dateKey + QStringLiteral(".desc")));
        params.append(qMakePair(dateKey + QStringLiteral(".lte"), today));
        params.append(qMakePair(QStringLiteral("vote_count.gte"), QStringLiteral("20")));
    } else if (list == QLatin1String("upcoming")) {
        params.append(qMakePair(QStringLiteral("sort_by"), QStringLiteral("popularity.desc")));
        params.append(qMakePair(dateKey + QStringLiteral(".gte"), today));
    } else {
        params.append(qMakePair(QStringLiteral("sort_by"), QStringLiteral("popularity.desc")));
        params.append(qMakePair(QStringLiteral("vote_count.gte"), QStringLiteral("50")));
    }
    return searchOf(get(apiKey, QStringLiteral("/discover/%1").arg(kind), params, 6 * 3600), kind);
}

QVariantMap search(const QString &apiKey, const QString &kind, const QString &query, int page) {
    if (!validListKind(kind))
        throw Error(QStringLiteral("Unknown kind of title."), 400);
    const auto q = query.simplified().left(100);
    const auto p = QString::number(std::clamp(page, 1, 500));
    if (q.isEmpty() && g_family)
        return familyList(apiKey, kind, QStringLiteral("popular"), page);
    if (q.isEmpty())
        return searchOf(get(apiKey, QStringLiteral("/trending/%1/week").arg(kind), {{"page", p}}, 6 * 3600), kind);
    return searchOf(get(apiKey, QStringLiteral("/search/%1").arg(kind == QLatin1String("all") ? QStringLiteral("multi") : kind),
                        {{"query", q}, {"page", p}, {"include_adult", "false"}}, 24 * 3600), kind);
}

QVariantMap list(const QString &apiKey, const QString &kind, const QString &list, int page) {
    if (g_family)
        return familyList(apiKey, kind, list, page);
    if (list == QLatin1String("trending"))
        return search(apiKey, kind, QString(), page);
    if (kind == QLatin1String("all") && (list == QLatin1String("popular") || list == QLatin1String("top"))) {
        const auto of = [&](const char *each) { return [apiKey, list, page, each] { return tmdb::list(apiKey, QString::fromLatin1(each), list, page); }; };
        const auto both = parallel<QVariantMap>({of("movie"), of("tv")});
        if (!both[0].ok() && !both[1].ok())
            throw Error(both[0].error, both[0].status);
        return byTurns(both[0].ok() ? *both[0].value : QVariantMap(), both[1].ok() ? *both[1].value : QVariantMap());
    }
    if (!validKind(kind))
        throw Error(QStringLiteral("Unknown kind of title."), 400);
    const bool tv = kind == QLatin1String("tv");
    const auto p = QString::number(std::clamp(page, 1, 500));
    QString path;
    QList<QPair<QString, QString>> params{{"page", p}};
    // TV's own popular list is mostly news, talk and soaps; discover
    // without them reads like a streaming service's.
    if (list == QLatin1String("popular") && tv) {
        path = QStringLiteral("/discover/tv");
        params += {{"sort_by", "popularity.desc"}, {"without_genres", "10763,10767,10766"},
                   {"vote_count.gte", "100"}, {"include_adult", "false"}};
    } else if (list == QLatin1String("popular"))
        path = QStringLiteral("/%1/popular").arg(kind);
    else if (list == QLatin1String("top"))
        path = QStringLiteral("/%1/top_rated").arg(kind);
    else if (list == QLatin1String("now"))
        path = tv ? QStringLiteral("/tv/on_the_air") : QStringLiteral("/movie/now_playing");
    else if (list == QLatin1String("upcoming") && !tv)
        path = QStringLiteral("/movie/upcoming");
    else if (list.startsWith(QLatin1String("genre:"))) {
        bool ok = false;
        const int genre = list.mid(6).toInt(&ok);
        if (!ok || genre <= 0)
            throw Error(QStringLiteral("Unknown list."), 400);
        path = QStringLiteral("/discover/%1").arg(kind);
        params += {{"with_genres", QString::number(genre)}, {"sort_by", "popularity.desc"},
                   {"include_adult", "false"}, {"vote_count.gte", "50"}};
        if (tv)
            params.append(qMakePair(QStringLiteral("without_genres"), QStringLiteral("10763,10767,10766")));
    } else
        throw Error(QStringLiteral("Unknown list."), 400);
    if (!tv && (list == QLatin1String("now") || list == QLatin1String("upcoming")))
        params.append(qMakePair(QStringLiteral("region"), region()));
    return searchOf(get(apiKey, path, params, 6 * 3600), kind);
}

QVariantMap details(const QString &apiKey, const QString &kind, int tmdbId) {
    if (!validKind(kind) || tmdbId <= 0)
        throw Error(QStringLiteral("Title not found."), 404);
    const auto extra = kind == QLatin1String("tv") ? QStringLiteral("external_ids,aggregate_credits,recommendations,content_ratings,videos")
                                                   : QStringLiteral("external_ids,credits,recommendations,release_dates,videos");
    return detailsOf(get(apiKey, QStringLiteral("/%1/%2").arg(kind).arg(tmdbId), {{"append_to_response", extra}}, 24 * 3600), kind);
}

QString titleRest(const QString &title, const QString &name) {
    const auto plain = [](QChar c) -> QString {
        QString out;
        for (const auto part : QString(c).normalized(QString::NormalizationForm_KD))
            if (part.isLetterOrNumber())
                out += part.toLower();
        return out;
    };
    QString wanted;
    for (const auto c : name)
        wanted += plain(c);
    if (wanted.isEmpty())
        return {};
    qsizetype at = 0, i = 0;
    for (; i < title.size() && at < wanted.size(); ++i) {
        const auto part = plain(title.at(i));
        if (!QStringView(wanted).mid(at).startsWith(part))
            return {};
        at += part.size();
    }
    // The name ends inside a word of the title ("Fate" in "Fatekeeper").
    if (at < wanted.size() || (i < title.size() && title.at(i).isLetterOrNumber()))
        return {};
    auto rest = title.mid(i);
    while (!rest.isEmpty() && !rest.at(0).isLetterOrNumber() && rest.at(0) != QLatin1Char('('))
        rest.remove(0, 1);
    return rest.trimmed();
}

QVariantMap logosOf(const QJsonObject &o, const QString &language) {
    struct Logo {
        QString path;
        double vote;
        int width;
        bool own;
    };
    QList<Logo> found;
    for (const auto &value : o.value("images").toObject().value("logos").toArray()) {
        const auto l = value.toObject();
        const auto said = l.value("iso_639_1").toString();
        const auto path = l.value("file_path").toString();
        if (!path.startsWith(QLatin1Char('/')) || (said != QLatin1String("en") && said != language))
            continue;
        found.append({path, l.value("vote_average").toDouble(), l.value("width").toInt(), said == language});
    }
    std::stable_sort(found.begin(), found.end(), [](const Logo &a, const Logo &b) { return a.own != b.own ? a.own : a.vote > b.vote; });
    QStringList urls;
    for (auto &l : found) {
        // Drawings are served as pictures too, under the same name.
        const bool drawing = l.path.endsWith(QLatin1String(".svg"), Qt::CaseInsensitive);
        if (drawing)
            l.path.replace(l.path.size() - 3, 3, QStringLiteral("png"));
        urls.append(image(l.path, drawing || l.width > 1600 ? "w500" : "original"));
    }
    // An upright picture with no name on it (the logo stands on it).
    QString tall;
    double liked = -1;
    for (const auto &value : o.value("images").toObject().value("posters").toArray()) {
        const auto p = value.toObject();
        if (!p.value("iso_639_1").toString().isEmpty() || p.value("width").toInt() < 700)
            continue;
        // (One vote says little.)
        const double votes = p.value("vote_count").toDouble(), vote = p.value("vote_average").toDouble() * votes / (votes + 3);
        if (vote > liked) {
            liked = vote;
            tall = image(p.value("file_path"), "w780");
        }
    }
    return {{"name", o.value("name").toString(o.value("title").toString())}, {"logos", urls},
            {"wide", image(o.value("backdrop_path"), "w1280")}, {"tall", tall}};
}

QVariantMap logos(const QString &apiKey, const QString &kind, int tmdbId, const QString &language) {
    if (!validKind(kind) || tmdbId <= 0)
        throw Error(QStringLiteral("Title not found."), 404);
    const auto languages = language.isEmpty() || language == QLatin1String("en") ? QStringLiteral("en,null") : language + QStringLiteral(",en,null");
    return logosOf(get(apiKey, QStringLiteral("/%1/%2").arg(kind).arg(tmdbId),
                       {{"append_to_response", "images"}, {"include_image_language", languages}}, 24 * 3600), language);
}

QVariantMap seasonOf(const QJsonObject &o) {
    QVariantList episodes;
    for (const auto &value : o.value("episodes").toArray()) {
        const auto e = value.toObject();
        episodes.append(QVariantMap{{"number", e.value("episode_number").toInt()},
                                    {"title", e.value("name").toString()},
                                    {"overview", e.value("overview").toString()},
                                    {"still", image(e.value("still_path"), "w300")},
                                    {"airDate", e.value("air_date").toString()},
                                    {"runtime", e.value("runtime").toInt()}});
    }
    return {{"number", o.value("season_number").toInt()}, {"name", o.value("name").toString()}, {"episodes", episodes}};
}

QVariantMap season(const QString &apiKey, int tmdbId, int number) {
    if (tmdbId <= 0 || number < 0)
        throw Error(QStringLiteral("Season not found."), 404);
    return seasonOf(get(apiKey, QStringLiteral("/tv/%1/season/%2").arg(tmdbId).arg(number), {}, 24 * 3600));
}

QVariantMap collection(const QString &apiKey, int collectionId) {
    if (collectionId <= 0)
        throw Error(QStringLiteral("Collection not found."), 404);
    const auto o = get(apiKey, QStringLiteral("/collection/%1").arg(collectionId), {}, 7 * 24 * 3600);
    QVariantList parts;
    for (const auto &value : o.value("parts").toArray())
        parts.append(titleOf(value.toObject(), QStringLiteral("movie")));
    std::stable_sort(parts.begin(), parts.end(), [](const QVariant &a, const QVariant &b) {
        const int x = a.toMap().value("year").toInt(), y = b.toMap().value("year").toInt();
        return (x ? x : 9999) < (y ? y : 9999);
    });
    return {{"name", o.value("name").toString()}, {"parts", parts}};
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
