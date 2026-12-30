import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A TV show or movie from the TV catalogue (Shows.qml): what it is, its
// seasons, and "Watch from" to find it on the installed show sources. The
// series opened from there carries the catalogue's ids and season, so
// trackers for TV and movies find it without a search.
Item {
    id: page
    property string kind: "tv"          // "tv" or "movie"
    property var summary: ({})
    readonly property int tmdbId: summary.tmdbId || 0
    property var task: Shows.details(kind, tmdbId)
    // Last time's answer, until this one is in (and when none comes).
    function soFar(task) { return !task ? null : task.ok ? task.result : task.partial || null }
    readonly property var show: soFar(task) || summary
    readonly property bool movie: kind === "movie"
    readonly property var seasons: (show.seasons || []).filter(s => s.number > 0)
    // Opened with Watch: "Watch from" as soon as the title is in.
    property bool autoWatch: false
    readonly property Flickable scroller: flick
    function watchNow() {
        if (!autoWatch || !task || !task.done) return
        autoWatch = false
        if (task.ok) watch(movie ? 0 : season)
    }
    Connections {
        target: page.task
        function onFinished() {
            if (page.manualRefresh) {
                page.manualRefresh = false
                Router.toast(page.task && page.task.ok ? qsTr("Details refreshed") : qsTr("Could not refresh details"),
                             page.task && page.task.ok ? "success" : "error")
            }
            page.watchNow()
        }
    }
    Component.onCompleted: { if (aboutShown) aboutSeen = true; loadSeason(); Qt.callLater(watchNow) }
    readonly property bool overTop: true
    readonly property bool topDark: head.tall && bar.ground < 0.5
    readonly property bool ownsWhite: true
    readonly property real inset: Router.shell?.topInset ?? 0

    // What is asked for only once its tab is opened stays after that.
    property string tab: "episodes"
    readonly property bool listed: !movie && (seasons.length > 0 || (!!task && task.loading && !show.overview))
    readonly property bool aboutShown: !listed || tab === "about"
    property bool aboutSeen: false
    onAboutShownChanged: if (aboutShown) aboutSeen = true
    readonly property var collectionTask: aboutSeen && show.collection ? Shows.collection(show.collection.id) : null

    // The season whose episodes are listed, and the one "Watch from" looks for.
    property int season: 1
    property var seasonTask: null
    property string asked: ""
    function loadSeason() {
        const key = listed && tmdbId > 0 && seasons.length > 0 ? tmdbId + "/" + season : ""
        if (key === asked) return
        asked = key
        seasonTask = key ? Shows.season(tmdbId, season) : null
    }
    onSeasonChanged: loadSeason()
    onListedChanged: loadSeason()
    readonly property var episodes: (soFar(seasonTask)?.episodes || []).map(ep => ({
        key: season + "/" + ep.number, number: ep.number, title: ep.title, image: ep.still || "", airDate: ep.airDate || "", duration: ep.runtime || 0,
        upcoming: !ep.airDate || new Date(ep.airDate) > new Date()
    }))
    onSeasonsChanged: {
        if (seasons.length > 0 && !seasons.some(s => s.number === season)) season = seasons[0].number
        loadSeason()
    }
    function showSeason(number) { flick.showList(); season = number }
    function seasonName(s) { return s.name || qsTr("Season %1").arg(s.number) }
    readonly property bool boxes: App.settings.episodeLayout === "numbers"
    // Another season, or the other view, comes up into its place.
    readonly property string arrangement: [boxes, episodes.length > 0 ? season : 0].join()
    onArrangementChanged: if (settled && !aboutShown && episodes.length > 0) arrive.rise()
    property bool settled: false
    Timer { interval: Motion.page + 200; running: true; onTriggered: page.settled = true }
    Arrive { id: arrive }

    // The episode pressed: played as soon as where to watch it is picked.
    property int wanted: 0
    function watch(number, episode, ask) {
        if (number > 0) season = number
        wanted = episode || 0
        const ids = { tmdb: tmdbId, imdb: show.imdbId || "", tvdb: show.tvdbId || 0 }
        const names = [show.originalTitle].concat(movie || number <= 1 ? [] : [show.title + " Season " + number])
        watchFrom.start({ title: movie || number <= 1 ? show.title : show.title + " Season " + number,
                          titles: names.filter(Boolean), anilistId: 0, kind: movie ? "movie" : "series",
                          season: movie ? 0 : number, year: Number(show.year) || 0, externalIds: ids }, false, !ask)
    }

    WatchFromDialog {
        id: watchFrom
        onChosen: (picked) => {
            if (!picked.source) return
            Router.openShowFrom({
                media: "anime", source: picked.source, url: picked.url, sourceUrl: picked.url,
                title: picked.title, cover: page.show.cover || "", banner: page.show.banner || "",
                mediaKind: page.movie ? "movie" : "series",
                externalIds: { tmdb: page.tmdbId, imdb: page.show.imdbId || "", tvdb: page.show.tvdbId || 0 },
                season: page.movie ? 0 : page.season,
                catalogTitle: page.show.title || ""
            }, page.wanted, page.season)
            page.wanted = 0
        }
    }

    property bool manualRefresh: false
    function moreItems() {
        return [
            { visible: watchFrom.usual(movie ? "movie" : "series") !== "", icon: "server", text: qsTr("Watch from"), run: () => watch(movie ? 0 : season, 0, true) },
            { visible: !!show.trailer, icon: "circle-play", text: qsTr("Trailer"), run: () => App.openUrl(show.trailer) },
            Router.recommendEntry({ media: "anime", title: show.title || "", cover: show.cover || "", source: "", sourceUrl: Shows.pageUrl(kind, tmdbId) }),
            { visible: !!(show.title || ""), icon: "copy", text: qsTr("Copy title"), run: () => { App.copy(show.title || ""); Router.toast(qsTr("Title copied"), "success") } },
            { visible: tmdbId > 0, icon: "link", text: qsTr("Copy link"), run: () => { App.copy(Shows.pageUrl(kind, tmdbId)); Router.toast(qsTr("Link copied"), "success") } },
            { icon: "external-link", text: qsTr("Open on TMDB"), run: () => App.openUrl(Shows.pageUrl(kind, tmdbId)) },
            { icon: "refresh-cw", text: qsTr("Refresh"), run: () => { page.manualRefresh = true; task = Shows.details(kind, tmdbId) } }
        ]
    }
    function openMore(anchor) { moreMenu.openAt(anchor, moreItems()) }
    MoreMenu { id: moreMenu; heading: page.show.title || "" }
    ActionMenu { id: picker; implicitWidth: 220 }
    LazyPanel {
        id: listSheet
        SheetDialog {
            heading: qsTr("Episodes")
            SheetChips {
                label: qsTr("View")
                options: [{ text: qsTr("Pictures"), on: !page.boxes, run: () => { flick.showList(); App.setSetting("episodeLayout", "pictures") } },
                          { text: qsTr("Numbers"), on: page.boxes, run: () => { flick.showList(); App.setSetting("episodeLayout", "numbers") } }]
            }
        }
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        anchors.topMargin: -page.inset
        property bool keepTabs: false
        contentHeight: Math.max(column.height + 48, keepTabs ? tabSlot.y + height - bar.height - bottomMargin : 0)
        // Another list in the same place: its start, if the last one was
        // scrolled into.
        function showList() {
            keepTabs = true
            contentY = Math.min(contentY, Math.max(0, tabSlot.y - bar.height))
        }
        // (As AnimeDetails: the row of tabs stays where it is on the screen.)
        function switchTab(value) {
            if (value === page.tab) return
            const at = Math.max(bar.height, tabSlot.y - contentY)
            keepTabs = true
            arrive.side(value === "about" ? 1 : -1)
            page.tab = value
            const place = () => { contentY = Math.max(0, tabSlot.y - at) }
            place()
            Qt.callLater(place)
        }

        DetailsTabs {
            id: tabRow
            visible: page.listed
            z: 4
            y: Math.max(tabSlot.y, flick.contentY + bar.height)
            stuck: flick.contentY + bar.height > tabSlot.y + 0.5
            model: [{ key: "episodes", label: qsTr("Episodes"), count: page.episodes.length }, { key: "about", label: qsTr("About") }]
            current: page.tab
            onPicked: (key) => flick.switchTab(key)
            ToolWord {
                id: pickerWord
                visible: page.tab === "episodes" && page.seasons.length > 1
                text: qsTr("S%1").arg(page.season)
                onClicked: picker.openAt(pickerWord, 0, height, page.seasons.map(s => ({
                    text: page.seasonName(s), checked: s.number === page.season, run: () => page.showSeason(s.number) })))
            }
            IconButton {
                visible: page.tab === "episodes" && page.episodes.length > 0
                anchors.verticalCenter: parent.verticalCenter
                diameter: 44
                iconSize: 20
                iconName: "sliders-horizontal"
                tip: qsTr("Episode list")
                onClicked: listSheet.open()
            }
        }

        Column {
            id: column
            width: parent.width

            ShowHead {
                id: head
                show: Object.assign({}, page.show, { description: page.show.overview || "" })
                logoOf: page.tmdbId ? { kind: page.kind, tmdbId: page.tmdbId, title: page.show.title || "" } : null
                here: page.visible
                facts: [tall ? "" : (page.show.makers || []).slice(0, 2).join(", "), page.show.year || "",
                        page.movie && page.show.runtime ? qsTr("%1 min").arg(page.show.runtime) : "",
                        page.seasons.length === 1 ? qsTr("1 season") : page.seasons.length ? qsTr("%1 seasons").arg(page.seasons.length) : "",
                        page.show.nextEpisode && page.show.nextEpisode.airDate ? qsTr("Ep %1 %2").arg(page.show.nextEpisode.number).arg(Router.ago(page.show.nextEpisode.airDate)) : page.show.rating || "", page.show.score ? "★ " + Math.round(page.show.score) + "%" : ""]
                primaryText: qsTr("Watch")
                primaryDetail: page.movie || page.seasons.length < 2 ? "" : qsTr("Season %1").arg(page.season)
                keepable: false
                waiting: !!page.task && page.task.loading
                extra: [
                    { visible: !!page.show.trailer, icon: "circle-play", text: qsTr("Trailer"), run: () => App.openUrl(page.show.trailer) },
                    { visible: !tall, icon: "ellipsis", text: qsTr("More"), run: (anchor) => page.openMore(anchor) }
                ]
                scrolled: flick.contentY
                inset: page.inset
                pageHeight: page.height + page.inset
                barHeight: bar.height
                onPrimary: page.watch(page.movie ? 0 : page.season)
            }
            Item { id: tabSlot; width: 1; height: tabRow.visible ? tabRow.height : 0 }

            Column {
                visible: !page.aboutShown
                width: parent.width
                topPadding: page.boxes ? 14 : Theme.compact ? 6 : 18
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                EpisodeFlow {
                    width: parent.width
                    view: flick
                    episodes: page.episodes
                    waiting: !!page.seasonTask && page.seasonTask.loading
                    boxes: page.boxes
                    marks: false
                    picture: page.show.banner || page.show.cover || ""
                    onOpened: (ep) => page.watch(page.season, ep.number)
                    onMenuRequested: (anchor, x, y, ep) => picker.openAt(anchor, x, y, [
                        { text: qsTr("Watch from"), icon: "server", run: () => page.watch(page.season, ep.number, true) }])
                }
                EmptyLine {
                    visible: !!page.seasonTask && !page.seasonTask.loading && page.episodes.length === 0
                    text: qsTr("No episodes yet")
                }
            }

            Loader {
                width: parent.width
                active: page.aboutSeen
                visible: page.aboutShown
                opacity: page.listed ? arrive.shown : 1
                transform: Translate { x: arrive.dx; y: arrive.dy }
                sourceComponent: AboutPanel {
                    series: page.show
                    summary: false
                    facts: [
                        { label: page.movie ? qsTr("Studio") : qsTr("Made by"), value: (page.show.makers || []).join(", ") },
                        { label: qsTr("Year"), value: page.show.year ? String(page.show.year) : "" },
                        { label: qsTr("Status"), value: Router.word(page.show.status) },
                        { label: qsTr("Length"), value: page.show.runtime ? (page.movie ? qsTr("%1 min") : qsTr("%1 min each")).arg(page.show.runtime) : "" },
                        { label: qsTr("Next episode"), value: page.show.nextEpisode && page.show.nextEpisode.airDate ? qsTr("Ep %1 %2").arg(page.show.nextEpisode.number).arg(Router.ago(page.show.nextEpisode.airDate)) : "" },
                        { label: qsTr("Rating"), value: page.show.score ? "★ " + Math.round(page.show.score) + "%" : "" },
                        { label: qsTr("Age rating"), value: page.show.rating || "" }
                    ]
                    rows: [
                        Router.friendsRow("anime", [page.show.title]),
                        { visible: !!page.show.trailer, icon: "circle-play", label: qsTr("Trailer"), external: true, run: () => App.openUrl(page.show.trailer) },
                        { icon: "external-link", label: qsTr("Open on TMDB"), external: true, run: () => App.openUrl(Shows.pageUrl(page.kind, page.tmdbId)) }
                    ]
                    Shelf {
                        title: qsTr("Cast")
                        items: page.show.cast || []
                        cardWidth: Math.round((Theme.compact ? 92 : 112) * Theme.coverScale)
                        subtitleFor: (it) => it.role || ""
                        onOpened: (it) => App.openUrl("https://www.themoviedb.org/person/" + it.personId)
                    }
                    Shelf {
                        title: page.show.collection ? page.show.collection.name : ""
                        items: page.collectionTask && page.collectionTask.ok ? page.collectionTask.result.parts : []
                        subtitleFor: (it) => it.year ? String(it.year) : ""
                        onOpened: (it, cover) => Router.openShow("movie", it, cover)
                    }
                    Shelf {
                        title: qsTr("More like this")
                        items: page.show.recommendations || []
                        subtitleFor: (it) => it.year ? String(it.year) : ""
                        onOpened: (it, cover) => Router.openShow(page.kind, it, cover)
                    }
                }
            }

            StateView {
                width: parent.width
                height: visible ? Math.max(200, needs) : 0
                visible: !!page.task && !page.task.loading && !page.task.ok && !page.summary.overview
                task: page.task
                onRetry: page.task = Shows.details(page.kind, page.tmdbId)
            }
        }
    }

    DetailsBar {
        id: bar
        y: -page.inset
        inset: page.inset
        title: page.show.title || ""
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
}
