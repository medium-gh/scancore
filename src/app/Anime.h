#pragma once

#include "core/Task.h"

#include <QJsonObject>
#include <QObject>
#include <QQmlEngine>

namespace sc {

// AniList metadata, ani.zip episode details, AniSkip ranges, ReAnime
// player links, and anime from Aniyomi extensions. AniList series are
// stored as "anime:anilist:<id>"; an extension's anime as
// "anime:aniyomi:<id>:<link>" (Library::idFor).
class Anime : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool webPlayerAvailable READ webPlayerAvailable CONSTANT)
    Q_PROPERTY(bool nativePlayerAvailable READ nativePlayerAvailable CONSTANT)
    // Which embedded browser shows the player: "system" (the platform's own
    // web view: Android WebView, WebView2 on Windows, WKWebView on macOS),
    // "webengine" (Qt WebEngine) or "" when there is none.
    Q_PROPERTY(QString playerEngine READ playerEngine CONSTANT)

public:
    explicit Anime(QObject *parent = nullptr) : QObject(parent) {}

    // An extension anime's episodes as library units (worker threads; for
    // restoring backups). Throws when its source is missing or off.
    static QVariantList fetchUnits(const QString &url);

    // SCANCORE's MyAnimeList client id (empty in builds without one).
    static QString malClientId();

    // AniList's covers for these anime as they are now (worker threads):
    // {id: cover}. A replaced cover gets a new address and the old one
    // stops working.
    static QHash<int, QString> currentCovers(const QList<int> &ids);
    // How many episodes of these anime have aired, by AniList (worker
    // threads): {id: episodes}; those AniList did not answer for are left out.
    static QHash<int, int> airedEpisodes(const QList<int> &ids);
    // An AniList anime's ids elsewhere (ani.zip): {anilist, mal, kitsu, imdb,
    // tmdb, tvdb, tvdbSeason, episodes}. Blocking; cached.
    static QJsonObject idsOf(int anilistId);
    // What was watched of a source's show, by AniList's titles in its list, as
    // its page was last kept. Blocking.
    struct Watched {
        QHash<int, int> titles; // {AniList id: its highest episode watched}
        QList<int> latest;      // those begun, the one watched last first
        int match = 0;          // the title the show is taken for
        bool sure = false;      // chosen by hand, or by an id
        int episodes = 0;       // how many episodes were finished
    };
    static Watched watchedIn(const QString &seriesId);

    // What a show of the reader's own videos is (worker threads): looked up
    // by its name when that is not known, `again` when it was looked for in
    // vain before. {match, missing: anime::missingAmong}; match as matchOf(),
    // with the seasons nothing was found for (`lost`) and, where nothing is
    // sure, what it may be (`maybe`: [{anilistId, title, cover, year,
    // episodes, format}]). `kept`: nobody is asked.
    static QVariantMap lookUp(const QVariantMap &series, const QVariantList &units, bool again, bool kept = false);
    // Where a show's episodes are downloaded from: {source}, or {source,
    // animeUrl} for one of AniList's; empty where there is no such place.
    static QVariantMap downloadsFrom(const QString &source, int anilistId);
    // As setMatch(), from any thread.
    static void chooseMatch(const QString &seriesId, const QVariantMap &match);
    // One season of it is another title: {anilistId, title}, or empty.
    static void setSeasonMatch(const QString &seriesId, int season, const QVariantMap &match);

    bool webPlayerAvailable() const;
    bool nativePlayerAvailable() const;
    QString playerEngine() const;

    Q_INVOKABLE QString seriesId(int anilistId) const;
    Q_INVOKABLE QStringList genres() const;

    // {trending, popular, season, top, movies, seasonName, catalog}: AniList's
    // lists, or MyAnimeList's rankings when that is the anime catalogue
    // (setting "catalogAnime"). MyAnimeList's titles carry idMal and no
    // anilistId (see anilistIdFor).
    Q_INVOKABLE sc::Task *home();
    Q_INVOKABLE sc::Task *trending(bool refresh = false);
    // The AniList entry of a MyAnimeList anime: its AniList id.
    Q_INVOKABLE sc::Task *anilistIdFor(int malId);
    // {results, hasNextPage}
    Q_INVOKABLE sc::Task *search(const QVariantMap &filters);
    Q_INVOKABLE sc::Task *media(int anilistId);
    // The order to watch its whole family in (core/WatchOrder.h): {rows:
    // [cards as search()'s, with `kind`: "" or "side story", "summary", …],
    // story: [ids in the story's order, when that is another one], whole}.
    // Kept on the device; the kept one comes first (progressed).
    // Of a "comic" or a "novel": the order to read those in. Its rows have
    // `chapters`, and `entry` to find one on the sources by.
    Q_INVOKABLE sc::Task *watchOrder(int anilistId, const QString &media = QStringLiteral("anime"));
    // Whether a comic or a novel seems to have one, by what is kept here
    // (empty: nobody knows yet), and the question that settles it. Any
    // thread; the question throws when AniList does not answer.
    static std::optional<bool> mayHaveOrder(int anilistId);
    static void askWhetherOrder(int anilistId);
    // What the library has of these titles, from AniList or a source: {id:
    // {id, source, sourceUrl, title, cover, category, saved, done, at}}.
    Q_INVOKABLE sc::Task *watchedOf(const QVariantList &anilistIds);
    Q_INVOKABLE sc::Task *episodes(int anilistId);
    // The pictures of these episodes ([{id, anilistId, episode}]): {id:
    // address or ""}. Those known here come first (progressed).
    Q_INVOKABLE sc::Task *stills(const QVariantList &rows);
    // One of them, on this thread; empty when there is none.
    static QString stillOf(int anilistId, int episode);
    Q_INVOKABLE sc::Task *recommendations(int anilistId);
    Q_INVOKABLE sc::Task *schedule(qint64 start, qint64 end);
    Q_INVOKABLE sc::Task *skipTimes(int anilistId, int episode, int duration);
    // A show's episode or a film by its IMDb id (IntroDB), in skipTimes' form.
    Q_INVOKABLE sc::Task *showSkipTimes(const QString &imdbId, int season, int episode);

    // Library series map for an AniList media map.
    Q_INVOKABLE QVariantMap seriesFor(const QVariantMap &media) const;

    // ---- anime extensions (Aniyomi)
    // Installed anime sources, shaped like Comics.sources(): [{key, label,
    // enabled, disabledReason, nsfw, language, languageName, base,
    // browseLatest, canBrowse, extension}]
    Q_INVOKABLE QVariantList sources() const;
    // What a saved show's cover is fetched with: its extension, when it has one.
    Q_INVOKABLE QString imageReferer(const QString &source) const;
    Q_INVOKABLE QString sourceLabel(const QString &key) const;
    // One source a page at a time ("popular", "latest" or "search"):
    // {items: [{id, media, source, sourceUrl, sourceLabel, title, cover,
    // referer, seasons}], hasNextPage}
    Q_INVOKABLE sc::Task *browse(const QString &source, const QString &listing, int page,
                                 const QString &query = QString(), const QVariantList &filters = {}, bool refresh = false);
    Q_INVOKABLE sc::Task *filters(const QString &source);
    // One search on several sources at once: every enabled one, or only
    // `keys`. Sources answer one by one (partial results while the rest
    // search): {anime: [items as browse(), best matches first], providers:
    // [{source, label, ok, count, error, verifyUrl, pending}], pending}
    Q_INVOKABLE sc::Task *searchSources(const QString &query, const QStringList &keys = {});
    // An extension's anime: {series: {id, media, source, sourceLabel,
    // sourceUrl, title, cover, description, genres, status, extra:
    // {background, author, seasons}}, episodes: [{key, number, title, url,
    // released, filler, overview, image}], seasons: [items as browse()]}
    Q_INVOKABLE sc::Task *sourceRelated(const QString &url, const QVariantMap &summary);
    // Its episodes have the names, pictures, days and filler marks AniList
    // (or, for other shows, TMDB) has for them, under the source's own keys
    // and addresses; series.match says which title that is. What is not kept
    // yet comes after the task has finished (Task::run's `more`).
    Q_INVOKABLE sc::Task *sourceAnime(const QString &url, const QVariantMap &summary = {});
    // The title a source's show was taken for: {anilistId | tmdbId, title},
    // {own} for the source's own list, {none} or empty; `by` "you" when it
    // was chosen (setMatch; an empty one is looked for again). The reader's
    // own videos are looked for by nobody but them; what they pick gives the
    // cover and the description too.
    Q_INVOKABLE QVariantMap matchOf(const QString &seriesId) const;
    Q_INVOKABLE void setMatch(const QString &seriesId, const QVariantMap &match);
    // Which episode comes after `number` of a show in the library: fillers
    // are passed over when they are skipped, as far as they are known here.
    Q_INVOKABLE int episodeAfter(const QString &seriesId, int number) const;
    // "Watch from": an AniList anime on the installed sources, under any
    // of its names, content language first: {matches: [{source,
    // sourceLabel, language, preferred, url, title, cover, referer,
    // seasons}], contentLanguage}
    // Only `keys` (anime source keys) when given, else every enabled one.
    Q_INVOKABLE sc::Task *watchFrom(const QVariantMap &media, const QStringList &keys = {});
    // The source an AniList anime plays from ({source, url, title,
    // sourceLabel}), {builtIn: true} when the built-in servers were picked,
    // or an empty map when nothing was (or the source is gone). An empty
    // match picks the built-in servers.
    Q_INVOKABLE QVariantMap provider(int anilistId) const;
    Q_INVOKABLE void setProvider(int anilistId, const QVariantMap &match);
    // One episode's videos on a source, as its hosters answer (partial
    // results stream in): {episodeUrl, hosters: [{id, name, lazy, state:
    // loading|ready|failed|idle, error, videos: [video]}], best: {hoster,
    // video} or null, message}. The episode is `episodeUrl`, or the one
    // numbered `number` of the anime at `animeUrl` (Watch from). A video is
    // as the host gives it (AnimeSource.h); `skips` holds its chapters in
    // AniSkip's form.
    // (`audio`: the one meant of an episode the source has subbed and dubbed.)
    Q_INVOKABLE sc::Task *videos(const QString &source, const QString &episodeUrl, const QString &animeUrl = QString(),
                                 double number = -1, const QString &audio = QString());
    // anime::audioFit: how a video's name fits the audio asked for.
    Q_INVOKABLE int audioFit(const QString &text, const QString &audio, const QString &from = QString()) const;
    // Episode `number` of a show with other voices ("ja" the original, "en",
    // "hi", …), on any source that has it: where it plays now first, then the
    // sources in that language, then the rest. {source, sourceLabel, url,
    // title, dub} (the show's page there), or an empty map. `media` as for
    // watchFrom, with `now` {source, url, title}.
    Q_INVOKABLE sc::Task *dubFrom(const QVariantMap &media, const QString &audio, double number);
    // "start", "pause" or "stop" for an add-on the reader lets hear it
    // (addons::playerEvent); in the background, nothing for other sources.
    Q_INVOKABLE void playerEvent(const QString &source, const QString &episodeUrl, const QString &action, double seconds,
                                 double duration);
    // Subtitles the reader's add-ons have for the video picked of an add-on's
    // episode, as they answer (partial results): [{url, lang, addon}].
    Q_INVOKABLE sc::Task *addonSubtitles(const QString &source, const QString &episodeUrl, const QVariantMap &video);
    // The same for a show or film from anywhere else, by what it is: `show`
    // {imdb, tmdb, season (0: a film), episode}.
    Q_INVOKABLE sc::Task *showSubtitles(const QVariantMap &show, const QVariantMap &video);
    // Subtitles looked for by hand, from the add-ons and from other
    // extensions' videos of the same film or episode, as they answer
    // (partial results): [{url, lang, code (the language's), place (0 up for
    // the reader's own languages, else 99), from, headers}]. `what` is what
    // plays: {title, titles, film, season, episode, year, anilistId,
    // externalIds, tmdb, now (the source it plays from), video, beside
    // (what this episode's other servers bring)}, `query` what was typed
    // ("Dark S1 E3"), which may be another title altogether, `own` how what
    // plays is written there.
    Q_INVOKABLE sc::Task *findSubtitles(const QVariantMap &what);
    // One of those as a file here, named `name` in the player's list: its path.
    Q_INVOKABLE sc::Task *keepSubtitle(const QVariantMap &subtitle, const QString &name);
    // Whether OpenSubtitles takes this key (fails with why not).
    Q_INVOKABLE sc::Task *checkSubtitleKey(const QString &key);
    // How a source's video did in the player (`error` empty: it plays), for
    // its health in Diagnostics.
    Q_INVOKABLE void playbackTold(const QString &source, const QString &error) const;
    // A lazy hoster's videos: [video]
    Q_INVOKABLE sc::Task *hosterVideos(const QString &source, const QString &hosterId);
    Q_INVOKABLE bool hasTorBox() const;
    Q_INVOKABLE sc::Task *pairTorBox();
    Q_INVOKABLE sc::Task *connectTorBox(const QString &key);
    Q_INVOKABLE bool disconnectTorBox();
    Q_INVOKABLE sc::Task *torBoxVideo(const QVariantMap &torrent);
    Q_INVOKABLE bool openMagnet(const QString &hash) const;
    // A video's final address, for the one about to play: video
    Q_INVOKABLE sc::Task *resolveVideo(const QString &source, const QString &videoId);
    Q_INVOKABLE sc::Task *videoThumbnails(const QString &source, const QString &videoId);
    Q_INVOKABLE sc::Task *previewTile(const QString &source, const QVariantMap &tile);

    // Other players for anime from extensions: [{id, name}]: mpv, VLC and
    // IINA where installed (not inside Flatpak), or the system's chooser of
    // player apps on Android.
    Q_INVOKABLE QVariantList externalPlayers() const;
    // Opens `video` (as the player has it: url, headers, subtitles, audio,
    // mpvArgs) there, from `startAt` seconds, with what each player takes
    // of its headers and tracks.
    // Whether openExternally hands the other player SCANCORE's relay (which
    // stops when SCANCORE closes) rather than the stream itself.
    Q_INVOKABLE bool relayedExternally(const QVariantMap &video) const;
    Q_INVOKABLE bool openExternally(const QString &player, const QVariantMap &video, const QString &title, double startAt) const;

    // For a download (blocking, on a worker): the episode's video as the
    // player would pick it (the server used last, else the source's best),
    // with its final address. Throws when there is none.
    // `audio`: the voices asked for, where the servers' names tell them.
    static QVariantMap videoForDownload(const QString &source, const QString &episodeUrl, const QString &animeUrl, double number,
                                        const QString &audio = {});
};

} // namespace sc
