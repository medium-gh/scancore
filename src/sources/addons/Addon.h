#pragma once

#include "sources/servers/Servers.h"

#include <QJsonArray>
#include <QJsonObject>
#include <QString>
#include <QVariantMap>
#include <functional>
#include <memory>

namespace sc::ext {
class AnimeSource;
}

namespace sc::addons {

// HTTP add-ons the reader added by address (Settings → Sources → Your
// servers, kind "addon"): stateless services that answer
// /{resource}/{type}/{id}[/{extra}].json. Nothing is installed or run on
// the device; only their JSON is read. Each is an anime source keyed
// "aniyomi:server-<id>", like Jellyfin, whose links are
//   "meta/<type>/<id>"            a film or show (its catalogue entry),
//   "season/<type>/<id>/<n>"      one season of a show,
//   "ep/<type>/<videoId>"         a film or episode to play,
// ids percent-encoded. Shows and films found by id (byIds) need no title
// matching: IMDb "tt…", "tt…:S:E" for episodes, "kitsu:ID[:EP]" for anime.

// The add-on's address without "/manifest.json" (stremio:// read as https).
// What follows a "?" stays: it belongs to every address of the add-on.
QString baseUrl(const QString &address);
// One of its addresses: `path` ("/manifest.json") goes before the "?".
QString under(const QString &base, const QString &path);

// Its manifest, kept for a few hours (the last one when it cannot be
// reached). Blocking; throws Error when there is none at all.
QJsonObject manifest(const servers::Server &server, bool fresh = false);

std::unique_ptr<ext::AnimeSource> createSource(const servers::Server &server);

// For Settings: {ok, addon, name, hooks (asks for player or library
// events), configurable}. Throws when it cannot be used (unreachable, only
// peer-to-peer streams, still to be set up). Blocking.
QVariantMap test(const servers::Server &server);

// The file that plays, by which add-ons tell subtitles for one release from
// those for another (a stream's behaviorHints).
struct Release {
    QString filename;
    double size = 0;
    QString hash;
};

// Subtitles every add-on that offers them has for this film or episode
// ({url, lang, addon}, the well-timed groups first). All are asked at the same
// time; `some` gets what there is each time one more has answered. Blocking;
// failures skipped.
QJsonArray subtitles(const QString &type, const QString &videoId, const Release &release = {},
                     const std::function<void(const QJsonArray &)> &some = {});
// Those for the video picked of an add-on's episode, `video` as
// Anime::videos gives it. Nothing for other sources.
QJsonArray subtitlesFor(const QString &sourceKey, const QString &episodeUrl, const QVariantMap &video,
                        const std::function<void(const QJsonArray &)> &some = {});
// The video with them after its own.
QVariantMap withSubtitles(const QString &sourceKey, const QString &episodeUrl, QVariantMap video);

// Player ("start", "pause", "stop") and library ("libraryAdd",
// "libraryRemove", "watched", "unwatched") events, sent only to add-ons the
// reader allowed to have them and that ask for them. `sourceKey` and
// `url` as the source gives them; other sources are ignored. Blocking;
// failures are only logged.
void playerEvent(const QString &sourceKey, const QString &episodeUrl, const QString &action, double seconds, double duration);
void libraryEvent(const QString &sourceKey, const QString &seriesUrl, const QString &action, const QString &episodeUrl = {});

} // namespace sc::addons
