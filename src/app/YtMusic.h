#pragma once

#include <QJsonObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// YouTube Music, built in (the Music mode "YouTube Music"): its home,
// explore, search, albums, artists, playlists, radio, lyrics and playback,
// read from the same API the web app uses, signed out.
//
// Every call blocks: run it on a worker thread (Task::run).
//
// A song is the shape Music uses for every source's songs ({id, title,
// artists, album, cover, duration, source: ":ytm", raw: {videoId}}) with
// artistLinks [{name, id}], albumId and video (a music video rather than
// the song's own audio). Anything else that opens is an item: {kind:
// album | single | playlist | artist | mood | mix, id, title, subtitle,
// cover, wide, round, color, source, raw: {browseId, params, playlistId}}.
// A shelf is {title, subtitle, kind: songs | items | categories, items,
// wide, more (an item to open for all of it)}.
namespace sc::ytm {

inline const QString Key = QStringLiteral(":ytm");
inline const QString Name = QStringLiteral("YouTube Music");

// Home: {tabs: [{id, title}] (moods), tab, shelves, next}. `params` is a
// mood's id; `continuation` is the `next` of the page before.
QVariantMap home(const QString &params, const QString &continuation);
// Explore: new releases, charts, moods and genres, new videos.
QVariantMap explore();
// An album, artist, playlist, mood or list opened: {kind, title, subtitle,
// second, description, cover, banner, artistLinks, subscribers, songs,
// songsTitle, songsMore, shelves, next, radio, save}. With a continuation,
// the next part of its songs: {songs, shelves, next}.
QVariantMap open(const QVariantMap &raw, const QString &continuation);
// A search: {top (an item or song, or null), shelves, filters: [{id,
// title}], filter, songs, items, next}. A filter shows one kind as a list.
QVariantMap search(const QString &query, const QString &filter, const QString &continuation);
// As you type: {queries: [text], items: [song or item]}.
QVariantMap suggest(const QString &query);
// A radio: from a song (raw.videoId), or a playlist or artist mix
// (raw.playlistId, raw.params): {songs, next}.
QVariantMap radio(const QVariantMap &raw, const QString &continuation);
// What goes with a song: {shelves}.
QVariantMap related(const QString &videoId);
// A song's lyrics: {found, lrc (synced, LRC text), plain, instrumental, source}.
QVariantMap lyrics(const QVariantMap &song, double duration);
// Where a song plays from: {url, headers}.
// `again`: a link that stopped working is not given twice.
QVariantMap stream(const QString &videoId, bool again = false);

// Parsers, public for the tests: one renderer as a song or an item, or
// null; a section as a shelf (empty when it has nothing to show).
QVariantMap itemOf(const QJsonObject &renderer, const QVariantMap &fallback = {});
QVariantMap shelfOf(const QJsonObject &section);
// The LRC title of a music video: "Artist - Song (Official Video)" is "Song".
QString cleanTitle(const QString &title);

} // namespace sc::ytm
