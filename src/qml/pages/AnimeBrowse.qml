import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Anime search: AniList's, with genre, year, format, status and sort
// filters (opened from an anime's studio, everything that studio made); or,
// Global or Selected (Settings "animeSearch"), the installed anime sources
// at once, a row per source.
Item {
    id: page
    property var initialFilters: ({})
    readonly property string studio: initialFilters.studio || ""
    readonly property int studioId: initialFilters.studioId || 0
    readonly property bool byStudio: studio !== "" || studioId > 0
    property string q: initialFilters.q || ""
    property var genres: initialFilters.genres || []
    property string format: initialFilters.format || ""
    property string status: ""
    property string sort: byStudio ? "POPULARITY_DESC" : ""
    property int yearFrom: 0
    property int yearTo: 0
    property int pageNumber: 1
    property var results: []
    property bool hasNext: false
    property var task: null
    // Installed anime sources, and where search looks.
    readonly property var sources: { App.dependOn(Extensions.revision); return Anime.sources().filter(s => s.enabled) }
    readonly property string mode: byStudio ? "catalogue"
        : App.settings.animeSearch === "global" || App.settings.animeSearch === "picked" ? App.settings.animeSearch : "catalogue"
    readonly property var picks: (App.settings.animeSearchPicks || []).filter(k => sources.some(s => s.key === k))
    readonly property var pickedRows: picks.map(k => sources.find(s => s.key === k))
    // Anime (AniList and the sources), or TV shows or movies from the TV
    // catalogue ("tv", "movie", or "all" for both), when this build has one.
    property string catalog: Shows.available && ["all", "tv", "movie"].includes(initialFilters.catalog) ? initialFilters.catalog : "anime"
    // One of the TV catalogue's lists (Shows.list) while nothing is typed,
    // from a row's More on the Shows page.
    property string list: initialFilters.list || ""
    readonly property bool tv: catalog !== "anime"
    readonly property bool useSources: !tv && mode !== "catalogue"
    property var sourceTask: null
    readonly property var sourceFound: !sourceTask ? null : sourceTask.ok ? sourceTask.result : sourceTask.loading ? (sourceTask.partial || null) : null
    readonly property var providerMap: {
        const map = {}
        for (const p of (sourceFound && sourceFound.providers) || []) map[p.source] = p
        return map
    }
    function choose(m) {
        App.setSetting("animeSearch", m)
        if (m === "picked" && picks.length === 0) pickSheet.start(sources, [])
        Qt.callLater(() => run(true))
    }
    SourcePickSheet {
        id: pickSheet
        onChosen: (keys) => {
            App.setSetting("animeSearchPicks", keys)
            App.setSetting("animeSearch", "picked")
            Qt.callLater(() => page.run(true))
        }
    }
    // One row of them, or one button for all.
    readonly property bool filtersInRow: width >= 1320 && !byStudio && !useSources && !tv
    // The same ones for the sheet phones open, and back from it.
    readonly property var sorts: [["", qsTr("Best match")], ["POPULARITY_DESC", qsTr("Most popular")], ["TRENDING_DESC", qsTr("Trending")],
                                  ["SCORE_DESC", qsTr("Highest rated")], ["START_DATE_DESC", qsTr("Newest")], ["FAVOURITES_DESC", qsTr("Most favourited")]]
    readonly property var formats: [["", qsTr("Any format")], ["TV", "TV"], ["MOVIE", qsTr("Movie")], ["OVA", "OVA"], ["ONA", "ONA"], ["SPECIAL", qsTr("Special")], ["TV_SHORT", qsTr("TV Short")]]
    readonly property var statuses: [["", qsTr("Any status")], ["RELEASING", qsTr("Airing")], ["FINISHED", qsTr("Finished")], ["NOT_YET_RELEASED", qsTr("Upcoming")]]
    readonly property bool filtersSet: sort !== "" || genres.length > 0 || format !== "" || status !== "" || yearFrom > 0 || yearTo > 0
    function sheetFilters(now) {
        const one = (name, list, value) => ({ type: "select", name: name, values: list.map(o => o[1]), state: now ? Math.max(0, list.findIndex(o => o[0] === value)) : 0 })
        const years = page.years.map(y => [y.value, y.label])
        return [one(qsTr("Sort"), sorts, sort),
                { type: "group", name: qsTr("Genres"), filters: Anime.genres().map(g => ({ type: "checkbox", name: g, state: now && genres.includes(g) })) },
                one(qsTr("Format"), formats, format), one(qsTr("Status"), statuses, status),
                one(qsTr("From"), years, yearFrom), one(qsTr("To"), years, yearTo)]
    }
    readonly property var filterDefaults: sheetFilters(false)
    function filterStates() { return sheetFilters(true) }
    LazyPanel {
        id: filterDialog
        FilterSheet {
            onFiltersApplied: (s) => {
                page.sort = page.sorts[s[0].state][0]
                page.genres = s[1].filters.filter(f => f.state).map(f => f.name)
                page.format = page.formats[s[2].state][0]
                page.status = page.statuses[s[3].state][0]
                page.yearFrom = page.years[s[4].state].value
                page.yearTo = page.years[s[5].state].value
                page.run(true)
            }
        }
    }
    readonly property var years: [{ value: 0, label: qsTr("Any") }].concat(
        Array.from({ length: 50 }, (_, i) => ({ value: new Date().getFullYear() + 1 - i, label: String(new Date().getFullYear() + 1 - i) })))

    function cancelSearch() {
        if (sourceTask?.loading) sourceTask.cancel()
        if (task?.loading) task.cancel()
    }
    Component.onDestruction: cancelSearch()
    function run(reset) {
        cancelSearch()
        if (useSources) {
            task = null
            results = []
            hasNext = false
            const text = q.trim()
            sourceTask = text.length && sources.length && (mode === "global" || picks.length) ? Anime.searchSources(text, mode === "picked" ? picks : []) : null
            return
        }
        sourceTask = null
        if (reset) {
            pageNumber = 1
            results = []
        }
        if (tv) {
            task = list && !q.trim() ? Shows.list(catalog, list, pageNumber) : Shows.search(catalog, q.trim(), pageNumber)
            return
        }
        task = byStudio ? Anime.search({ studio: studio, studioId: studioId, sort: sort, page: pageNumber })
            : Anime.search({ q: q, genres: genres, format: format, status: status, sort: sort,
                             yearFrom: yearFrom, yearTo: yearTo, page: pageNumber })
    }
    function search(text) {
        field.text = text
        q = text
        run(true)
    }

    Component.onCompleted: {
        run(true)
        if (initialFilters.focus) Qt.callLater(() => field.forceActiveFocus())
    }
    Connections {
        target: page.task
        function onFinished(result) {
            page.results = page.pageNumber === 1 ? result.results : page.results.concat(result.results)
            page.hasNext = result.hasNextPage
        }
    }
    Timer { id: debounce; interval: 450; onTriggered: page.run(true) }

    function loadMore() {
        if (useSources || !hasNext || !task || task.loading) return
        pageNumber += 1
        run(false)
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60
        onAtYEndChanged: if (atYEnd) page.loadMore()

        Column {
            id: column
            width: parent.width
            spacing: 20

            PageHeader {
                title: page.byStudio ? page.studio : page.list && !page.q.trim() && page.initialFilters.title ? page.initialFilters.title : qsTr("Browse shows")
                showBack: true
            }

            Segmented {
                x: Theme.gutter
                visible: Shows.available && !page.byStudio
                options: [{ value: "all", label: qsTr("All") }, { value: "movie", label: qsTr("Movies") }, { value: "tv", label: qsTr("Series") }, { value: "anime", label: qsTr("Anime") }]
                value: page.catalog
                onPicked: (v) => { page.catalog = v; page.list = ""; page.run(true) }
            }

            SearchScope {
                visible: !page.byStudio && !page.tv
                catalogLabel: "AniList"
                mode: page.mode
                picked: page.pickedRows
                providers: page.providerMap
                onChose: (m) => page.choose(m)
                onEditPicks: pickSheet.start(page.sources, page.picks)
                onOpenSource: (key) => Router.openSource(key, page.q.trim() ? "search" : "", page.q.trim())
            }

            Flow {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 10
                SearchField {
                    id: field
                    visible: !page.byStudio
                    width: Math.min(page.filtersInRow ? Math.max(240, parent.width - 1040) : 360, parent.width - (filterButton.visible ? filterButton.width + parent.spacing : 0))
                    text: page.q
                    placeholderText: page.catalog === "all" ? qsTranslate("AnimePage", "Search shows") : page.catalog === "tv" ? qsTr("Search TV shows") : page.catalog === "movie" ? qsTr("Search movies")
                        : page.mode === "catalogue" ? qsTr("Search AniList")
                        : page.mode === "picked" ? qsTr("Search your selected sources") : qsTr("Search every source")
                    onTextChanged: if (text !== page.q) { page.q = text; debounce.restart() }
                }
                // One button for all of them, as Comics has.
                IconButton {
                    id: filterButton
                    visible: !page.filtersInRow && !page.byStudio && !page.useSources && !page.tv
                    diameter: Theme.compact ? 44 : 38
                    filled: true
                    active: page.filtersSet
                    iconName: "funnel"
                    iconColor: page.filtersSet ? Theme.accent : Theme.textMuted
                    tip: qsTr("Filters")
                    onClicked: filterDialog.get().start(page.filterDefaults, page.filterStates())
                }
                Select {
                    visible: page.filtersInRow || page.byStudio && !page.useSources && !page.tv
                    model: [{ value: "", label: qsTr("Best match") }, { value: "POPULARITY_DESC", label: qsTr("Most popular") },
                            { value: "TRENDING_DESC", label: qsTr("Trending") }, { value: "SCORE_DESC", label: qsTr("Highest rated") },
                            { value: "START_DATE_DESC", label: qsTr("Newest") }, { value: "FAVOURITES_DESC", label: qsTr("Most favourited") }].slice(page.byStudio ? 1 : 0)
                    value: page.sort
                    onPicked: (v) => { page.sort = v; page.run(true) }
                }
                // Genres in one dropdown, not a wall of every genre.
                MultiSelect {
                    visible: page.filtersInRow
                    placeholder: qsTr("Any genre")
                    title: qsTr("Genres")
                    model: page.byStudio ? [] : Anime.genres()
                    selected: page.genres
                    onPicked: (chosen) => { page.genres = chosen; page.run(true) }
                }
                Select {
                    visible: page.filtersInRow
                    model: [{ value: "", label: qsTr("Any format") }, { value: "TV", label: "TV" }, { value: "MOVIE", label: qsTr("Movie") },
                            { value: "OVA", label: "OVA" }, { value: "ONA", label: "ONA" }, { value: "SPECIAL", label: qsTr("Special") },
                            { value: "TV_SHORT", label: qsTr("TV Short") }]
                    value: page.format
                    onPicked: (v) => { page.format = v; page.run(true) }
                }
                Select {
                    visible: page.filtersInRow
                    model: [{ value: "", label: qsTr("Any status") }, { value: "RELEASING", label: qsTr("Airing") },
                            { value: "FINISHED", label: qsTr("Finished") }, { value: "NOT_YET_RELEASED", label: qsTr("Upcoming") }]
                    value: page.status
                    onPicked: (v) => { page.status = v; page.run(true) }
                }
                Select {
                    visible: page.filtersInRow
                    implicitWidth: 160
                    model: page.years
                    value: page.yearFrom
                    displayText: page.yearFrom ? qsTr("From ") + page.yearFrom : qsTr("From any year")
                    onPicked: (v) => { page.yearFrom = v; page.run(true) }
                }
                Select {
                    visible: page.filtersInRow
                    implicitWidth: 160
                    model: page.years
                    value: page.yearTo
                    displayText: page.yearTo ? qsTr("To ") + page.yearTo : qsTr("To any year")
                    onPicked: (v) => { page.yearTo = v; page.run(true) }
                }
            }

            // The genres picked, each one click from gone.
            Flow {
                visible: !page.byStudio && !page.useSources && !page.tv && page.genres.length > 0
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                spacing: 8
                Repeater {
                    model: page.genres
                    Chip {
                        required property string modelData
                        text: modelData
                        selected: true
                        trailingIcon: "x"
                        onClicked: {
                            page.genres = page.genres.filter(g => g !== modelData)
                            page.run(true)
                        }
                    }
                }
            }

            SourceResults {
                visible: page.useSources
                found: page.useSources ? page.sourceFound : null
                itemsKey: "anime"
                searchTask: page.sourceTask
                retrySource: key => Anime.searchSources(page.q.trim(), [key])
                loading: !!page.sourceTask && page.sourceTask.loading
                canOpen: (key) => true
                onOpened: (it, cover) => Router.openSeries(it, cover)
                onOpenSource: (key) => Router.openSource(key, "search", page.q.trim())
            }
            // No anime source to search yet: where to get one.
            StateView {
                width: parent.width
                within: flick
                end: 60
                empty: page.useSources && page.sources.length === 0
                emptyTitle: qsTr("No show sources yet")
                actionText: qsTr("Extensions")
                actionIcon: "puzzle"
                onActed: Router.openExtensions()
            }
            StateView {
                visible: page.useSources && !!page.sourceTask && !page.sourceTask.loading && !page.sourceTask.ok
                width: parent.width
                within: flick
                end: 60
                task: page.useSources ? page.sourceTask : null
                onRetry: page.run(true)
            }
            CoverGrid {
                visible: !page.useSources
                items: page.results
                subtitleFor: (it) => [page.catalog === "all" ? (it.kind === "movie" ? qsTr("Movie") : qsTr("Series")) : it.format, it.year, it.score ? it.score + "%" : ""].filter(Boolean).join(" · ")
                onOpened: (it, cover) => page.tv ? Router.openShow(it.kind || page.catalog, it, cover) : Router.openSeries(it, cover)
            }

            // When the results do not fill the page there is no scrolling to
            // reach the end with.
            ScButton {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: page.hasNext && page.task !== null && page.task.ok
                text: qsTr("Load more")
                onClicked: page.loadMore()
            }

            StateView {
                width: parent.width
                within: page.results.length ? null : flick
                end: 60
                task: page.useSources ? null : page.task
                compact: page.results.length > 0
                empty: page.task && page.task.ok && page.results.length === 0
                emptyTitle: qsTr("No shows match these filters")
                onRetry: page.run(page.pageNumber === 1)
            }
        }
    }

    BackToTop { flick: flick }
}
