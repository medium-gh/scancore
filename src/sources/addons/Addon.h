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
// reached; `fresh`: from the add-on itself or not at all). Blocking; throws
// Error when there is none.
QJsonObject manifest(const servers::Server &server, bool fresh = false);
// The last one there was, without asking; empty when there was none.
QJsonObject keptManifest(const servers::Server &server);

std::unique_ptr<ext::AnimeSource> createSource(const servers::Server &server);

// What the Add-ons page says of one, from its manifest: {id, source, address,
// host, known (there is a manifest), name, version, about, logo, adult,
// streams, subtitles, details, catalogues: [{key, name, type, searches, on}],
// peerToPeer (its streams are nothing SCANCORE plays), needsSetup,
// configurable, setup (its own page for that), usable, hooks (asks to hear
// what is played and saved), events (it may)}.
QVariantMap about(const servers::Server &server, const QJsonObject &manifest);

// The file that plays, by which add-ons tell subtitles for one release from
// those for another (a stream's behaviorHints).
struct Release {
    QString filename;
    double size = 0;
    QString hash;
};

// Subtitles every add-on that offers them has for this film or episode
// ({url, lang, from (its name), addon}, the well-timed groups first). All are asked at the same
// time; `some` gets what there is each time one more has answered. Blocking;
// failures skipped.
QJsonArray subtitles(const QString &type, const QString &videoId, const Release &release = {},
                     const std::function<void(const QJsonArray &)> &some = {});
// How many one add-on has, for its test. Throws when it does not answer.
int subtitlesOf(const servers::Server &server, const QString &type, const QString &videoId);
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
