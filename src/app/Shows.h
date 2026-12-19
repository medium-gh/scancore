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
    // The title's page on TMDB.
    Q_INVOKABLE QString pageUrl(const QString &kind, int tmdbId) const;
};

} // namespace sc
