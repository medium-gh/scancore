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
    // Opened for a watch party (Router.openPartyAnime): starts this episode.
    property real partyEpisode: 0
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
    property var relatedTask: fromSource ? Anime.sourceRelated(sourceUrl, summary) : null
    property var recsTask: fromSource || anilistId === 0 ? null : Anime.recommendations(anilistId)

    readonly property var media: fromSource ? (episodesTask && episodesTask.ok ? episodesTask.result.series : summary)
                               : mediaTask && mediaTask.ok ? mediaTask.result : Object.assign({ anilistId: anilistId }, summary)
    readonly property var series: fromSource ? media : Anime.seriesFor(media)
    readonly property string seriesId: fromSource ? (summary.id || media.id || "") : Anime.seriesId(anilistId)
    readonly property var episodes: !episodesTask || !episodesTask.ok ? [] : fromSource ? VideoPrefs.oneAudio(episodesTask.result.episodes) : episodesTask.result
    readonly property var seasons: fromSource && episodesTask && episodesTask.ok ? episodesTask.result.seasons : []
    readonly property string mediaKind: media.mediaKind || (media.extra || {}).mediaKind || ""
    // What trackers see it as: anime, or a TV show or movie (Simkl only).
    readonly property string trackMedia: { App.dependOn(Trackers.services); return page.seriesId ? Trackers.mediaOf(page.seriesId, "anime") : "anime" }
    readonly property bool film: fromSource && (mediaKind === "movie" || media.single === true || (media.extra || {}).single === true)
    readonly property var seasonNumbers: Array.from(new Set(episodes
        .filter(ep => ep.season !== undefined && ep.season !== null).map(ep => Number(ep.season)))).sort((a, b) => a - b)
    property int shownSeason: -1
    onShownSeasonChanged: range = 0
    readonly property var seasonEpisodes: shownSeason < 0 ? episodes : episodes.filter(ep => ep.season === shownSeason)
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
    readonly property string timeDetail: {
        const t = timeSpent
        if (!t || t.seconds < 60) return ""
        const parts = [qsTr("Watched for %1").arg(durationText(t.seconds))]
        if (t.perUnit > 0) {
            const left = episodes.filter(ep => !watched(ep)).length
            if (left > 1) parts.push(qsTr("%1 to catch up").arg(durationText(t.perUnit * left)))
        }
        return parts.join(" · ")
    }
    readonly property bool saved: { App.dependOn(page.libraryRevision); return Library.isSaved(seriesId) }
    readonly property var muteEntry: { App.dependOn(page.libraryRevision); return Router.muteEntry(seriesId) }
    property bool descending: false
    // Episodes, Reviews or Discussion.
    property string tab: "episodes"
    // Long series are shown 100 episodes at a time.
    property int range: 0
    readonly property int rangeSize: 100
    readonly property var visibleEpisodes: {
        if (film) return []
        const list = descending ? seasonEpisodes.slice().reverse() : seasonEpisodes
        return list.slice(range * rangeSize, (range + 1) * rangeSize)
    }
    onEpisodesChanged: {
        const i = resumeInfo.index
        range = Math.max(0, Math.floor((descending ? episodes.length - 1 - i : i) / rangeSize))
    }
    onDescendingChanged: range = 0

    readonly property var resumeInfo: {
        App.dependOn(page.libraryRevision)
        if (film) {
            const playback = Library.lastProgress(seriesId)
            return { index: 0, label: playback && !playback.completed && playback.percent > 0
                ? qsTranslate("ResumeCard", "Continue") : qsTranslate("NativePlayer", "Play"), detail: "" }
        }
        if (episodes.length === 0) return { index: 0, label: qsTr("Watch"), detail: "" }
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = episodes.findIndex(e => e.key === last.unitKey)
            if (i >= 0) {
                if (last.completed && i + 1 < episodes.length)
                    return { index: i + 1, label: qsTr("Watch episode ") + (i + 2), detail: "" }
                return { index: i, label: qsTr("Continue episode ") + (i + 1), detail: last.percent > 0.02 ? Math.round(last.percent * 100) + qsTr("% watched") : "" }
            }
        }
        return { index: 0, label: qsTr("Watch episode 1"), detail: "" }
    }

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
            downloadFrom.start(Object.assign({ anilistId: anilistId }, media), false)
            return
        }
        Downloads.enqueue(Object.assign({}, series, { id: seriesId }), list.map(ep => ({
            key: ep.key, title: ep.title, url: ep.url || "",
            download: Object.assign({}, downloadSource, fromSource ? { episodeUrl: ep.url } : { number: Number(ep.number) })
        })))
        Router.toast(list.length === 1 ? qsTr("Downloading episode %1").arg(list[0].number) : qsTr("Downloading %1 episodes").arg(list.length), "info")
    }
    // The next few episodes always here: fetched on Wi-Fi, gone once watched.
    readonly property int keeping: { App.dependOn(Downloads.revision); return seriesId && !film ? Downloads.keeping(seriesId) : 0 }
    property int pendingKeep: 0
    function keepNext(count) {
        if (count && !downloadSource) {
            pendingKeep = count
            downloadFrom.start(Object.assign({ anilistId: anilistId }, media), false)
            return
        }
        Downloads.keep(Object.assign({}, series, { id: seriesId }), count, downloadSource || {}, episodes)
    }
    // Its episodes and its source as they are now.
    function keepOn() { if (keeping && downloadSource && episodes.length) keepNext(keeping) }
    function keepMenu() {
        keepChoices.openAt(downloadMenu.anchor, 0, downloadMenu.anchor.height, [0, 1, 3, 5, 10].map(n => ({
            text: n ? qsTr("Next %1 on Wi-Fi").arg(n) : qsTr("Off"), checked: n === keeping, run: () => keepNext(n)
        })))
    }
    ActionMenu { id: downloadMenu; property Item anchor: null }
    ActionMenu { id: keepChoices }
    // Picking episodes: a tap picks one, a long press everything between the
    // last one picked and it.
    property bool selecting: false
    property var selection: ({})
    property int lastPicked: -1
    readonly property int pickedCount: Object.keys(selection).length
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
        const items = [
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
        episodeActions.openAt(anchor, x, y, items)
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
        Router.openWatch(media, episodes, i)
    }

    Connections {
        target: page.episodesTask
        function onFinished() {
            page.keepOn()
            if (page.partyEpisode > 0) {
                const i = page.episodes.findIndex(e => Number(e.number) === page.partyEpisode)
                page.partyEpisode = 0
                page.watch(Math.max(0, i))
            } else if (page.autoResume) {
                page.autoResume = false
                const at = page.startKey ? page.episodes.findIndex(e => e.key === page.startKey) : -1
                page.watch(at >= 0 ? at : page.resumeInfo.index)
            }
        }
    }

    // Wide windows: the details in a column of their own on the left, the
    // episodes beside them; each scrolls by itself.
    readonly property bool wide: !Theme.compact && width >= 1100
    SmoothFlickable {
        id: side
        visible: page.wide
        width: page.wide ? Math.round(Math.min(520, Math.max(400, page.width * 0.36))) : 0
        height: parent.height
        contentHeight: page.wide ? header.height + 40 : 0
    }
    Rectangle {
        visible: page.wide
        x: side.width
        width: 1
        height: parent.height
        color: Theme.border
    }

    SmoothFlickable {
        id: flick
        anchors.left: page.wide ? side.right : parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        // Once the tabs have been switched, room below them for a whole
        // screen, so a short tab (Reviews loading) keeps them in place.
        property bool keepTabs: false
        contentHeight: column.height + (keepTabs ? Math.max(60, height - column.height + tabBar.y) : 60)

        // Another tab: the tab row stays where it was on screen, at the top
        // if the reader had scrolled past it, instead of the page jumping
        // back up as the tab's content changes.
        function switchTab(value) {
            if (value === page.tab) return
            const at = Math.max(0, tabBar.y - contentY)
            keepTabs = true
            page.tab = value
            const place = () => { contentY = Math.max(0, tabBar.y - at) }
            place()
            Qt.callLater(place)
        }

        Column {
            id: column
            width: parent.width
            spacing: Theme.compact ? 20 : 26
            topPadding: page.wide ? 36 : 0

            Item {
                id: headerSlot
                width: parent.width
                height: page.wide ? 0 : header.height
            DetailsHeader {
                id: header
                parent: page.wide ? side.contentItem : headerSlot
                stacked: Theme.compact || page.wide || width < 600
                series: Object.assign({}, page.media, { author: page.fromSource ? ((page.media.extra || {}).author || "") : (page.media.studios || []).join(", ") })
                logoOf: VideoPrefs.logoOf(page.media)
                kicker: page.fromSource ? (page.media.sourceLabel || "") : qsTranslate("ShowsPage", "Shows") + (page.media.format ? " · " + page.media.format : "")
                meta: page.film ? [page.media.year || ""] : page.fromSource ? [page.media.status, page.media.year || "", page.seasons.length === 1 ? qsTr("1 season") : page.seasons.length ? qsTr("%1 seasons").arg(page.seasons.length) : page.episodes.length === 1 ? qsTr("1 episode") : page.episodes.length ? qsTr("%1 episodes").arg(page.episodes.length) : ""] : [
                    page.media.status,
                    page.media.year,
                    page.media.episodes === 1 ? qsTr("1 episode") : page.media.episodes ? qsTr("%1 episodes").arg(page.media.episodes) : (page.media.released ? page.media.released + qsTr(" episodes so far") : ""),
                    page.media.duration ? page.media.duration + qsTr(" min") : "",
                    page.media.score ? "★ " + page.media.score + "%" : "",
                    page.media.nextEpisode ? qsTr("Ep ") + page.media.nextEpisode + " " + App.relativeTime(page.media.nextAiringAt) : ""
                ]
                primaryText: page.resumeInfo.label
                primaryDetail: page.resumeInfo.detail
                timeDetail: page.timeDetail
                busy: page.episodesTask ? page.episodesTask.loading : false
                saved: page.saved
                // AniList's studios and genres open what else they have.
                authorLinks: page.fromSource ? [] : (page.media.studios || [])
                genreLinks: !page.fromSource
                onAuthorClicked: (name) => {
                    const i = (page.media.studios || []).indexOf(name)
                    Router.openAnimeBrowse({ studio: name, studioId: (page.media.studioIds || [])[i] || 0 })
                }
                onGenreClicked: (genre) => Router.openAnimeBrowse({ genres: [genre] })
                onPrimary: page.watch(page.resumeInfo.index)
                onToggleSaved: {
                    if (!page.saved && !page.series.id) {
                        // A MyAnimeList title is saved as its AniList entry.
                        Router.toast(page.malTask && page.malTask.loading ? qsTr("Still looking this show up. Try again in a moment.")
                                                                        : qsTr("AniList has no entry for this show yet, so it cannot be saved."))
                    } else if (page.saved) {
                        Router.unsave(Object.assign({}, page.series, { id: page.seriesId }))
                    } else {
                        Library.save(page.series)
                        Router.toast(qsTr("Added to your library"), "success", { label: qsTr("View"), run: () => Router.go("library") })
                    }
                }
                actions: [
                    { visible: page.film && page.canDownload && page.episodes.length > 0, quick: true, icon: "download", text: qsTr("Download"), run: () => page.download(page.episodes) },
                    { visible: !page.fromSource && page.hasSources, quick: true, icon: "server", text: qsTr("Watch from"), run: () => watchFrom.get().start(page.media, false) },
                    { visible: !!page.media.trailer, quick: true, icon: "circle-play", text: qsTr("Watch trailer"), run: () => App.openUrl(page.media.trailer) },
                    { visible: Trackers.anyConnected && Trackers.services.some(s => s.connected && s.media.indexOf(page.trackMedia) >= 0), quick: true,
                      icon: "link", text: qsTr("Tracking"), run: () => tracking.open() },
                    page.saved ? page.muteEntry : { visible: false },
                    { visible: !page.fromSource, icon: "external-link", text: qsTr("Open on AniList"), run: () => App.openUrl("https://anilist.co/anime/" + page.anilistId) },
                    // Retro: a tile for it on the hub.
                    { visible: Theme.retro && page.seriesId.length > 0, icon: Retro.isPinned(page.seriesId) ? "pin-off" : "pin",
                      text: Retro.isPinned(page.seriesId) ? qsTr("Unpin from the hub") : qsTr("Pin to the hub"),
                      run: () => Retro.isPinned(page.seriesId) ? Retro.unpin(page.seriesId)
                          : Retro.pin(Object.assign({}, page.series, { id: page.seriesId, media: "anime",
                                                                       anilistId: page.anilistId || (page.series.extra || {}).anilistId || 0 }), "medium") }
                ]
                Component.onCompleted: Qt.callLater(() => Router.shell.land(header.coverItem))
            }
            }

            Segmented {
                id: tabBar
                x: Theme.gutter
                // Reviews and discussions are kept by AniList title.
                visible: !page.fromSource
                options: [{ value: "episodes", label: qsTr("Episodes") }]
                    .concat([{ value: "reviews", label: qsTr("Reviews") }, { value: "discussion", label: qsTr("Discussion") }])
                value: page.tab
                onPicked: (v) => flick.switchTab(v)
            }
            Loader {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                active: page.tab === "reviews"
                visible: active
                sourceComponent: Reviews {
                    media: "anime"
                    anilistId: page.anilistId
                    title: page.media.title || ""
                }
            }
            Loader {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                active: page.tab === "discussion"
                visible: active
                sourceComponent: Discussion {
                    media: "anime"
                    anilistId: page.anilistId
                    title: page.media.title || ""
                }
            }

            Item {
                width: parent.width
                height: 34
                visible: !page.film && page.tab === "episodes" && page.episodes.length > 0
                Text {
                    x: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Episodes")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gutter - 6
                    anchors.verticalCenter: parent.verticalCenter
                    IconButton {
                        id: downloadButton
                        visible: page.canDownload
                        iconName: "download"
                        tip: qsTr("Download episodes")
                        onClicked: {
                            const batch = ReadingTools.batch(page.episodes, page.downloadStates, page.progress)
                            const left = batch.unread, missing = batch.missing
                            downloadMenu.anchor = downloadButton
                            downloadMenu.openAt(downloadButton, 0, downloadButton.height, ReadingTools.retryItems(batch).concat([
                                { text: qsTr("Next %1 unwatched").arg(Math.min(5, left.length)), icon: "download", enabled: left.length > 0, run: () => page.download(left.slice(0, 5)) },
                                { text: qsTr("Next %1 unwatched").arg(Math.min(10, left.length)), icon: "download", enabled: left.length > 5, run: () => page.download(left.slice(0, 10)) },
                                { text: qsTr("All %1 unwatched").arg(left.length), icon: "download", enabled: left.length > 0, run: () => page.download(left) },
                                { text: qsTr("Everything not downloaded (%1)").arg(missing.length), icon: "download", enabled: missing.length > 0, run: () => page.download(missing) },
                                null,
                                { text: qsTr("Choose episodes…"), icon: "list-checks", run: () => page.startPicking() },
                                { text: page.keeping ? qsTr("Keep the next %1 downloaded").arg(page.keeping) : qsTr("Keep the next ones downloaded"),
                                  icon: "refresh-cw", checked: page.keeping > 0, run: () => page.keepMenu() }
                            ]))
                        }
                    }
                    IconButton {
                        iconName: "arrow-down-wide-narrow"
                        rotation: page.descending ? 0 : 180
                        tip: page.descending ? qsTr("Newest first") : qsTr("Oldest first")
                        onClicked: page.descending = !page.descending
                        Behavior on rotation { NumberAnimation { duration: Motion.normal } }
                    }
                    IconButton {
                        visible: page.selecting
                        iconName: "x"
                        active: true
                        tip: qsTr("Cancel")
                        onClicked: page.endPicking()
                    }
                    IconButton {
                        id: episodesMore
                        visible: !page.selecting
                        iconName: "ellipsis"
                        tip: qsTr("More")
                        togglesPopup: downloadMenu
                        onClicked: if (!popupWasUp) downloadMenu.openAt(episodesMore, 0, height + 6, [
                            { text: qsTr("Select episodes"), icon: "list-checks", run: () => page.startPicking() },
                            { text: qsTr("Mark all as watched"), icon: "check", run: () => Router.markUnits(page.series, page.episodes, true) }])
                    }
                }
            }

            // What to do with the episodes picked.
            ChipRow {
                width: parent.width
                visible: !page.film && page.tab === "episodes" && (page.seasonNumbers.length > 1 || page.seasonNumbers.includes(0))
                Chip {
                    text: qsTranslate("ShowsPage", "All seasons")
                    selected: page.shownSeason === -1
                    onClicked: page.shownSeason = -1
                }
                Repeater {
                    model: page.seasonNumbers
                    Chip {
                        required property int modelData
                        text: modelData === 0 ? qsTranslate("ShowsPage", "Specials") : qsTr("Season %1").arg(modelData)
                        selected: page.shownSeason === modelData
                        onClicked: page.shownSeason = modelData
                    }
                }
            }
            Flow {
                visible: page.selecting && page.tab === "episodes"
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 6
                Text {
                    height: 32
                    verticalAlignment: Text.AlignVCenter
                    rightPadding: 6
                    text: page.pickedCount === 0 ? qsTr("Tap to pick · hold for a range") : qsTr("%1 picked").arg(page.pickedCount)
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                ScButton { compact: true; text: qsTr("All"); onClicked: page.pickWhere(() => true) }
                ScButton { compact: true; text: qsTr("Unwatched"); onClicked: page.pickWhere(e => !page.watched(e)) }
                ScButton {
                    visible: page.canDownload
                    compact: true
                    text: qsTr("Not downloaded")
                    onClicked: page.pickWhere(e => !page.downloadStates[e.key])
                }
                ScButton {
                    compact: true
                    text: qsTr("None")
                    visible: page.pickedCount > 0
                    onClicked: { page.selection = ({}); page.lastPicked = -1 }
                }
                ScButton {
                    visible: page.canDownload
                    compact: true
                    variant: "primary"
                    iconName: "download"
                    text: qsTr("Download")
                    enabled: page.pickedCount > 0
                    onClicked: { page.download(page.pickedEpisodes().filter(e => !page.downloadStates[e.key] || page.downloadStates[e.key].status === "failed")); page.endPicking() }
                }
                ScButton {
                    compact: true
                    iconName: "eye"
                    text: qsTr("Mark watched")
                    enabled: page.pickedCount > 0
                    onClicked: { Router.markUnits(page.series, page.pickedEpisodes(), true); page.endPicking() }
                }
                ScButton {
                    compact: true
                    iconName: "eye-off"
                    text: qsTr("Mark unwatched")
                    enabled: page.pickedCount > 0
                    onClicked: { Router.markUnits(page.series, page.pickedEpisodes(), false); page.endPicking() }
                }
                ScButton {
                    visible: page.canDownload
                    compact: true
                    iconName: "trash"
                    text: qsTr("Remove downloads")
                    enabled: page.pickedEpisodes().some(e => page.downloadStates[e.key] && page.downloadStates[e.key].status === "done")
                    onClicked: removal.get().ask(page.seriesId, page.pickedEpisodes())
                }
            }

            Flow {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 8
                visible: !page.film && page.tab === "episodes" && page.seasonEpisodes.length > page.rangeSize
                Repeater {
                    model: Math.ceil(page.seasonEpisodes.length / page.rangeSize)
                    Chip {
                        required property int index
                        readonly property int first: page.descending ? page.seasonEpisodes.length - index * page.rangeSize : index * page.rangeSize + 1
                        readonly property int last: page.descending ? Math.max(1, first - page.rangeSize + 1) : Math.min(page.seasonEpisodes.length, first + page.rangeSize - 1)
                        text: first + "–" + last
                        selected: page.range === index
                        onClicked: page.range = index
                    }
                }
            }

            Flow {
                id: episodeFlow
                visible: page.tab === "episodes"
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 16
                readonly property int columns: Math.max(2, Math.floor((width + spacing) / (250 + spacing)))
                readonly property real cardWidth: (width - (columns - 1) * spacing) / columns
                readonly property real cardHeight: cardWidth * 9 / 16 + 54
                // The rows in view, and a screen more each way.
                readonly property real above: flick.contentY - y
                readonly property int firstRow: Math.floor((above - flick.height) / (cardHeight + spacing))
                readonly property int lastRow: Math.floor((above + 2 * flick.height) / (cardHeight + spacing))
                Repeater {
                    model: page.visibleEpisodes
                    // A card is made as it nears the screen, off the frame, and stays.
                    delegate: Item {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property int row: Math.floor(index / episodeFlow.columns)
                        width: episodeFlow.cardWidth
                        height: episodeFlow.cardHeight
                        Loader {
                            id: card
                            property bool made: false
                            anchors.fill: parent
                            asynchronous: true
                            active: made || (slot.row >= episodeFlow.firstRow && slot.row <= episodeFlow.lastRow)
                            onLoaded: made = true
                            sourceComponent: AbstractButton {
                                readonly property var modelData: slot.modelData
                                id: ep
                                readonly property var state: page.progress[modelData.key] || null
                                hoverEnabled: true
                                // By key: a Repeater hands its delegates copies of the
                                // model's objects, so indexOf(modelData) is always -1.
                                readonly property int at: page.episodes.findIndex(e => e.key === modelData.key)
                                readonly property bool picked: page.selecting && page.selection[modelData.key] === true
                                onClicked: page.selecting ? page.pick(at) : page.watch(at)
                                // A long press or right click: mark it (or those
                                // before it) watched, download it; while picking,
                                // everything up to it.
                                onPressAndHold: page.selecting ? page.pickRange(at) : page.episodeMenu(ep, ep.width / 2, ep.width * 9 / 32, modelData)
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    // Mice only: touch taps ignore acceptedButtons.
                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                    onTapped: (point) => page.selecting ? page.pickRange(ep.at) : page.episodeMenu(ep, point.position.x, point.position.y, ep.modelData)
                                }
                                background: null
                                contentItem: Column {
                                    spacing: 8
                                    Item {
                                        width: ep.width
                                        height: width * 9 / 16
                                        Cover {
                                            anchors.fill: parent
                                            source: ep.modelData.image || page.media.banner || page.media.cover || ""
                                            title: ep.modelData.title
                                            zoom: ep.hovered ? 1.05 : 1
                                            Behavior on zoom { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                                        }
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Theme.radiusMd
                                            color: "black"
                                            opacity: ep.hovered ? 0.35 : (ep.state && ep.state.completed ? 0.45 : 0)
                                            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
                                        }
                                        // Picked: a ring and a tick.
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Theme.radiusMd
                                            visible: page.selecting
                                            color: ep.picked ? Theme.alpha(Theme.accent, 0.28) : "transparent"
                                            border.width: ep.picked ? 2 : 0
                                            border.color: Theme.accent
                                            Rectangle {
                                                x: 8
                                                anchors.bottom: parent.bottom
                                                anchors.bottomMargin: 16
                                                width: 26; height: 26; radius: 13
                                                color: ep.picked ? Theme.accent : Theme.alpha("#000000", 0.55)
                                                border.width: ep.picked ? 0 : 2
                                                border.color: "white"
                                                Icon { anchors.centerIn: parent; visible: ep.picked; name: "check"; size: 15; color: Theme.accentInk }
                                            }
                                        }
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: 46
                                            height: 46
                                            radius: 23
                                            color: Theme.alpha("#ffffff", 0.92)
                                            scale: ep.hovered && !page.selecting ? 1 : 0.6
                                            opacity: ep.hovered && !page.selecting ? 1 : 0
                                            Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutBack } }
                                            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                                            Icon { anchors.centerIn: parent; anchors.horizontalCenterOffset: 2; name: "play"; size: 20; color: "#111" }
                                        }
                                        Rectangle {
                                            x: 8; y: 8
                                            height: 22
                                            width: epNum.implicitWidth + 14
                                            radius: 6
                                            color: Theme.alpha("#000000", 0.65)
                                            Text { id: epNum; anchors.centerIn: parent; text: "EP " + ep.modelData.number; color: "white"; font.family: Theme.fontSans; font.pixelSize: 11; font.weight: Font.Bold }
                                        }
                                        // Download: start it, see it go, or delete it.
                                        IconButton {
                                            readonly property var job: page.downloadStates[ep.modelData.key] || null
                                            visible: page.canDownload || job !== null
                                            anchors.right: parent.right
                                            anchors.top: parent.top
                                            anchors.margins: 4
                                            diameter: 32
                                            iconSize: 16
                                            iconName: !job ? "download" : job.status === "done" ? "check" : job.status === "failed" ? "triangle-alert" : job.status === "running" ? "loader-circle" : "clock"
                                            iconColor: "white"
                                            background: Rectangle { radius: 16; color: Theme.alpha("#000000", 0.6) }
                                            tip: !job ? qsTr("Download")
                                                : job.status === "done" ? qsTr("Downloaded · manage download")
                                                : job.status === "failed" ? qsTr("Download failed: try again")
                                                : job.status === "running" && job.total > 0 ? Math.floor(job.done / job.total * 100) + "%" + qsTr(": stop")
                                                : qsTr("Waiting: stop")
                                            onClicked: {
                                                if (!job) page.download([ep.modelData])
                                                else if (job.status === "failed") page.download([ep.modelData])
                                                else if (job.status === "done") removal.get().ask(page.seriesId, [ep.modelData])
                                                else Downloads.removeUnit(page.seriesId, ep.modelData.key)
                                            }
                                            onPressAndHold: if (job?.status === "done") removal.get().ask(page.seriesId, [ep.modelData])
                                        }
                                        Rectangle {
                                            visible: ep.state !== null
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.margins: 8
                                            height: 4
                                            radius: 2
                                            color: Theme.alpha("#000000", 0.5)
                                            Rectangle {
                                                width: parent.width * (ep.state ? (ep.state.completed ? 1 : Math.max(0.04, ep.state.percent)) : 0)
                                                height: parent.height
                                                radius: 2
                                                color: "white"
                                            }
                                        }
                                    }
                                    Item {
                                        width: ep.width
                                        height: Math.max(epText.implicitHeight, watchedButton.height)
                                        Column {
                                            id: epText
                                            width: parent.width - watchedButton.width - 6
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 8
                                            Text {
                                                width: parent.width
                                                text: ep.modelData.title
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.textSm
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                width: parent.width
                                                text: [ep.modelData.airDate || ep.modelData.released ? App.relativeTime(ep.modelData.airDate || ep.modelData.released) : "",
                                                       ep.modelData.filler ? qsTr("Filler") : ""].filter(s => s).join(" · ")
                                                color: Theme.textFaint
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.textXs
                                            }
                                        }
                                        // Watched, or not, without playing it.
                                        IconButton {
                                            id: watchedButton
                                            readonly property bool on: !!(ep.state && ep.state.completed)
                                            anchors.right: parent.right
                                            anchors.rightMargin: -4
                                            anchors.verticalCenter: parent.verticalCenter
                                            diameter: 32
                                            iconSize: 16
                                            iconName: on ? "circle-check" : "circle"
                                            iconColor: on ? Theme.accent : Theme.textFaint
                                            tip: on ? qsTr("Watched: mark unwatched") : qsTr("Mark as watched")
                                            onClicked: page.markWatched(ep.modelData, !on)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            StateView {
                width: parent.width
                height: visible ? 220 : 0
                // Only on the episodes tab (StateView shows itself when needed).
                task: page.tab !== "episodes" ? null : page.malTask && !page.malTask.ok ? page.malTask : page.episodesTask
                empty: page.tab === "episodes" && page.episodesTask && page.episodesTask.ok && page.episodes.length === 0 && page.seasons.length === 0
                emptyTitle: qsTr("No episodes yet")
                emptyText: page.fromSource ? qsTr("The source lists no episodes for it.")
                    : page.media.nextEpisode ? qsTr("Episode ") + page.media.nextEpisode + qsTr(" airs ") + App.relativeTime(page.media.nextAiringAt) + "." : qsTr("This show has not aired yet.")
                emptyIcon: "calendar"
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
                visible: !!offer.pkg && page.tab === "episodes"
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

            // Its comic and novel, and where it leaves off in them.
            StoryPanel {
                width: parent.width
                seriesId: page.seriesId
                media: "anime"
                title: page.media.title || ""
                anilistId: page.fromSource ? 0 : page.anilistId
            }

            Shelf {
                title: qsTr("Related")
                items: page.fromSource ? (page.relatedTask?.ok ? page.relatedTask.result : []) : (page.media.relations || []).map(r => Object.assign({ media: "anime", id: Anime.seriesId(r.anilistId) }, r))
                subtitleFor: (it) => page.fromSource ? it.sourceLabel : it.relation + (it.format ? " · " + it.format : "")
                onOpened: (it, cover) => Router.openSeries(it, cover)
            }
            Shelf {
                title: qsTr("You might also like")
                items: page.recsTask && page.recsTask.ok ? page.recsTask.result : []
                subtitleFor: (it) => [it.format, it.year].filter(Boolean).join(" · ")
                onOpened: (it, cover) => Router.openSeries(it, cover)
            }
        }
    }

    BackToTop { flick: flick }

    LazyPanel { id: watchFrom; WatchFromDialog {} }

    LazyPanel {
        id: tracking
        TrackingDialog {
            seriesId: page.seriesId
            media: page.trackMedia
            seriesTitle: page.media.title || ""
        }
    }
}
