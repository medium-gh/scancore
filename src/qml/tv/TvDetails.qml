import QtQuick
import Scancore

// A title on the TV: its art, what it is and Watch (or Resume) at the top;
// its episodes underneath (in ranges or seasons), its family in the order to
// watch it, or titles like it.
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
    function said(i, plain, season) {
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
                if (last.completed && next < episodes.length) return { index: next, label: said(next, qsTr("Play E%1"), qsTr("Play S%1 E%2")) }
                return { index: i, label: said(i, qsTr("Resume E%1"), qsTr("Resume S%1 E%2")) }
            }
        }
        return { index: 0, label: said(0, qsTr("Play E%1"), qsTr("Play S%1 E%2")) }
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
    readonly property string wide: {
        if (tmdb) return show.backdrop ? show.backdrop.replace("/w780/", "/w1280/") : ""
        return media.banner || (media.extra || {}).banner || summary.banner || firstMatch.banner || ""
    }
    readonly property string poster: tmdb ? show.cover || "" : media.cover || summary.cover || ""
    readonly property string referer: fromSource ? Anime.imageReferer(media.source || summary.source || "") : ""
    readonly property string kicker: tmdb ? (movie ? qsTr("Movie") : qsTr("Series"))
        : fromSource ? Anime.sourceLabel(media.source || summary.source || "") : qsTr("Anime")
    readonly property var tags: {
        if (tmdb) return [show.year, movie && show.runtime ? qsTr("%1 min").arg(show.runtime) : "",
                          !movie && tmdbSeasons.length ? (tmdbSeasons.length === 1 ? qsTr("1 season") : qsTr("%1 seasons").arg(tmdbSeasons.length)) : "",
                          show.rating || "", show.score ? "★ " + Math.round(show.score) + "%" : ""].concat((show.genres || []).slice(0, 2).map(Router.word)).filter(Boolean)
        const m = media
        return [Router.word(m.status), m.year, !film && (m.episodes || episodes.length) > 1 ? qsTr("%1 episodes").arg(m.episodes || episodes.length) : "",
                m.duration ? qsTr("%1 min").arg(m.duration) : "", m.score ? "★ " + m.score + "%" : ""].concat((m.genres || []).slice(0, 2).map(Router.word)).filter(Boolean)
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
                          season: movie ? 0 : n, externalIds: ids }, false, !ask)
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
    // "episodes", "order" or "more".
    property string tab: film ? "more" : "episodes"
    property bool orderSeen: false
    onTabChanged: if (tab === "order") {
        orderSeen = true
        if (family.error) family.ask()
    }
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
    readonly property int rangeSize: episodes.length > 1000 ? 100 : episodes.length > 240 ? 50 : 24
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
    // Show the range or season with the episode to watch next.
    onEpisodesChanged: showResume()
    function showResume() {
        const ep = episodes[resumeInfo.index]
        if (!ep) return
        if (seasonNumbers.length > 1) seasonAt = Math.max(0, seasonNumbers.indexOf(Number(ep.season)))
        const inSeason = seasonEpisodes.findIndex(e => e.key === ep.key)
        range = Math.max(0, Math.min(ranges - 1, Math.floor(inSeason / rangeSize)))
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
                 sub: started && left > 0 ? qsTr("%1 min left").arg(left) : e.runtime || media.duration ? qsTr("%1 min").arg(e.runtime || media.duration) : "",
                 episode: e }
    }
    readonly property var episodeCards: {
        if (tab !== "episodes") return []
        if (tmdb) {
            return (soFar(seasonTask)?.episodes || []).map(e => ({
                key: "s" + tmdbSeason + "e" + e.number, title: e.title || qsTr("Episode %1").arg(e.number), ep: "EP " + e.number,
                wide: e.still || "", poster: page.poster, unitShort: "E" + e.number,
                sub: e.runtime ? qsTr("%1 min").arg(e.runtime) : "", tmdbEpisode: e.number }))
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
    readonly property bool hasEpisodes: !film && (tmdb ? tmdbSeasons.length > 0 : episodes.length > 0 || loading)
    readonly property bool hasMore: moreCards.length > 0
    readonly property var tabs: [hasEpisodes ? "episodes" : "", family.there ? "order" : "", hasMore ? "more" : ""].filter(Boolean)
    function tabName(key) { return key === "episodes" ? qsTr("Episodes") : key === "order" ? family.name : qsTr("More like this") }
    onTabsChanged: if (tabs.length && tabs.indexOf(tab) < 0) tab = tabs[0]
    function openCard(card) {
        if (card.open) { card.open(); return }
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
    // "buttons", "tabs" (the tabs and the chips beside them) or "rail".
    // ("about": the description, when there is more of it than shows.)
    property string zone: "buttons"
    property int buttonAt: 0
    property int tabAt: 0
    readonly property var buttonItems: [playButton, saveButton, moreButton].filter(b => b.visible)
    // (One tab is only a heading, which the remote passes by.)
    readonly property int tabStop: tabs.length > 1 ? tabs.length : 0
    readonly property int tabCount: tabStop + chips.length
    property int tabStopWas: 0
    onTabStopChanged: {
        // Titles like it came: the remote stays on its chip.
        if (zone === "tabs" && tabAt >= tabStopWas) tabAt += tabStop - tabStopWas
        tabStopWas = tabStop
    }
    function focusIn() {
        if (zone === "rail" && rail.items.length) rail.forceActiveFocus()
        else if (zone === "about" && about.stop) about.forceActiveFocus()
        else if (zone === "tabs" && tabCount) (tabAt < tabStop ? tabStops.itemAt(tabAt) : chipStops.itemAt(tabAt - tabStop)).forceActiveFocus()
        else { zone = "buttons"; (buttonItems[Math.min(buttonAt, buttonItems.length - 1)] || playButton).forceActiveFocus() }
    }
    function focusTab(i) {
        tabAt = Math.max(0, Math.min(tabCount - 1, i))
        zone = "tabs"
        focusIn()
    }
    function down() {
        if (zone === "about") { zone = "buttons"; focusIn() }
        else if (zone === "buttons") {
            if (tabCount) { focusTab(Math.min(tabAt, tabCount - 1)) ; return }
            if (rail.items.length) { zone = "rail"; focusIn() }
        } else if (zone === "tabs" && rail.items.length) { zone = "rail"; focusIn() }
    }
    function up() {
        if (zone === "rail") { if (tabCount) focusTab(tabAt); else { zone = "buttons"; focusIn() } }
        else if (zone === "tabs") { zone = "buttons"; focusIn() }
        else if (zone === "buttons" && about.stop) { zone = "about"; focusIn() }
    }
    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Up: up(); break
        case Qt.Key_Down: down(); break
        case Qt.Key_Left:
            if (zone === "buttons") { buttonAt = Math.max(0, buttonAt - 1); focusIn() }
            else if (zone === "tabs") focusTab(tabAt - 1)
            break
        case Qt.Key_Right:
            if (zone === "buttons") { buttonAt = Math.min(buttonItems.length - 1, buttonAt + 1); focusIn() }
            else if (zone === "tabs") focusTab(tabAt + 1)
            break
        default: return
        }
        event.accepted = true
    }

    // ------------------------------------------------------------ picture
    TvBackdrop {
        anchors.right: parent.right
        width: 1500
        height: 844
        wide: page.wide
        poster: page.wide ? "" : page.poster
        referer: VideoPrefs.refererOf(page.wide || page.poster, page.referer)
        settleDelay: 0
        come: Tv.phase(page.enterT, 0, 1600, [0.2, 0.6, 0.2, 1])
    }

    TvButton {
        x: 96
        y: 64
        kind: "glassy"
        icon: "arrow-left"
        activeFocusOnTab: false
        onActivated: if (page.tv) page.tv.back()
        opacity: page.rise(0)
    }

    Column {
        x: 120
        y: 188
        width: 1200

        TvTitle {
            id: name
            width: parent.width
            kicker: page.kicker
            text: page.title
            of: page.logoOf
            here: !!page.tv && page.tv.page === page && !(Router.logos && Router.logos.covered)
            stage: page
        }
        Item { width: 1; height: 26 }
        TvTags {
            width: parent.width
            tags: (name.logo.rest ? [name.logo.rest] : []).concat(page.tags)
            opacity: page.rise(120)
            transform: Translate { y: page.lift(120) }
        }
        Item { width: 1; height: 26 }
        // (Steps aside when the row of titles rises over it.)
        TvAbout {
            id: about
            width: 860
            text: page.overview
            title: page.title
            tv: page.tv
            onActiveFocusChanged: if (activeFocus) page.zone = "about"
            opacity: page.rise(180)
            transform: Translate { y: page.lift(180) }
        }
        Item { width: 1; height: 28; visible: about.visible }
        Row {
            spacing: 16
            opacity: page.rise(240) * page.overviewShown
            transform: Translate { y: page.lift(240) }
            TvButton {
                id: playButton
                kind: "primary"
                icon: "play"
                text: page.resumeInfo.label
                enabled: page.tmdb ? !!page.soFar(page.showTask) : page.episodes.length > 0
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(playButton) }
                onActivated: page.primary()
            }
            TvButton {
                id: saveButton
                visible: !page.tmdb && !!page.seriesId
                kind: "glassy"
                icon: page.saved ? "bookmark-check" : "bookmark"
                text: page.saved ? qsTr("In library") : qsTr("Add to library")
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(saveButton) }
                onActivated: page.toggleSaved()
            }
            TvButton {
                id: moreButton
                kind: "glassy"
                icon: "ellipsis"
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(moreButton) }
                onActivated: page.more()
            }
        }
    }

    // ------------------------------------------------------------ lower
    // Posters with titles are taller than the room below: on them, the
    // row rises over the overview, which steps aside.
    readonly property bool lowerRaised: zone === "rail" && rail.shape === "poster"
    property real overviewShown: lowerRaised ? 0 : 1
    Behavior on overviewShown { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
    Item {
        x: 120
        y: page.lowerRaised ? 580 : 700
        Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        width: parent.width - 120
        height: 500
        visible: page.tabs.length > 0
        opacity: page.rise(320)
        transform: Translate { y: page.lift(320) }

        Row {
            id: tabsRow
            spacing: 28
            height: 60
            // Episodes | Watch Order | More like this
            Rectangle {
                visible: page.tabs.length > 1
                width: tabInner.width + 10
                height: 60
                radius: 30
                color: "transparent"
                border.width: 1.5
                border.color: Tv.border
                Row {
                    id: tabInner
                    x: 5
                    y: 5
                    spacing: 4
                    Repeater {
                        id: tabStops
                        model: page.tabs
                        TvControl {
                            id: tabStop
                            required property string modelData
                            required property int index
                            readonly property bool on: page.tab === modelData
                            width: tabLabel.implicitWidth + 48
                            height: 50
                            onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = index }
                            onActivated: page.tab = modelData
                            Rectangle {
                                anchors.fill: parent
                                radius: 25
                                color: tabStop.focused ? Tv.focus : tabStop.on ? Tv.chosen : "transparent"
                                Behavior on color { ColorAnimation { duration: Tv.quick } }
                            }
                            Text {
                                id: tabLabel
                                anchors.centerIn: parent
                                text: page.tabName(tabStop.modelData)
                                color: tabStop.focused ? Tv.focusInk : tabStop.on ? Tv.text : Tv.textMuted
                                font.family: Tv.sans
                                font.pixelSize: 22
                                font.weight: Font.DemiBold
                                font.variableAxes: ({ "wght": 600 })
                            }
                        }
                    }
                }
            }
            Text {
                visible: page.tabs.length === 1
                anchors.verticalCenter: parent.verticalCenter
                text: page.tabName(page.tab)
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 32
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Repeater {
                    id: chipStops
                    model: page.chips
                    TvPill {
                        required property string modelData
                        required property int index
                        text: modelData
                        on: page.chipAt === index
                        onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.tabStop + index }
                        onActivated: page.pickChip(index)
                    }
                }
            }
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
            y: 86 - rail.head
            width: parent.width
            shape: page.tab === "episodes" ? "still" : "poster"
            cardWidth: page.tab === "episodes" ? 352 : 200
            gap: 28
            showTitles: true
            items: page.tab === "episodes" ? page.episodeCards : page.tab === "order" ? page.orderCards : page.moreCards
            loading: page.tab === "order" ? !page.orderCards.length && !family.error : page.tab === "episodes" && (page.loading || (page.tmdb && page.seasonTask && !page.seasonTask.done && !page.soFar(page.seasonTask)))
            onActiveFocusChanged: if (activeFocus) page.zone = "rail"
            onOpened: (card) => page.openCard(card)
            menus: !page.tmdb
            onMenu: (card) => page.cardMenu(card)
            // Another list, or back from the player: on the episode to watch
            // next. Marking one by hand leaves the remote where it is.
            readonly property string listed: page.tab + page.tmdb + items.length + (items[0]?.key || "")
            onListedChanged: Qt.callLater(place)
            function place() {
                let at = 0
                if (page.tab === "episodes" && !page.tmdb) {
                    const ep = page.episodes[page.resumeInfo.index]
                    at = ep ? items.findIndex(c => c.key === ep.key) : -1
                } else if (page.tab === "order") at = items.findIndex(c => c.here)
                current = Math.max(0, at)
            }
        }
    }
}
