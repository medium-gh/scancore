#pragma once

#include "core/Task.h"

#include <QObject>
#include <QQmlEngine>

namespace sc {

// TV shows and movies for the Shows section, from TMDB (see
// sources/catalogue/Tmdb.h). Hidden in builds without SCANCORE_TMDB_API_KEY.
// `kind` is "tv" or "movie".
class Shows : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available CONSTANT)

public:
    explicit Shows(QObject *parent = nullptr) : QObject(parent) {}

    bool available() const;

    // {results: [{kind, tmdbId, title, originalTitle, year, overview,
    // cover, backdrop, score}], hasNextPage}. No query: the week's trending.
    // Kind "all": TV and movies together.
    Q_INVOKABLE sc::Task *search(const QString &kind, const QString &query, int page = 1);
    // One of TMDB's lists (Tmdb.h list()), same shape as search().
    Q_INVOKABLE sc::Task *list(const QString &kind, const QString &list, int page = 1);
    // One title with genres, seasons and its IMDb id (Tmdb.h).
    Q_INVOKABLE sc::Task *details(const QString &kind, int tmdbId);
    // Saved shows' episodes airing soon or aired this past week, by air
    // date: each of `shows` ({tmdbId, ...}) as given, with season, number,
    // episodeTitle, airDate and aired.
    Q_INVOKABLE sc::Task *upcoming(const QVariantList &shows);
    // A TV season's episodes and a film series (Tmdb.h).
    Q_INVOKABLE sc::Task *season(int tmdbId, int number);
    Q_INVOKABLE sc::Task *collection(int collectionId);
    // A show's or film's own logo (its name as a transparent picture), in
    // the reader's language or English: {url, width, height, left, top,
    // across, down, light, rest}: the picture, the part of it drawn on, how
    // light that is (0 to 1), and what the title adds to it ("Season 2"). Empty when it has none that
    // reads on a dark picture. `of` is {kind, tmdbId}, {anilistId, title},
    // or {kind, title, externalIds}. knownLogo() has the ones asked for
    // before, at once (`old`: due to be asked for again); an empty map with
    // `none` when there is none.
    Q_INVOKABLE sc::Task *logo(const QVariantMap &of);
    Q_INVOKABLE QVariantMap knownLogo(const QVariantMap &of) const;
    // Those of the titles likely to be opened next, one after another in the
    // background, so they are there with the page. Not on mobile data.
    Q_INVOKABLE void keepLogos(const QVariantList &of);
    // The title's page on TMDB.
    Q_INVOKABLE QString pageUrl(const QString &kind, int tmdbId) const;
};

} // namespace sc
