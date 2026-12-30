import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Anime details: AniList metadata, episodes with thumbnails and progress,
// related entries and recommendations. An anime opened from an extension's
// source (sourceUrl) shows what that source lists instead: its details, its
// episodes, or its seasons.
Item {
    id: page
    property int anilistId: 0
    property var summary: ({})
    property bool autoResume: false
    // With autoResume: this episode, not the next one.
    property string startKey: ""
    readonly property Flickable scroller: flick
    // Its picture goes up under a phone's status bar (PageStack.reaching).
    readonly property bool overTop: true
    readonly property bool topDark: head.tall && bar.ground < 0.5
    // Its own button is the white one (TabBar.quiet).
    readonly property bool ownsWhite: true
    readonly property real inset: Router.shell?.topInset ?? 0
    // Opened for a watch party (Router.openPartyAnime): starts this episode.
    property real partyEpisode: 0
    // Opened at an episode of the TV catalogue's: played, if the source has
    // it.
    property int wantedEpisode: 0
    property int wantedSeason: 0
    property string url: ""
    property string sourceUrl: ""
    readonly property bool fromSource: sourceUrl.length > 0

    // A MyAnimeList title (the anime catalogue) opens as its AniList entry.
    property var malTask: !fromSource && anilistId === 0 && summary.idMal ? Anime.anilistIdFor(summary.idMal) : null
    Connections {
        target: page.malTask
        function onFinished(id) { page.anilistId = id }
    }
    property var mediaTask: fromSource || anilistId === 0 ? null : Anime.media(anilistId)
    property var episodesTask: fromSource ? Anime.sourceAnime(sourceUrl, summary) : anilistId === 0 ? null : Anime.episodes(anilistId)
    // Asked for once their tab is opened.
    property var relatedTask: fromSource && aboutSeen ? Anime.sourceRelated(sourceUrl, summary) : null
    property var charactersTask: knownId === 0 || !aboutSeen ? null : Comics.characters({ extra: { anilist: knownId } }, "anime")
    property var recsTask: fromSource || anilistId === 0 || !aboutSeen ? null : Anime.recommendations(anilistId)

    // Last time's answer, until this one is in (and when none comes); what is
    // on the page stays while it is asked for again.
    property var last: ({})
    function soFar(task, what) {
        const now = !task ? null : task.ok ? task.result : task.partial || null
        if (now) last[what] = now
        return now || last[what] || null
    }
    readonly property var sourcePage: fromSource ? soFar(episodesTask, "page") : null
    readonly property var media: fromSource ? (sourcePage ? sourcePage.series : summary)
                               : soFar(mediaTask, "media") || Object.assign({ anilistId: anilistId }, summary)
    readonly property var series: fromSource ? media : Anime.seriesFor(media)
    readonly property string seriesId: fromSource ? (summary.id || media.id || "") : Anime.seriesId(anilistId)
    readonly property var episodes: fromSource ? (sourcePage ? VideoPrefs.oneAudio(sourcePage.episodes) : []) : soFar(episodesTask, "episodes") || []
    // Which of AniList's titles it is: opened as one, or what a source's show
    // was found to be.
    readonly property var match: fromSource ? media.match || ({}) : ({})
    readonly property int knownId: fromSource ? match.anilistId || 0 : anilistId
    readonly property string referer: fromSource ? Anime.imageReferer(media.source || summary.source || "") : ""
    // (As it was when the page opened: a logo does not come in place of a
    // name that has been read.)
    readonly property var firstMatch: fromSource ? Anime.matchOf(summary.id || Library.idFor("anime", summary.source || "", sourceUrl)) : ({})
    readonly property var seasons: sourcePage ? sourcePage.seasons : []
    readonly property string mediaKind: media.mediaKind || (media.extra || {}).mediaKind || ""
    // What trackers see it as: anime, or a TV show or movie (Simkl only).
    readonly property string trackMedia: { App.dependOn(Trackers.services); return page.seriesId ? Trackers.mediaOf(page.seriesId, "anime") : "anime" }
    readonly property bool film: fromSource && (mediaKind === "movie" || media.single === true || (media.extra || {}).single === true)
    readonly property bool hasSources: { App.dependOn(Extensions.revision); return Anime.sources().some(s => s.enabled) }
    // The library as of when this page was last in sight: while a reader or
    // the player sits on top, progress saves every few seconds and would
    // re-query and re-sort this page each time, out of sight.
    property int libraryRevision: Library.revision
    Connections {
        target: Library
        function onChanged() { if (page.visible) page.libraryRevision = Library.revision }
    }
    onVisibleChanged: if (visible) { libraryRevision = Library.revision; providerRevision++ }
    // A value from here on, not a binding that follows every change.
    Component.onCompleted: {
        libraryRevision = Library.revision
        loadTime()
        // Opening a show sees its new episodes (the badges go) without
        // marking any watched.
        if (seriesId) Library.markSeen(seriesId)
    }
    readonly property var progress: { App.dependOn(page.libraryRevision); return Library.progressMap(seriesId) }
    // Time spent watching on every device, and what an episode usually
    // takes (Activity.seriesTime): read again whenever the page shows.
    property var timeSpent: null
    onLibraryRevisionChanged: loadTime()
    onSeriesIdChanged: loadTime()
    function loadTime() {
        if (!seriesId) return
        const task = Activity.seriesTime(seriesId)
        task.finished.connect((result) => page.timeSpent = result)
    }
    function durationText(seconds) {
        const h = Math.floor(seconds / 3600), m = Math.floor((seconds % 3600) / 60)
        return h >= 10 ? qsTr("%1 h").arg(h) : h > 0 ? qsTr("%1 h %2 min").arg(h).arg(m) : qsTr("%1 min").arg(Math.max(1, m))
    }
    function remainingRuntimeSeconds(epList, progressMap, defaultMinutes, perUnitSeconds) {
        if (!Array.isArray(epList) || epList.length === 0) return 0
        const map = progressMap || ({})
        let left = 0
        for (let i = 0; i < epList.length; ++i) {
            const ep = epList[i]
            if (!ep || !ep.key || !(map[ep.key] && map[ep.key].completed)) left++
        }
        const each = Number(perUnitSeconds) > 0 ? Number(perUnitSeconds) : Math.max(0, Number(defaultMinutes) || 0) * 60
        return left > 0 && each > 0 ? Math.round(each * left) : 0
    }
    readonly property string timeWatched: timeSpent && timeSpent.seconds >= 60 ? durationText(timeSpent.seconds) : ""
    readonly property string timeLeft: {
        if (film || episodes.length === 0) return ""
        const sec = remainingRuntimeSeconds(episodes, progress, minutes, timeSpent && timeSpent.perUnit > 0 ? timeSpent.perUnit : 0)
        return sec > 0 ? durationText(sec) : ""
    }
    readonly property bool saved: { App.dependOn(page.libraryRevision); return Library.isSaved(seriesId) }
    readonly property var muteEntry: { App.dependOn(page.libraryRevision); return Router.muteEntry(seriesId) }
    // Episodes, Watch Order, Discussion or About. What each needs is asked
    // for when it is first opened, and kept.
    property string tab: "episodes"
    // (A film has no episodes: it opens on what it is about.)
    readonly property string showing: film && tab !== "order" ? "about" : tab
    property bool aboutSeen: film || tab === "about"
    property bool talkSeen: tab === "talk"
    property bool orderSeen: tab === "order"
    onTabChanged: {
        if (tab === "about") aboutSeen = true
        else if (tab === "talk") talkSeen = true
        else if (tab === "order") orderSeen = true
    }
    // The show's family in the order to watch it. About leaves out what it has.
    WatchOrder {
        id: family
        anilistId: page.knownId
        likely: page.media.hasOrder === true
        unsure: page.media.orderUnsure === true
        wanted: page.orderSeen || (page.aboutSeen && page.tab === "about")
        revision: page.libraryRevision
        // A source can have several of them in one list.
        own: {
            const out = {}
            if (wanted) for (const ep of page.episodes) if (page.watched(ep)) out[ep.anilistId || page.knownId] = (out[ep.anilistId || page.knownId] || 0) + 1
            return out
        }
        onThereChanged: if (!there && page.tab === "order") page.tab = "episodes"
    }
    // What stands beside it under About: not what Watch Order has.
    function besideOrder(items) {
        if (!family.there) return items
        const ids = {}, names = {}
        for (const r of family.answer ? family.answer.rows : []) {
            ids[r.anilistId] = true
            for (const name of [r.title, r.romaji]) if (name) names[name.toLowerCase()] = true
        }
        const its = ["sequel", "prequel", "side story", "parent", "summary", "spin off", "alternative"]
        return Array.from(items).filter(it => it.anilistId ? !(family.answer ? ids[it.anilistId] : its.indexOf(it.relation) >= 0) : !names[(it.title || "").toLowerCase()])
    }
    // ---------------------------------------------------------- what it lists

    // This show's own list: its order, and what it leaves out.
    readonly property var listSettings: { App.dependOn(page.libraryRevision); return seriesId ? Library.seriesSettings(seriesId) : ({}) }
    readonly property bool descending: listSettings.sort === "desc"
    readonly property bool onlyUnwatched: listSettings.onlyUnread === true
    readonly property bool noFiller: listSettings.noFiller === true && shelf.anyFiller
    function setListSetting(key, value) {
        flick.showList()
        Library.setSeriesSetting(seriesId, key, value)
        // (Those kept downloaded leave the same ones out.)
        if (key === "noFiller") Qt.callLater(keepOn)
    }

    // Its season, its part of a long list, and those done with.
    EpisodeShelf {
        id: shelf
        episodes: page.film ? [] : page.episodes
        at: page.resumeInfo.index
        progress: page.progress
        descending: page.descending
        onlyUnwatched: page.onlyUnwatched
        noFiller: page.noFiller
        flat: page.selecting
        onTurning: flick.showList()
    }
    // Another arrangement comes up into its place.
    readonly property string arrangement: [shelf.boxes, descending, onlyUnwatched, noFiller, shelf.season, shelf.range].join()
    onArrangementChanged: if (settled && tab === "episodes") arrive.rise()
    property bool settled: false
    Timer { interval: Motion.page + 200; running: true; onTriggered: page.settled = true }
    readonly property bool filled: episodes.length > 0
    onFilledChanged: if (filled && settled && tab === "episodes") arrive.rise()
    Arrive { id: arrive }

    // The one after it: fillers are passed over when they are skipped or
    // left out.
    readonly property bool passFiller: noFiller || App.settings.skipFiller === true
    function after(i) {
        do ++i; while (passFiller && i < episodes.length && episodes[i].filler)
        return i
    }
    // Which one, said by its season where there are several.
    function inSeason(ep) { return shelf.seasonNumbers.length > 1 && Number(ep.season) > 0 }
    function said(ep, plain, season) {
        const n = Router.episodeNumber(ep)
        return inSeason(ep) ? season.arg(ep.season).arg(n) : plain.arg(n)
    }
    readonly property var resumeInfo: {
        App.dependOn(page.libraryRevision)
        const left = (ep, percent) => {
            const minutes = Number(ep.duration) || Number(ep.runtime) || page.minutes
            return minutes > 0 && percent < 0.02 ? qsTr("%1 min").arg(Math.round(minutes)) : percent < 0.02 ? "" : minutes > 0 ? qsTr("%1 min left").arg(Math.max(1, Math.round(minutes * (1 - percent)))) : Math.round(percent * 100) + "%"
        }
        if (film) {
            const playback = Library.lastProgress(seriesId)
            const going = !!playback && !playback.completed && playback.percent > 0
            return { index: 0, label: going ? qsTranslate("ResumeCard", "Continue") : qsTranslate("NativePlayer", "Play"),
                     detail: going ? left(episodes[0] || {}, playback.percent) : "", share: going ? playback.percent : -1 }
        }
        if (episodes.length === 0) return { index: 0, label: qsTr("Watch"), detail: "", share: -1 }
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = episodes.findIndex(e => e.key === last.unitKey)
            if (i >= 0) {
                const next = after(i)
                if (last.completed && next < episodes.length)
                    return { index: next, label: said(episodes[next], qsTr("Watch episode %1"), qsTr("Watch S%1 E%2")), detail: left(episodes[next], 0), share: -1 }
                if (last.completed) return { index: i, label: said(episodes[i], qsTr("Watch episode %1 again"), qsTr("Watch S%1 E%2 again")), detail: "", share: -1 }
                return { index: i, label: said(episodes[i], qsTr("Episode %1"), "S%1 E%2"), name: said(episodes[i], qsTr("Continue episode %1"), qsTr("Continue S%1 E%2")), detail: left(episodes[i], last.percent), share: last.percent }
            }
        }
        return { index: 0, label: said(episodes[0], qsTr("Watch episode %1"), qsTr("Watch S%1 E%2")), detail: "", share: -1 }
    }
    // How long an episode is, when the catalogue says.
    readonly property real minutes: Number(media.duration) > 0 ? Number(media.duration) : 0

    // Episodes can be downloaded when they play from an anime source with
    // SCANCORE's own player: {source, animeUrl?}, or null.
    // The source picked for an AniList anime changes here and in the player.
    property int providerRevision: 0
    readonly property var downloadSource: {
        App.dependOn(Downloads.revision)
        App.dependOn(page.providerRevision)
        if (!Anime.nativePlayerAvailable) return null
        // Files on this device are there already.
        if (fromSource) return (media.source || summary.source || "aniyomi:local") !== "aniyomi:local" ? { source: media.source || summary.source } : null
        const p = Anime.provider(anilistId)
        return p.source ? { source: p.source, animeUrl: p.url } : null
    }
    // An AniList anime with no source picked yet: downloading asks where
    // from first (the player's "Watch from"), then goes on.
    readonly property bool canDownload: downloadSource !== null
        || (!fromSource && anilistId > 0 && Anime.nativePlayerAvailable && hasSources)
    property var pendingDownload: null
    readonly property var downloadStates: { App.dependOn(Downloads.revision); return seriesId ? Downloads.states(seriesId) : ({}) }
    function download(list) {
        if (list.length === 0) return
        if (!downloadSource) {
            if (!canDownload) return
            pendingDownload = list
            downloadFrom.start(Object.assign({ anilistId: anilistId }, media), false, true)
            return
        }
        const audio = Library.seriesSettings(seriesId).voice || VideoPrefs.audio
        Downloads.enqueue(Object.assign({}, series, { id: seriesId }), list.map(ep => ({
            key: ep.key, title: ep.title, url: ep.url || "",
            download: Object.assign({ image: ep.image || "", audio: audio }, downloadSource, fromSource ? { episodeUrl: ep.url } : { number: Number(ep.number) })
        })))
        Router.toast(list.length === 1 ? qsTr("Downloading episode %1").arg(list[0].number) : qsTr("Downloading %1 episodes").arg(list.length), "info")
    }
    // The next few episodes always here: fetched on Wi-Fi, gone once watched.
    readonly property int keeping: { App.dependOn(Downloads.revision); return seriesId && !film ? Downloads.keeping(seriesId) : 0 }
    property int pendingKeep: 0
    function keepNext(count) {
        if (count && !downloadSource) {
            pendingKeep = count
            downloadFrom.start(Object.assign({ anilistId: anilistId }, media), false, true)
            return
        }
        Downloads.keep(Object.assign({}, series, { id: seriesId }), count, downloadSource || {}, episodes)
    }
    // Its episodes and its source as they are now.
    function keepOn() { if (keeping && downloadSource && episodes.length) keepNext(keeping) }
    ActionMenu { id: keepChoices }
    // Picking episodes: a tap picks one, a long press everything between the
    // last one picked and it.
    property bool selecting: false
    property var selection: ({})
    property int lastPicked: -1
    readonly property int pickedCount: Object.keys(selection).length
    // By key: a list hands its cells copies of the model's objects.
    function indexOf(ep) { return episodes.findIndex(e => e.key === ep.key) }
    function pickedEpisodes() { return episodes.filter(e => selection[e.key]) }
    function pick(index, on) {
        const s = Object.assign({}, selection)
        const key = episodes[index].key
        if (on === undefined ? s[key] : !on) delete s[key]
        else s[key] = true
        selection = s
        lastPicked = index
    }
    function pickRange(index) {
        if (lastPicked < 0) return pick(index, true)
        const s = Object.assign({}, selection)
        for (let i = Math.min(lastPicked, index); i <= Math.max(lastPicked, index); ++i) s[episodes[i].key] = true
        selection = s
        lastPicked = index
    }
    function startPicking(index) {
        selecting = true
        selection = ({})
        lastPicked = -1
        if (index !== undefined && index >= 0) pick(index, true)
    }
    // Picking episodes has the bar's place; Back leaves it first.
    readonly property bool takesBar: selecting
    readonly property bool holdsBack: selecting
    function stepBack() {
        if (!selecting) return false
        endPicking()
        return true
    }
    function endPicking() { selecting = false; selection = ({}); lastPicked = -1 }
    function pickWhere(test) {
        const s = {}
        for (const e of episodes) if (test(e)) s[e.key] = true
        selection = s
    }
    // An episode marked by hand, and those before it.
    function watched(ep) { return !!(progress[ep.key] && progress[ep.key].completed) }
    function markWatched(ep, on) { Library.markUnits(series, [ep], on) }
    function episodeMenu(anchor, x, y, ep) {
        const index = episodes.findIndex(e => e.key === ep.key)
        const seen = watched(ep)
        const job = downloadStates[ep.key] || null
        // (Its day, where the row leaves it out.)
        const day = ep.airDate || ep.released ? Router.ago(ep.airDate || ep.released) : ""
        const items = [
            { visible: day.length > 0, text: day, icon: "calendar", enabled: false },
            { text: qsTr("Pick from here"), icon: "list-checks", run: () => startPicking(index) },
            null,
            { text: seen ? qsTr("Mark unwatched") : qsTr("Mark watched"), icon: seen ? "eye-off" : "eye",
              run: () => markWatched(ep, !seen) },
            { text: qsTr("Earlier ones watched"), icon: "check-check", enabled: index > 0,
              run: () => Router.markUnits(series, episodes.slice(0, index), true) },
            { text: qsTr("Earlier ones unwatched"), icon: "undo-2", enabled: index > 0,
              run: () => Router.markUnits(series, episodes.slice(0, index), false) }
        ]
        if (canDownload || job) {
            items.push(null)
            items.push(job && job.status === "done"
                ? { text: qsTr("Remove download"), icon: "trash", danger: true, run: () => removal.get().ask(page.seriesId, [ep]) }
                : { text: qsTr("Download"), icon: "download", enabled: !job || job.status === "failed", run: () => download([ep]) })
        }
        episodeActions.openAt(anchor, x, y, items.filter(i => !i || i.visible !== false))
    }
    LazyPanel { id: removal; RemoveDownloadsDialog { onRemoved: if (page.selecting) page.endPicking() } }
    ActionMenu { id: episodeActions }
    WatchFromDialog {
        id: downloadFrom
        onChosen: (picked) => {
            page.providerRevision++
            const list = page.pendingDownload
            page.pendingDownload = null
            const keep = page.pendingKeep
            page.pendingKeep = 0
            if (!picked.source) {
                Router.toast(qsTr("Downloads come from a show extension. Pick one to download from."), "info")
                return
            }
            if (list) page.download(list)
            if (keep) page.keepNext(keep)
            else page.keepOn()
        }
        onDismissed: { page.pendingDownload = null; page.pendingKeep = 0 }
    }

    function watch(i) {
        if (i < 0 || i >= episodes.length) return
        Library.markSeen(seriesId)
        Router.openWatch(media, episodes, i, page)
    }
    // Its episodes are on their way.
    readonly property bool waiting: !!episodesTask && episodesTask.loading && !episodes.length && !seasons.length
    // Opened to play: the episode asked for, or the next one. Last time's
    // list will do where it is sure to have it; -1 when it is not there.
    readonly property bool starting: partyEpisode > 0 || wantedEpisode > 0 || autoResume
    function startAt() {
        if (partyEpisode > 0) return episodes.findIndex(e => Number(e.number) === partyEpisode)
        if (wantedEpisode > 0) {
            const seasons = shelf.seasonNumbers.length > 1
            return episodes.findIndex(e => Number(Router.episodeNumber(e)) === wantedEpisode && (!seasons || Number(e.season) === wantedSeason))
        }
        if (startKey) return episodes.findIndex(e => e.key === startKey)
        const last = film ? null : Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = episodes.findIndex(e => e.key === last.unitKey)
            if (i < 0 || (last.completed && after(i) >= episodes.length)) return -1
        }
        return resumeInfo.index
    }
    function start(i) {
        partyEpisode = 0
        wantedEpisode = 0
        autoResume = false
        watch(i)
    }

    Connections {
        target: page.episodesTask
        function onFinished() {
            page.keepOn()
            if (!page.starting) return
            const at = page.startAt()
            page.start(at >= 0 ? at : page.wantedEpisode > 0 ? -1 : page.partyEpisode > 0 ? 0 : page.resumeInfo.index)
        }
        function onProgressed() {
            const at = page.starting && page.episodes.length > 0 ? page.startAt() : -1
            if (at >= 0) page.start(at)
        }
    }

    // ------------------------------------------------------------- what else

    // (Reviews and discussions are kept by AniList title.)
    readonly property var tabs: [film ? null : { key: "episodes", label: qsTr("Episodes"), count: episodes.length },
                                 family.there ? { key: "order", label: family.name } : null,
                                 film || (fromSource && !knownId) ? null : { key: "talk", label: qsTr("Discussion"), count: talk.item ? talk.item.count : 0 },
                                 { key: "about", label: qsTr("About") }].filter(Boolean)
    readonly property int ownScore: { App.dependOn(page.libraryRevision); return seriesId ? Number(Library.seriesSettings(seriesId).score) || 0 : 0 }
    readonly property bool tracked: Trackers.anyConnected && Trackers.services.some(s => s.connected && s.media.indexOf(trackMedia) >= 0)
    readonly property string sourceName: {
        App.dependOn(page.providerRevision)
        return fromSource ? media.sourceLabel || "" : anilistId > 0 ? Anime.provider(anilistId).sourceLabel || "" : ""
    }
    readonly property bool muted: { App.dependOn(page.libraryRevision); return saved && Library.seriesSettings(seriesId).muted === true }
    // Where its episodes' names come from can be changed (MatchSheet); a video
    // of the reader's own has its cover and all else from there too.
    readonly property bool file: fromSource && (media.source || summary.source) === "aniyomi:local"
    readonly property bool canMatch: fromSource && (file || !film) && episodes.length > 0
    readonly property string matchLabel: file ? qsTr("Find details") : qsTr("Episode names")
    readonly property string matchName: match.anilistId || match.tmdbId ? match.title || "AniList" : file ? "" : qsTr("The source")
    LazyPanel {
        id: matching
        MatchSheet {
            seriesId: page.seriesId
            show: page.media.title || ""
            file: page.file
            // (Its own videos are looked up again first.)
            onChosen: if (!file) page.reload()
        }
    }
    Connections {
        target: page.file ? OwnVideos : null
        function onFound() { page.reload() }
    }
    function moreItems() {
        return [
            { visible: film && canDownload && episodes.length > 0, icon: "download", text: qsTr("Download"), run: () => download(episodes) },
            { visible: !fromSource && hasSources, icon: "server", text: qsTr("Watch from"), value: sourceName, run: () => watchFrom.get().start(media, false) },
            { visible: !!media.trailer, icon: "circle-play", text: qsTr("Watch trailer"), run: () => App.openUrl(media.trailer) },
            { visible: tracked, icon: "link", text: qsTr("Tracking"), value: Router.trackedOn(seriesId), run: () => tracking.open() },
            { visible: canMatch, icon: file ? "search" : "type", text: matchLabel, value: matchName, run: () => matching.open() },
            Router.recommendEntry(Object.assign({}, series, { media: "anime", title: media.title || "", cover: media.cover || series.cover || "", anilistId: knownId })),
            saved ? muteEntry : { visible: false },
            { visible: knownId > 0, icon: "external-link", text: qsTr("Open on AniList"), run: () => App.openUrl("https://anilist.co/anime/" + knownId) },
            { visible: !!(media.title || ""), icon: "copy", text: qsTr("Copy title"), run: () => { App.copy(media.title || ""); Router.toast(qsTr("Title copied"), "success") } },
            { visible: knownId > 0, icon: "copy", text: qsTr("Copy AniList ID"), run: () => { App.copy(String(knownId)); Router.toast(qsTr("AniList ID copied"), "success") } },
            { visible: knownId > 0 || (fromSource && /^https?:/.test(sourceUrl)), icon: "link", text: qsTr("Copy link"),
              run: () => { App.copy(knownId > 0 ? "https://anilist.co/anime/" + knownId : sourceUrl); Router.toast(qsTr("Link copied"), "success") } },
            // Retro: a tile for it on the hub.
            { visible: Theme.retro && seriesId.length > 0, icon: Retro.isPinned(seriesId) ? "pin-off" : "pin",
              text: Retro.isPinned(seriesId) ? qsTr("Unpin from the hub") : qsTr("Pin to the hub"),
              run: () => Retro.isPinned(seriesId) ? Retro.unpin(seriesId)
                  : Retro.pin(Object.assign({}, series, { id: seriesId, media: "anime",
                                                          anilistId: anilistId || (series.extra || {}).anilistId || 0 }), "medium") },
            { icon: "refresh-cw", text: qsTr("Refresh"), run: () => reload() },
            { visible: saved, icon: "trash", danger: true, text: qsTr("Remove from library"), run: () => toggleSaved() }
        ]
    }
    function reload() {
        const before = episodesTask
        if (fromSource) episodesTask = Anime.sourceAnime(sourceUrl, summary)
        else if (anilistId > 0) {
            mediaTask = Anime.media(anilistId)
            episodesTask = Anime.episodes(anilistId)
        }
        // What it would still find out is not wanted any more.
        if (before && before !== episodesTask) before.cancel()
    }
    function toggleSaved() {
        if (!saved && !series.id) {
            // A MyAnimeList title is saved as its AniList entry.
            Router.toast(malTask && malTask.loading ? qsTr("Still looking this show up. Try again in a moment.")
                                                    : qsTr("AniList has no entry for this show yet, so it cannot be saved."))
        } else if (saved) {
            Router.unsave(Object.assign({}, series, { id: seriesId }))
        } else {
            Library.save(series)
            Router.toast(qsTr("Added to your library"), "success", { label: qsTr("View"), run: () => Router.go("library") })
        }
    }
    function openMore(anchor) { moreMenu.openAt(anchor, moreItems()) }
    MoreMenu { id: moreMenu; heading: page.media.title || "" }

    ActionMenu { id: picker; implicitWidth: 190 }

    LazyPanel {
        id: listSheet
        SheetDialog {
            id: listPanel
            heading: qsTr("Episodes")
            readonly property var batch: visible ? ReadingTools.batch(page.episodes, page.downloadStates, page.progress) : ({ missing: [], unread: [], failed: [] })
            function load(list) { close(); page.download(list) }
            SheetChips {
                label: qsTr("View")
                options: [{ text: qsTr("Pictures"), on: !shelf.boxes, run: () => { flick.showList(); App.setSetting("episodeLayout", "pictures") } },
                          { text: qsTr("Numbers"), on: shelf.boxes, run: () => { flick.showList(); App.setSetting("episodeLayout", "numbers") } }]
            }
            SheetChips {
                label: qsTr("Order")
                options: [{ text: qsTr("Oldest first"), on: !page.descending, run: () => page.setListSetting("sort", null) },
                          { text: qsTr("Newest first"), on: page.descending, run: () => page.setListSetting("sort", "desc") }]
            }
            SheetChips {
                label: qsTr("Show only")
                options: [{ text: qsTr("Unwatched"), on: page.onlyUnwatched, run: () => page.setListSetting("onlyUnread", page.onlyUnwatched ? null : true) },
                          { text: qsTr("No filler"), visible: shelf.anyFiller, on: page.noFiller, run: () => page.setListSetting("noFiller", page.noFiller ? null : true) }]
            }
            SheetChips {
                visible: page.canDownload
                label: qsTr("Download")
                options: {
                    const left = listPanel.batch.unread, missing = listPanel.batch.missing, failed = listPanel.batch.failed
                    return [
                        { text: qsTr("Retry %1 failed").arg(failed.length), visible: failed.length > 0, run: () => { listPanel.close(); for (const id of failed) Downloads.retry(id) } },
                        { text: qsTr("Next %1").arg(Math.min(5, left.length)), visible: left.length > 0, run: () => listPanel.load(left.slice(0, 5)) },
                        { text: qsTr("Next %1").arg(Math.min(10, left.length)), visible: left.length > 5, run: () => listPanel.load(left.slice(0, 10)) },
                        { text: qsTr("All unwatched, %1").arg(left.length), visible: left.length > 10, run: () => listPanel.load(left) },
                        { text: qsTr("Everything, %1").arg(missing.length), visible: missing.length > left.length, run: () => listPanel.load(missing) }
                    ]
                }
            }
            Column {
                width: parent.width
                SheetRow {
                    id: keepRow
                    visible: page.canDownload
                    iconName: "refresh-cw"
                    text: qsTr("Keep the next ones downloaded")
                    value: page.keeping ? String(page.keeping) : qsTr("Off")
                    onClicked: keepChoices.openAt(keepRow, keepRow.width, keepRow.height, [0, 1, 3, 5, 10].map(n => ({
                        text: n ? qsTr("Next %1 on Wi-Fi").arg(n) : qsTr("Off"), checked: n === page.keeping, run: () => page.keepNext(n)
                    })))
                }
                SheetRow { iconName: "list-checks"; text: qsTr("Select episodes"); onClicked: { listPanel.close(); page.startPicking() } }
                SheetRow { iconName: "check"; text: qsTr("Mark all as watched"); onClicked: { listPanel.close(); Router.markUnits(page.series, page.episodes, true) } }
            }
        }
    }

    // --------------------------------------------------------------- the page

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        // Up under a phone's status bar.
        anchors.topMargin: -page.inset
        // Once the tabs have been switched, room below them for a whole
        // screen, so a short tab (Reviews loading) keeps them in place.
        property bool keepTabs: false
        // (In one go: a moment of a shorter page would move it.)
        contentHeight: pickBar.room + Math.max(column.height + 48, keepTabs ? tabSlot.y + height - bar.height - bottomMargin : 0)

        // Another list in the same place: its start, if the last one was
        // scrolled into.
        function showList() {
            keepTabs = true
            contentY = Math.min(contentY, Math.max(0, tabSlot.y - bar.height))
        }
        // Another tab: the tab row stays where it was on screen, under the
        // bar if the reader had scrolled past it, instead of the page jumping
        // back up as the tab's content changes.
        function switchTab(value) {
            if (value === page.showing) return
            const at = Math.max(bar.height, tabSlot.y - contentY)
            keepTabs = true
            const order = page.tabs.map(t => t.key)
            arrive.side(order.indexOf(value) > order.indexOf(page.showing) ? 1 : -1)
            page.tab = value
            const place = () => { contentY = Math.max(0, tabSlot.y - at) }
            place()
            Qt.callLater(place)
        }

        DetailsTabs {
            id: tabRow
            visible: page.tabs.length > 1
            z: 4
            y: Math.max(tabSlot.y, flick.contentY + bar.height)
            stuck: flick.contentY + bar.height > tabSlot.y + 0.5
            model: page.tabs
            current: page.showing
            onPicked: (key) => flick.switchTab(key)
            ToolWord {
                id: pickerWord
                visible: page.tab === "episodes" && shelf.parts
                text: shelf.word
                onClicked: picker.openAt(pickerWord, 0, height, shelf.choices())
            }
            IconButton {
                visible: page.tab === "episodes" && page.episodes.length > 0
                anchors.verticalCenter: parent.verticalCenter
                diameter: 44
                iconSize: 20
                iconName: page.selecting ? "x" : "sliders-horizontal"
                active: page.selecting || page.onlyUnwatched || page.noFiller
                tip: page.selecting ? qsTr("Cancel") : qsTr("Episode list")
                onClicked: page.selecting ? page.endPicking() : listSheet.open()
            }
            IconButton {
                visible: page.tab === "order" && family.rows.length > 1
                anchors.verticalCenter: parent.verticalCenter
                diameter: 44
                iconSize: 20
                iconName: "share-2"
                tip: qsTranslate("PartyPanel", "Share")
                onClicked: family.share(page.media.title)
            }
            IconButton {
                id: wayButton
                visible: page.tab === "order" && family.choice
                anchors.verticalCenter: parent.verticalCenter
                diameter: 44
                iconSize: 20
                iconName: "arrow-up-down"
                tip: family.ways[family.told ? 1 : 0].label
                onClicked: picker.openAt(wayButton, 0, height, family.ways.map(w => ({
                    text: w.label, checked: (w.value === "story") === family.told, run: () => { arrive.rise(); family.choose(w.value) } })))
            }
        }

        Column {
            id: column
            width: parent.width

            ShowHead {
                id: head
                referer: page.referer
                // (With AniList's wide picture where the source has none.)
                show: page.media.banner || !page.firstMatch.banner ? page.media : Object.assign({}, page.media, { banner: page.firstMatch.banner })
                logoOf: VideoPrefs.logoOf(page.fromSource ? Object.assign({}, page.media, { match: page.firstMatch }) : page.media)
                here: page.visible
                facts: page.film ? [page.media.year || "", page.media.sourceLabel || ""]
                    : page.fromSource ? [tall ? "" : page.media.author || (page.media.extra || {}).author || "", page.media.year || "", Router.word(page.media.status),
                                         page.seasons.length === 1 ? qsTr("1 season") : page.seasons.length ? qsTr("%1 seasons").arg(page.seasons.length) : "",
                                         page.timeLeft ? qsTr("%1 left").arg(page.timeLeft) : "", page.media.sourceLabel || ""]
                    : [tall ? "" : (page.media.studios || []).slice(0, 2).join(", "), page.media.year || "", Router.word(page.media.status), page.media.score ? "★ " + page.media.score + "%" : "",
                       page.timeLeft ? qsTr("%1 left").arg(page.timeLeft) : "",
                       page.media.nextEpisode ? qsTr("Ep %1 %2").arg(page.media.nextEpisode).arg(Router.ago(page.media.nextAiringAt)) : ""]
                primaryText: page.resumeInfo.label
                primaryDetail: page.resumeInfo.detail
                primaryName: page.resumeInfo.name || ""
                share: page.resumeInfo.share
                playable: page.episodes.length > 0 || busy
                busy: page.waiting
                waiting: !!page.mediaTask && page.mediaTask.loading || (page.fromSource && page.waiting)
                saved: page.saved
                library: ({ id: page.seriesId, media: "anime" })
                extra: tall ? [] : [
                    { visible: !!page.media.trailer, icon: "circle-play", text: qsTr("Watch trailer"), run: () => App.openUrl(page.media.trailer) },
                    { visible: !!(page.media.title || page.knownId > 0), icon: "copy", text: page.knownId > 0 ? qsTr("Copy ID") : qsTr("Copy title"),
                      run: () => {
                          const t = String(page.media.title || "").trim()
                          const out = page.knownId > 0 ? (t ? t + " (AniList #" + page.knownId + ")" : "AniList #" + page.knownId) : t
                          App.copy(out)
                          Router.toast(page.knownId > 0 ? qsTr("Title & AniList ID copied") : qsTr("Title copied"), "success")
                      } },
                    { icon: "ellipsis", text: qsTr("More"), run: (anchor) => page.openMore(anchor) }
                ]
                scrolled: flick.contentY
                inset: page.inset
                pageHeight: page.height + page.inset
                barHeight: bar.height
                onPrimary: page.watch(page.resumeInfo.index)
                onToggled: page.toggleSaved()
            }

            Item { id: tabSlot; width: 1; height: tabRow.visible ? tabRow.height : 0 }

            // ------------------------------------------------- the episodes
            Column {
                id: episodesTab
                visible: page.tab === "episodes" && !page.film
                width: parent.width
                topPadding: shelf.boxes ? 14 : shelf.foldable > 0 ? (Theme.compact ? 0 : 6) : Theme.compact ? 6 : 18
                spacing: shelf.boxes || shelf.groups.length > 1 ? 14 : 0
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }

                // Which episodes to pick at once.
                PickWhich {
                    visible: page.selecting
                    choices: [
                        { text: qsTr("All"), run: () => page.pickWhere(() => true) },
                        { text: qsTr("Unwatched"), run: () => page.pickWhere(e => !page.watched(e)) },
                        { text: qsTr("Not downloaded"), visible: page.canDownload, run: () => page.pickWhere(e => !page.downloadStates[e.key]) },
                        { text: qsTr("None"), visible: page.pickedCount > 0, run: () => { page.selection = ({}); page.lastPicked = -1 } }
                    ]
                }
                // Own videos: what is out and not among them.
                NoticeRow {
                    readonly property var gone: Array.from(page.media.missing || [])
                    visible: gone.length > 0
                    iconName: "circle-alert"
                    tone: Theme.textMuted
                    text: qsTr("Not in your folder: %1").arg(gone.map(g => gone.length > 1 && g.season > 0 ? qsTr("Season %1").arg(g.season) + " (" + g.text + ")" : g.text).join(" · "))
                    actionText: page.knownId > 0 ? qsTr("Find them") : ""
                    onActed: Router.openSeries({ media: "anime", source: "anilist", anilistId: page.knownId, title: page.match.title || page.media.title, cover: page.media.cover || "" })
                }
                FoldRow {
                    there: shelf.foldable > 0
                    width: parent.width
                    open: shelf.open
                    text: shelf.foldName
                    onPressed: shelf.touched = true
                    onClicked: shelf.open = !shelf.open
                }
                Repeater {
                    model: shelf.groups.length
                    Column {
                        id: group
                        required property int index
                        readonly property var part: shelf.groups[index] || ({ label: "", episodes: [] })
                        width: episodesTab.width
                        spacing: 10
                        Text {
                            visible: text.length > 0
                            x: Theme.gutter
                            topPadding: 4
                            text: group.part.label
                            color: Theme.text
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.textLg
                            font.weight: Font.DemiBold
                        }
                        EpisodeFlow {
                            width: parent.width
                            view: flick
                            episodes: group.part.episodes
                            waiting: page.waiting
                            boxes: shelf.boxes
                            folded: shelf.folded
                            about: shelf.touched
                            progress: page.progress
                            jobs: page.downloadStates
                            selection: page.selection
                            selecting: page.selecting
                            canLoad: page.canDownload
                            currentKey: shelf.key
                            picture: page.media.banner || page.media.cover || ""
                            referer: page.referer
                            minutes: page.minutes
                            onOpened: (ep) => page.watch(page.indexOf(ep))
                            onPicked: (ep) => App.shiftHeld() ? page.pickRange(page.indexOf(ep)) : page.pick(page.indexOf(ep))
                            onPickedTo: (ep) => page.pickRange(page.indexOf(ep))
                            onMenuRequested: (anchor, x, y, ep) => page.episodeMenu(anchor, x, y, ep)
                            onWatchedRequested: (ep, on) => page.markWatched(ep, on)
                            onLoadRequested: (ep) => page.download([ep])
                            onUnloadRequested: (ep) => removal.get().ask(page.seriesId, [ep])
                            onStopRequested: (ep) => Downloads.removeUnit(page.seriesId, ep.key)
                        }
                    }
                }
                Row {
                    visible: shelf.boxes && shelf.anyFiller && !page.noFiller
                    x: Theme.gutter
                    FillerMark {}
                }
                EmptyLine {
                    visible: page.episodes.length > 0 && shelf.listed.length === 0
                    text: qsTr("Nothing left to show")
                }

                StateView {
                    width: parent.width
                    height: visible ? Math.max(240, needs) : 0
                    // (StateView shows itself when needed.)
                    task: page.waiting || page.episodes.length || page.seasons.length ? null : page.malTask && !page.malTask.ok ? page.malTask : page.episodesTask
                    empty: !!page.episodesTask && page.episodesTask.ok && page.episodes.length === 0 && page.seasons.length === 0
                    emptyTitle: qsTr("No episodes yet")
                    emptyText: page.fromSource ? qsTr("The source lists no episodes for it.")
                        : page.media.nextEpisode ? qsTr("Episode ") + page.media.nextEpisode + qsTr(" airs ") + Router.ago(page.media.nextAiringAt) + "." : qsTr("This show has not aired yet.")
                    emptyIcon: "calendar"
                    errorTitle: page.fromSource && !!page.episodesTask && page.episodesTask.status === 404 ? qsTranslate("WatchPage", "Its source is not installed here.") : ""
                    onRetry: page.episodesTask = page.fromSource ? Anime.sourceAnime(page.sourceUrl, page.summary) : Anime.episodes(page.anilistId)
                }

                // An anime from an extension not installed here (an Aniyomi
                // import keeps them there): installs the one a repository offers,
                // then lists its episodes.
                ScButton {
                    id: installSource
                    readonly property string sourceKey: page.summary.source || (/^(aniyomi|cloudstream):[^:]+/.exec(page.sourceUrl) || [""])[0]
                    readonly property var offer: {
                        App.dependOn(Extensions.revision)
                        return page.fromSource && page.episodesTask && page.episodesTask.status === 404 ? Extensions.offering(sourceKey) : ({})
                    }
                    property var task: null
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !!offer.pkg
                    variant: "primary"
                    iconName: "download"
                    loading: !!task && task.loading
                    text: qsTr("Install %1").arg(offer.name || "")
                    onClicked: {
                        task = Extensions.install(offer.kind, offer.pkg)
                        task.finished.connect((r) => { if (!r.trusted) Router.toast(r.name + qsTr(" installed. Trust it under Installed to use it."), "success") })
                        task.failed.connect((e) => Router.toast(e, "error"))
                    }
                    // Its sources are listed a moment after it is installed.
                    Connections {
                        target: Extensions
                        enabled: !!installSource.task && installSource.task.ok
                        function onExtensionsChanged() {
                            installSource.task = null
                            page.episodesTask = Anime.sourceAnime(page.sourceUrl, page.summary)
                        }
                    }
                }

                // A source that splits the anime: each season opens on its own.
                Shelf {
                    title: qsTr("Seasons")
                    items: page.seasons
                    subtitleFor: (it) => it.season >= 0 ? qsTr("Season %1").arg(it.season) : ""
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                }
            }

            // --------------------------------------------- what to watch when
            Loader {
                width: parent.width
                active: page.orderSeen
                visible: page.showing === "order"
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                sourceComponent: Item {
                    implicitHeight: rows.height
                    WatchOrderList {
                        id: rows
                        width: Math.min(parent.width, 820 + 2 * sides)
                        order: family
                        onHere: if (!page.film) flick.switchTab("episodes")
                    }
                }
            }

            // ----------------------------------------------------- about it
            Loader {
                width: parent.width
                active: page.aboutSeen
                visible: page.showing === "about"
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                sourceComponent: AboutPanel {
                    series: page.media
                    summary: false
                    genreLinks: !page.fromSource
                    onGenreClicked: (genre) => Router.openAnimeBrowse({ genres: [genre] })
                    facts: [
                        page.fromSource ? { label: qsTr("Studio"), value: (page.media.extra || {}).author || "" }
                            : { label: qsTr("Studio"), links: (page.media.studios || []).map((name, i) => ({
                                text: name, run: () => Router.openAnimeBrowse({ studio: name, studioId: (page.media.studioIds || [])[i] || 0 }) })) },
                        { label: qsTr("Year"), value: page.media.year ? String(page.media.year) : "" },
                        { label: qsTr("Status"), value: Router.word(page.media.status) },
                        { label: qsTr("Type"), value: Router.word(page.media.format) },
                        { label: qsTr("Episodes"), value: page.film ? "" : page.media.episodes ? String(page.media.episodes) : page.media.released ? qsTr("%1 so far").arg(page.media.released) : page.episodes.length ? String(page.episodes.length) : "" },
                        { label: qsTr("Progress"), value: !page.film && page.episodes.length > 0 ? (() => {
                            const done = page.episodes.filter(ep => page.watched(ep)).length
                            return qsTr("%1 / %2 (%3%)").arg(done).arg(page.episodes.length).arg(Math.round(done * 100 / page.episodes.length))
                        })() : "" },
                        { label: qsTr("Length"), value: page.minutes > 0 ? (page.film ? qsTr("%1 min").arg(page.minutes) : qsTr("%1 min each").arg(page.minutes)) : "" },
                        { label: qsTr("Rating"), value: page.media.score ? "★ " + page.media.score + "%" : "" },
                        { label: qsTr("Next episode"), value: page.media.nextEpisode ? qsTr("Ep %1 %2").arg(page.media.nextEpisode).arg(Router.ago(page.media.nextAiringAt)) : "" },
                        { label: qsTr("Time watched"), value: page.timeWatched },
                        { label: qsTr("Left to watch"), value: page.timeLeft },
                        { label: qsTr("Source"), value: page.fromSource ? page.media.sourceLabel || "" : "" }
                    ]
                    rows: [
                        Router.friendsRow("anime", [page.media.title, page.media.romaji]),
                        { visible: page.seriesId.length > 0, icon: "star", label: qsTranslate("ScoreSheet", "Your score"), value: page.ownScore > 0 ? page.ownScore + " / 10" : "", run: () => scoring.open() },
                        { visible: page.tracked, icon: "link", label: qsTr("Tracking"), value: Router.trackedOn(page.seriesId), run: () => tracking.open() },
                        { visible: !page.fromSource && page.hasSources, icon: "server", label: qsTr("Watch from"), value: page.sourceName, run: () => watchFrom.get().start(page.media, false) },
                        { visible: page.canMatch, icon: page.file ? "search" : "type", label: page.matchLabel, value: page.matchName, run: () => matching.open() },
                        { visible: !!page.media.trailer, icon: "circle-play", label: qsTr("Trailer"), external: true, run: () => App.openUrl(page.media.trailer) },
                        { visible: page.saved, icon: page.muted ? "bell-off" : "bell", label: qsTr("New episode alerts"), value: page.muted ? qsTr("Off") : qsTr("On"),
                          run: () => Library.setSeriesSetting(page.seriesId, "muted", page.muted ? undefined : true) }
                    ]

                    // Its comic and novel, and where it leaves off in them.
                    StoryPanel {
                        width: parent.width
                        seriesId: page.seriesId
                        media: "anime"
                        title: page.media.title || ""
                        anilistId: page.knownId
                    }
                    CharacterShelf { task: page.charactersTask; from: page.series.title || "" }
                    Shelf {
                        title: qsTr("Related")
                        items: page.besideOrder(page.fromSource ? (page.relatedTask?.ok ? page.relatedTask.result : []) : (page.media.relations || []).map(r => Object.assign({ media: "anime", id: Anime.seriesId(r.anilistId) }, r)))
                        subtitleFor: (it) => page.fromSource ? it.sourceLabel : Router.word(it.relation) + (it.format ? " · " + Router.word(it.format) : "")
                        onOpened: (it, cover) => Router.openSeries(it, cover)
                    }
                    Shelf {
                        title: qsTranslate("ShowDetails", "More like this")
                        items: page.recsTask && page.recsTask.ok ? page.recsTask.result : []
                        subtitleFor: (it) => [Router.word(it.format), it.year].filter(Boolean).join(" · ")
                        onOpened: (it, cover) => Router.openSeries(it, cover)
                    }
                }
            }

            // ------------------------------------------------ what is said
            Loader {
                id: talk
                x: Theme.gutter
                width: parent.width - 2 * x
                active: page.talkSeen
                visible: page.tab === "talk"
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                sourceComponent: TalkPanel {
                    width: Math.min(parent.width, 820)
                    media: "anime"
                    anilistId: page.knownId
                    title: page.media.title || ""
                    friends: true
                }
            }
        }
    }

    // What to do with the episodes picked.
    PickBar {
        id: pickBar
        width: page.width
        open: page.selecting
        count: page.pickedCount
        onClosed: page.endPicking()
        actions: [
            { text: qsTr("Download"), icon: "download", primary: true, visible: page.canDownload, enabled: page.pickedCount > 0,
              run: () => { page.download(page.pickedEpisodes().filter(e => !page.downloadStates[e.key] || page.downloadStates[e.key].status === "failed")); page.endPicking() } },
            { text: qsTr("Mark watched"), icon: "eye", enabled: page.pickedCount > 0,
              run: () => { Router.markUnits(page.series, page.pickedEpisodes(), true); page.endPicking() } },
            { text: qsTr("Mark unwatched"), icon: "eye-off", enabled: page.pickedCount > 0,
              run: () => { Router.markUnits(page.series, page.pickedEpisodes(), false); page.endPicking() } },
            { text: qsTr("Remove downloads"), icon: "trash", visible: page.canDownload,
              enabled: page.pickedEpisodes().some(e => page.downloadStates[e.key] && page.downloadStates[e.key].status === "done"),
              run: () => removal.get().ask(page.seriesId, page.pickedEpisodes()) }
        ]
    }

    DetailsBar {
        id: bar
        // (The page itself starts under the status bar.)
        y: -page.inset
        inset: page.inset
        title: page.media.title || ""
        logo: head.logo
        overArt: head.tall
        plain: !head.tall
        rests: head.tall ? 0 : 16
        ground: head.ground
        named: head.named
        moreShown: head.tall ? 1 : head.ground
        onMore: (anchor) => page.openMore(anchor)
    }

    BackToTop { flick: flick }

    LazyPanel { id: watchFrom; WatchFromDialog {} }

    LazyPanel { id: scoring; ScoreSheet { seriesId: page.seriesId } }
    LazyPanel {
        id: tracking
        TrackingDialog {
            seriesId: page.seriesId
            media: page.trackMedia
            seriesTitle: page.media.title || ""
        }
    }
}
