import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Everything at a glance: continue where you left off, library updates and
// what is new across comics, novels and anime.
Item {
    id: page

    property var historyTask: Library.continueItems("", 24)
    property var libraryTask: Library.entries("")
    function sectionEnabled(key) {
        App.dependOn(PageLayout.revision)
        return !PageLayout.isHidden("home", key) && !PageLayout.isRemoved("home", key)
    }
    // A retry must still respect later layout changes. A reorder alone should
    // neither start a new request nor discard a shelf's current results.
    component HomeRequest: QtObject {
        required property string sectionKey
        required property var fetch
        property string requestKey: ""
        property bool allowed: true
        property bool deferred: false
        property bool requested: false
        function approach() {
            if (requested) return
            requested = true
            sync()
        }
        readonly property bool active: allowed && page.sectionEnabled(sectionKey)
        onRequestKeyChanged: {
            if (task?.loading) task.cancel()
            task = null
            lastResult = null
            Qt.callLater(sync)
        }
        property var task: null
        property var lastResult: null
        readonly property var result: task?.ok ? task.result : (task?.partial || lastResult)
        readonly property bool waiting: active && !result && (!task || task.loading)
        readonly property bool stale: !!result && (task?.status >= 400 || !!task?.error || result.stale === true)
        readonly property string failure: !result && task?.done ? task.error : ""
        function reload(force = true) {
            if (active && !task?.loading) {
                lastResult = result
                task = fetch(force)
            }
        }
        function sync() {
            if (!active) {
                if (task?.loading) task.cancel()
                task = null
                lastResult = null
            } else if (!task && (!deferred || requested || !Theme.touch)) {
                reload(false)
            }
        }
        onActiveChanged: Qt.callLater(sync)
        Component.onCompleted: sync()
        Component.onDestruction: if (task?.loading) task.cancel()
    }
    readonly property bool mature: App.settings.showNsfwSources === true
    function feed(key) {
        App.dependOn(PageLayout.revision)
        return PageLayout.look("home", key).feed || "auto"
    }
    function wantsCatalogue(key) {
        return Router.sectionShown(key) && feed(key) !== "library"
    }
    HomeRequest {
        id: latest
        deferred: true
        sectionKey: "comics"
        requestKey: (App.settings.catalogComic || "comick") + page.mature
        allowed: page.wantsCatalogue(sectionKey) && App.settings.catalogComic !== "none"
        fetch: force => Comics.catalogFeeds(page.mature, force)
    }
    HomeRequest {
        id: trending
        deferred: true
        sectionKey: "anime"
        requestKey: App.settings.catalogAnime || "anilist"
        allowed: page.wantsCatalogue(sectionKey) && requestKey !== "none"
        fetch: force => Anime.trending(force)
    }
    HomeRequest {
        id: novels
        deferred: true
        sectionKey: "novels"
        requestKey: (App.settings.catalogNovel || "anilist") + page.mature
        allowed: page.wantsCatalogue(sectionKey) && App.settings.catalogNovel !== "none"
        fetch: force => Novels.catalogFeeds(page.mature, force)
    }
    HomeRequest {
        id: wtr
        deferred: true
        sectionKey: "wtr"
        allowed: Router.sectionShown("novels")
        fetch: force => Novels.browse("wtr-lab", "popular", 1, "", [], force)
    }
    // The column needs one layout pass before the offsets are meaningful.
    // Retain results once fetched. Explicit retries and pull-to-refresh still
    // work for every enabled shelf, regardless of its scroll position.
    component FeedShelf: Shelf {
        required property var feedRequest
        function consider() {
            if (preload || page.editing) feedRequest.approach()
        }
        onPreloadChanged: if (preload) Qt.callLater(consider)
        Component.onCompleted: Qt.callLater(consider)
        Connections {
            target: page
            function onEditingChanged() { if (page.editing) feedRequest.approach() }
        }
    }
    component Discovery: PageSection {
        id: discovery
        required property var request
        required property string media
        readonly property var choices: request.result?.shelves || []
        readonly property var selected: choices.find(s => s.key === look.feed) || choices[0]
        readonly property var entries: media === "anime" ? request.result?.trending || [] : selected?.items || []
        readonly property bool saved: look.feed === "library" || !entries.length
        readonly property var localItems: page.library.filter(it => it.media === media)
        arranger: layout
        feedOptions: [{value: "auto", label: qsTr("Discover")}]
            .concat(choices.map(s => ({value: s.key, label: Router.shelfTitle(s.key)})))
            .concat([{value: "library", label: qsTr("My library")}])
        shown: Router.sectionShown(key) && body.hasContent
        FeedShelf {
            feedRequest: discovery.request
            title: discovery.label
            subtitle: discovery.saved && discovery.localItems.length ? qsTr("My library")
                : discovery.media === "anime" ? qsTr("Trending now")
                : discovery.selected ? Router.shelfTitle(discovery.selected.key) : ""
            items: discovery.saved ? discovery.localItems : discovery.entries
            loading: discovery.request.waiting && items.length === 0
            error: items.length ? "" : discovery.request.failure
            refreshing: !!discovery.request.task?.loading
            refreshable: discovery.request.active
            cached: discovery.request.stale
            onRetry: discovery.request.reload()
            actionText: qsTr("Browse")
            onAction: Router.go(discovery.key)
            subtitleFor: (it) => [it.type || it.format || it.author, it.year].filter(Boolean).join(" · ")
            onOpened: (it, cover) => it.catalog ? storyReadFrom.get().start(it) : Router.openSeries(it, cover)
        }
    }
    HomeRequest { id: recentDownloads; sectionKey: "recentDownloads"; fetch: () => Downloads.savedSeries(true) }
    HomeRequest { id: offlineReady; sectionKey: "offlineReady"; fetch: () => Downloads.savedSeries(false) }
    HomeRequest { id: upcoming; sectionKey: "upcoming"; fetch: () => Upkeep.radar(14) }
    Connections {
        target: Downloads
        function onChanged() { downloadRefresh.restart() }
        function onMihonLinked() { downloadRefresh.restart() }
    }
    Timer {
        id: downloadRefresh
        interval: 250
        onTriggered: { recentDownloads.reload(); offlineReady.reload() }
    }
    function refreshHome() {
        refresh.restart()
        latest.reload()
        trending.reload()
        novels.reload()
        wtr.reload()
        recentDownloads.reload()
        offlineReady.reload()
        upcoming.reload()
        for (let i = 0; i < extraShelves.count; ++i) extraShelves.itemAt(i)?.reload()
    }
    // Only a change to the added shelves rebuilds them (not moving one).
    readonly property string extrasJson: { App.dependOn(PageLayout.revision); return JSON.stringify(PageLayout.extras("home")) }
    readonly property var latestTask: latest.task
    readonly property var animeTask: trending.task
    readonly property var novelsTask: novels.task

    // The last results, kept while a refresh runs.
    property var history: []
    property var library: []
    readonly property var updates: library.filter(e => e.newUnits > 0)
    Connections {
        target: page.historyTask
        function onFinished() { page.history = Router.keepTask(page.history, page.historyTask) }
    }
    Connections {
        target: page.libraryTask
        function onFinished() { page.library = Router.keepTask(page.library, page.libraryTask) }
    }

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
        interval: 400
        onTriggered: {
            page.historyTask = Library.continueItems("", 24)
            page.libraryTask = Library.entries("")
            if (page.storyEnabled) Story.refreshCards()
        }
    }

    LazyPanel { id: storyReadFrom; ReadFromDialog {} }
    readonly property bool storyEnabled: sectionEnabled("story")
    onStoryEnabledChanged: if (storyEnabled) Story.refreshCards()

    // Edit page: arrange the sections (PageLayout).
    property bool editing: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: editing
    readonly property Flickable scroller: flick
    readonly property int greetingSpace: App.settings.homeSpacing === "compact" ? 12
        : App.settings.homeSpacing === "spacious" ? 44 : Theme.sectionGap
    readonly property bool inlineEdit: !Theme.glass && !editing
        && sectionEnabled("greeting")
        && PageLayout.order("home", layout.declared)[0] === "greeting"
    PageArranger {
        id: layout
        page: "home"
        column: column
        editing: page.editing
        removable: true
        defaults: ["greeting", "resume", "continue", "story", "updates", "comics", "novels", "anime", "wtr", "recentDownloads", "offlineReady", "upcoming"]
    }

    // The time of day's, or the reader's own words (Settings → Interface).
    function greeting() {
        const h = new Date().getHours()
        const time = h < 5 ? qsTr("Up late") : h < 12 ? qsTr("Good morning") : h < 18 ? qsTr("Good afternoon") : qsTr("Good evening")
        const name = typeof App.settings.homeName === "string" ? App.settings.homeName.trim() : ""
        const own = typeof App.settings.homeGreeting === "string" ? App.settings.homeGreeting.trim() : ""
        if (own) return own.replace(/\{time\}/g, time).replace(/\{name\}/g, name).replace(/\s+([,!.?])/g, "$1").replace(/,\s*$/, "").trim()
        return name ? qsTr("%1, %2").arg(time).arg(name) : time
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60
        boundsBehavior: Theme.touch && !page.editing ? Flickable.DragOverBounds : Flickable.StopAtBounds
        property bool pullReady: false
        onVerticalOvershootChanged: if (dragging) pullReady = verticalOvershoot < -64
        onDragEnded: {
            if (pullReady) page.refreshHome()
            pullReady = false
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            y: -height - 8
            visible: flick.dragging && flick.verticalOvershoot < -12
            text: flick.pullReady ? qsTr("Release to refresh") : qsTr("Pull to refresh")
            font.family: Theme.fontSans
            color: Theme.textMuted
        }

        Column {
            id: column
            width: parent.width
            topPadding: page.inlineEdit ? page.greetingSpace : 0
            spacing: Theme.sectionGap

            // Edit page, at the top right whatever comes first.
            Item {
                width: parent.width
                // Glass: the hero's orb has it.
                visible: !Theme.glass && !page.inlineEdit
                height: visible ? editButton.height : 0
                IconButton {
                    id: editButton
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gutter - 6
                    y: 12
                    iconName: "layout-dashboard"
                    tip: qsTr("Edit page")
                    active: page.editing
                    onClicked: page.editing = !page.editing
                }
            }

            PageSection {
                arranger: layout
                key: "greeting"
                label: qsTr("Greeting")
                // Glass: what was read last is the hero, where to pick up on it.
                Loader {
                    active: Theme.glass && page.history.length > 0
                    visible: active
                    width: parent.width
                    // (A Loader emptied keeps its height: a gap after leaving Glass.)
                    height: item ? item.implicitHeight : 0
                    sourceComponent: GlassHero {
                        entry: page.history.length ? page.history[0] : ({})
                        onEditPage: page.editing = !page.editing
                    }
                }
                Column {
                    visible: !(Theme.glass && page.history.length > 0)
                    width: parent.width
                    spacing: 18
                    Item {
                        width: parent.width
                        height: Theme.compact ? 70 : 84
                        IconButton {
                            id: inlineButton
                            visible: page.inlineEdit
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.gutter - 6
                            anchors.verticalCenter: Theme.compact ? parent.verticalCenter : undefined
                            anchors.bottom: Theme.compact ? undefined : parent.bottom
                            anchors.bottomMargin: 8
                            iconName: "layout-dashboard"
                            tip: qsTr("Edit page")
                            onClicked: page.editing = true
                        }
                        // Signed in: the account's picture with its frame;
                        // a tap opens the account.
                        ProfileAvatar {
                            id: homeAvatar
                            visible: Account.signedIn
                            x: Theme.gutter + width * 0.2
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Theme.compact ? 2 : 4
                            width: Theme.compact ? 46 : 60
                            height: width
                            url: String(Account.user.avatar || "")
                            name: Account.user.username || Account.user.email || ""
                            frame: Account.user.frame || ""
                            // (A moving frame kept Home drawing all the time.)
                            animate: avatarHover.hovered
                            TapHandler { onTapped: Router.openSettings("account") }
                            HoverHandler { id: avatarHover; cursorShape: Qt.PointingHandCursor }
                        }
                        Column {
                            id: heading
                            readonly property real lead: homeAvatar.visible ? homeAvatar.width * 1.3 + 14 : 0
                            readonly property real available: Math.max(0, page.width - 2 * Theme.gutter - lead - (page.inlineEdit ? inlineButton.width + 6 : 0))
                            x: Theme.gutter + lead
                            anchors.bottom: parent.bottom
                            spacing: 6
                            Row {
                                spacing: 10
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, Math.min(implicitWidth, heading.available - (homeTitle.visible ? homeTitle.width + 10 : 0)))
                                    elide: Text.ElideRight
                                    text: Qt.formatDate(new Date(), "dddd, d MMMM")
                                    color: Theme.textFaint
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textSm
                                    font.weight: Font.Medium
                                    font.capitalization: Font.AllUppercase
                                    font.letterSpacing: 1.2
                                }
                                TitleChip {
                                    id: homeTitle
                                    anchors.verticalCenter: parent.verticalCenter
                                    title: Account.signedIn ? (Account.user.title || "") : ""
                                    frame: Account.user.frame || ""
                                }
                            }
                            Text {
                                id: greetingText
                                text: page.greeting()
                                // A long greeting of your own shrinks to fit.
                                width: Math.min(implicitWidth, heading.available)
                                fontSizeMode: Text.HorizontalFit
                                minimumPixelSize: 18
                                elide: Text.ElideRight
                                color: Theme.text
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.compact ? 32 : 42
                                font.weight: Font.Bold
                                font.letterSpacing: -1
                            }
                        }
                        // Only when it fits beside the greeting (not on landscape phones).
                        Row {
                            id: quickLinks
                            visible: !Theme.compact && heading.width + width + 4 * Theme.gutter <= parent.width
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.gutter + (inlineButton.visible ? 40 : 0)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 6
                            spacing: 10
                            ScButton {
                                text: qsTr("Comics")
                                iconName: "book-open"
                                onClicked: Router.go("comics")
                            }
                            ScButton {
                                text: qsTr("Novels")
                                iconName: "book-text"
                                onClicked: Router.go("novels")
                            }
                            ScButton {
                                text: qsTranslate("ShowsPage", "Shows")
                                iconName: "tv"
                                onClicked: Router.go("anime")
                            }
                        }
                    }
                    // December to 7 January: the year's Wrapped.
                    Rectangle {
                        id: wrappedBanner
                        readonly property int year: Router.wrappedYear()
                        visible: year > 0 && Number(App.settings.wrappedDismissed) !== year
                        x: Theme.gutter
                        width: parent.width - 2 * Theme.gutter
                        height: visible ? Math.max(76, bannerText.height + 32) : 0
                        radius: Theme.radiusXl
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            // Wrapped's own opening colours.
                            GradientStop { position: 0; color: "#4b1fd1" }
                            GradientStop { position: 0.6; color: "#c0267a" }
                            GradientStop { position: 1; color: "#e2471f" }
                        }
                        TapHandler { onTapped: Router.openWrapped(wrappedBanner.year) }
                        Image {
                            id: bannerMark
                            x: 18
                            anchors.verticalCenter: parent.verticalCenter
                            // The mark, twice as wide as it is high.
                            source: App.icon("scancore-mark", "#ffffff")
                            sourceSize: Qt.size(80 * Screen.devicePixelRatio, 40 * Screen.devicePixelRatio)
                            width: 40
                            height: 20
                            fillMode: Image.PreserveAspectFit
                        }
                        Column {
                            id: bannerText
                            anchors.left: bannerMark.right
                            anchors.leftMargin: 14
                            anchors.right: bannerClose.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: qsTr("Your %1 Wrapped is here").arg(wrappedBanner.year)
                                color: "white"
                                font.family: Theme.fontDisplay
                                font.pixelSize: Theme.textXl
                                font.weight: Font.Bold
                            }
                            Text {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: qsTr("Your year in comics, novels, shows and music")
                                color: Qt.rgba(1, 1, 1, 0.8)
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                        }
                        IconButton {
                            id: bannerClose
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "x"
                            iconColor: "white"
                            tip: qsTr("Not now")
                            onClicked: App.setSetting("wrappedDismissed", wrappedBanner.year)
                        }
                    }
                }
            }

            // The latest of them, large.
            PageSection {
                arranger: layout
                key: "resume"
                label: qsTr("Last read or watched")
                shown: page.history.length > 0 && !Theme.glass
                Loader {
                    width: parent.width
                    active: page.history.length > 0
                    visible: active
                    sourceComponent: ResumeCard { entry: page.history[0] }
                }
            }

            PageSection {
                arranger: layout
                key: "continue"
                label: qsTr("Continue")
                Shelf {
                    title: qsTr("Continue")
                    items: page.history.slice(page.sectionEnabled("resume") || Theme.glass ? 1 : 0)
                    loading: page.historyTask ? page.historyTask.loading && page.history.length === 0 : false
                    subtitleFor: (it) => it.media === "anime" ? VideoPrefs.unitLine(it) : (it.unitTitle || "")
                    progressFor: (it) => it.completed ? 1 : (it.percent || 0)
                    onOpened: (it, cover) => Router.resume(it)
                }
            }

            // An anime season finished: where its comic or novel goes on.
            PageSection {
                arranger: layout
                key: "story"
                label: qsTr("Continue the story")
                shown: Story.cards.length > 0
                Column {
                    width: parent.width
                    spacing: 14
                    visible: Story.cards.length > 0
                    Text {
                        x: Theme.gutter
                        text: qsTr("Continue the story")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textXl
                        font.weight: Font.DemiBold
                    }
                    ListView {
                        maximumFlickVelocity: Motion.flickVelocity
                        flickDeceleration: Motion.flickDeceleration
                        WheelScroll {}
                        width: parent.width
                        height: Theme.compact ? 132 : 144
                        orientation: ListView.Horizontal
                        leftMargin: Theme.gutter
                        rightMargin: Theme.gutter
                        spacing: 12
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: Story.cards
                        delegate: StoryCard {
                            required property var modelData
                            entry: modelData
                            onOpen: (e) => {
                                if (e.seriesId) Router.openSeries(Library.seriesRow(e.seriesId), null)
                                else if (e.entry) storyReadFrom.get().start(e.entry)
                            }
                        }
                    }
                }
            }

            PageSection {
                arranger: layout
                key: "updates"
                label: qsTr("New in your library")
                Shelf {
                    title: qsTr("New in your library")
                    items: page.updates
                    // Seen without reading: the shelf and the badges go.
                    actionText: qsTr("Clear")
                    onAction: Library.markAllSeen()
                    badgeFor: (it) => "+" + it.newUnits
                    subtitleFor: (it) => it.latestTitle || ""
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                }
            }

            Discovery { key: "comics"; media: "comic"; label: qsTr("Comics"); request: latest }
            Discovery { key: "novels"; media: "novel"; label: qsTr("Novels"); request: novels }
            Discovery { key: "anime"; media: "anime"; label: qsTranslate("ShowsPage", "Shows"); request: trending }
            PageSection {
                arranger: layout
                key: "wtr"
                label: "WTR-LAB"
                FeedShelf {
                    feedRequest: wtr
                    title: "WTR-LAB"
                    items: wtr.result?.items || []
                    loading: wtr.waiting
                    error: wtr.failure
                    refreshing: !!wtr.task?.loading
                    refreshable: true
                    cached: wtr.stale
                    onRetry: wtr.reload()
                    actionText: qsTr("Browse")
                    onAction: Router.openSource("wtr-lab")
                    subtitleFor: it => it.author || ""
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                }
            }

            PageSection {
                arranger: layout
                key: "recentDownloads"
                label: qsTr("Recently downloaded")
                Shelf {
                    title: qsTr("Recently downloaded")
                    items: recentDownloads.result || []
                    loading: recentDownloads.waiting
                    error: recentDownloads.failure
                    onRetry: recentDownloads.reload()
                    actionText: qsTr("Downloads")
                    onAction: Router.go("downloads")
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                }
            }
            PageSection {
                arranger: layout
                key: "offlineReady"
                label: qsTr("Available offline")
                Shelf {
                    title: qsTr("Available offline")
                    items: offlineReady.result || []
                    loading: offlineReady.waiting
                    error: offlineReady.failure
                    onRetry: offlineReady.reload()
                    subtitleFor: it => qsTr("%1 saved").arg(it.savedUnits)
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                }
            }
            PageSection {
                arranger: layout
                key: "upcoming"
                label: qsTr("Upcoming releases")
                Shelf {
                    title: qsTr("Upcoming releases")
                    items: {
                        let releases = []
                        for (const day of upcoming.result || []) {
                            releases = releases.concat(day.items)
                            if (releases.length >= 24) break
                        }
                        return releases.slice(0, 24)
                    }
                    loading: upcoming.waiting
                    error: upcoming.failure
                    onRetry: upcoming.reload()
                    actionText: qsTr("Calendar")
                    onAction: Router.push("pages/Upcoming.qml", {})
                    subtitleFor: it => Qt.formatDate(new Date(it.at * 1000), "ddd, d MMM")
                    onOpened: (it, cover) => Router.openSeries(it.media === "anime" ? it : Library.seriesRow(it.seriesId), cover)
                }
            }

            // Shelves of an extension's own listings, added in Edit page.
            Repeater {
                id: extraShelves
                model: JSON.parse(page.extrasJson)
                PageSection {
                    id: extraSection
                    required property var modelData
                    arranger: layout
                    key: modelData.key
                    label: modelData.label
                    readonly property var service: modelData.media === "anime" ? Anime : modelData.media === "novel" ? Novels : Comics
                    readonly property var task: listingRequest.task
                    function reload() { listingRequest.reload() }
                    HomeRequest {
                        id: listingRequest
                        deferred: true
                        sectionKey: extraSection.key
                        fetch: force => extraSection.modelData.tmdb ? Shows.search(extraSection.modelData.tmdb, "", 1)
                            : extraSection.service.browse(extraSection.modelData.source, extraSection.modelData.listing, 1, "", extraSection.modelData.filters || [], force)
                    }
                    FeedShelf {
                        feedRequest: listingRequest
                        title: extraSection.modelData.label
                        items: listingRequest.result?.items || listingRequest.result?.results || []
                        loading: listingRequest.waiting
                        error: listingRequest.failure
                        refreshable: true
                        refreshing: !!listingRequest.task?.loading
                        cached: listingRequest.stale
                        verifyUrl: extraSection.task && !extraSection.task.loading ? extraSection.task.verifyUrl : ""
                        actionText: qsTr("More")
                        onAction: extraSection.modelData.tmdb ? Router.openAnimeBrowse({ catalog: extraSection.modelData.tmdb })
                                                              : Router.openSource(extraSection.modelData.source)
                        onRetry: listingRequest.reload()
                        onOpened: (it, cover) => extraSection.modelData.tmdb ? Router.openShow(extraSection.modelData.tmdb, it, cover)
                                                                             : Router.openSeries(it, cover)
                    }
                }
            }
        }
    }

    BackToTop { flick: flick }
    EditPageBar {
        editing: page.editing
        arrangers: [layout]
        canAdd: true
        onDone: page.editing = false
        onAdd: addSection.open()
    }
    LazyPanel { id: addSection; AddSectionSheet { arranger: layout } }
}
