import QtQuick
import Scancore

// Shows: one page for films, series and anime, as streaming apps have it.
// A spotlight, what you were watching, then rows from the TV catalogue
// (TMDB, in builds with its key), the anime catalogue and the installed
// video sources, each row loading as it nears the screen. The chips narrow
// the page to films, series or anime.
Item {
    id: page
    // "all", "movie", "tv" or "anime".
    property string filter: "all"
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: false
    readonly property Flickable scroller: flick
    readonly property var keeps: ["filter"]
    readonly property bool catalogue: Shows.available
    readonly property bool animeOnly: filter === "anime" || (!catalogue && filter === "all")

    function search(text) {
        Router.openAnimeBrowse({ catalog: catalogue && filter !== "anime" ? filter : "anime", q: text, focus: !text })
    }

    // ------------------------------------------------------------ sources
    readonly property var sources: {
        App.dependOn(Extensions.revision, App.settings.showNsfwSources)
        return Anime.sources().filter(s => s.enabled && (!s.nsfw || App.settings.showNsfwSources === true))
    }
    function typesOf(s) { return Array.from(s.mediaTypes || []) }
    function isAnimeSource(s) {
        const t = typesOf(s)
        return !t.length || t.some(x => ["Anime", "AnimeMovie", "OVA"].includes(x))
    }
    readonly property var shownSources: sources.filter(s => {
        const t = typesOf(s)
        if (filter === "movie") return t.includes("Movie")
        if (filter === "tv") return t.some(x => ["TvSeries", "Cartoon", "AsianDrama", "Documentary"].includes(x))
        if (filter === "anime") return isAnimeSource(s)
        return true
    }).sort((a, b) => Number(isAnimeSource(a)) - Number(isAnimeSource(b)))

    // ------------------------------------------------------------ rows
    property var animeTask: null
    function animeHome() {
        if (!animeTask || (animeTask.done && !animeTask.ok)) animeTask = Anime.home()
        return animeTask
    }
    function tmdbRow(kind, list, title) {
        return { key: kind + ":" + list, title: title, kind: kind, fetch: () => Shows.list(kind, list, 1),
                 more: () => Router.openAnimeBrowse({ catalog: kind, list: list, title: title }) }
    }
    function animeRow(field, title) {
        return { key: "anime:" + field, title: title, anime: true, fetch: () => page.animeHome(),
                 pick: r => r[field] || [], titleOf: field === "season" ? (r => r.seasonName || title) : null,
                 more: field === "season" ? () => Router.openAnimeSchedule() : () => Router.openAnimeBrowse({}),
                 moreText: field === "season" ? qsTr("Schedule") : "" }
    }
    function sourceRows() {
        return shownSources.slice(0, 5).map(s => ({
            key: "source:" + s.key, title: s.label, source: s.key,
            fetch: () => Anime.browse(s.key, "popular", 1, "", []),
            more: () => Router.openSource(s.key) }))
    }
    readonly property var rows: {
        const f = filter
        App.dependOn(Extensions.revision)
        if (animeOnly)
            return [animeRow("trending", qsTr("Trending anime")), animeRow("season", qsTr("This season")),
                    animeRow("popular", qsTr("All-time popular")), animeRow("top", qsTr("Top rated anime"))].concat(sourceRows())
        if (f === "movie")
            return [tmdbRow("movie", "trending", qsTr("Trending movies")), tmdbRow("movie", "popular", qsTr("Popular")),
                    tmdbRow("movie", "now", qsTr("In cinemas")), tmdbRow("movie", "upcoming", qsTr("Coming soon")),
                    tmdbRow("movie", "top", qsTr("Top rated")), tmdbRow("movie", "genre:28", qsTr("Action")),
                    tmdbRow("movie", "genre:35", qsTr("Comedy")), tmdbRow("movie", "genre:878", qsTr("Science fiction")),
                    tmdbRow("movie", "genre:27", qsTr("Horror")), tmdbRow("movie", "genre:16", qsTr("Animation")),
                    tmdbRow("movie", "genre:10749", qsTr("Romance")), tmdbRow("movie", "genre:99", qsTr("Documentary"))].concat(sourceRows())
        if (f === "tv")
            return [tmdbRow("tv", "trending", qsTr("Trending series")), tmdbRow("tv", "popular", qsTr("Popular")),
                    tmdbRow("tv", "now", qsTr("On the air")), tmdbRow("tv", "top", qsTr("Top rated")),
                    tmdbRow("tv", "genre:18", qsTr("Drama")), tmdbRow("tv", "genre:35", qsTr("Comedy")),
                    tmdbRow("tv", "genre:80", qsTr("Crime")), tmdbRow("tv", "genre:10765", qsTr("Sci-fi and fantasy")),
                    tmdbRow("tv", "genre:9648", qsTr("Mystery")), tmdbRow("tv", "genre:16", qsTr("Animation")),
                    tmdbRow("tv", "genre:99", qsTr("Documentary"))].concat(sourceRows())
        const src = sourceRows()
        return [tmdbRow("all", "trending", qsTr("Trending now")), tmdbRow("movie", "popular", qsTr("Popular movies")),
                tmdbRow("tv", "popular", qsTr("Popular series")), animeRow("trending", qsTr("Trending anime"))]
            .concat(src.slice(0, 2))
            .concat([tmdbRow("movie", "now", qsTr("In cinemas")), tmdbRow("tv", "top", qsTr("Top rated series")),
                     tmdbRow("movie", "top", qsTr("Top rated movies")), animeRow("season", qsTr("This season")),
                     tmdbRow("tv", "now", qsTr("On the air"))])
            .concat(src.slice(2))
    }

    // ------------------------------------------------------------ spotlight
    property var spotTask: null
    function loadSpot() {
        // From filter itself: animeOnly may not have caught up yet here.
        const anime = filter === "anime" || (!catalogue && filter === "all")
        spotTask = anime ? animeHome() : Shows.list(filter, "trending", 1)
    }
    onFilterChanged: loadSpot()
    Component.onCompleted: loadSpot()
    function meta(parts) { return parts.filter(Boolean).join("  ·  ") }
    readonly property var spotItems: {
        if (!spotTask || !spotTask.ok) return []
        const r = spotTask.result
        if (animeOnly)
            return (r.spotlight || r.trending || []).filter(m => m.banner).slice(0, 6).map((m, i) => ({
                title: m.title, logo: VideoPrefs.logoOf(m), kicker: qsTr("#%1 in anime").arg(i + 1), overview: (m.description || "").replace(/<[^>]*>/g, ""),
                meta: meta([m.format, m.year, m.score ? m.score + "%" : "", (m.genres || []).slice(0, 2).join(", ")]),
                wide: m.banner, tall: m.cover,
                open: () => Router.openSeries(m, null), watch: () => Router.openSeries(m, null) }))
        return (r.results || []).filter(t => t.backdrop && t.cover).slice(0, 6).map((t, i) => ({
            title: t.title, overview: t.overview, logo: { kind: t.kind, tmdbId: t.tmdbId, title: t.title },
            kicker: qsTr("#%1 this week").arg(i + 1) + "  ·  " + (t.kind === "movie" ? qsTr("Movie") : qsTr("Series")),
            meta: meta([t.year, t.score ? t.score + "%" : ""]),
            wide: t.backdrop.replace("/w780/", "/w1280/"), tall: t.cover.replace("/w342/", "/w780/"),
            open: () => Router.openShow(t.kind, t, null), watch: () => Router.watchShow(t.kind, t) }))
    }

    // ------------------------------------------------------------ continue
    property var historyTask: Library.continueItems("anime", 16)
    property bool libraryStale: false
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; refresh.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.libraryStale = true }
    }
    Timer { id: refresh; interval: 500; onTriggered: page.historyTask = Library.continueItems("anime", 16) }
    property var history: []
    Connections {
        target: page.historyTask
        function onFinished() { page.history = Router.keepTask(page.history, page.historyTask) }
    }

    // A row that asks for its titles once it nears the screen.
    component ShowRow: Shelf {
        id: row
        required property var modelData
        property var task: null
        readonly property var result: task && task.ok ? task.result : null
        title: result && modelData.titleOf ? modelData.titleOf(result) : modelData.title
        items: !result ? [] : modelData.pick ? modelData.pick(result) : (result.results || result.items || [])
        loading: !task || task.loading
        error: task && task.done && !task.ok ? task.error : ""
        verifyUrl: task && task.done ? task.verifyUrl : ""
        refreshable: false
        actionText: modelData.moreText || qsTr("More")
        moreTile: !Theme.compact
        subtitleFor: it => modelData.anime ? [it.format, it.year].filter(Boolean).join(" · ")
            : modelData.kind === "all" ? [it.kind === "movie" ? qsTr("Movie") : qsTr("Series"), it.year].filter(Boolean).join(" · ")
            : it.year ? String(it.year) : ""
        function start() { if (!task && nearPage) task = modelData.fetch() }
        onNearPageChanged: start()
        Component.onCompleted: Qt.callLater(start)
        onRetry: task = modelData.fetch()
        onAction: modelData.more()
        onOpened: (it, cover) => modelData.source || modelData.anime ? Router.openSeries(it, cover)
                                                                      : Router.openShow(it.kind || modelData.kind, it, cover)
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60

        Column {
            id: column
            width: parent.width
            spacing: Theme.sectionGap

            Column {
                width: parent.width
                spacing: 14
                PageHeader {
                    title: qsTr("Shows")
                    keepBeside: true
                    SearchField {
                        visible: !Theme.compact
                        width: 300
                        placeholderText: qsTranslate("AnimePage", "Search shows")
                        onSubmitted: (text) => page.search(text)
                    }
                    IconButton {
                        visible: Theme.compact
                        iconName: "search"
                        tip: qsTranslate("AnimePage", "Search shows")
                        onClicked: page.search("")
                    }
                }
                ChipRow {
                    width: parent.width
                    visible: page.catalogue
                    Chip { text: qsTr("All"); selected: page.filter === "all"; onClicked: page.filter = "all" }
                    Chip { text: qsTr("Movies"); selected: page.filter === "movie"; onClicked: page.filter = "movie" }
                    Chip { text: qsTr("Series"); selected: page.filter === "tv"; onClicked: page.filter = "tv" }
                    Chip { text: qsTr("Anime"); selected: page.filter === "anime"; onClicked: page.filter = "anime" }
                }
            }

            ShowSpotlight {
                items: page.spotItems
                loading: !!page.spotTask && page.spotTask.loading
            }

            Shelf {
                title: qsTranslate("AnimePage", "Continue watching")
                items: page.filter === "all" ? page.history
                    : page.history.filter(it => VideoPrefs.isFilm(it) === (page.filter === "movie"))
                subtitleFor: (it) => VideoPrefs.unitLine(it)
                progressFor: (it) => it.completed ? 1 : (it.percent || 0)
                onOpened: (it, cover) => Router.resume(it)
            }

            Repeater {
                model: page.rows
                delegate: ShowRow {}
            }

            // Every source for this view, and where to add more.
            Column {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 12
                Text {
                    text: qsTr("Sources")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: page.shownSources
                        Chip {
                            required property var modelData
                            text: modelData.label
                            onClicked: Router.openSource(modelData.key)
                        }
                    }
                    Chip {
                        iconName: "puzzle"
                        text: qsTranslate("AnimePage", "Extensions")
                        onClicked: Router.openExtensions()
                    }
                }
            }
        }
    }

    BackToTop { flick: flick }
}
