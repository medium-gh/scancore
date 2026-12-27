import QtQuick
import Scancore

// A title on the TV: its own picture over the whole screen, what it is and
// Watch (or Resume) on it, and its episodes under that. Down into them the
// name goes up into the corner and they have the screen, with who is in it,
// its family in the order to watch it, titles like it and all that is known.
//   mode "tmdb": a film or series from the TV catalogue; Watch finds it on
//     the show sources and opens it there (the source's own page here).
//   mode "anilist": an anime by its AniList id.
//   mode "source": a title on a show source (its episodes are its own).
TvStage {
    id: page

    property var tv: null
    property string mode: "anilist"
    property string kind: "tv"
    property var summary: ({})
    property int anilistId: 0
    property string sourceUrl: ""
    // Straight on: Watch (the spotlight), or where it was left (Continue).
    property bool autoWatch: false
    property bool autoResume: false
    // An episode picked on the catalogue's page: {season, number}.
    property var playEpisode: null

    readonly property bool tmdb: mode === "tmdb"
    readonly property bool fromSource: mode === "source"

    // ------------------------------------------------------------ data
    // The catalogue.
    readonly property int tmdbId: summary.tmdbId || 0
    property var showTask: tmdb ? Shows.details(kind, tmdbId) : null
    // Last time's answer, until this one is in (and when none comes).
    function soFar(task) { return !task ? null : task.ok ? task.result : task.partial || null }
    readonly property var show: soFar(showTask) || summary
    readonly property bool movie: tmdb && kind === "movie"
    readonly property var tmdbSeasons: (show.seasons || []).filter(s => s.number > 0)
    property int tmdbSeason: 1
    property var seasonTask: tmdb && !movie ? Shows.season(tmdbId, tmdbSeason) : null

    // Anime.
    property var malTask: mode === "anilist" && anilistId === 0 && summary.idMal ? Anime.anilistIdFor(summary.idMal) : null
    Connections { target: page.malTask; function onFinished(id) { page.anilistId = id } }
    property var mediaTask: mode === "anilist" && anilistId > 0 ? Anime.media(anilistId) : null
    property var episodesTask: fromSource ? Anime.sourceAnime(sourceUrl, summary) : mode === "anilist" && anilistId > 0 ? Anime.episodes(anilistId) : null
    property var recsTask: fromSource ? Anime.sourceRelated(sourceUrl, summary) : mode === "anilist" && anilistId > 0 ? Anime.recommendations(anilistId) : null

    readonly property var media: tmdb ? ({})
        : fromSource ? (sourcePage ? sourcePage.series : summary)
        : soFar(mediaTask) || Object.assign({ anilistId: anilistId }, summary)
    readonly property var sourcePage: fromSource ? soFar(episodesTask) : null
    readonly property var series: tmdb ? null : fromSource ? media : Anime.seriesFor(media)
    readonly property string seriesId: tmdb ? "" : fromSource ? (summary.id || media.id || "") : Anime.seriesId(anilistId)
    readonly property var episodes: tmdb ? [] : fromSource ? (sourcePage ? VideoPrefs.oneAudio(sourcePage.episodes) : []) : soFar(episodesTask) || []
    readonly property string mediaKind: media.mediaKind || (media.extra || {}).mediaKind || summary.mediaKind || ""
    readonly property bool film: movie || (fromSource && (mediaKind === "movie" || media.single === true || (media.extra || {}).single === true))
    readonly property bool loading: tmdb ? !soFar(showTask) && !(showTask && showTask.done) : !episodes.length && !(episodesTask && episodesTask.done)

    property int libraryRevision: Library.revision
    Connections { target: Library; function onChanged() { if (page.visible) page.libraryRevision = Library.revision } }
    onVisibleChanged: if (visible) libraryRevision = Library.revision
    readonly property var progress: { App.dependOn(page.libraryRevision); return seriesId ? Library.progressMap(seriesId) : ({}) }
    readonly property bool saved: { App.dependOn(page.libraryRevision); return !!seriesId && Library.isSaved(seriesId) }
    Component.onCompleted: { if (seriesId) Library.markSeen(seriesId); enter(0) }

    // The show's list can leave fillers out: they are passed over then.
    readonly property bool anyFiller: episodes.some(e => e.filler)
    readonly property bool noFiller: { App.dependOn(page.libraryRevision); return anyFiller && !!seriesId && Library.seriesSettings(seriesId).noFiller === true }
    readonly property bool passFiller: noFiller || App.settings.skipFiller === true
    function after(i) {
        do ++i; while (passFiller && i < episodes.length && episodes[i].filler)
        return i
    }
    function playName(i, plain, season) {
        const ep = episodes[i], n = Router.episodeNumber(ep) || i + 1
        return seasonNumbers.length > 1 && Number(ep.season) > 0 ? season.arg(ep.season).arg(n) : plain.arg(n)
    }
    readonly property var resumeInfo: {
        App.dependOn(page.libraryRevision)
        if (tmdb) return { index: 0, label: qsTr("Watch") }
        if (film) {
            const last = Library.lastProgress(seriesId)
            return { index: 0, label: last && !last.completed && last.percent > 0 ? qsTr("Resume") : qsTr("Play") }
        }
        if (!episodes.length) return { index: 0, label: qsTr("Watch") }
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = episodes.findIndex(e => e.key === last.unitKey)
            if (i >= 0) {
                const next = after(i)
                if (last.completed && next < episodes.length) return { index: next, label: playName(next, qsTr("Play E%1"), qsTr("Play S%1 E%2")) }
                return { index: i, label: playName(i, qsTr("Resume E%1"), qsTr("Resume S%1 E%2")) }
            }
        }
        return { index: 0, label: playName(0, qsTr("Play E%1"), qsTr("Play S%1 E%2")) }
    }

    // ------------------------------------------------------------ what shows
    function strip(html) { return String(html || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim() }
    readonly property string title: tmdb ? show.title || "" : media.title || summary.title || summary.catalogTitle || ""
    // What its logo is known by (a source's show: as of opening, so that it
    // does not come in place of a name that has been read).
    readonly property var firstMatch: fromSource ? Anime.matchOf(summary.id || Library.idFor("anime", summary.source || "", sourceUrl)) : ({})
    readonly property var logoOf: tmdb ? { kind: movie ? "movie" : "tv", tmdbId: tmdbId, title: title }
        : VideoPrefs.logoOf(Object.assign({}, media, { title: title, match: firstMatch, externalIds: media.externalIds || (media.extra || {}).externalIds || summary.externalIds, mediaKind: media.mediaKind || summary.mediaKind }))
    readonly property string overview: tmdb ? show.overview || "" : strip(media.description || summary.description)
    // Its picture as wide as the screen: found with its logo.
    readonly property string wide: (tmdb ? show.backdrop : "") || name.logo.about.wide || ""
    readonly property string banner: tmdb ? "" : media.banner || (media.extra || {}).banner || summary.banner || firstMatch.banner || ""
    // None: the cover at the right in its place.
    property bool waited: false
    Timer { running: true; interval: 2500; onTriggered: page.waited = true }
    readonly property bool plain: !wide && !scene.sharp && (waited || !name.logo.looking)
    readonly property string poster: tmdb ? show.cover || "" : media.cover || summary.cover || ""
    readonly property string referer: fromSource ? Anime.imageReferer(media.source || summary.source || "") : ""
    readonly property string kicker: tmdb ? (movie ? qsTr("Movie") : qsTr("Series"))
        : fromSource ? Anime.sourceLabel(media.source || summary.source || "") : qsTr("Anime")
    readonly property string score: { const n = Math.round((tmdb ? show.score : media.score) || 0); return n > 0 ? n + "%" : "" }
    readonly property var genres: ((tmdb ? show.genres : media.genres) || []).map(Router.word)
    readonly property string airs: {
        if (tmdb) return show.nextEpisode && show.nextEpisode.airDate ? words("Ep %1 %2").arg(show.nextEpisode.number).arg(Router.ago(show.nextEpisode.airDate)) : ""
        return media.nextEpisode ? words("Ep %1 %2").arg(media.nextEpisode).arg(Router.ago(media.nextAiringAt)) : ""
    }
    // Under the name, in one line.
    readonly property var line: {
        const m = tmdb ? show : media, count = !film && !tmdb ? m.episodes || episodes.length : 0
        return [m.year, tmdb && !movie && tmdbSeasons.length ? (tmdbSeasons.length === 1 ? qsTr("1 season") : qsTr("%1 seasons").arg(tmdbSeasons.length)) : "",
                count > 1 ? qsTr("%1 episodes").arg(count) : "", film && (m.runtime || m.duration) ? qsTr("%1 min").arg(m.runtime || m.duration) : "",
                genres.slice(0, 3).join(", "), airs]
    }
    // The words the phone's page has for these.
    function words(text) { return qsTranslate("AnimeDetails", text) }
    readonly property var facts: {
        const m = tmdb ? show : media, minutes = m.runtime || m.duration || 0
        return [
            { label: tmdb && !movie ? qsTranslate("ShowDetails", "Made by") : words("Studio"), value: (tmdb ? m.makers || [] : fromSource ? [(m.extra || {}).author || ""] : m.studios || []).join(", ") },
            { label: words("Year"), value: m.year ? String(m.year) : "" },
            { label: words("Status"), value: Router.word(m.status) },
            { label: words("Type"), value: tmdb ? kicker : Router.word(m.format) },
            { label: words("Episodes"), value: film || tmdb ? "" : m.episodes ? String(m.episodes) : m.released ? words("%1 so far").arg(m.released) : episodes.length ? String(episodes.length) : "" },
            { label: words("Length"), value: minutes > 0 ? (film ? qsTr("%1 min") : words("%1 min each")).arg(minutes) : "" },
            { label: words("Rating"), value: score ? "★ " + score : "" },
            { label: qsTranslate("ShowDetails", "Age rating"), value: tmdb ? m.rating || "" : "" },
            { label: words("Next episode"), value: airs },
            { label: qsTranslate("CatalogueFilters", "Genres"), value: genres.slice(0, 5).join(", ") },
            { label: words("Source"), value: fromSource ? kicker : "" }
        ]
    }
    // Where it was left, over the buttons.
    readonly property var leftOff: {
        const e = tmdb ? null : episodes[resumeInfo.index], p = e && progress[e.key]
        if (!p || p.completed || !((p.percent || 0) > 0.02)) return null
        const pos = p.position || {}
        return { share: p.percent, minutes: pos.duration > 0 ? Math.round((pos.duration - (pos.seconds || 0)) / 60) : 0, name: film ? "" : Router.episodeName(e) || "" }
    }

    // Who is in it.
    readonly property int knownId: tmdb ? 0 : fromSource ? (media.match || firstMatch || {}).anilistId || 0 : anilistId
    property var peopleTask: null
    // (Once the page is there: it is the last thing looked for.)
    Timer { running: page.knownId > 0 && !page.peopleTask && page.enterT >= 1600; interval: 400; onTriggered: page.peopleTask = Comics.characters({ extra: { anilist: page.knownId } }, "anime") }
    readonly property var peopleCards: (tmdb ? show.cast || [] : peopleTask && peopleTask.ok ? Array.from(peopleTask.result || []) : []).filter(p => p.cover).map((p, i) => ({
        key: "p" + (p.personId || p.id || i), title: p.title, poster: p.cover, person: p,
        sub: tmdb ? p.role || "" : p.role === "main" ? qsTranslate("CharacterShelf", "Main") : p.role === "supporting" ? qsTranslate("CharacterShelf", "Supporting") : "" }))
    function openPerson(card) {
        const p = card.person, address = tmdb ? "https://www.themoviedb.org/person/" + p.personId : p.link || ""
        const mine = !tmdb && Social.stars !== null, on = mine && Social.starred(p)
        if (!mine) { if (address) tv.link(card.title, address); return }
        tv.ask({ kicker: card.sub, title: card.title, options: [
            { value: "star", label: on ? qsTranslate("CharacterShelf", "Remove from profile") : qsTranslate("CharacterShelf", "Add to profile"), icon: on ? "x" : "heart" },
            address ? { value: "link", label: qsTr("Open on the website"), icon: "external-link" } : null
        ].filter(Boolean), onPick: (v) => { if (v === "star") Social.star(p, title); else tv.link(card.title, address) } })
    }
    onTabChanged: {
        if (tab === "people" && !tmdb && Social.who) Social.needStars()
        if (tab === "order") {
            orderSeen = true
            if (family.error) family.ask()
        }
    }

    // ------------------------------------------------------------ watching
    WatchFromDialog {
        id: watchFrom
        onChosen: (picked) => {
            if (!picked.source) return
            const props = {
                media: "anime", id: page.keeping ? Library.idFor("anime", picked.source, picked.url) : "", source: picked.source, url: picked.url, sourceUrl: picked.url,
                title: picked.title, cover: page.show.cover || "", banner: page.wide,
                mediaKind: page.movie ? "movie" : "series",
                externalIds: { tmdb: page.tmdbId, imdb: page.show.imdbId || "", tvdb: page.show.tvdbId || 0 },
                season: page.movie ? 0 : page.tmdbSeason, catalogTitle: page.show.title || ""
            }
            if (page.keeping) {
                page.keeping = false
                Library.save(props)
                Router.toast(qsTr("Added to your library"), "success")
                return
            }
            if (page.tv) page.tv.push("pages/AnimeDetails.qml", { sourceUrl: picked.url, summary: props, autoResume: true, playEpisode: page.pending })
            page.pending = null
        }
    }
    property var pending: null
    // The catalogue: find it on the sources (season `season`, from episode).
    function watchFromSources(season, episode, keep, ask) {
        keeping = !!keep
        tmdbSeason = season || tmdbSeason
        pending = episode ? { season: tmdbSeason, number: episode } : null
        const n = tmdbSeason
        const ids = { tmdb: tmdbId, imdb: show.imdbId || "", tvdb: show.tvdbId || 0 }
        const names = [show.originalTitle].concat(movie || n <= 1 ? [] : [show.title + " Season " + n])
        watchFrom.start({ title: movie || n <= 1 ? show.title : show.title + " Season " + n,
                          titles: names.filter(Boolean), anilistId: 0, kind: movie ? "movie" : "series",
                          season: movie ? 0 : n, year: Number(show.year) || 0, externalIds: ids }, false, !ask)
    }
    function watch(i) {
        if (tmdb) { watchFromSources(movie ? 0 : tmdbSeason, 0); return }
        if (i < 0 || i >= episodes.length) return
        if (seriesId) Library.markSeen(seriesId)
        away = true
        Router.openWatch(media, episodes, i, page)
    }
    // Back from the player: on what comes next, in its own range.
    property bool away: false
    onResumeInfoChanged: if (away && visible) {
        away = false
        showResume()
        Qt.callLater(rail.place)
    }
    function primary() { watch(resumeInfo.index) }
    function toggleSaved() {
        if (!seriesId || !series) return
        if (saved) Library.remove(seriesId)
        else Library.save(series)
        libraryRevision = Library.revision
    }

    // Opened to play: once what is needed is in.
    function autoStart() {
        if (autoWatch && showTask && showTask.done) {
            autoWatch = false
            if (showTask.ok) watch(0)
        }
        if (autoResume && episodesTask) {
            const done = episodesTask.done
            if (!episodes.length) { if (done) autoResume = false; return }
            // Last time's list will do where it is sure to have the episode.
            let at = resumeInfo.index, sure = true
            if (playEpisode) {
                const i = episodes.findIndex(e => Number(Router.episodeNumber(e)) === playEpisode.number
                    && (e.season === undefined || e.season === null || Number(e.season) === playEpisode.season))
                if (i >= 0) at = i
                sure = i >= 0
            } else if (!film) {
                const last = Library.lastProgress(seriesId), i = last && last.unitKey ? episodes.findIndex(e => e.key === last.unitKey) : -1
                sure = !(last && last.unitKey) || (i >= 0 && (!last.completed || after(i) < episodes.length))
            }
            if (!done && !sure) return
            autoResume = false
            watch(at)
        }
    }
    Connections { target: page.showTask; function onFinished() { page.autoStart() } }
    Connections { target: page.episodesTask; function onFinished() { page.autoStart() } function onProgressed() { page.autoStart() } }
    Timer { running: true; interval: 50; onTriggered: page.autoStart() }

    // ------------------------------------------------------------ lower part
    // "episodes", "order", "people", "more" or "info".
    property string tab: film ? "people" : "episodes"
    property bool orderSeen: false
    WatchOrder {
        id: family
        anilistId: page.tmdb ? 0 : page.fromSource ? (page.media.match || {}).anilistId || 0 : page.anilistId
        likely: page.media.hasOrder === true
        unsure: page.media.orderUnsure === true
        wanted: page.orderSeen
        revision: page.libraryRevision
        own: {
            const out = {}
            if (wanted) for (const ep of page.episodes) if (page.watched(ep)) out[ep.anilistId || anilistId] = (out[ep.anilistId || anilistId] || 0) + 1
            return out
        }
    }
    readonly property var orderCards: tab !== "order" ? [] : family.rows.map(r => ({
        key: "o" + r.anilistId, title: r.title, poster: r.coverSmall || r.cover, ep: String(r.place), watched: r.done, here: r.open,
        progress: r.at > 0 && !r.done && r.all > 0 ? r.at / r.all : -1,
        sub: (r.next ? [qsTranslate("NowPlayingPage", "Up next")] : []).concat(family.facts(r)).join(" · "),
        series: r.copy ? { media: "anime", id: r.copy.id, source: r.copy.source, sourceUrl: r.copy.sourceUrl, title: r.copy.title, cover: r.copy.cover } : Anime.seriesFor(r),
        open: () => r.open ? null : family.open(r, null) }))
    readonly property var seasonNumbers: tmdb ? tmdbSeasons.map(s => s.number)
        : Array.from(new Set(episodes.filter(e => e.season !== undefined && e.season !== null).map(e => Number(e.season)))).sort((a, b) => a - b)
    property int seasonAt: 0
    readonly property int rangeSize: episodes.length > 1000 || seasonNumbers.length > 1 ? 100 : episodes.length > 240 ? 50 : 24
    property int range: 0
    // (A few left over go with the last range, not in one of their own.)
    readonly property int ranges: Math.max(1, Math.round(seasonEpisodes.length / rangeSize))
    function rangeEnd(i) { return i >= ranges - 1 ? seasonEpisodes.length : (i + 1) * rangeSize }
    readonly property var seasonEpisodes: {
        if (tmdb) return []
        const all = noFiller ? episodes.filter(e => !e.filler) : episodes
        if (seasonNumbers.length > 1) return all.filter(e => Number(e.season) === seasonNumbers[seasonAt])
        return all
    }
    readonly property var chips: {
        if (tab === "order") return family.choice ? family.ways.map(w => w.label) : []
        if (tab !== "episodes") return []
        if (seasonNumbers.length > 1) return seasonNumbers.map(n => qsTr("Season %1").arg(n))
        if (ranges < 2) return []
        const out = []
        for (let i = 0; i < ranges; ++i)
            out.push((Router.episodeNumber(seasonEpisodes[i * rangeSize]) || i * rangeSize + 1) + "–" + (Router.episodeNumber(seasonEpisodes[rangeEnd(i) - 1]) || rangeEnd(i)))
        return out
    }
    readonly property int chipAt: tab === "order" ? (family.told ? 1 : 0) : seasonNumbers.length > 1 ? seasonAt : range
    function pickChip(i) {
        if (tab === "order") family.choose(family.ways[i].value)
        else if (seasonNumbers.length > 1) {
            seasonAt = i
            if (tmdb) tmdbSeason = seasonNumbers[i]
            range = 0
        } else range = i
    }
    // Right from the last episode shown, or Left from the first: on into the
    // ones after, or before.
    function turn(step) {
        if (tab !== "episodes") return
        if (!tmdb && range + step >= 0 && range + step < ranges) range += step
        else if (seasonNumbers.length > 1 && seasonAt + step >= 0 && seasonAt + step < seasonNumbers.length) {
            pickChip(seasonAt + step)
            if (step < 0) range = ranges - 1
        } else return
        rail.from = step
    }
    // Show the range or season with the episode to watch next.
    onEpisodesChanged: showResume()
    function showResume() {
        const ep = episodes[resumeInfo.index]
        if (!ep) return
        if (seasonNumbers.length > 1) seasonAt = Math.max(0, seasonNumbers.indexOf(Number(ep.season)))
        const inSeason = seasonEpisodes.findIndex(e => e.key === ep.key)
        range = Math.max(0, Math.min(ranges - 1, Math.floor(inSeason / rangeSize)))
    }

    function aired(day) {
        const at = /^(\d{4})-(\d\d)-(\d\d)/.exec(day || "")
        return at ? Router.dayText(new Date(Number(at[1]), Number(at[2]) - 1, Number(at[3]), 12)) : ""
    }
    function episodeCard(e) {
        const p = progress[e.key] || {}
        const pos = p.position || {}
        const left = pos.duration > 0 ? Math.round((pos.duration - (pos.seconds || 0)) / 60) : 0
        const started = !p.completed && (p.percent || 0) > 0.02
        const n = Router.episodeNumber(e)
        return { key: e.key, title: e.naming ? "" : Router.episodeName(e) || qsTr("Episode %1").arg(n), ep: "EP " + n,
                 wide: e.image || e.still || "", poster: e.naming ? "" : page.poster, referer: e.known ? "" : page.referer, filler: !!e.filler,
                 unitShort: "E" + n, watched: !!p.completed,
                 progress: started ? p.percent : -1,
                 line: [aired(e.airDate), started && left > 0 ? qsTr("%1 min left").arg(left) : e.runtime || media.duration ? qsTr("%1 min").arg(e.runtime || media.duration) : ""],
                 about: e.naming ? "" : strip(e.overview), episode: e }
    }
    readonly property var episodeCards: {
        if (tab !== "episodes") return []
        if (tmdb) {
            return (soFar(seasonTask)?.episodes || []).map(e => ({
                key: "s" + tmdbSeason + "e" + e.number, title: e.title || qsTr("Episode %1").arg(e.number), ep: "EP " + e.number,
                wide: (e.still || "").replace("/w300/", "/w780/"), poster: page.poster, unitShort: "E" + e.number,
                line: [aired(e.airDate), e.runtime ? qsTr("%1 min").arg(e.runtime) : ""], about: strip(e.overview), tmdbEpisode: e.number }))
        }
        return seasonEpisodes.slice(range * rangeSize, rangeEnd(range)).map(episodeCard)
    }
    readonly property var moreCards: {
        if (tmdb) return (show.recommendations || []).filter(t => t.cover).map(t => ({
            key: "t" + t.tmdbId, title: t.title, poster: t.cover, open: () => Router.openShow(t.kind || page.kind, t, null) }))
        if (!recsTask || !recsTask.ok) return []
        return Array.from(recsTask.result || []).map(m => ({ key: m.id || ("a" + m.anilistId), title: m.title, poster: m.cover, series: fromSource ? m : Anime.seriesFor(m),
            open: () => Router.openSeries(m, null) }))
    }
    // Nothing to play, for certain: it did not load, or none is out yet.
    readonly property var mainTask: tmdb ? showTask : episodesTask
    readonly property bool unable: !!mainTask && mainTask.done && (tmdb ? !soFar(showTask) : !episodes.length)
    readonly property string failed: unable ? mainTask.error || "" : ""
    onUnableChanged: if (zone === "buttons") Qt.callLater(focusIn)
    readonly property bool hasEpisodes: !film && (tmdb ? tmdbSeasons.length > 0 : episodes.length > 0 || loading)
    readonly property bool hasMore: moreCards.length > 0
    readonly property var tabs: [hasEpisodes ? "episodes" : "", family.there ? "order" : "", peopleCards.length ? "people" : "", hasMore ? "more" : "", loading ? "" : "info"].filter(Boolean)
    function tabName(key) {
        return key === "episodes" ? qsTr("Episodes") : key === "order" ? family.name : key === "more" ? qsTr("More like this")
            : key === "people" ? (tmdb ? qsTranslate("ShowDetails", "Cast") : qsTranslate("CharacterShelf", "Characters")) : qsTranslate("TvShell", "Details")
    }
    // One more of them, before the one the remote is on: it stays there.
    property string tabHeld
    onTabsChanged: {
        if (zone === "tabs" && tabAt < tabCount) { const at = tabs.indexOf(tabHeld); if (at >= 0) tabAt = at; Qt.callLater(focusIn) }
        // Until the remote has been on them: the first there is, also when it
        // comes after the others.
        if (tabs.length && (tabs.indexOf(tab) < 0 || zone === "buttons" && !tabHeld)) tab = tabs[0]
    }
    function openCard(card) {
        if (card.open) { card.open(); return }
        if (card.person) { openPerson(card); return }
        if (card.tmdbEpisode) { watchFromSources(tmdbSeason, card.tmdbEpisode); return }
        // By key: a list hands its cards copies of the episodes.
        if (card.episode) watch(episodes.findIndex(e => e.key === card.episode.key))
    }

    // ------------------------------------------------------------- menus
    function watched(e) { return !!(progress[e.key] && progress[e.key].completed) }
    readonly property var item: series ? Object.assign({}, series, { id: seriesId, media: "anime" }) : null
    // Select held on an episode, or on a title like this one.
    function cardMenu(card) {
        const e = card.episode
        if (!e || !item || !seriesId) { if (card.entry || card.series) tv.titleMenu(card); return }
        const at = episodes.findIndex(x => x.key === e.key), seen = watched(e), before = episodes.slice(0, at)
        tv.ask({ kicker: title, title: card.title, options: [
            { value: "seen", label: seen ? qsTr("Mark unwatched") : qsTr("Mark watched"), icon: seen ? "eye-off" : "eye" },
            before.some(b => !watched(b)) ? { value: "before", label: qsTr("Earlier ones watched"), icon: "check-check" } : null,
            before.some(watched) ? { value: "unbefore", label: qsTr("Earlier ones unwatched"), icon: "undo-2" } : null
        ].filter(Boolean), onPick: (v) => {
            if (v === "seen") Library.markUnits(series, [e], !seen)
            else Router.markUnits(item, before, v === "before")
        } })
    }
    function more() {
        const seen = episodes.filter(watched).length
        const some = seasonNumbers.length > 1 && seasonEpisodes.length < episodes.length ? seasonEpisodes : null
        tv.ask({ kicker: kicker, title: title, options: [
            tmdb ? { value: "keep", label: qsTr("Add to library"), icon: "bookmark-plus" } : null,
            show.trailer || media.trailer ? { value: "trailer", label: qsTr("Trailer"), icon: "circle-play" } : null,
            mode === "anilist" || tmdb && watchFrom.usual(movie ? "movie" : "series") ? { value: "from", label: qsTr("Watch from"), icon: "server" } : null,
            some && some.some(e => !watched(e)) ? { value: "season", label: qsTr("Mark season %1 watched").arg(seasonNumbers[seasonAt]), icon: "check" } : null,
            seen < episodes.length && !film ? { value: "all", label: qsTr("Mark all as watched"), icon: "check-check" } : null,
            seen > 0 ? { value: "none", label: film ? qsTr("Mark unwatched") : qsTr("Mark all as unwatched"), icon: "undo-2" } : null,
            anyFiller ? { value: "filler", label: noFiller ? qsTr("Show fillers") : qsTr("Leave out fillers"), icon: noFiller ? "funnel-x" : "funnel" } : null
        ].concat(seriesId && saved ? tv.libraryOptions(item) : [], tmdb ? [] : [{ value: "everything", label: qsTr("Everything else"), icon: "sliders-horizontal" }]).filter(Boolean),
            onPick: (v) => {
                if (v === "keep") watchFromSources(movie ? 0 : tmdbSeason, 0, true)
                else if (v === "trailer") App.openUrl(show.trailer || media.trailer)
                else if (v === "from" && tmdb) watchFromSources(movie ? 0 : tmdbSeason, 0, false, true)
                else if (v === "from") sourcePicker.get().start(media, false)
                else if (v === "filler") { Library.setSeriesSetting(seriesId, "noFiller", noFiller ? null : true); libraryRevision = Library.revision; showResume() }
                else if (v === "season") Router.markUnits(item, some, true)
                else if (v === "all" || v === "none") Router.markUnits(item, episodes, v === "all")
                else if (v === "everything") tv.push("pages/AnimeDetails.qml", { anilistId: anilistId, sourceUrl: sourceUrl, summary: summary, everything: true })
                else tv.libraryPick(item, v)
            } })
    }
    // Which source an anime plays from (its own choice is kept there).
    LazyPanel { id: sourcePicker; WatchFromDialog {} }
    // A film or series of the catalogue is kept as the source's own title.
    property bool keeping: false

    // ------------------------------------------------------------ focus
    // "buttons", "about" (the description, when there is more of it than
    // shows), "tabs" (the parts, and beside them which of its episodes),
    // "rail" or "info" (the whole description, longer than its room).
    property string zone: "buttons"
    property int buttonAt: 0
    property int tabAt: 0
    readonly property var buttonItems: [playButton, retryButton, saveButton, trailerButton, moreButton].filter(b => b.visible)
    readonly property int tabCount: tabs.length + (choice.visible ? 1 : 0)
    // The lists have the screen.
    readonly property bool raised: zone === "tabs" || zone === "rail" || zone === "info"
    property real p: raised ? 1 : 0
    Behavior on p { NumberAnimation { duration: Tv.ms(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
    function focusIn() {
        const tabStop = zone === "tabs" && tabCount ? (tabAt < tabs.length ? tabBar.stop(tabAt) : choice) : null
        if (zone === "rail" && rail.items.length) rail.forceActiveFocus()
        else if (zone === "info" && tab === "info" && info.stop) info.words.forceActiveFocus()
        else if (zone === "about" && about.stop) about.forceActiveFocus()
        else if (tabStop) tabStop.forceActiveFocus()
        else { zone = "buttons"; (buttonItems[Math.min(buttonAt, buttonItems.length - 1)] || playButton).forceActiveFocus() }
    }
    function to(z) { zone = z; focusIn() }
    function toTabs() { tabAt = Math.max(0, tabs.indexOf(tab)); to("tabs") }
    function down() {
        if (zone === "about") to("buttons")
        else if (zone === "buttons" || zone === "tabs") {
            if (tab !== "info" && rail.items.length) to("rail")
            else if (zone === "tabs") { if (tab === "info" && info.stop) to("info") }
            else if (tabCount) toTabs()
        }
    }
    function up() {
        if (zone === "rail" || zone === "info") toTabs()
        else if (zone === "tabs") to("buttons")
        else if (zone === "buttons" && about.stop) to("about")
    }
    function back() {
        if (!raised) return false
        to("buttons")
        return true
    }
    Keys.onPressed: (event) => {
        const step = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
        if (event.key === Qt.Key_Up) up()
        else if (event.key === Qt.Key_Down) down()
        else if (!step) return
        else if (zone === "buttons") { buttonAt = Math.max(0, Math.min(buttonItems.length - 1, buttonAt + step)); focusIn() }
        else if (zone === "tabs") { tabAt = Math.max(0, Math.min(tabCount - 1, tabAt + step)); focusIn() }
        event.accepted = true
    }

    // ------------------------------------------------------------ picture
    TvScene {
        id: scene
        anchors.fill: parent
        wide: page.wide
        banner: page.waited || !name.logo.looking ? page.banner : ""
        cover: page.poster
        referer: page.referer
        come: Tv.phase(page.enterT, 0, 1400, [0.2, 0.6, 0.2, 1])
        down: page.p
    }
    Cover {
        id: standing
        height: Math.min(640, page.lowerAt - 172)
        width: Math.round(height / 1.5)
        x: parent.width - 120 - width
        y: 116
        radius: 22
        source: page.plain ? page.poster : ""
        referer: VideoPrefs.refererOf(page.poster, page.referer)
        pixelScale: Tv.unit
        tint: "transparent"
        opacity: page.rise(200) * Math.max(0, 1 - page.p * 1.6) * here
        visible: opacity > 0
        property real here: page.plain && !!page.poster ? 1 : 0
        Behavior on here { NumberAnimation { duration: Tv.settle } }
    }

    // A mouse's way back (the remote has its own).
    HoverHandler { id: mouse }
    TvButton {
        x: 96
        y: 56
        kind: "glassy"
        icon: "arrow-left"
        visible: mouse.hovered
        activeFocusOnTab: false
        onActivated: if (page.tv) page.tv.back()
        opacity: page.rise(0)
    }

    // ---------------------------------------------------------------- top
    // Where the tabs stand: over a row of stills, or low, with the row under
    // them still to come (posters would be cut off there).
    readonly property bool stills: tab === "episodes" && hasEpisodes
    readonly property real lowerAt: stills || !tabs.length ? 676 : 912
    TvTitle {
        id: name
        x: 120
        width: 1100
        y: Tv.mix(said.headAt - 24, 312, page.p) - height
        scale: Tv.mix(1, 0.56, page.p)
        transformOrigin: Item.BottomLeft
        kicker: page.fromSource ? page.kicker : ""
        text: page.title
        of: page.logoOf
        here: !!page.tv && page.tv.page === page && !(Router.logos && Router.logos.covered)
        stage: page
    }
    Column {
        id: said
        readonly property real headAt: page.lowerAt - 44 - height
        x: 120
        y: headAt - 90 * page.p
        width: 1000
        opacity: Math.max(0, 1 - page.p * 1.8)
        visible: opacity > 0
        TvFacts {
            width: parent.width
            score: page.score
            rating: page.tmdb ? page.show.rating || "" : ""
            facts: (name.logo.rest ? [name.logo.rest] : []).concat(page.line)
            opacity: page.rise(120)
            transform: Translate { y: page.lift(120) }
        }
        Item { width: 1; height: 24; visible: about.visible }
        TvAbout {
            id: about
            width: 900
            lines: 3
            text: page.overview
            title: page.title
            tv: page.tv
            onActiveFocusChanged: if (activeFocus) page.zone = "about"
            opacity: page.rise(180)
            transform: Translate { y: page.lift(180) }
        }
        Item { width: 1; height: 26; visible: !!page.leftOff }
        // Where it was left.
        Row {
            visible: !!page.leftOff
            spacing: 20
            opacity: page.rise(210)
            transform: Translate { y: page.lift(210) }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 260
                height: 6
                radius: 3
                color: Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.24)
                Rectangle { width: parent.width * Math.min(1, page.leftOff ? page.leftOff.share : 0); height: parent.height; radius: 3; color: Tv.text }
            }
            Text {
                width: Math.min(implicitWidth, 620)
                text: page.leftOff ? [page.leftOff.minutes > 0 ? qsTr("%1 min left").arg(page.leftOff.minutes) : "", page.leftOff.name].filter(Boolean).join("   ·   ") : ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Tv.textSoft
                font.family: Tv.sans
                font.pixelSize: 22
            }
        }
        Text {
            topPadding: 24
            width: Math.min(implicitWidth, 900)
            visible: page.failed.length > 0
            text: page.failed
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
        }
        Item { width: 1; height: 28 }
        Row {
            spacing: 16
            opacity: page.rise(240)
            transform: Translate { y: page.lift(240) }
            TvButton {
                id: playButton
                visible: !page.unable
                kind: "primary"
                icon: "play"
                text: page.resumeInfo.label
                enabled: page.tmdb ? !!page.soFar(page.showTask) : page.episodes.length > 0
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(playButton) }
                onActivated: page.primary()
            }
            TvButton {
                id: retryButton
                visible: page.failed.length > 0
                kind: "primary"
                icon: "refresh-cw"
                text: qsTranslate("TvBook", "Try again")
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(retryButton) }
                // (Then to the button that comes in its place.)
                onActivated: {
                    if (page.tmdb) page.showTask = Shows.details(page.kind, page.tmdbId)
                    else page.episodesTask = page.fromSource ? Anime.sourceAnime(page.sourceUrl, page.summary) : Anime.episodes(page.anilistId)
                    page.buttonAt = 0
                    page.focusIn()
                }
            }
            TvButton {
                id: saveButton
                visible: !page.tmdb && !!page.seriesId
                kind: "glassy"
                icon: page.saved ? "bookmark-check" : "bookmark"
                hint: page.saved ? qsTr("In library") : qsTr("Add to library")
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(saveButton) }
                onActivated: page.toggleSaved()
            }
            TvButton {
                id: trailerButton
                visible: !!(page.show.trailer || page.media.trailer)
                kind: "glassy"
                icon: "circle-play"
                hint: qsTr("Trailer")
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(trailerButton) }
                onActivated: App.openUrl(page.show.trailer || page.media.trailer)
            }
            TvButton {
                id: moreButton
                kind: "glassy"
                icon: "ellipsis"
                Accessible.name: qsTr("More")
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(moreButton) }
                onActivated: page.more()
            }
        }
    }

    // ------------------------------------------------------------ lower
    Item {
        x: 120
        y: Tv.mix(page.lowerAt, 372, page.p)
        width: parent.width - 120
        height: 1080 - 372
        visible: page.tabs.length > 0 || page.loading
        opacity: page.rise(320)
        transform: Translate { y: page.lift(320) }

        TvTabs {
            id: tabBar
            width: parent.width - 120 - (choice.visible ? choice.width + 40 : 0)
            names: page.tabs.map(key => ({ key: key, label: page.tabName(key) }))
            open: page.tab
            // The remote on one opens it.
            onArrived: (index) => { page.zone = "tabs"; page.tabAt = index; page.tabHeld = page.tabs[index]; page.tab = page.tabs[index] }
            onPicked: (key) => { page.tab = key; page.down() }
        }
        // Which season or range of episodes; which way through the order.
        TvPill {
            id: choice
            visible: page.chips.length > 1
            x: parent.width - 120 - width
            y: 2
            more: true
            most: 420
            text: page.chips[page.chipAt] || ""
            onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.tabs.length }
            onActivated: page.tv.ask({ kicker: page.title, title: page.tabName(page.tab), selected: page.chipAt,
                                       options: page.chips.map((c, i) => ({ value: i, label: c })), onPick: (i) => page.pickChip(i) })
        }

        Text {
            visible: page.tab === "order" && family.error.length > 0
            y: 92
            width: parent.width - 120
            text: family.error
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
            wrapMode: Text.Wrap
        }
        TvRail {
            id: rail
            y: 88
            width: parent.width
            untitled: true
            visible: page.tab !== "info"
            opacity: page.stills ? 1 : page.p
            shape: page.stills ? "still" : "poster"
            cardWidth: page.stills ? 400 : 224
            gap: 28
            showTitles: true
            items: page.stills ? page.episodeCards : page.tab === "order" ? page.orderCards : page.tab === "people" ? page.peopleCards : page.tab === "more" ? page.moreCards : []
            loading: page.tab === "order" ? !page.orderCards.length && !family.error : page.stills && (page.loading || (page.tmdb && page.seasonTask && !page.seasonTask.done && !page.soFar(page.seasonTask)))
            onActiveFocusChanged: if (activeFocus) page.zone = "rail"
            onOpened: (card) => page.openCard(card)
            onPast: (step) => page.turn(step)
            menus: !page.tmdb && page.tab !== "people"
            onMenu: (card) => page.cardMenu(card)
            // Another list, or back from the player: on the episode to watch
            // next. Marking one by hand leaves the remote where it is.
            readonly property string listed: page.tab + page.tmdb + items.length + (items[0]?.key || "")
            // Gone on into these from the ones before (1) or after (-1).
            property int from: 0
            onListedChanged: Qt.callLater(place)
            function place() {
                if (!items.length) return
                let at = 0
                if (from) { at = from > 0 ? 0 : items.length - 1; from = 0 }
                else if (page.tab === "episodes" && !page.tmdb) {
                    const ep = page.episodes[page.resumeInfo.index]
                    at = ep ? items.findIndex(c => c.key === ep.key) : -1
                } else if (page.tab === "order") at = items.findIndex(c => c.here)
                current = Math.max(0, at)
            }
        }
        // The episode the remote is on.
        Column {
            readonly property var card: page.stills ? rail.currentItem : null
            visible: !!card && opacity > 0
            opacity: page.p
            y: rail.y + rail.artHeight + 76
            width: 1100
            spacing: 12
            Text {
                width: parent.width
                visible: text.length > 0
                text: (parent.card?.line || []).filter(Boolean).join("   ·   ")
                color: Tv.textMuted
                elide: Text.ElideRight
                font.family: Tv.sans
                font.pixelSize: 24
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: parent.card?.about || ""
                textFormat: Text.PlainText
                color: Tv.textSoft
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                font.family: Tv.sans
                font.pixelSize: 26
                lineHeightMode: Text.FixedHeight
                lineHeight: 39
            }
        }
        TvInfo {
            id: info
            y: 92
            width: parent.width - 120
            visible: page.tab === "info" && opacity > 0
            opacity: page.p
            text: page.overview
            title: page.title
            facts: page.facts
            tv: page.tv
            words.onActiveFocusChanged: if (words.activeFocus) page.zone = "info"
        }
    }
}
