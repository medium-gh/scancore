import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// Novel discovery (the chosen catalogue's shelves, and those of any source
// that has its own) and search, through the catalogue or across novel sources.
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
    readonly property string folderList: JSON.stringify(App.settings.localFolders || [])
    onFolderListChanged: if (source === "local" && searchTask && !bookLink) run(query)
    // The results so far: sources answer one by one, so the grid fills
    // while the slower ones are still searching.
    readonly property var found: !searchTask ? null : searchTask.ok ? searchTask.result : searchTask.loading ? (searchTask.partial || null) : null
    readonly property int stillSearching: found && searchTask.loading ? (found.pending || 0) : 0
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
    readonly property var feeds: feedsTask && feedsTask.ok ? feedsTask.result : ({ shelves: [] })
    readonly property string catalogLabel: catalogueKey === "novelupdates" ? "Novel Updates" : catalogueKey === "mal" ? "MyAnimeList" : "AniList"
    property bool catalogFailed: false
    readonly property bool catalogResults: !!searchTask && searchTask.ok && !bookLink && !catalogFailed && useCatalog && query.length > 0
    property var historyTask: Library.continueItems("novel", 16)
    property var libraryTask: Library.entries("novel")
    // Books on this device are listed without a search.
    readonly property bool browsingLocal: source === "local" && query.length === 0
    readonly property bool searching: !editing && (query.length > 0 || source === "local")
    // Edit page: arrange the sections (PageLayout).
    property bool editing: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: editing || query.length > 0 || mode === "local"
    readonly property Flickable scroller: flick
    PageArranger { id: topLayout; page: "novels-top"; column: column; editing: page.editing; defaults: ["search", "sources"] }
    PageArranger {
        id: idleLayout
        page: "novels"
        column: idle
        editing: page.editing
        defaults: ["recent", "continue", "foryou", "saved", "trending", "popular", "top", "newest", "completed", "lightnovels", "updated", "latest"]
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
    function choose(m) {
        page.here = m === "local"
        App.setSetting("novelSource", page.here && !page.catalogueOn ? "local" : "all")
        if (m !== "local") App.setSetting("novelSearch", m)
        if (m === "picked" && page.picks.length === 0) pickSheet.start(page.pickable, [])
        Qt.callLater(() => page.run(field.text))
    }
    SourcePickSheet {
        id: pickSheet
        onChosen: (keys) => {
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

    function search(text) {
        field.text = text
        run(text)
    }

    Component.onDestruction: if (searchTask?.loading) searchTask.cancel()
    property bool pinnedRun: false
    function run(text, pinned = false) {
        pinnedRun = pinned
        if (searchTask?.loading) searchTask.cancel()
        if (Router.takeRepositoryLink(text)) return
        query = text.trim()
        if (query.length > 0 && !bookLink) recent.remember(query)
        catalogFailed = false
        // A pasted book link goes to the sources, which open it.
        searchTask = bookLink ? Novels.search(query, "all")
            : query.length > 0 && useCatalog ? Novels.catalog(query)
            : (query.length > 0 && source !== "") || source === "local" ? Novels.search(query, source) : null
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

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60

        Column {
            id: column
            width: parent.width
            spacing: Math.round(Theme.sectionGap * 0.72)

            PageHeader {
                title: qsTr("Novels")
                note: page.browsingLocal && page.found && page.found.books.length > 0 ? page.found.books.length : ""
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
                    visible: !!App.settings.wtrBookmark && /^https:\/\/(www\.)?wtr-lab\.com\//i.test(App.settings.wtrBookmark)
                    iconName: "bookmark"
                    tip: qsTr("Resume WTR-LAB")
                    onClicked: Router.openWtr(App.settings.wtrBookmark)
                }
                // A book of your own (issue #16): an EPUB, FB2 or MOBI
                // opens in the novel reader, a PDF as pages.
                IconButton {
                    visible: !Theme.compact
                    iconName: "folder-open"
                    tip: qsTr("Open a book file, including EPUB exports from WebToEpub")
                    onClicked: bookFile.open()
                }
                // Plugins, beside comics' extensions.
                IconButton {
                    visible: Theme.compact
                    iconName: "puzzle"
                    tip: qsTr("Extensions")
                    onClicked: Router.openExtensions()
                }
                IconButton {
                    id: moreButton
                    visible: Theme.compact
                    iconName: "ellipsis"
                    tip: qsTr("More")
                    onClicked: moreMenu.openAt(moreButton, moreButton.width - moreMenu.implicitWidth, moreButton.height + 6, [
                        { text: qsTr("Browse WTR-LAB"), icon: "book-text", run: () => Router.openSource("wtr-lab") },
                        { text: qsTr("Search WTR-LAB"), icon: "search", run: () => Router.openWtr("https://wtr-lab.com/en/novel-list#search") },
                        null,
                        { text: qsTr("Open a book file"), icon: "folder-open", run: () => bookFile.open() }
                    ])
                }
                ScButton {
                    visible: !Theme.compact
                    text: qsTr("Extensions")
                    iconName: "puzzle"
                    onClicked: Router.openExtensions()
                }
            }

            ActionMenu { id: moreMenu }

            PageSection {
                arranger: topLayout
                key: "search"
                label: qsTr("Search bar")
                Row {
                    x: Theme.gutter
                    width: Math.min(parent.width - 2 * Theme.gutter, 760)
                    spacing: 8
                    SearchField {
                    id: field
                    width: parent.width - (pins.visible ? pins.width + parent.spacing : 0)
                    large: true
                    placeholderText: page.mode === "catalogue" ? qsTr("Search %1, or paste a book link").arg(page.catalogLabel)
                        : page.mode === "local" ? qsTr("Search this device")
                        : page.mode === "picked" ? qsTr("Search your selected sources") : qsTr("Search every source")
                    onSubmitted: (text) => page.run(text)
                    onTextChanged: if (text.length === 0 && page.query.length > 0) page.run("")
                    }
                    SavedQueries {
                        id: pins
                        anchors.verticalCenter: parent.verticalCenter
                        storeKey: "pinnedNovelQueries"
                        query: field.text
                        scopeKey: !page.source ? "" : JSON.stringify([page.mode, page.source, App.settings.catalogNovel])
                        scopeLabel: page.mode === "catalogue" ? page.catalogLabel : page.mode === "picked"
                            ? page.pickedRows.map(r => r.label || r.key).join(", ") : page.mode
                        onChosen: item => {
                            field.text = item.query
                            page.run(item.query, true)
                        }
                    }
                }
            }
            PageSection {
                arranger: topLayout
                key: "sources"
                label: qsTr("Where to search")
                Column {
                    width: parent.width
                    spacing: 12
                    Flow {
                        visible: !Theme.compact
                        x: Theme.gutter
                        width: parent.width - 2 * Theme.gutter
                        spacing: 8
                        ScButton {
                            compact: true
                            text: qsTr("Browse WTR-LAB")
                            iconName: "book-text"
                            onClicked: Router.openSource("wtr-lab")
                        }
                        ScButton {
                            compact: true
                            text: qsTr("Search WTR-LAB")
                            iconName: "search"
                            onClicked: Router.openWtr("https://wtr-lab.com/en/novel-list#search")
                        }
                    }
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
            }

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
                    task: page.searchTask
                    empty: !page.wtrLink && page.searchTask && page.searchTask.ok && !!page.found && page.found.books.length === 0
                    emptyTitle: page.browsingLocal ? qsTr("No books on this device yet") : qsTr("No novels found")
                    emptyText: page.browsingLocal
                        ? ""
                        : qsTr("Try fewer words, another source, or paste the book's link.")
                    actionText: page.browsingLocal ? qsTr("Choose folders") : ""
                    actionIcon: "folder-open"
                    onActed: Router.openSettings("sources")
                    onRetry: page.run(page.query)
                }
            }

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
                        key: "recentNovelSearches"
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
                    shown: page.useCatalog && page.forYou.length > 0
                    Shelf {
                        title: qsTr("For you")
                        items: page.forYou
                        subtitleFor: (it) => it.because ? qsTr("Like %1").arg(it.because) : ""
                        onOpened: (it, cover) => readFrom.get().start(it)
                    }
                }
                PageSection {
                    arranger: idleLayout
                    key: "saved"
                    label: qsTr("Saved novels")
                    Shelf {
                        title: qsTr("Saved novels")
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
                        Shelf {
                            width: parent.width
                            title: Router.shelfTitle(feed.modelData.key)
                            subtitle: page.catalogLabel
                            items: feed.modelData.items
                            subtitleFor: (it) => [it.type, it.status].filter(s => s).join(" · ")
                            badgeFor: (it) => it.rating ? "★ " + it.rating : ""
                            onOpened: (it, cover) => readFrom.get().start(it)
                            // The whole list, page after page.
                            actionText: feed.modelData.more ? qsTr("See all") : ""
                            moreTile: feed.modelData.more === true
                            onAction: Router.openCatalogList("novel", feed.modelData.key, feed.modelData.periods)
                        }
                    }
                }
                Shelf {
                    visible: page.useCatalog && !page.feeds.shelves.length
                    title: qsTr("Trending this week")
                    loading: page.feedsTask ? page.feedsTask.loading : false
                    error: !loading && page.feedsTask ? page.feedsTask.error || qsTr("No titles returned by %1.").arg(page.catalogLabel) : ""
                    onRetry: page.retryFeeds++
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
                        media: "novel"
                        scope: page.source
                        active: page.sourceMode && !page.searching
                    }
                }
            }
        }
    }

    BackToTop { flick: flick }
    EditPageBar {
        editing: page.editing
        arrangers: [topLayout, idleLayout]
        onDone: page.editing = false
    }

    FileDialog {
        id: bookFile
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Books (*.epub *.fb2 *.fb2.zip *.mobi *.azw3 *.azw *.prc *.pdf)"), qsTr("All files (*)")]
        onAccepted: Router.openFile(selectedFile)
    }
}
