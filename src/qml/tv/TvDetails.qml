import QtQuick
import Scancore

// A title on the TV: its art, what it is and Watch (or Resume) at the top;
// its episodes underneath (in ranges or seasons), or titles like it.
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
    readonly property var show: showTask && showTask.ok ? showTask.result : summary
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
        : fromSource ? (episodesTask && episodesTask.ok ? episodesTask.result.series : summary)
        : mediaTask && mediaTask.ok ? mediaTask.result : Object.assign({ anilistId: anilistId }, summary)
    readonly property var series: tmdb ? null : fromSource ? media : Anime.seriesFor(media)
    readonly property string seriesId: tmdb ? "" : fromSource ? (summary.id || media.id || "") : Anime.seriesId(anilistId)
    readonly property var episodes: tmdb || !episodesTask || !episodesTask.ok ? [] : fromSource ? VideoPrefs.oneAudio(episodesTask.result.episodes) : episodesTask.result
    readonly property string mediaKind: media.mediaKind || (media.extra || {}).mediaKind || summary.mediaKind || ""
    readonly property bool film: movie || (fromSource && (mediaKind === "movie" || media.single === true || (media.extra || {}).single === true))
    readonly property bool loading: tmdb ? !(showTask && showTask.done) : !(episodesTask && episodesTask.done)

    property int libraryRevision: Library.revision
    Connections { target: Library; function onChanged() { if (page.visible) page.libraryRevision = Library.revision } }
    onVisibleChanged: if (visible) libraryRevision = Library.revision
    readonly property var progress: { App.dependOn(page.libraryRevision); return seriesId ? Library.progressMap(seriesId) : ({}) }
    readonly property bool saved: { App.dependOn(page.libraryRevision); return !!seriesId && Library.isSaved(seriesId) }
    Component.onCompleted: { if (seriesId) Library.markSeen(seriesId); enter(0) }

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
                if (last.completed && i + 1 < episodes.length) return { index: i + 1, label: qsTr("Play E%1").arg(episodes[i + 1].number || i + 2) }
                return { index: i, label: qsTr("Resume E%1").arg(episodes[i].number || i + 1) }
            }
        }
        return { index: 0, label: qsTr("Play E%1").arg(episodes[0].number || 1) }
    }

    // ------------------------------------------------------------ what shows
    function strip(html) { return String(html || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim() }
    readonly property string title: tmdb ? show.title || "" : media.title || summary.title || summary.catalogTitle || ""
    readonly property string overview: tmdb ? show.overview || "" : strip(media.description || summary.description)
    readonly property string wide: {
        if (tmdb) return show.backdrop ? show.backdrop.replace("/w780/", "/w1280/") : ""
        return media.banner || (media.extra || {}).banner || summary.banner || ""
    }
    readonly property string poster: tmdb ? show.cover || "" : media.cover || summary.cover || ""
    readonly property string referer: fromSource ? Anime.imageReferer(media.source || summary.source || "") : ""
    readonly property string kicker: tmdb ? (movie ? qsTr("Movie") : qsTr("Series"))
        : fromSource ? Anime.sourceLabel(media.source || summary.source || "") : qsTr("Anime")
    readonly property var tags: {
        if (tmdb) return [show.year, movie && show.runtime ? qsTr("%1 min").arg(show.runtime) : "",
                          !movie && tmdbSeasons.length ? (tmdbSeasons.length === 1 ? qsTr("1 season") : qsTr("%1 seasons").arg(tmdbSeasons.length)) : "",
                          show.rating || "", show.score ? "★ " + Math.round(show.score) + "%" : ""].concat((show.genres || []).slice(0, 2)).filter(Boolean)
        const m = media
        return [m.status, m.year, !film && (m.episodes || episodes.length) ? qsTr("%1 episodes").arg(m.episodes || episodes.length) : "",
                m.duration ? qsTr("%1 min").arg(m.duration) : "", m.score ? "★ " + m.score + "%" : ""].concat((m.genres || []).slice(0, 2)).filter(Boolean)
    }

    // ------------------------------------------------------------ watching
    WatchFromDialog {
        id: watchFrom
        onChosen: (picked) => {
            if (!picked.source) return
            const props = {
                media: "anime", source: picked.source, url: picked.url, sourceUrl: picked.url,
                title: picked.title, cover: page.show.cover || "", banner: page.wide,
                mediaKind: page.movie ? "movie" : "series",
                externalIds: { tmdb: page.tmdbId, imdb: page.show.imdbId || "", tvdb: page.show.tvdbId || 0 },
                season: page.movie ? 0 : page.tmdbSeason, catalogTitle: page.show.title || ""
            }
            if (page.tv) page.tv.push("pages/AnimeDetails.qml", { sourceUrl: picked.url, summary: props, autoResume: true, playEpisode: page.pending })
            page.pending = null
        }
    }
    property var pending: null
    // The catalogue: find it on the sources (season `season`, from episode).
    function watchFromSources(season, episode) {
        tmdbSeason = season || tmdbSeason
        pending = episode ? { season: tmdbSeason, number: episode } : null
        const n = tmdbSeason
        const ids = { tmdb: tmdbId, imdb: show.imdbId || "", tvdb: show.tvdbId || 0 }
        const names = [show.originalTitle].concat(movie || n <= 1 ? [] : [show.title + " Season " + n])
        watchFrom.start({ title: movie || n <= 1 ? show.title : show.title + " Season " + n,
                          titles: names.filter(Boolean), anilistId: 0, kind: movie ? "movie" : "series",
                          season: movie ? 0 : n, externalIds: ids }, false)
    }
    function watch(i) {
        if (tmdb) { watchFromSources(movie ? 0 : tmdbSeason, 0); return }
        if (i < 0 || i >= episodes.length) return
        if (seriesId) Library.markSeen(seriesId)
        Router.openWatch(media, episodes, i)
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
        if (autoResume && episodesTask && episodesTask.done) {
            autoResume = false
            if (!episodesTask.ok || !episodes.length) return
            let i = resumeInfo.index
            if (playEpisode) {
                const at = episodes.findIndex(e => Number(e.number) === playEpisode.number
                    && (e.season === undefined || e.season === null || Number(e.season) === playEpisode.season))
                if (at >= 0) i = at
            }
            watch(i)
        }
    }
    Connections { target: page.showTask; function onFinished() { page.autoStart() } }
    Connections { target: page.episodesTask; function onFinished() { page.autoStart() } }
    Timer { running: true; interval: 50; onTriggered: page.autoStart() }

    // ------------------------------------------------------------ lower part
    // "episodes" or "more".
    property string tab: film ? "more" : "episodes"
    readonly property var seasonNumbers: tmdb ? tmdbSeasons.map(s => s.number)
        : Array.from(new Set(episodes.filter(e => e.season !== undefined && e.season !== null).map(e => Number(e.season)))).sort((a, b) => a - b)
    property int seasonAt: 0
    readonly property int rangeSize: episodes.length > 1000 ? 100 : episodes.length > 240 ? 50 : 24
    property int range: 0
    readonly property var seasonEpisodes: {
        if (tmdb) return []
        if (seasonNumbers.length > 1) return episodes.filter(e => Number(e.season) === seasonNumbers[seasonAt])
        return episodes
    }
    readonly property var chips: {
        if (tab !== "episodes") return []
        if (seasonNumbers.length > 1) return seasonNumbers.map(n => qsTr("Season %1").arg(n))
        if (seasonEpisodes.length <= rangeSize) return []
        const out = []
        for (let i = 0; i < seasonEpisodes.length; i += rangeSize) {
            const a = seasonEpisodes[i].number || i + 1
            const b = seasonEpisodes[Math.min(seasonEpisodes.length, i + rangeSize) - 1].number || Math.min(seasonEpisodes.length, i + rangeSize)
            out.push(a + "–" + b)
        }
        return out
    }
    readonly property int chipAt: seasonNumbers.length > 1 ? seasonAt : range
    function pickChip(i) {
        if (seasonNumbers.length > 1) {
            seasonAt = i
            if (tmdb) tmdbSeason = seasonNumbers[i]
            range = 0
        } else range = i
    }
    // Show the range or season with the episode to watch next.
    onEpisodesChanged: {
        const ep = episodes[resumeInfo.index]
        if (!ep) return
        if (seasonNumbers.length > 1) seasonAt = Math.max(0, seasonNumbers.indexOf(Number(ep.season)))
        const inSeason = seasonEpisodes.findIndex(e => e.key === ep.key)
        range = Math.max(0, Math.floor(inSeason / rangeSize))
    }

    function episodeCard(e) {
        const p = progress[e.key] || {}
        const pos = p.position || {}
        const left = pos.duration > 0 ? Math.round((pos.duration - (pos.seconds || 0)) / 60) : 0
        const started = !p.completed && (p.percent || 0) > 0.02
        return { key: e.key, title: e.title || qsTr("Episode %1").arg(e.number), ep: "EP " + (e.number || ""),
                 wide: e.image || e.still || "", poster: page.poster, referer: page.referer,
                 unitShort: "E" + (e.number || ""), watched: !!p.completed,
                 progress: started ? p.percent : -1,
                 sub: started && left > 0 ? qsTr("%1 min left").arg(left) : media.duration ? qsTr("%1 min").arg(media.duration) : "",
                 episode: e }
    }
    readonly property var episodeCards: {
        if (tab !== "episodes") return []
        if (tmdb) {
            if (!seasonTask || !seasonTask.ok) return []
            return (seasonTask.result.episodes || []).map(e => ({
                key: "s" + tmdbSeason + "e" + e.number, title: e.title || qsTr("Episode %1").arg(e.number), ep: "EP " + e.number,
                wide: e.still || "", poster: page.poster, unitShort: "E" + e.number,
                sub: e.runtime ? qsTr("%1 min").arg(e.runtime) : "", tmdbEpisode: e.number }))
        }
        return seasonEpisodes.slice(range * rangeSize, (range + 1) * rangeSize).map(episodeCard)
    }
    readonly property var moreCards: {
        if (tmdb) return (show.recommendations || []).filter(t => t.cover).map(t => ({
            key: "t" + t.tmdbId, title: t.title, poster: t.cover, open: () => Router.openShow(t.kind || page.kind, t, null) }))
        if (!recsTask || !recsTask.ok) return []
        return Array.from(recsTask.result || []).map(m => ({ key: m.id || ("a" + m.anilistId), title: m.title, poster: m.cover,
            open: () => Router.openSeries(m, null) }))
    }
    readonly property bool hasEpisodes: !film && (tmdb ? tmdbSeasons.length > 0 : episodes.length > 0 || loading)
    readonly property bool hasMore: moreCards.length > 0
    readonly property var tabs: [hasEpisodes ? "episodes" : "", hasMore ? "more" : ""].filter(Boolean)
    onTabsChanged: if (tabs.length && tabs.indexOf(tab) < 0) tab = tabs[0]
    function openCard(card) {
        if (card.open) { card.open(); return }
        if (card.tmdbEpisode) { watchFromSources(tmdbSeason, card.tmdbEpisode); return }
        // By key: a list hands its cards copies of the episodes.
        if (card.episode) watch(episodes.findIndex(e => e.key === card.episode.key))
    }

    // ------------------------------------------------------------ focus
    // "buttons", "tabs" (the tabs and the chips beside them) or "rail".
    property string zone: "buttons"
    property int buttonAt: 0
    property int tabAt: 0
    readonly property var buttonItems: [playButton, saveButton, trailerButton].filter(b => b.visible)
    readonly property int tabCount: tabs.length + chips.length
    function focusIn() {
        if (zone === "rail" && rail.items.length) rail.forceActiveFocus()
        else if (zone === "tabs" && tabCount) tabStops.itemAt(tabAt) ? tabStops.itemAt(tabAt).forceActiveFocus() : chipStops.itemAt(tabAt - tabs.length).forceActiveFocus()
        else { zone = "buttons"; (buttonItems[Math.min(buttonAt, buttonItems.length - 1)] || playButton).forceActiveFocus() }
    }
    function focusTab(i) {
        tabAt = Math.max(0, Math.min(tabCount - 1, i))
        zone = "tabs"
        focusIn()
    }
    function down() {
        if (zone === "buttons") {
            if (tabs.length > 1 || chips.length) { focusTab(Math.min(tabAt, tabCount - 1)) ; return }
            if (rail.items.length) { zone = "rail"; focusIn() }
        } else if (zone === "tabs" && rail.items.length) { zone = "rail"; focusIn() }
    }
    function up() {
        if (zone === "rail") { if (tabs.length > 1 || chips.length) focusTab(tabAt); else { zone = "buttons"; focusIn() } }
        else if (zone === "tabs") { zone = "buttons"; focusIn() }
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
        referer: page.referer
        settleDelay: 0
        opacity: Tv.phase(page.enterT, 0, 1600, [0.2, 0.6, 0.2, 1])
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

        Text {
            text: page.kicker.toUpperCase()
            color: Tv.textSoft
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
            opacity: page.rise(0)
            transform: Translate { y: page.lift(0) }
        }
        Item { width: 1; height: 16 }
        Text {
            width: parent.width
            text: page.title
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 84
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -84 * 0.025
            elide: Text.ElideRight
            opacity: page.rise(60)
            transform: Translate { y: page.lift(60) }
        }
        Item { width: 1; height: 26 }
        Flow {
            width: parent.width
            spacing: 10
            opacity: page.rise(120)
            transform: Translate { y: page.lift(120) }
            Repeater {
                model: page.tags
                Rectangle {
                    required property var modelData
                    width: tagText.implicitWidth + 36
                    height: 44
                    radius: 22
                    color: Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.12)
                    Text {
                        id: tagText
                        anchors.centerIn: parent
                        text: String(parent.modelData)
                        color: "#e4e4e7"
                        font.family: Tv.sans
                        font.pixelSize: 20
                        font.weight: Font.Medium
                        font.variableAxes: ({ "wght": 500 })
                    }
                }
            }
        }
        Item { width: 1; height: 32 }
        Row {
            spacing: 16
            opacity: page.rise(180)
            transform: Translate { y: page.lift(180) }
            TvButton {
                id: playButton
                kind: "primary"
                icon: "play"
                text: page.resumeInfo.label
                enabled: page.tmdb ? !!page.showTask && page.showTask.ok : page.episodes.length > 0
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
                id: trailerButton
                visible: !!page.show.trailer
                kind: "glassy"
                icon: "circle-play"
                iconSize: 28
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(trailerButton) }
                onActivated: App.openUrl(page.show.trailer)
            }
        }
        Item { width: 1; height: 30 }
        Text {
            width: 800
            text: page.overview
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
            lineHeightMode: Text.FixedHeight
            lineHeight: 36
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            opacity: page.rise(240) * page.overviewShown
            transform: Translate { y: page.lift(240) }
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
            // Episodes | More like this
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
                                color: tabStop.focused ? Tv.focus : tabStop.on ? Tv.surface2 : "transparent"
                                border.width: tabStop.on && !tabStop.focused ? 1.5 : 0
                                border.color: Tv.borderStrong
                                Behavior on color { ColorAnimation { duration: Tv.quick } }
                            }
                            Text {
                                id: tabLabel
                                anchors.centerIn: parent
                                text: tabStop.modelData === "episodes" ? qsTr("Episodes") : qsTr("More like this")
                                color: tabStop.focused ? Tv.focusInk : tabStop.on ? Tv.text : Tv.textMuted
                                font.family: Tv.sans
                                font.pixelSize: 21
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
                text: page.tab === "episodes" ? qsTr("Episodes") : qsTr("More like this")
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
                    TvControl {
                        id: chip
                        required property string modelData
                        required property int index
                        readonly property bool on: page.chipAt === index
                        width: chipLabel.implicitWidth + 52
                        height: 50
                        onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.tabs.length + index }
                        onActivated: page.pickChip(index)
                        Rectangle {
                            anchors.fill: parent
                            radius: 25
                            color: chip.on ? Tv.text : "transparent"
                            border.width: 1.5
                            border.color: chip.on ? Tv.text : Tv.border
                            Behavior on color { ColorAnimation { duration: Tv.quick } }
                            TvRing { on: chip.focused; radius: 25 }
                        }
                        Text {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: chip.modelData
                            color: chip.on ? Tv.bg : Tv.text
                            font.family: Tv.sans
                            font.pixelSize: 20
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                        }
                    }
                }
            }
        }

        TvRail {
            id: rail
            y: 86 - rail.head
            width: parent.width
            shape: page.tab === "episodes" ? "still" : "poster"
            cardWidth: page.tab === "episodes" ? 352 : 200
            gap: 28
            showTitles: true
            items: page.tab === "episodes" ? page.episodeCards : page.moreCards
            loading: page.tab === "episodes" && (page.loading || (page.tmdb && page.seasonTask && !page.seasonTask.done))
            onActiveFocusChanged: if (activeFocus) page.zone = "rail"
            onOpened: (card) => page.openCard(card)
            // The episode to watch next, when the list arrives.
            onItemsChanged: {
                if (page.tab !== "episodes" || page.tmdb) { current = 0; return }
                const ep = page.episodes[page.resumeInfo.index]
                const at = ep ? items.findIndex(c => c.key === ep.key) : -1
                current = Math.max(0, at)
            }
        }
    }
}
