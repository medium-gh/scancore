import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Comic search across every source, plus the latest chapters when idle.
Item {
    id: page
    property string query: ""
    // Where search looks (Settings "comicSearch"): the catalogue, every
    // source that is on ("global") or the ones picked ("picked"); "local"
    // lists this device's files.
    readonly property bool catalogueOn: (App.settings.catalogComic || "comick") !== "none"
        && (App.settings.catalogComic !== "mal" || Trackers.malAvailable)
    readonly property string mode: App.settings.comicSource === "local" ? "local"
        : App.settings.comicSearch === "global" || App.settings.comicSearch === "picked" ? App.settings.comicSearch
        : catalogueOn ? "catalogue" : "global"
    // The sources picked that are still there and on.
    readonly property var picks: (App.settings.comicSearchPicks || []).filter(k => sources.some(s => s.key === k))
    readonly property var pickedRows: picks.map(k => sources.find(s => s.key === k))
    // The source key the search goes to: "all", "local", one picked site,
    // several ("pick:a,b"), or "" (Selected with nothing picked yet).
    readonly property string source: mode === "local" ? "local"
        : mode === "picked" ? (picks.length === 1 ? picks[0] : picks.length ? "pick:" + picks.join(",") : "")
        : "all"
    property var searchTask: null
    property var browseTask: null
    property var browseItems: []
    property int browsePage: 0
    property bool browseHasNext: true
    property int browseGeneration: 0
    // One site picked (not All sources, not this device) that can be browsed.
    readonly property bool sitePicked: source !== "all" && source !== "local" && sources.some(s => s.key === source && s.canBrowse)
    // That site's own lists, as on its page (SourcePage): popular, or its
    // latest updates when it has them; it goes on as the page scrolls.
    property string siteListing: "popular"
    readonly property bool siteHasLatest: sitePicked && (sources.find(s => s.key === source) || {}).browseLatest === true
    // That site's own search filters (an extension's, as in Mihon), when
    // Comick's are not in use: [] for sites without any.
    property var siteFilterDefaults: []
    property var siteFilterStates: []
    readonly property var siteFiltersTask: sitePicked ? Comics.filters(source) : null
    readonly property int siteFilterCount: sitePicked && siteFilterDefaults.length ? siteSheet.changes(siteFilterStates, siteFilterDefaults) : 0
    readonly property bool siteFiltering: siteFilterCount > 0
    // The site's own lists: popular with an empty search box, its search
    // with words once filters are set (pages as the list scrolls).
    readonly property bool browsingSource: sitePicked && (query.length === 0 || siteFiltering)
    // The results so far: sources answer one by one, so the grid fills
    // while the slower ones are still searching.
    readonly property var found: browsingSource ? ({ comics: browseItems, providers: [] })
        : !searchTask ? null : searchTask.ok ? searchTask.result : searchTask.loading ? (searchTask.partial || null) : null
    readonly property int stillSearching: found && searchTask && searchTask.loading ? (found.pending || 0) : 0
    property int latestLimit: 36
    property var latestTask: Comics.latest(latestLimit)
    property var historyTask: Library.continueItems("comic", 16)
    // The shelves of the chosen comic catalogue, when search goes through it.
    // A bool between the setting and the task: every setting change runs
    // bindings on App.settings again, and a new task here rebuilt every
    // shelf (a quarter-second stall on switching search modes).
    readonly property bool mature: App.settings.showNsfwSources === true
    onMatureChanged: {
        if (!mature && searchTask && comick) run(query, pinnedRun)
    }
    property var feedsTask: catalogueOn ? Comics.catalogFeeds(mature) : null
    readonly property var feeds: feedsTask && feedsTask.ok ? feedsTask.result : ({ shelves: [] })
    // The catalogue's name, for messages.
    readonly property string catalogLabel: viaComick ? qsTr("Comick")
        : feedsTask && feedsTask.ok && feedsTask.result.label ? feedsTask.result.label
        : App.settings.catalogComic === "anilist" ? "AniList" : App.settings.catalogComic === "mal" ? "MyAnimeList" : qsTr("Comick")
    property var history: []
    Connections {
        target: page.historyTask
        function onFinished() { page.history = Router.keepTask(page.history, page.historyTask) }
    }
    // Library changes come every couple of seconds while reading (progress):
    // a page out of sight (another section, under a reader or the player)
    // only notes them and reloads once it shows again.
    property bool libraryStale: false
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; refreshHistory.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refreshHistory.restart(); else page.libraryStale = true }
    }
    Timer {
        id: refreshHistory
        interval: 500
        onTriggered: { page.historyTask = Library.continueItems("comic", 16); page.forYouTask = Comics.forYou("comic") }
    }
    // For you (Comics.forYou): from what was read lately; kept as it was
    // while a new one loads.
    property var forYouTask: Comics.forYou("comic")
    property var forYou: []
    Connections {
        target: page.forYouTask
        function onFinished() { page.forYou = Router.keepTask(page.forYou, page.forYouTask) }
    }
    Connections {
        target: Comics
        function onForYouChanged() { page.forYouTask = Comics.forYou("comic") }
    }
    // Files on this device are listed without a search.
    // "All sources" searches the chosen comic catalogue, then finds the pick
    // on a source.
    readonly property bool useCatalog: mode === "catalogue"
    // The catalogue could not be reached, so the sources were searched instead.
    property bool catalogFailed: false
    // Comick's own search filters (CatalogueFilters), kept between visits;
    // with some set, an empty search box browses by them. They are there on
    // All sources whatever the catalogue: with AniList, MyAnimeList or none
    // chosen, a filtered search goes through Comick's (the button was
    // missing then).
    readonly property bool comick: mode === "catalogue" || (mode === "global" && !catalogueOn)
    readonly property var catalogFilters: comick ? filterSheet.normal(App.settings.comickFilters) : ({})
    readonly property int filterCount: comick ? filterSheet.count(catalogFilters) : 0
    readonly property bool filtering: filterCount > 0
    readonly property bool viaComick: filtering && !(useCatalog && (App.settings.catalogComic || "comick") === "comick")
    // Searches go through a catalogue: the chosen one, or Comick's for its filters.
    readonly property bool searchCatalog: useCatalog || viaComick
    readonly property bool catalogResults: !!searchTask && searchTask.ok && !catalogFailed && searchCatalog && (query.length > 0 || filtering)
    readonly property bool browsingLocal: source === "local" && query.length === 0
    readonly property bool searching: !editing && (query.length > 0 || filtering || source === "local" || browsingSource)
    // Several sources' results (Global, Selected, or the catalogue out of
    // reach): a row per source.
    readonly property bool multiResults: !!found && !catalogResults && !browsingSource && source !== "local"
        && !(mode === "picked" && picks.length === 1)
    // Edit page: arrange the sections (PageLayout).
    property bool editing: false
    PageArranger { id: topLayout; page: "comics-top"; column: column; editing: page.editing; defaults: ["search", "sources"] }
    PageArranger {
        id: idleLayout
        page: "comics"
        column: idle
        editing: page.editing
        // Comick's shelves in the order readers look for them: what is hot
        // now, what is still coming out, the best of all time, what is new,
        // by kind, then what can be read to the end. A catalogue without
        // some (AniList, MyAnimeList) shows the ones it has.
        defaults: ["recent", "continue", "foryou", "trending", "ongoing", "newfollow", "popular", "top", "newest",
                   "manhwa", "manga", "manhua", "season", "finished", "completed", "latest"]
    }
    Component.onCompleted: {
        // Before 3.0 one site was picked with comicSource: now Selected.
        const old = App.settings.comicSource
        if (old && old !== "all" && old !== "local") {
            App.setSetting("comicSearchPicks", [old])
            App.setSetting("comicSearch", "picked")
            App.setSetting("comicSource", "all")
        }
        if (source === "local" || browsingSource || filtering) run("")
    }

    function moreSource() {
        if (!browsingSource || (browseTask && browseTask.loading) || !browseHasNext) return
        const generation = browseGeneration
        const next = browsePage + 1
        browseTask = siteFiltering ? Comics.browse(source, "search", next, query, siteFilterStates)
            : Comics.browse(source, siteHasLatest ? siteListing : "popular", next)
        browseTask.finished.connect((result) => {
            if (generation !== page.browseGeneration) return
            const seen = new Set(page.browseItems.map(item => item.id))
            const fresh = result.items.filter(item => {
                if (seen.has(item.id)) return false
                seen.add(item.id)
                return true
            })
            page.browseItems = page.browseItems.concat(fresh)
            page.browsePage = next
            page.browseHasNext = result.hasNextPage
        })
    }

    function search(text) {
        field.text = text
        run(text)
    }

    Component.onDestruction: {
        if (searchTask?.loading) searchTask.cancel()
        if (browseTask?.loading) browseTask.cancel()
    }
    property bool pinnedRun: false
    function run(text, pinned = false) {
        pinnedRun = pinned
        const trimmed = text.trim()
        if (Router.takeRepositoryLink(trimmed)) return
        // A pasted series link opens that series directly.
        if (/^https?:\/\//.test(trimmed) && Comics.sourceForUrl(trimmed)) {
            Router.openSeries({ media: "comic", sourceUrl: trimmed, title: "", source: Comics.sourceForUrl(trimmed) }, null)
            return
        }
        query = trimmed
        if (searchTask?.loading) searchTask.cancel()
        browseGeneration += 1
        if (browseTask && browseTask.loading) browseTask.cancel()
        browseTask = null
        browseItems = []
        browsePage = 0
        browseHasNext = true
        if (query.length > 0) recent.remember(query)
        catalogFailed = false
        searchTask = (query.length > 0 || filtering) && searchCatalog ? Comics.catalog(query, catalogFilters, viaComick ? "comick" : "")
            : (query.length > 0 && !browsingSource && source !== "") || source === "local" ? Comics.search(query, source) : null
        if (browsingSource) moreSource()
        flick.scrollTo(0)
    }

    Connections {
        target: page.searchTask
        function onFailed() {
            if (page.pinnedRun || page.filtering || page.searchTask.status === 499 || !page.searchCatalog || page.catalogFailed || page.query.length === 0) return
            page.catalogFailed = true
            // Every source now.
            page.searchTask = Comics.search(page.query, "all")
        }
    }

    ReadFromDialog { id: readFrom }
    CatalogueFilters {
        id: filterSheet
        onChosen: (filters) => {
            App.setSetting("comickFilters", filters)
            page.run(field.text)
        }
    }
    // A picked site's own filters (SourcePage shows the same sheet).
    FilterSheet {
        id: siteSheet
        onFiltersApplied: (states) => {
            page.siteFilterStates = states
            page.run(field.text)
        }
    }
    Connections {
        target: page.siteFiltersTask
        function onFinished(list) {
            page.siteFilterDefaults = list || []
            if (!page.siteFilterStates.length) page.siteFilterStates = page.siteFilterDefaults
        }
    }
    function clearSiteFilters() {
        page.siteFilterStates = page.siteFilterDefaults
        page.run(field.text)
    }

    // Each source's entry in the running search, by key, for the chips.
    readonly property var providerMap: {
        const map = {}
        for (const p of (page.found && page.found.providers) || []) map[p.source] = p
        return map
    }
    readonly property var sources: { App.dependOn(Extensions.revision); return Comics.sources().filter(s => s.enabled && (!s.nsfw || page.mature)) }
    // Each site has filters and lists of its own: a new choice starts fresh.
    function freshSite() {
        page.siteFilterDefaults = []
        page.siteFilterStates = []
        page.siteListing = "popular"
    }
    function choose(m) {
        freshSite()
        App.setSetting("comicSource", m === "local" ? "local" : "all")
        if (m !== "local") App.setSetting("comicSearch", m)
        if (m === "picked" && page.picks.length === 0) pickSheet.start(page.pickable, [])
        Qt.callLater(() => page.run(field.text))
    }
    readonly property var pickable: sources.filter(s => s.key !== "local")
    SourcePickSheet {
        id: pickSheet
        onChosen: (keys) => {
            page.freshSite()
            App.setSetting("comicSearchPicks", keys)
            App.setSetting("comicSource", "all")
            App.setSetting("comicSearch", "picked")
            Qt.callLater(() => page.run(field.text))
        }
    }
    function openSource(key) {
        const s = page.sources.find(x => x.key === key)
        if (s && s.canBrowse) Router.openSource(key, page.query ? "search" : "", page.query)
    }

    function searchBack() { return tabs.back() }
    function openResultTab(result, select) { tabs.open(result, select) }
    SearchTabs {
        id: tabs
        anchors.fill: parent
    }
    SmoothFlickable {
        id: flick
        anchors.fill: parent
        anchors.topMargin: tabs.barHeight
        visible: tabs.current === 0
        clip: tabs.barHeight > 0
        contentHeight: column.height + 60
        // A site's list loads its next page before the end comes into view.
        onContentYChanged: if (page.browsingSource && page.browseItems.length && contentY + height > contentHeight - 1200
                               && page.browseTask && page.browseTask.ok) page.moreSource()

        Column {
            id: column
            width: parent.width
            spacing: Math.round(Theme.sectionGap * 0.72)

            PageHeader {
                title: qsTr("Comics")
                subtitle: page.sources.length === 1 ? qsTr("1 source") : qsTr("%1 sources").arg(page.sources.length)
                // Beside the title on phones too, with Extensions as an icon
                // there: a row of their own under it took too much room.
                keepBeside: true
                IconButton {
                    iconName: "layout-dashboard"
                    tip: qsTr("Edit page")
                    active: page.editing
                    onClicked: page.editing = !page.editing
                }
                IconButton {
                    visible: Theme.compact
                    iconName: "puzzle"
                    tip: qsTr("Extensions")
                    onClicked: Router.openExtensions()
                    // A dot when updates wait.
                    Rectangle {
                        visible: Extensions.updateCount > 0
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 4
                        width: 8
                        height: 8
                        radius: 4
                        color: Theme.accent
                    }
                }
                ScButton {
                    visible: !Theme.compact
                    text: qsTr("Extensions")
                    iconName: "puzzle"
                    onClicked: Router.openExtensions()
                    // A dot when updates wait.
                    Rectangle {
                        visible: Extensions.updateCount > 0
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 4
                        width: 8
                        height: 8
                        radius: 4
                        color: Theme.accent
                    }
                }
            }

            PageSection {
                arranger: topLayout
                key: "search"
                label: qsTr("Search bar")
                Column {
                    x: Theme.gutter
                    width: Math.min(parent.width - 2 * Theme.gutter, 760)
                    spacing: 8
                    Row {
                        width: parent.width
                        spacing: 8
                        SearchField {
                            id: field
                            width: parent.width - (pins.visible ? pins.width + parent.spacing : 0) - (filterButton.visible ? filterButton.width + parent.spacing : 0)
                            large: true
                            placeholderText: page.mode === "catalogue" ? qsTr("Search %1").arg(page.catalogLabel)
                                : page.mode === "local" ? qsTr("Search this device")
                                : page.mode === "picked" ? qsTr("Search your selected sources") : qsTr("Search every source")
                            onSubmitted: (text) => page.run(text)
                            onTextChanged: if (text.length === 0 && page.query.length > 0) page.run("")
                        }
                        // Comick's filters: genres, tags and much more; with
                        // a site picked, that site's own (an extension's).
                        SavedQueries {
                            id: pins
                            anchors.verticalCenter: parent.verticalCenter
                            storeKey: "pinnedComicQueries"
                            query: field.text
                            filtered: page.filtering || page.siteFiltering
                            scopeKey: !page.source || page.siteFiltersTask?.loading ? "" :
                                JSON.stringify([page.mode, page.source, App.settings.catalogComic, page.siteFilterDefaults])
                            scopeLabel: page.mode === "catalogue" ? page.catalogLabel : page.mode === "picked"
                                ? page.pickedRows.map(r => r.label || r.key).join(", ") : page.mode
                            filters: ({ catalog: page.catalogFilters, site: page.siteFilterStates })
                            onChosen: item => {
                                if (page.comick) App.setSetting("comickFilters", item.filters.catalog)
                                page.siteFilterStates = item.filters.site
                                field.text = item.query
                                page.run(item.query, true)
                            }
                        }
                        IconButton {
                            id: filterButton
                            visible: page.comick || (page.sitePicked && page.siteFilterDefaults.length > 0)
                            anchors.verticalCenter: field.verticalCenter
                            diameter: Math.max(40, field.height)
                            iconName: "funnel"
                            tip: qsTr("Search filters")
                            active: page.comick ? page.filtering : page.siteFiltering
                            onClicked: page.comick ? filterSheet.start(page.catalogFilters) : siteSheet.start(page.siteFilterDefaults, page.siteFilterStates)
                            Rectangle {
                                visible: page.comick ? page.filtering : page.siteFiltering
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 2
                                width: Math.max(18, countText.implicitWidth + 8)
                                height: 18
                                radius: 9
                                color: Theme.accent
                                Text {
                                    id: countText
                                    anchors.centerIn: parent
                                    text: page.comick ? page.filterCount : page.siteFilterCount
                                    color: Theme.accentInk
                                    font.family: Theme.fontSans
                                    font.pixelSize: 11
                                    font.weight: Font.Bold
                                }
                            }
                        }
                    }
                    // What the filters do now, and a way out.
                    Row {
                        readonly property int count: page.comick ? page.filterCount : page.siteFilterCount
                        visible: count > 0
                        spacing: 6
                        Chip {
                            text: parent.count === 1 ? qsTr("1 filter on") : qsTr("%1 filters on").arg(parent.count)
                            iconName: "funnel"
                            onClicked: filterButton.clicked()
                        }
                        Chip {
                            text: qsTr("Clear")
                            iconName: "funnel-x"
                            onClicked: {
                                if (!page.comick) {
                                    page.clearSiteFilters()
                                    return
                                }
                                App.setSetting("comickFilters", ({}))
                                page.run(field.text)
                            }
                        }
                    }
                }
            }

            PageSection {
                arranger: topLayout
                key: "sources"
                label: qsTr("Where to search")
                SearchScope {
                    catalogLabel: page.catalogueOn ? page.catalogLabel : ""
                    mode: page.mode
                    offersLocal: true
                    picked: page.pickedRows
                    providers: page.providerMap
                    onChose: (m) => page.choose(m)
                    onEditPicks: pickSheet.start(page.pickable, page.picks)
                    onOpenSource: (key) => page.openSource(key)
                }
            }

            // ---------------------------------------------------- results
            Column {
                visible: page.searching
                width: parent.width
                spacing: 18

                Item {
                    width: parent.width
                    height: 24
                    visible: !!page.found && !page.multiResults
                    Text {
                        x: Theme.gutter
                        text: !page.found ? ""
                            : page.browsingLocal ? page.found.comics.length + qsTr(" on this device")
                            : page.browsingSource ? page.found.comics.length + " · " + ((page.sources.find(s => s.key === page.source) || {}).label || "")
                            : page.catalogResults && page.query.length === 0 ? qsTr("%1 titles from %2's catalogue, filtered").arg(page.found.comics.length).arg(page.catalogLabel)
                            : page.catalogResults ? qsTr("%1 titles for “%2” from %3's catalogue").arg(page.found.comics.length).arg(page.query).arg(page.catalogLabel)
                            : page.found.comics.length + qsTr(" results for “") + page.query + "”"
                                + (page.catalogFailed ? qsTr(" · %1 is unavailable, so your sources were searched").arg(page.catalogLabel) : "")
                                + (page.stillSearching ? (page.stillSearching === 1 ? qsTr(" · 1 source still searching") : qsTr(" · %1 sources still searching").arg(page.stillSearching)) : "")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                    Text {
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.gutter
                        readonly property var failed: page.found ? page.found.providers.filter(p => !p.ok && !p.pending) : []
                        visible: failed.length > 0
                        text: (failed.length === 1 ? qsTr("%1 is unavailable") : qsTr("%1 are unavailable")).arg(failed.map(p => p.label).join(", "))
                        color: Theme.warning
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        MouseArea {
                            id: failedHover
                            anchors.fill: parent
                            hoverEnabled: true
                        }
                        ToolTip.visible: failedHover.containsMouse
                        ToolTip.text: failed.map(p => p.label + ": " + p.error).join("\n")
                    }
                }

                // The site's popular list or its latest updates.
                Item {
                    visible: page.browsingSource && !page.siteFiltering && page.siteHasLatest
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    height: listingSwitch.height
                    Segmented {
                        id: listingSwitch
                        options: [{ value: "popular", label: qsTr("Popular") }, { value: "latest", label: qsTr("Latest") }]
                        value: page.siteListing
                        onPicked: (v) => {
                            if (v === page.siteListing) return
                            page.siteListing = v
                            page.run(field.text)
                        }
                    }
                }

                Flow {
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    spacing: 8
                    Repeater {
                        model: page.found ? page.found.providers.filter(p => p.verifyUrl) : []
                        ScButton {
                            required property var modelData
                            compact: true
                            iconName: "globe"
                            text: qsTr("Pass %1's browser check").arg(modelData.label)
                            onClicked: Router.openSiteCheck(modelData.verifyUrl)
                        }
                    }
                }

                SourceResults {
                    openTab: page.openResultTab
                    visible: page.multiResults
                    found: page.multiResults ? page.found : null
                    itemsKey: "comics"
                    searchTask: page.searchTask
                    retrySource: key => Comics.search(page.query, key)
                    loading: !!page.searchTask && page.searchTask.loading
                    subtitleFor: (it) => [it.type, it.units ? (it.units === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(it.units)) : ""].filter(s => s).join(" · ")
                    canOpen: (key) => (page.sources.find(s => s.key === key) || {}).canBrowse === true
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                    onOpenSource: (key) => page.openSource(key)
                }
                CoverGrid {
                    openTab: page.openResultTab
                    visible: !page.multiResults
                    keyboardNavigation: page.browsingSource
                    items: page.found && !page.multiResults ? page.found.comics : []
                    subtitleFor: (it) => it.catalog
                        ? [it.type, it.status, it.lastChapter ? qsTr("Ch. ") + it.lastChapter : ""].filter(s => s).join(" · ")
                        : [it.sourceLabel, it.type, it.units ? (it.units === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(it.units)) : ""].filter(s => s).join(" · ")
                    onOpened: (it, cover) => it.catalog ? readFrom.start(it) : Router.openSeries(it, cover)
                }

                StateView {
                    width: parent.width
                    task: page.browsingSource ? page.browseTask : page.searchTask
                    empty: (page.browsingSource ? page.browseTask && page.browseTask.ok : page.searchTask && page.searchTask.ok) && !!page.found && page.found.comics.length === 0
                    emptyTitle: page.browsingLocal ? qsTr("No comics on this device yet") : qsTr("No comics found")
                    emptyText: page.browsingLocal
                        ? qsTr("Add comic folders in Settings → Sources.")
                        : qsTr("Try a shorter title or another source. You can also paste a series link.")
                    emptyIcon: page.browsingLocal ? "folder-open" : "search"
                    onRetry: page.browsingSource ? page.moreSource() : page.run(page.query)
                }
                ScButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: page.browsingSource && page.browseTask && page.browseTask.ok && page.browseHasNext
                    text: qsTr("Show more")
                    onClicked: page.moreSource()
                }
                // Not in the catalogue: the same words on every source, a tap away.
                ScButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: page.catalogResults && page.query.length > 0
                    compact: true
                    iconName: "globe"
                    text: qsTr("Search every source")
                    onClicked: page.choose("global")
                }
                ScButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: page.browsingLocal && page.searchTask && page.searchTask.ok && page.found.comics.length === 0
                    text: qsTr("Choose folders")
                    iconName: "folder-open"
                    onClicked: Router.openSettings("sources")
                }
            }

            // ---------------------------------------------------- idle
            Column {
                id: idle
                visible: !page.searching
                width: parent.width
                spacing: Theme.sectionGap

                PageSection {
                    arranger: idleLayout
                    key: "recent"
                    label: qsTr("Recent searches")
                    RecentSearches {
                        id: recent
                        key: "recentComicSearches"
                        onPicked: (text) => page.search(text)
                    }
                }

                PageSection {
                    arranger: idleLayout
                    key: "continue"
                    label: qsTr("Continue reading")
                    Shelf {
                        title: qsTr("Continue reading")
                        items: page.history
                        subtitleFor: (it) => Router.unitDetail(it)
                        progressFor: (it) => it.completed ? 1 : (it.percent || 0)
                        onOpened: (it, cover) => Router.resume(it)
                    }
                }
                PageSection {
                    arranger: idleLayout
                    key: "foryou"
                    label: qsTr("For you")
                    Shelf {
                        title: qsTr("For you")
                        items: page.forYou
                        subtitleFor: (it) => it.because ? qsTr("Like %1").arg(it.because) : ""
                        onOpened: (it, cover) => readFrom.start(it)
                    }
                }

                // While the catalogue loads (or fails), one shelf shows that.
                Shelf {
                    width: parent.width
                    visible: page.catalogueOn && !(page.feedsTask && page.feedsTask.ok)
                    title: qsTr("Trending this week")
                    items: []
                    loading: page.feedsTask ? page.feedsTask.loading : false
                    error: page.feedsTask && !page.feedsTask.loading ? page.feedsTask.error : ""
                    onRetry: page.feedsTask = Qt.binding(() => page.catalogueOn ? Comics.catalogFeeds(page.mature) : null)
                }
                Repeater {
                    model: page.catalogueOn ? page.feeds.shelves : []
                    PageSection {
                        id: feed
                        required property var modelData
                        arranger: idleLayout
                        key: modelData.key
                        label: Router.shelfTitle(modelData.key)
                        Shelf {
                            width: parent.width
                            title: Router.shelfTitle(feed.modelData.key)
                            items: feed.modelData.items
                            subtitleFor: (it) => [it.type, it.lastChapter ? qsTr("Ch. ") + it.lastChapter : ""].filter(s => s).join(" · ")
                            onOpened: (it, cover) => readFrom.start(it)
                            // The whole list, page after page.
                            actionText: feed.modelData.more ? qsTr("See all") : ""
                            moreTile: feed.modelData.more === true
                            onAction: Router.openCatalogList("comic", feed.modelData.key, feed.modelData.periods)
                        }
                    }
                }

                PageSection {
                    arranger: idleLayout
                    key: "latest"
                    label: qsTr("Latest chapters")
                  Column {
                    width: parent.width
                    spacing: 16
                    Text {
                        x: Theme.gutter
                        text: qsTr("Latest chapters")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textXl
                        font.weight: Font.DemiBold
                    }
                    CoverGrid {
                        items: page.latestTask && page.latestTask.ok ? page.latestTask.result.updates : []
                        subtitleFor: (it) => (it.chapterTitle || "") + (it.publishedAt ? " · " + App.relativeTime(it.publishedAt) : "")
                        onOpened: (it, cover) => Router.openSeries(it, cover)
                    }
                    StateView {
                        width: parent.width
                        task: page.latestTask
                        onRetry: page.latestTask = Comics.latest(page.latestLimit)
                    }
                    ScButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: page.latestTask && page.latestTask.ok && page.latestLimit < 360
                        text: qsTr("Show more")
                        onClicked: {
                            page.latestLimit += 36
                            page.latestTask = Comics.latest(page.latestLimit)
                        }
                    }
                  }
                }
            }
        }
    }

    BackToTop { flick: flick; visible: flick.visible && shown }
    EditPageBar {
        editing: page.editing
        arrangers: [topLayout, idleLayout]
        onDone: page.editing = false
    }
}
