import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Comics: what is being read, picks for the reader and the catalogue's lists;
// and the search, through the catalogue, across every source or in the ones
// picked. The word beside the title says where all of it comes from.
Item {
    id: page
    property string query: ""
    // Where search looks (Settings "comicSearch"): the catalogue, every
    // source that is on ("global") or the ones picked ("picked"); "local"
    // lists this device's files.
    readonly property bool catalogueOn: (App.settings.catalogComic || "comick") !== "none"
        && (App.settings.catalogComic !== "mal" || Trackers.malAvailable)
    // A look at this device lasts until SCANCORE is closed: it opens on the
    // catalogue again (without one, it opens where it was left).
    property bool here: !catalogueOn && App.settings.comicSource === "local"
    readonly property string mode: here ? "local"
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
    property var historyTask: Library.continueItems("comic", 16)
    // The shelves of the chosen comic catalogue, when search goes through it.
    // A bool between the setting and the task: every setting change runs
    // bindings on App.settings again, and a new task here rebuilt every
    // shelf (a quarter-second stall on switching search modes).
    readonly property bool mature: App.settings.showNsfwSources === true
    onMatureChanged: {
        if (!mature && searchTask && comick) run(query, pinnedRun)
    }
    readonly property bool sourceMode: mode === "global" || mode === "picked"
    readonly property string catalogueKey: App.settings.catalogComic || "comick"
    property int retryFeeds: 0
    // Its rows stay built for a while when search looks somewhere else, so
    // coming back to them takes no time.
    property bool catalogKept: false
    onUseCatalogChanged: {
        if (!useCatalog) { catalogRest.restart(); return }
        catalogRest.stop()
        if (catalogKept && feedsTask && !feedsTask.ok && !feedsTask.loading) retryFeeds++
        catalogKept = true
    }
    Timer {
        id: catalogRest
        interval: 120000
        onTriggered: page.catalogKept = false
    }
    property var feedsTask: catalogKept && catalogueKey ? Comics.catalogFeeds(mature, retryFeeds > 0) : null
    onCatalogueKeyChanged: if (useCatalog && query) Qt.callLater(() => page.run(query))
    // Kept while the same catalogue is asked again (pulling the page down).
    property var feeds: ({ shelves: [] })
    property string feedsOf: ""
    function takeFeeds() {
        const of = catalogueKey + mature
        if (feedsTask && feedsTask.ok) { feeds = Router.keepTask(feeds, feedsTask); feedsOf = of }
        else if (!feedsTask || feedsOf !== of) feeds = { shelves: [] }
    }
    onFeedsTaskChanged: Qt.callLater(takeFeeds)
    // Rows that did not answer are asked for again, three times at most.
    property int asked: 0
    Timer {
        interval: 12000
        running: page.visible && page.asked < 3 && !!page.feedsTask && page.feedsTask.ok && page.feedsTask.result.partial === true
        onTriggered: { page.asked++; page.retryFeeds++ }
    }
    Connections {
        target: page.feedsTask
        function onFinished() { page.takeFeeds() }
    }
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
        onTriggered: { page.historyTask = Library.continueItems("comic", 16); page.refreshForYou++ }
    }
    // For you (Comics.forYou): from what was read lately; kept as it was
    // while a new one loads.
    property int refreshForYou: 0
    readonly property var forYouTask: {
        App.dependOn(refreshForYou)
        return catalogKept ? Comics.forYou("comic") : null
    }
    property var forYou: []
    Connections {
        target: page.forYouTask
        function onFinished() { page.forYou = Router.keepTask(page.forYou, page.forYouTask) }
    }
    Connections {
        target: Comics
        function onForYouChanged() { page.refreshForYou++ }
    }
    // Files on this device are listed without a search.
    // "All sources" searches the chosen comic catalogue, then finds the pick
    // on a source.
    readonly property bool useCatalog: mode === "catalogue"
    // The catalogue could not be reached, so the sources were searched instead.
    property bool catalogFailed: false
    // Keep the filter shortcut when Catalogue falls back to All because
    // no catalogue is configured. Explicit Global and Selected stay on sources.
    readonly property bool comick: useCatalog || (mode === "global" && !catalogueOn && App.settings.comicSearch !== "global")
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
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: editing || query.length > 0 || browsingSource || mode === "local"
    readonly property Flickable scroller: flick
    PageArranger {
        id: idleLayout
        page: "comics"
        column: idle
        editing: page.editing
        // Those that are one thing seen several ways stand in one place: what
        // is read most, the kinds, what changed. A catalogue without some of
        // them (AniList, MyAnimeList) shows the ones it has.
        defaults: ["recent", "continue", "foryou", "trending", "popular", "top", "newfollow", "manhwa", "manga", "manhua",
                   "updated", "newest", "ongoing", "completed", "finished", "season", "genres", "latest"]
        groups: [["trending", "popular", "top", "newfollow"], ["manhwa", "manga", "manhua"],
                 ["updated", "newest", "ongoing", "completed", "finished", "season"]]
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

    property alias field: head.field
    function search(text) {
        field.text = text
        run(text)
    }

    // ------------------------------------------------ where it comes from
    readonly property string placeName: mode === "catalogue" ? catalogName(catalogueKey) : mode === "local" ? qsTr("This device")
        : mode === "global" ? qsTr("Every source") : picks.length === 1 ? pickedRows[0].label : qsTr("My sources")
    function catalogName(key) { return key === "anilist" ? "AniList" : key === "mal" ? "MyAnimeList" : qsTr("Comick") }
    function chooseCatalogue(key) {
        if (catalogueKey !== key) App.setSetting("catalogComic", key)
        choose("catalogue")
    }
    function places() {
        const catalogue = (key) => ({ text: catalogName(key), icon: "library", checked: mode === "catalogue" && catalogueKey === key, run: () => chooseCatalogue(key) })
        return [catalogue("comick"), catalogue("anilist")].concat(Trackers.malAvailable ? [catalogue("mal")] : []).concat([
            null,
            { text: qsTr("Every source"), icon: "globe", checked: mode === "global", run: () => choose("global") },
            // Chosen again: which ones they are.
            { text: qsTr("My sources"), icon: "list-checks", detail: picks.length ? String(picks.length) : "", checked: mode === "picked",
              run: () => mode === "picked" ? pickSheet.start(pickable, picks) : choose("picked") },
            { text: qsTr("This device"), icon: "folder-open", checked: mode === "local", run: () => choose("local") },
            null,
            { text: qsTr("Extensions"), icon: "puzzle", detail: updatesText(Extensions.updateCount), run: () => Router.openExtensions() }
        ])
    }
    function updatesText(n) { return n > 1 ? qsTr("%1 updates").arg(n) : n === 1 ? qsTr("1 update") : "" }
    function more() {
        return [{ text: editing ? qsTr("Done editing") : qsTr("Edit page"), icon: "sliders-horizontal", run: () => { editing = !editing } }]
            .concat(pins.rows((list) => head.openMore(list)))
    }
    SavedQueries {
        id: pins
        storeKey: "pinnedComicQueries"
        query: page.field.text
        filtered: page.filtering || page.siteFiltering
        scopeKey: !page.source || page.siteFiltersTask?.loading ? "" :
            JSON.stringify([page.mode, page.source, App.settings.catalogComic, page.siteFilterDefaults])
        scopeLabel: page.mode === "catalogue" ? page.catalogLabel : page.mode === "picked"
            ? page.pickedRows.map(r => r.label || r.key).join(", ") : page.mode
        filters: ({ catalog: page.catalogFilters, site: page.siteFilterStates })
        onChosen: item => {
            if (page.comick) App.setSetting("comickFilters", item.filters.catalog)
            page.siteFilterStates = item.filters.site
            page.field.text = item.query
            page.run(item.query, true)
        }
    }

    // A genre picked on the page: a filter of the catalogue's search, till
    // Back (or Clear) lets go of it.
    property bool byGenre: false
    readonly property var genres: [["action", qsTr("Action")], ["romance", qsTr("Romance")], ["fantasy", qsTr("Fantasy")], ["comedy", qsTr("Comedy")],
        ["drama", qsTr("Drama")], ["martial-arts", qsTr("Martial arts")], ["mystery", qsTr("Mystery")], ["sports", qsTr("Sports")],
        ["slice-of-life", qsTr("Slice of life")], ["horror", qsTr("Horror")], ["isekai", qsTr("Isekai")], ["psychological", qsTr("Psychological")]]
    function openGenre(slug) {
        byGenre = true
        App.setSetting("comickFilters", { genres: { [slug]: 1 } })
        run("")
    }
    function clearFilters() {
        byGenre = false
        if (!comick) { clearSiteFilters(); return }
        App.setSetting("comickFilters", ({}))
        run(field.text)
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

    LazyPanel { id: readFrom; ReadFromDialog {} }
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
    // Built-in vs extension source filter (#67).
    property string sourceOrigin: "all"
    readonly property var builtinSourceKeys: {
        App.dependOn(Extensions.revision)
        const map = {}
        const list = Comics.builtinSources()
        for (let i = 0; i < list.length; ++i) {
            if (list[i] && list[i].key) map[list[i].key] = true
        }
        return map
    }
    readonly property var allPickable: sources.filter(s => s.key !== "local")
    readonly property int builtinPickableCount: allPickable.filter(s => !!builtinSourceKeys[s.key]).length
    readonly property int extensionPickableCount: allPickable.length - builtinPickableCount
    // Each site has filters and lists of its own: a new choice starts fresh.
    function freshSite() {
        page.siteFilterDefaults = []
        page.siteFilterStates = []
        page.siteListing = "popular"
    }
    function choose(m) {
        freshSite()
        page.here = m === "local"
        App.setSetting("comicSource", page.here && !page.catalogueOn ? "local" : "all")
        if (m !== "local") App.setSetting("comicSearch", m)
        if (m === "picked" && page.picks.length === 0) pickSheet.start(page.pickable, [])
        Qt.callLater(() => page.run(field.text))
    }
    readonly property var pickable: sourceOrigin === "builtin"
        ? allPickable.filter(s => !!builtinSourceKeys[s.key])
        : sourceOrigin === "extension"
        ? allPickable.filter(s => !builtinSourceKeys[s.key])
        : allPickable
    SourcePickSheet {
        id: pickSheet
        onChosen: (keys) => {
            page.freshSite()
            page.here = false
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

    // Back leaves a result's tab, then what was searched for.
    readonly property bool holdsBack: tabs.current > 0 || query.length > 0 || byGenre
    function searchBack() {
        if (tabs.back()) return true
        if (!holdsBack) return false
        field.text = ""
        if (byGenre) clearFilters()
        else if (query.length > 0) run("")
        return true
    }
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
            topPadding: Theme.compact ? 8 : 20

            TabHead {
                id: head
                title: qsTr("Comics")
                place: page.placeName
                placesFor: page.places
                placeDot: Extensions.updateCount > 0
                note: page.browsingLocal && page.found && page.found.comics.length > 0 ? page.found.comics.length : ""
                moreFor: page.more
                searches: true
                searchOpen: page.query.length > 0
                recentKey: "recentComicSearches"
                hint: page.mode === "catalogue" ? qsTr("Search %1").arg(page.catalogLabel)
                    : page.mode === "local" ? qsTr("Search this device")
                    : page.mode === "picked" ? qsTr("Search your selected sources") : qsTr("Search every source")
                onSubmitted: (text) => page.run(text)
                onCleared: if (page.query.length > 0) page.run("")
                // Comick's filters: genres, tags and much more; with a site
                // picked, that site's own (an extension's).
                RoundButton {
                    id: filterButton
                    visible: page.comick || (page.sitePicked && page.siteFilterDefaults.length > 0)
                    iconName: "sliders-horizontal"
                    tip: qsTr("Search filters")
                    count: page.comick ? page.filterCount : page.siteFilterCount
                    onClicked: page.comick ? filterSheet.start(page.catalogFilters) : siteSheet.start(page.siteFilterDefaults, page.siteFilterStates)
                }
            }
            // What the filters do now, and a way out.
            Item {
                readonly property int count: page.comick ? page.filterCount : page.siteFilterCount
                width: parent.width
                height: visible ? 12 + chips.height : 0
                visible: count > 0
                Row {
                    id: chips
                    x: Theme.gutter
                    y: 12
                    spacing: 6
                    Chip {
                        readonly property string only: page.byGenre ? (page.genres.find(g => page.catalogFilters.genres?.[g[0]] === 1) || ["", ""])[1] : ""
                        text: only || (chips.parent.count === 1 ? qsTr("1 filter on") : qsTr("%1 filters on").arg(chips.parent.count))
                        iconName: "sliders-horizontal"
                        onClicked: filterButton.clicked()
                    }
                    Chip {
                        text: qsTr("Clear")
                        iconName: "x"
                        onClicked: page.clearFilters()
                    }
                }
            }
            // The sources picked, each a way to its own page.
            Item {
                width: parent.width
                height: visible ? 12 + scope.height : 0
                visible: page.mode === "picked"
                SearchScope {
                    id: scope
                    y: 12
                    choice: false
                    mode: page.mode
                    picked: page.pickedRows
                    providers: page.providerMap
                    onEditPicks: pickSheet.start(page.pickable, page.picks)
                    onOpenSource: (key) => page.openSource(key)
                }
            }
            // Built-in vs extension source filter chips (#67).
            Item {
                width: parent.width
                height: visible ? 10 + originChips.height : 0
                visible: (page.mode === "picked" || page.mode === "global") && page.extensionPickableCount > 0
                Flow {
                    id: originChips
                    x: Theme.gutter
                    y: 10
                    width: parent.width - 2 * Theme.gutter
                    spacing: 6
                    Chip {
                        text: qsTr("All (%1)").arg(page.allPickable.length)
                        selected: page.sourceOrigin === "all"
                        onClicked: page.sourceOrigin = "all"
                    }
                    Chip {
                        text: qsTr("Built-in (%1)").arg(page.builtinPickableCount)
                        selected: page.sourceOrigin === "builtin"
                        onClicked: page.sourceOrigin = "builtin"
                    }
                    Chip {
                        text: qsTr("Extensions (%1)").arg(page.extensionPickableCount)
                        selected: page.sourceOrigin === "extension"
                        onClicked: page.sourceOrigin = "extension"
                    }
                }
            }
            Item { width: 1; height: page.searching ? 16 : Theme.compact ? 12 : 18 }

            // ---------------------------------------------------- results
            Column {
                visible: page.searching
                width: parent.width
                spacing: 18

                Item {
                    width: parent.width
                    height: 24
                    // Nothing found says so further down.
                    visible: !!page.found && !page.multiResults && !page.browsingLocal
                             && (page.found.comics.length > 0 || !!page.catalogFailed || page.stillSearching > 0 || page.found.providers.some(p => !p.ok && !p.pending))
                    Text {
                        x: Theme.gutter
                        text: !page.found ? ""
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
                    subtitleFor: (it) => [Router.word(it.type), it.units ? (it.units === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(it.units)) : ""].filter(s => s).join(" · ")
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
                        ? [Router.word(it.type), Router.word(it.status), it.lastChapter ? qsTr("Ch. %1").arg(it.lastChapter) : ""].filter(s => s).join(" · ")
                        : [it.sourceLabel, Router.word(it.type), it.units ? (it.units === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(it.units)) : ""].filter(s => s).join(" · ")
                    onOpened: (it, cover) => it.catalog ? readFrom.get().start(it) : Router.openSeries(it, cover)
                }

                StateView {
                    width: parent.width
                    within: page.found && page.found.comics.length > 0 ? null : flick
                    end: 60 + (everySource.visible ? everySource.height + parent.spacing : 0)
                    task: page.browsingSource ? page.browseTask : page.searchTask
                    empty: (page.browsingSource ? page.browseTask && page.browseTask.ok : page.searchTask && page.searchTask.ok) && !!page.found && page.found.comics.length === 0
                    emptyTitle: page.browsingLocal ? qsTr("No comics on this device yet") : qsTr("No comics found")
                    emptyText: page.browsingLocal
                        ? ""
                        : qsTr("Try a shorter title or another source. You can also paste a series link.")
                    actionText: page.browsingLocal ? qsTr("Choose folders") : ""
                    actionIcon: "folder-open"
                    onActed: Router.openSettings("sources")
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
                    id: everySource
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: page.catalogResults && page.query.length > 0
                    compact: true
                    iconName: "globe"
                    text: qsTr("Search every source")
                    onClicked: page.choose("global")
                }
            }

            // ---------------------------------------------------- idle
            Column {
                id: idle
                visible: !page.searching
                width: parent.width
                spacing: 0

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
                        id: going
                        title: qsTr("Continue reading")
                        items: page.history
                        subtitleFor: (it) => special ? Router.handLine(it) : Router.unitDetail(it)
                        progressFor: (it) => special ? Router.handShare(it) : it.completed ? 1 : (it.percent || 0)
                        onOpened: (it, cover) => Router.resume(it)
                        form: "tiles"
                        formWord: qsTr("Tiles")
                        formBare: true
                        formed: PickTiles {
                            items: going.shownItems
                            lineFor: going.subtitleFor
                            shareFor: going.progressFor
                            onOpened: (it, cover) => going.opened(it, cover)
                        }
                    }
                }
                PageSection {
                    arranger: idleLayout
                    key: "foryou"
                    label: qsTr("For you")
                    shown: page.useCatalog && page.forYou.length > 0
                    ForYouShelf {
                        picks: page.forYou
                        onOpened: (it, cover) => readFrom.get().start(it)
                    }
                }

                // While the catalogue loads (or fails), one shelf shows that.
                Item {
                    width: parent.width
                    height: visible ? Theme.sectionGap + waiting.height : 0
                    visible: page.useCatalog && !page.feeds.shelves.length && !page.editing
                    Shelf {
                        id: waiting
                        y: Theme.sectionGap
                        title: Router.shelfWord("trending")
                        look: PageLayout.look("comics", "trending")
                        items: []
                        loading: page.feedsTask ? page.feedsTask.loading : false
                        error: !loading && page.feedsTask ? page.feedsTask.error || qsTr("No titles returned by %1.").arg(page.catalogLabel) : ""
                        onRetry: page.retryFeeds++
                    }
                }
                Repeater {
                    model: page.feeds.shelves
                    PageSection {
                        id: feed
                        required property var modelData
                        shown: page.useCatalog && modelData.items.length > 0
                        arranger: idleLayout
                        key: modelData.key
                        label: Router.shelfTitle(modelData.key)
                        word: Router.shelfWord(modelData.key)
                        Shelf {
                            width: parent.width
                            title: Router.shelfTitle(feed.modelData.key)
                            items: feed.modelData.items
                            subtitleFor: (it) => chart ? Router.factsLine(it) : feed.modelData.key === "updated" ? Router.updatedLine(it)
                                : [Router.word(it.type), it.lastChapter ? qsTr("Ch. %1").arg(it.lastChapter) : ""].filter(s => s).join(" · ")
                            onOpened: (it, cover) => readFrom.get().start(it)
                            // The whole list, page after page.
                            actionText: feed.modelData.more ? qsTr("See all") : ""
                            moreTile: feed.modelData.more === true && !run
                            onAction: Router.openCatalogList("comic", feed.modelData.key, feed.modelData.periods)
                        }
                    }
                }

                PageSection {
                    arranger: idleLayout
                    key: "genres"
                    label: qsTr("Genres")
                    shown: page.useCatalog
                    Column {
                        width: parent.width
                        spacing: 4
                        ShelfHead {
                            title: qsTr("Genres")
                            more: qsTr("Search filters")
                            onAction: filterSheet.start(page.catalogFilters)
                        }
                        Flow {
                            x: Theme.gutter
                            width: parent.width - 2 * Theme.gutter
                            spacing: 8
                            Repeater {
                                model: page.genres
                                Chip {
                                    required property var modelData
                                    roomy: true
                                    text: modelData[1]
                                    onClicked: page.openGenre(modelData[0])
                                }
                            }
                        }
                    }
                }

                PageSection {
                    arranger: idleLayout
                    key: "latest"
                    label: qsTr("Source listings")
                    SourceShelves {
                        id: listings
                        media: "comic"
                        scope: page.source
                        active: page.sourceMode && !page.searching
                    }
                }
            }
        }
    }

    BackToTop { flick: flick; visible: flick.visible && shown }
    PullLine {
        flick: flick
        on: !page.editing && flick.visible
        busy: page.found ? !!page.browsingSource ? !!page.browseTask?.loading : !!page.searchTask?.loading : page.useCatalog ? !!page.feedsTask?.loading : listings.loading
        onPulled: {
            if (page.found) { page.run(page.query, page.pinnedRun); return }
            refreshHistory.restart()
            if (page.useCatalog) page.retryFeeds++
            else listings.again()
        }
    }
    EditPageBar {
        editing: page.editing
        arrangers: [idleLayout]
        onDone: page.editing = false
    }
}
