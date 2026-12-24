#pragma once

#include <QJsonObject>
#include <QList>
#include <QNetworkCookie>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

#include <functional>
#include <optional>

// YouTube Music, built in (the Music mode "YouTube Music"): its home,
// explore, search, albums, artists, playlists, radio, lyrics and playback,
// read from the same API the web app uses, signed out or with the account
// signed in to (setSession). Playback never carries the account.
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

// The account: music.youtube.com's cookies and who they are for. An empty
// cookie is signed out. It is kept on this device (Music) and goes to
// music.youtube.com only.
struct Session {
    QByteArray cookie;
    // The page's own ids: its visitor, a brand channel ("" for the account's
    // own one), and which of the browser's accounts it is.
    QString visitor, channel, user;
};
void setSession(const Session &session);
bool signedIn();
// Whether cookies are a signed-in account's.
bool holdsAccount(const QByteArray &cookie);
// A signed-in page's ids out of its answer to YtmSignIn::script(), without
// the cookie yet; nothing while it is not signed in.
std::optional<Session> pageSession(QString json);
// A Cookie header of the cookies that go to music.youtube.com.
QByteArray cookieHeader(const QList<QNetworkCookie> &cookies);
// What signs a request made at `time` (seconds) with those cookies.
QByteArray signature(const QByteArray &cookie, qint64 time);
// Who is signed in: {name, handle, picture}.
QVariantMap account();

// Signed in: likes a song or takes the like back.
void like(const QString &videoId, bool on);
// Signed in: an album or playlist in or out of the account's library, or an
// artist followed or not. `raw` is the item's.
void keep(const QVariantMap &raw, bool on);
// Signed in: the account's own, the latest first: {songs (liked), items
// (playlists, albums and artists)}.
QVariantMap library();
// Signed in: a song played here is in the account's history too, which its
// Home goes by.
void remember(const QString &videoId);

// Home: {tabs: [{id, title}] (moods), tab, shelves, next}. `params` is a
// mood's id; `continuation` is the `next` of the page before.
QVariantMap home(const QString &params, const QString &continuation);
// A Home out of what is played here, for who isn't signed in: a shelf of
// what goes with each song in `songs` ({title, raw}), what is new from each
// artist in `artists` ({name, id}) and their radios: {shelves}. `so` is
// told as shelves come in; one that fails is left out.
QVariantMap mine(const QVariantList &songs, const QVariantList &artists, const std::function<void(const QVariantMap &)> &so = {});
// Explore: new releases, charts, moods and genres, new videos.
QVariantMap explore();
// The charts of a country ("ZZ" is the whole world's), as a page opened:
// {title, shelves, place, places: [{value, label}]}. (Signed out, Home and
// Explore are of where the connection is, whatever is asked for.)
QVariantMap charts(const QString &country);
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
// A song's lyrics: {found, lines (word by word, as Lyrics.h has them), lrc
// (synced, LRC text), plain, instrumental, source}.
QVariantMap lyrics(const QVariantMap &song, double duration);
// Where a song plays from: {url, headers}.
// `again`: a link that stopped working is not given twice.
QVariantMap stream(const QString &videoId, bool again = false);
// A song's video, looked for among its artists' ones: {id, url}.
QVariantMap video(const QVariantMap &song);

// Parsers, public for the tests: one renderer as a song or an item, or
// null; a section as a shelf (empty when it has nothing to show).
// Which of `videos` is the song's, the official one first: its id or "".
QString videoAmong(const QVariantList &videos, const QVariantMap &song);
QVariantMap itemOf(const QJsonObject &renderer, const QVariantMap &fallback = {});
QVariantMap shelfOf(const QJsonObject &section);
// The LRC title of a music video: "Artist - Song (Official Video)" is "Song".
QString cleanTitle(const QString &title);

} // namespace sc::ytm
