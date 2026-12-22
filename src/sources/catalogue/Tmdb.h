#pragma once

#include <QJsonObject>
#include <QString>
#include <QVariantMap>

namespace sc::catalogue::tmdb {

// TMDB (themoviedb.org): search and details for TV shows and movies, the
// catalogue behind Shows and Movies in the Shows section. Every call needs
// SCANCORE's API key (SCANCORE_TMDB_API_KEY, passed in by the app). The key
// never becomes part of a cache key. Blocking; worker threads. Answers are
// cached, and stale ones are used when TMDB fails.
//
// `kind` is "tv" or "movie".

// {results: [title], hasNextPage}. An empty query lists the week's trending.
// Kind "all" searches TV and movies together; each title keeps its kind.
QVariantMap search(const QString &apiKey, const QString &kind, const QString &query, int page);
// One of TMDB's lists: "trending" (kind may be "all"), "popular", "top",
// "now" (in cinemas, or on the air this week), "upcoming" (movies), or
// "genre:<id>" (popular in that genre). Same shape as search().
QVariantMap list(const QString &apiKey, const QString &kind, const QString &list, int page);

// One title with its genres, seasons (TV) and external ids:
// {kind, tmdbId, imdbId, title, originalTitle, year, overview, cover,
//  backdrop, genres, status, runtime, score, seasons: [{number, name,
//  episodes, year, cover}], nextEpisode, lastEpisode: {season, number,
//  title, airDate}, cast: [{personId, title, role, cover}], recommendations:
//  [title], rating, trailer (a YouTube address), makers (networks or
//  studios), collection: {id, name}}
QVariantMap details(const QString &apiKey, const QString &kind, int tmdbId);
// A TV season: {number, name, episodes: [{number, title, overview, still,
// airDate, runtime}]}.
QVariantMap season(const QString &apiKey, int tmdbId, int number);
// The title's own logos, transparent pictures of its name: {name, logos:
// [address]}, the ones in `language` first, then English; none in others.
QVariantMap logos(const QString &apiKey, const QString &kind, int tmdbId, const QString &language);
// A film series: {name, parts: [title]}, oldest first.
QVariantMap collection(const QString &apiKey, int collectionId);

// For tests: TMDB's answers in SCANCORE's shape.
// A title: {kind, tmdbId, title, originalTitle, year, overview, cover,
// backdrop, score}.
QVariantMap titleOf(const QJsonObject &result, const QString &kind);
QVariantMap searchOf(const QJsonObject &page, const QString &kind);

// Kids' profiles: lists and search keep to animation, family and kids'
// titles (films rated PG or under), never horror, crime, thrillers or war.
void setFamilyOnly(bool on);
bool familyOnly();
// Whether a raw TMDB result (with genre_ids) is one of those.
bool familySafe(const QJsonObject &result);
QVariantMap detailsOf(const QJsonObject &object, const QString &kind);
QVariantMap seasonOf(const QJsonObject &object);
QVariantMap logosOf(const QJsonObject &object, const QString &language);

// The season a show's title names ("Season 2", "S02", "2nd Season",
// "Part 2" does not count), or 0 when it names none.
int seasonInTitle(const QString &title);

// What `title` adds to `name`, its series' ("Attack on Titan Final Season"
// to "Attack on Titan": "Final Season"); nothing when it is another title.
QString titleRest(const QString &title, const QString &name);

// The title with the season it names taken off ("Frieren Season 2" →
// "Frieren"), for finding the show.
QString titleWithoutSeason(const QString &title);

} // namespace sc::catalogue::tmdb
