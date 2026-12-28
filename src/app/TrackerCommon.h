#pragma once

#include "TrackerRules.h"

#include <QJsonObject>
#include <QStringList>
#include <QVariantMap>

#include <functional>
#include <optional>

// Shared by Trackers.cpp (AniList, MyAnimeList, Comick) and
// MoreTrackers.cpp (Kitsu, MangaUpdates, Shikimori, Bangumi, Simkl).
namespace sc::tracking {

// {seriesId: {service: {id, title}}}
QVariantMap allLinks();
// Ids are numbers on most services, and short text on Comick.
bool hasId(const QVariant &id);
void saveLink(const QString &seriesId, const QString &service, const QVariant &id, const QString &title);
void saveMiss(const QString &seriesId, const QString &service, bool missed);
bool missedRecently(const QString &seriesId, const QString &service);
// Whether finishing something of the series is told to `service`: with
// everything (Settings → Connections), or only when linked by hand or
// already ("linked"), or never ("none"); not where the reader took its link
// away.
bool told(const QString &seriesId, const QString &service);
QJsonObject seriesExtra(const QString &seriesId);
QStringList lookupTitles(const QString &seriesId, const QString &title);
QVariantMap exactMatch(const QVariantList &candidates, const QString &title);
QVariantMap matchByTitles(const std::function<QVariantList(const QString &)> &search, const QStringList &names);
// The series' AniList entry when SCANCORE knows it, or 0.
int anilistIdOf(const QString &seriesId);
// AniList titles: [{id, idMal, title, titles, detail, cover, total}].
QVariantList anilistSearch(const QString &media, const QString &title);
// How far the series is: the highest chapter or episode number finished.
int progressOf(const QString &seriesId);
// What a tracker sees a series as: its section ("comic", "novel", "anime"),
// or "show" or "movie" for a title of the Shows section that its source or
// the TV catalogue marked so. Those go to TV and movie trackers only.
QString mediaOf(const QString &seriesId, const QString &media);
// The season a show's series is (its source's, else the one its title
// names), 1 when nothing says.
int seasonOf(const QString &seriesId, const QString &title);

// A service added in 2.3.0. search() gives [{id, title, titles, detail,
// cover, total}] like the others; push() moves the entry on the signed-in
// account forward to `progress` (nothing when it is already there).
struct Service {
    QString key;
    QString label;
    QStringList media;
    std::function<bool()> available;
    std::function<QVariantList(const QString &media, const QString &title)> search;
    std::function<void(const QVariant &id, const QString &media, int progress, int season)> push;
    // The reader's own server (Komga, Kavita): signed in with the server
    // itself (Settings → Sources → Your servers), not here.
    bool own = false;
    // Finds the entry straight from ids the series carries (IMDb, TMDB),
    // before any search by title. Optional; an invalid id when it has none.
    std::function<QVariant(const QJsonObject &extra, const QString &media)> lookup;
    // How far the account is with the entries `ids` of one media; an entry it
    // does not have is left out. Optional.
    std::function<Standings(const QStringList &ids, const QString &media)> standings;
    // The reader's score, 1 to 10 (0 takes it away), for an entry on the
    // account; false when the account does not have the entry. Optional.
    std::function<bool(const QVariant &id, const QString &media, int score)> rate;
};
const QList<Service> &services();
// services() and one for each of the reader's Komga and Kavita servers
// ("server-<id>").
QList<Service> allServices();
std::optional<Service> service(const QString &key);

// Signs in and stores the account; returns {name}. Blocking.
QVariantMap passwordSignIn(const QString &service, const QString &user, const QString &password);
QVariantMap tokenSignIn(const QString &service, const QString &token);
// Shikimori: the code its sign-in page came back with.
QVariantMap shikimoriCode(const QString &code, const QString &redirect);
QString shikimoriAuthorizeUrl(const QString &redirect, const QString &state);
// MangaBaka: browser sign-in (PKCE) when SCANCORE has a client id, else a
// pasted token.
bool mangabakaOAuth();
QString mangabakaAuthorizeUrl(const QString &redirect, const QString &state, const QString &challenge);
QVariantMap mangabakaCode(const QString &code, const QString &redirect, const QString &verifier);
// Simkl: a code to enter on simkl.com/pin, then waits for it (polls).
QVariantMap simklPin();
QVariantMap simklWait(const QString &userCode, int seconds, int interval);

// Simkl, when connected: what is playing ("start", "pause" or "stop" at
// `percent` of episode `episode`), found by the ids the series carries.
// Blocking; failures are only logged.
void simklScrobble(const QString &seriesId, const QString &action, double percent, int episode);
// Simkl, when connected: episodes and films marked watched there since the
// last pull are marked here too, for library series it can match. Cheap
// when nothing changed (one small request). Blocking. Returns the number of
// series changed.
int simklPull();

// Progress made elsewhere, for the library's linked series (Settings →
// Connections): where a tracker is ahead since the last look, the chapters
// or episodes up to there are finished here too. Returns how many series
// changed. `refused` hears of a service that signed SCANCORE out. Blocking.
int pullProgress(const std::function<void(const QString &service, const QString &label)> &refused);
// SCANCORE told the service of this progress itself: nothing to bring back.
void sawProgress(const QString &seriesId, const QString &service, int progress);

// The connected MangaBaka account's library: [{id, title, titles, cover,
// media ("comic" or "novel"), state, progress, anilist, mal, updatedAt}].
// Blocking.
QVariantList mangabakaLibrary();

// Moves the series forward on one of these services, matching it by title
// the first time. Throws Error (401 when the service signed SCANCORE out).
void update(const Service &service, const QString &seriesId, const QString &media, const QString &title, int progress);

} // namespace sc::tracking
