import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// Novels: the one lying open, the chosen catalogue's lists (or those of the
// sources themselves), and the search, through the catalogue or across novel
// sources. The word beside the title says where all of it comes from.
Item {
    id: page
    property string query: ""
    // Where search looks (Settings "novelSearch"): the novel catalogue,
    // every source that is on ("global") or the ones picked ("picked");
    // "local" lists this device's books.
    readonly property bool catalogueOn: (App.settings.catalogNovel || "anilist") !== "none"
        && (App.settings.catalogNovel !== "mal" || Trackers.malAvailable)
    // A look at this device lasts until SCANCORE is closed: it opens on the
    // catalogue again (without one, it opens where it was left).
    property bool here: !catalogueOn && App.settings.novelSource === "local"
    readonly property string mode: here ? "local"
        : App.settings.novelSearch === "global" || App.settings.novelSearch === "picked" ? App.settings.novelSearch
        : catalogueOn ? "catalogue" : "global"
    readonly property var pickable: allSources.filter(s => s.enabled && s.searchable && s.key !== "local")
    readonly property var picks: (App.settings.novelSearchPicks || []).filter(k => pickable.some(s => s.key === k))
    readonly property var pickedRows: picks.map(k => pickable.find(s => s.key === k))
    readonly property string source: mode === "local" ? "local"
        : mode === "picked" ? (picks.length === 1 ? picks[0] : picks.length ? "pick:" + picks.join(",") : "")
        : "all"
    readonly property bool bookLink: /^https?:\/\//i.test(query)
    readonly property bool wtrLink: /^https:\/\/(www\.)?wtr-lab\.com(\/|$)/i.test(query)
    readonly property bool multiResults: !bookLink && !!found && !catalogResults && source !== "local" && !(mode === "picked" && picks.length === 1)
    property var searchTask: null
    property var browseTask: null
    property var browseItems: []
    property int browsePage: 0
    property bool browseHasNext: true
    property int browseGeneration: 0
    readonly property bool sitePicked: source !== "all" && source !== "local" && allSources.some(s => s.key === source && s.canBrowse)
    property var siteFilterDefaults: []
    property var siteFilterStates: []
    readonly property var siteFiltersTask: sitePicked ? Novels.filters(source) : null
    readonly property int siteFilterCount: sitePicked && siteFilterDefaults.length ? siteSheet.changes(siteFilterStates, siteFilterDefaults) : 0
    readonly property bool siteFiltering: siteFilterCount > 0
    readonly property bool browsingSource: sitePicked && siteFiltering
    readonly property string folderList: JSON.stringify(App.settings.localFolders || [])
    onFolderListChanged: if (source === "local" && searchTask && !bookLink) run(query)
    // The results so far: sources answer one by one, so the grid fills
    // while the slower ones are still searching.
    readonly property var found: browsingSource ? ({ books: browseItems, providers: [] })
        : !searchTask ? null : searchTask.ok ? searchTask.result : searchTask.loading ? (searchTask.partial || null) : null
    readonly property int stillSearching: found && searchTask && searchTask.loading ? (found.pending || 0) : 0
    // Catalogue results are matched against reading sources when opened.
    readonly property bool useCatalog: mode === "catalogue"
    // A bool between the setting and the task: every setting change runs
    // bindings on App.settings again, and a new task here rebuilt every
    // shelf (a quarter-second stall on switching search modes).
    readonly property bool mature: App.settings.showNsfwSources === true
    onMatureChanged: if (!mature && searchTask && useCatalog && !bookLink) run(query, pinnedRun)
    readonly property bool sourceMode: mode === "global" || mode === "picked"
    readonly property string catalogueKey: App.settings.catalogNovel || "anilist"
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
    property var feedsTask: catalogKept && catalogueKey ? Novels.catalogFeeds(mature, retryFeeds > 0) : null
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
    readonly property string catalogLabel: catalogueKey === "novelupdates" ? "Novel Updates" : catalogueKey === "mal" ? "MyAnimeList" : "AniList"
    property bool catalogFailed: false
    readonly property bool catalogResults: !!searchTask && searchTask.ok && !bookLink && !catalogFailed && useCatalog && query.length > 0
    property var historyTask: Library.continueItems("novel", 16)
    property var libraryTask: Library.entries("novel")
    // Books on this device are listed without a search.
    readonly property bool browsingLocal: source === "local" && query.length === 0
    readonly property bool searching: !editing && (query.length > 0 || source === "local" || browsingSource)
    // Edit page: arrange the sections (PageLayout).
    property bool editing: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: editing || query.length > 0 || browsingSource || mode === "local"
    readonly property Flickable scroller: flick
    PageArranger {
        id: idleLayout
        page: "novels"
        column: idle
        editing: page.editing
        defaults: ["recent", "continue", "audiobooks", "trending", "popular", "top", "newest", "lightnovels", "updated", "completed", "foryou", "saved", "latest"]
        groups: [["trending", "popular", "top", "newest", "lightnovels", "updated", "completed"]]
    }
    Component.onCompleted: {
        // Before 3.0 one source was picked with novelSource: now Selected.
        const old = App.settings.novelSource
        if (old && old !== "all" && old !== "local") {
            App.setSetting("novelSearchPicks", [old])
            App.setSetting("novelSearch", "picked")
            App.setSetting("novelSource", "all")
        }
        if (source === "local") run("")
    }
    function freshSite() {
        page.siteFilterDefaults = []
        page.siteFilterStates = []
    }
    function clearSiteFilters() {
        page.siteFilterStates = page.siteFilterDefaults
        page.run(field.text)
    }
    function moreSource() {
        if (!browsingSource || (browseTask && browseTask.loading) || !browseHasNext) return
        const generation = browseGeneration
        const next = browsePage + 1
        browseTask = Novels.browse(source, "search", next, query, siteFilterStates)
        browseTask.finished.connect((result) => {
            if (generation !== page.browseGeneration) return
            const list = (result && result.items) || []
            const seen = new Set(page.browseItems.map(item => item.id || item.sourceUrl || item.url))
            const fresh = list.filter(item => {
                const k = item.id || item.sourceUrl || item.url
                if (seen.has(k)) return false
                seen.add(k)
                return true
            })
            page.browseItems = page.browseItems.concat(fresh)
            page.browsePage = next
            page.browseHasNext = !!(result && result.hasNextPage)
        })
    }
    function choose(m) {
        freshSite()
        page.here = m === "local"
        App.setSetting("novelSource", page.here && !page.catalogueOn ? "local" : "all")
        if (m !== "local") App.setSetting("novelSearch", m)
        if (m === "picked" && page.picks.length === 0) pickSheet.start(page.pickable, [])
        Qt.callLater(() => page.run(field.text))
    }
    SourcePickSheet {
        id: pickSheet
        onChosen: (keys) => {
            page.freshSite()
            page.here = false
            App.setSetting("novelSearchPicks", keys)
            App.setSetting("novelSource", "all")
            App.setSetting("novelSearch", "picked")
            Qt.callLater(() => page.run(field.text))
        }
    }
    function openSource(key) {
        const s = page.allSources.find(x => x.key === key)
        if (s && s.canBrowse && String(key).startsWith("lnreader:")) Router.openSource(key, page.query ? "search" : "", page.query)
    }
    readonly property var allSources: { App.dependOn(Extensions.revision); return Novels.sources() }
    // Each source's entry in the running search, by key, for the chips.
    readonly property var providerMap: {
        const map = {}
        for (const p of (page.found && page.found.providers) || []) map[p.source] = p
        return map
    }
    readonly property var sources: allSources.filter(s => s.enabled && s.searchable)
        .sort((a, b) => a.label.localeCompare(b.label))

    // Library changes come every couple of seconds while reading (progress):
    // a page out of sight (another section, under a reader or the player)
    // only notes them and reloads once it shows again.
    property bool libraryStale: false
    // The listener's own audiobooks are looked for as the page first shows.
    property bool booksAsked: false
    Timer { interval: 400; running: page.visible && !page.booksAsked; onTriggered: { page.booksAsked = true; Audiobooks.refresh() } }
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; refresh.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.libraryStale = true }
    }
    Timer {
        id: refresh
        interval: 500
        onTriggered: {
            page.historyTask = Library.continueItems("novel", 16)
            page.libraryTask = Library.entries("novel")
            page.refreshForYou++
        }
    }
    // For you (Comics.forYou): from what was read lately; kept as it was
    // while a new one loads.
    property int refreshForYou: 0
    readonly property var forYouTask: {
        App.dependOn(refreshForYou)
        return catalogKept ? Comics.forYou("novel") : null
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
    property var history: []
    property var saved: []
    Connections {
        target: page.historyTask
        function onFinished() { page.history = Router.keepTask(page.history, page.historyTask) }
    }
    Connections {
        target: page.libraryTask
        function onFinished() { page.saved = Router.keepTask(page.saved, page.libraryTask) }
    }

    property alias field: head.field
    function search(text) {
        field.text = text
        run(text)
    }
    // Back leaves what was searched for.
    readonly property bool holdsBack: query.length > 0
    function searchBack() {
        if (!holdsBack) return false
        field.text = ""
        if (query.length > 0) run("")
        return true
    }

    // ------------------------------------------------ where it comes from
    readonly property string placeName: mode === "catalogue" ? catalogLabel : mode === "local" ? qsTr("This device")
        : mode === "global" ? qsTr("Every source") : picks.length === 1 ? pickedRows[0].label : qsTr("My sources")
    function chooseCatalogue(key) {
        if (catalogueKey !== key) App.setSetting("catalogNovel", key)
        choose("catalogue")
    }
    function places() {
        const catalogue = (key, label) => ({ text: label, icon: "library", checked: mode === "catalogue" && catalogueKey === key, run: () => chooseCatalogue(key) })
        return [catalogue("anilist", "AniList"), catalogue("novelupdates", "Novel Updates")].concat(Trackers.malAvailable ? [catalogue("mal", "MyAnimeList")] : []).concat([
            { text: "WTR-LAB", icon: "book-text", run: () => Router.openSource("wtr-lab") },
            null,
            { text: qsTr("Every source"), icon: "globe", checked: mode === "global", run: () => choose("global") },
            // Chosen again: which ones they are.
            { text: qsTr("My sources"), icon: "list-checks", detail: picks.length ? String(picks.length) : "", checked: mode === "picked",
              run: () => mode === "picked" ? pickSheet.start(pickable, picks) : choose("picked") },
            { text: qsTr("This device"), icon: "folder-open", checked: mode === "local", run: () => choose("local") },
            null,
            { text: qsTr("Open a book file"), icon: "file-text", run: () => bookFile.open() },
            Audiobooks.available ? { text: qsTranslate("AudiobooksPage", "Audiobooks"), icon: "headphones", run: () => Router.openAudiobooks() } : undefined,
            { text: qsTr("Extensions"), icon: "puzzle", detail: Extensions.updateCount > 1 ? qsTr("%1 updates").arg(Extensions.updateCount)
                : Extensions.updateCount === 1 ? qsTr("1 update") : "", run: () => Router.openExtensions() }
        ].filter(p => p !== undefined))
    }
    readonly property bool wtrPlace: !!App.settings.wtrBookmark && /^https:\/\/(www\.)?wtr-lab\.com\//i.test(App.settings.wtrBookmark)
    function more() {
        return [{ text: editing ? qsTr("Done editing") : qsTr("Edit page"), icon: "sliders-horizontal", run: () => { editing = !editing } }]
            .concat(pins.rows((list) => head.openMore(list)))
            .concat([null, { text: qsTr("Search WTR-LAB"), icon: "search", run: () => Router.openWtr("https://wtr-lab.com/en/novel-list#search") }])
            .concat(wtrPlace ? [{ text: qsTr("Resume WTR-LAB"), icon: "bookmark", run: () => Router.openWtr(App.settings.wtrBookmark) }] : [])
    }
    SavedQueries {
        id: pins
        storeKey: "pinnedNovelQueries"
        query: page.field.text
        scopeKey: !page.source ? "" : JSON.stringify([page.mode, page.source, App.settings.catalogNovel])
        scopeLabel: page.mode === "catalogue" ? page.catalogLabel : page.mode === "picked"
            ? page.pickedRows.map(r => r.label || r.key).join(", ") : page.mode
        onChosen: item => {
            page.field.text = item.query
            page.run(item.query, true)
        }
    }

    Component.onDestruction: {
        if (searchTask?.loading) searchTask.cancel()
        if (browseTask?.loading) browseTask.cancel()
    }
    property bool pinnedRun: false
    function run(text, pinned = false) {
        pinnedRun = pinned
        if (searchTask?.loading) searchTask.cancel()
        if (Router.takeRepositoryLink(text)) return
        query = text.trim()
        browseGeneration += 1
        if (browseTask && browseTask.loading) browseTask.cancel()
        browseTask = null
        browseItems = []
        browsePage = 0
        browseHasNext = true
        if (query.length > 0 && !bookLink) recent.remember(query)
        catalogFailed = false
        // A pasted book link goes to the sources, which open it.
        searchTask = bookLink ? Novels.search(query, "all")
            : browsingSource ? null
            : query.length > 0 && useCatalog ? Novels.catalog(query)
            : (query.length > 0 && source !== "") || source === "local" ? Novels.search(query, source) : null
        if (browsingSource) moreSource()
        flick.scrollTo(0)
    }

    Connections {
        target: page.searchTask
        function onFailed() {
            if (page.pinnedRun || page.bookLink || page.searchTask.status === 499 || !page.useCatalog || page.catalogFailed || page.query.length === 0) return
            page.catalogFailed = true
            page.searchTask = Novels.search(page.query, "all")
        }
    }

    LazyPanel { id: readFrom; ReadFromDialog {} }
    // A picked novel source's own filters (Novels.filters, #56).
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

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60

        Column {
            id: column
            width: parent.width
            topPadding: Theme.compact ? 8 : 20

            TabHead {
                id: head
                title: qsTr("Novels")
                place: page.placeName
                placesFor: page.places
                placeDot: Extensions.updateCount > 0
                note: page.browsingLocal && page.found && page.found.books.length > 0 ? page.found.books.length : ""
                moreFor: page.more
                searches: true
                searchOpen: page.query.length > 0
                recentKey: "recentNovelSearches"
                hint: page.mode === "catalogue" ? qsTr("Search %1, or paste a link").arg(page.catalogLabel)
                    : page.mode === "local" ? qsTr("Search this device")
                    : page.mode === "picked" ? qsTr("Search your selected sources") : qsTr("Search every source")
                onSubmitted: (text) => page.run(text)
                onCleared: if (page.query.length > 0) page.run("")
                RoundButton {
                    id: filterButton
                    visible: page.sitePicked && page.siteFilterDefaults.length > 0
                    iconName: "sliders-horizontal"
                    tip: qsTr("Search filters")
                    count: page.siteFilterCount
                    onClicked: siteSheet.start(page.siteFilterDefaults, page.siteFilterStates)
                }
            }
            // Active source filter chips (#56).
            Item {
                width: parent.width
                height: visible ? 12 + siteFilterChips.height : 0
                visible: page.siteFilterCount > 0
                Row {
                    id: siteFilterChips
                    x: Theme.gutter
                    y: 12
                    spacing: 6
                    Chip {
                        text: page.siteFilterCount === 1 ? qsTr("1 filter on") : qsTr("%1 filters on").arg(page.siteFilterCount)
                        iconName: "sliders-horizontal"
                        onClicked: filterButton.clicked()
                    }
                    Chip {
                        text: qsTr("Clear")
                        iconName: "x"
                        onClicked: page.clearSiteFilters()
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
            Item { width: 1; height: page.searching ? 16 : Theme.compact ? 12 : 18 }

            Column {
                visible: page.searching
                width: parent.width
                spacing: 18
                Text {
                    x: Theme.gutter
                    // Nothing found says so further down.
                    visible: !!page.found && !page.multiResults && !page.browsingLocal
                             && (page.found.books.length > 0 || (!page.wtrLink && (!!page.catalogFailed || page.stillSearching > 0)))
                    text: !page.found ? ""
                        : page.catalogResults ? qsTr("%1 titles for “%2” from %3's catalogue").arg(page.found.books.length).arg(page.query).arg(page.catalogLabel)
                        : page.found.books.length + qsTr(" results for “") + page.query + "”"
                            + (page.catalogFailed ? qsTr(" · %1 is unavailable, so your sources were searched").arg(page.catalogLabel) : "")
                                + (page.stillSearching ? (page.stillSearching === 1 ? qsTr(" · 1 source still searching") : qsTr(" · %1 sources still searching").arg(page.stillSearching)) : "")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
                Flow {
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    spacing: 8
                    visible: !page.multiResults
                    Repeater {
                        model: page.found && !page.multiResults ? page.found.providers.filter(p => p.verifyUrl) : []
                        ScButton {
                            required property var modelData
                            compact: true
                            iconName: "globe"
                            text: qsTr("Pass %1's browser check").arg(modelData.label)
                            onClicked: Router.openSiteCheck(modelData.verifyUrl)
                        }
                    }
                }

                Flow {
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    visible: page.wtrLink
                    spacing: 8
                    ScButton {
                        text: qsTr("Read on WTR-LAB")
                        onClicked: Router.openWtr(page.query)
                    }
                    ScButton {
                        text: qsTr("Open EPUB")
                        onClicked: bookFile.open()
                    }
                }
                SourceResults {
                    visible: page.multiResults
                    found: page.multiResults ? page.found : null
                    itemsKey: "books"
                    searchTask: page.searchTask
                    retrySource: key => Novels.search(page.query, key)
                    loading: !!page.searchTask && page.searchTask.loading
                    subtitleFor: (it) => it.author || ""
                    canOpen: (key) => String(key).startsWith("lnreader:")
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                    onOpenSource: (key) => page.openSource(key)
                }
                CoverGrid {
                    visible: !page.multiResults
                    items: page.found && !page.multiResults ? page.found.books : []
                    subtitleFor: (it) => it.catalog
                        ? [it.type, it.status, it.year > 0 ? String(it.year) : ""].filter(s => s).join(" · ")
                        : it.sourceLabel + (it.author ? " · " + it.author : "")
                    onOpened: (it, cover) => it.catalog ? readFrom.get().start(it) : Router.openSeries(it, cover)
                }
                StateView {
                    width: parent.width
                    within: page.found && page.found.books.length > 0 ? null : flick
                    end: 60
                    task: page.browsingSource ? page.browseTask : page.searchTask
                    empty: !page.wtrLink && (page.browsingSource ? page.browseTask && page.browseTask.ok : page.searchTask && page.searchTask.ok) && !!page.found && page.found.books.length === 0
                    emptyTitle: page.browsingLocal ? qsTr("No books on this device yet") : qsTr("No novels found")
                    emptyText: page.browsingLocal
                        ? ""
                        : qsTr("Try fewer words, another source, or paste the book's link.")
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
            }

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
                        key: "recentNovelSearches"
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
                        formed: BookBoard {
                            items: going.shownItems
                            lineFor: going.subtitleFor
                            shareFor: going.progressFor
                            onOpened: (it, cover) => going.opened(it, cover)
                        }
                    }
                }
                PageSection {
                    arranger: idleLayout
                    key: "audiobooks"
                    label: qsTranslate("AudiobooksPage", "Audiobooks")
                    Shelf {
                        title: qsTranslate("AudiobooksPage", "Audiobooks")
                        actionText: title
                        onAction: Router.openAudiobooks()
                        items: Array.from(Audiobooks.books).slice(0, 16)
                        coverRatio: 1
                        subtitleFor: (it) => it.author || ""
                        progressFor: (it) => it.state === "finished" ? 1 : it.state === "current" ? it.part : -1
                        onOpened: (it, cover) => Router.openAudiobook(it.id)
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
                PageSection {
                    arranger: idleLayout
                    key: "saved"
                    label: qsTr("Saved novels")
                    Shelf {
                        title: qsTr("Saved")
                        actionText: qsTr("Library")
                        onAction: Router.openLibrary("novel")
                        items: page.saved
                        badgeFor: (it) => it.newUnits > 0 ? "+" + it.newUnits : ""
                        subtitleFor: (it) => it.author || ""
                        onOpened: (it, cover) => Router.openSeries(it, cover)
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
                            told: true
                            items: feed.modelData.items
                            subtitleFor: (it) => chart ? Router.authorLine(it) : [it.type, it.status].filter(s => s).join(" · ")
                            badgeFor: (it) => it.rating ? "★ " + it.rating : ""
                            onOpened: (it, cover) => readFrom.get().start(it)
                            // The whole list, page after page.
                            actionText: feed.modelData.more ? qsTr("See all") : ""
                            moreTile: feed.modelData.more === true && !run
                            onAction: Router.openCatalogList("novel", feed.modelData.key, feed.modelData.periods)
                        }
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
                        look: PageLayout.look("novels", "trending")
                        told: true
                        loading: page.feedsTask ? page.feedsTask.loading : false
                        error: !loading && page.feedsTask ? page.feedsTask.error || qsTr("No titles returned by %1.").arg(page.catalogLabel) : ""
                        onRetry: page.retryFeeds++
                    }
                }
                ScButton {
                    objectName: "switchNovelCatalogue"
                    visible: page.useCatalog && !page.feeds.shelves.length && !!page.feedsTask && !page.feedsTask.loading
                    x: (parent.width - width) / 2
                    text: qsTr("Switch to %1").arg(page.catalogueKey === "anilist" ? "Novel Updates" : "AniList")
                    onClicked: App.setSetting("catalogNovel", page.catalogueKey === "anilist" ? "novelupdates" : "anilist")
                }
                PageSection {
                    arranger: idleLayout
                    key: "latest"
                    label: qsTr("Source listings")
                    SourceShelves {
                        id: listings
                        media: "novel"
                        scope: page.source
                        active: page.sourceMode && !page.searching
                    }
                }
            }
        }
    }

    BackToTop { flick: flick }
    PullLine {
        flick: flick
        on: !page.editing && flick.visible
        busy: page.found ? !!page.searchTask?.loading : page.useCatalog ? !!page.feedsTask?.loading : listings.loading
        onPulled: {
            if (page.found) { page.run(page.query, page.pinnedRun); return }
            refresh.restart()
            if (page.useCatalog) page.retryFeeds++
            else listings.again()
        }
    }
    EditPageBar {
        editing: page.editing
        arrangers: [idleLayout]
        onDone: page.editing = false
    }

    FileDialog {
        id: bookFile
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Books (*.epub *.fb2 *.fb2.zip *.mobi *.azw3 *.azw *.prc *.pdf)"), qsTr("All files (*)")]
        onAccepted: Router.openFile(selectedFile)
    }
}
