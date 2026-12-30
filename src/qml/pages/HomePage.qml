import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Everything at a glance: where you left off, what is new in the library and
// what comes out today, then what there is across comics, novels and shows.
// Its first parts stand close together: a large picture of what was read or
// watched last, the ones before it, and what is new.
Item {
    id: page

    property var historyTask: Library.continueItems("", 24)
    property var freshTask: Library.fresh(24)
    // What there is to go on with stands beside the picture (a wide page).
    readonly property bool wide: width >= 860
    readonly property real room: width - 2 * Theme.gutter
    readonly property bool resuming: ready && history.length > 0 && sectionEnabled("resume")
    readonly property var others: history.slice(resuming ? 1 : 0)
    readonly property bool beside: {
        App.dependOn(PageLayout.revision)
        const order = PageLayout.order("home", layout.declared)
        return wide && resuming && !editing && others.length > 0 && sectionEnabled("continue") && PageLayout.look("home", "continue").style === "tiles" && order.indexOf("continue") === order.indexOf("resume") + 1
    }
    readonly property int listWidth: Math.round(Math.max(296, Math.min(420, room * 0.3)))
    readonly property int pictureWidth: beside ? room - listWidth - 20 : room
    readonly property int pictureHeight: !wide ? (width < 600 ? 236 : 300)
        : Math.round(Math.max(300, Math.min(pictureWidth * 4 / 7, Math.max(384, Math.min(480, height * 0.5)))))
    function sectionEnabled(key) {
        App.dependOn(PageLayout.revision)
        return !PageLayout.isHidden("home", key) && !PageLayout.isRemoved("home", key)
    }
    // A retry must still respect later layout changes. A reorder alone should
    // neither start a new request nor discard a shelf's current results.
    component HomeRequest: QtObject {
        required property string sectionKey
        // Another section it fills too.
        property string also: ""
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
        readonly property bool active: allowed && (page.sectionEnabled(sectionKey) || also.length > 0 && page.sectionEnabled(also))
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
        id: feedShelf
        required property var feedRequest
        // Of several in one place the one shown asks first, the others a
        // moment after it.
        property PageSection section: null
        function consider() {
            if (!page.editing && (!preload || section && !section.chosen)) return
            // (The page may be going away by now.)
            feedRequest?.approach?.()
            if (section) layout?.near?.(section.key)
        }
        onPreloadChanged: if (preload) Qt.callLater(consider)
        Component.onCompleted: Qt.callLater(consider)
        Connections {
            target: page
            function onEditingChanged() { if (page.editing) feedShelf.feedRequest.approach() }
        }
        Connections {
            target: feedShelf.section
            function onWanted() { feedShelf.feedRequest.approach() }
            function onChosenChanged() { if (feedShelf.section.chosen) feedShelf.feedRequest.approach() }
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
            section: discovery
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
            subtitleFor: (it) => [it.type || it.format || it.author, it.lastChapter ? qsTr("Ch. %1").arg(it.lastChapter) : it.year].filter(Boolean).join(" · ")
            onOpened: (it, cover) => it.catalog ? storyReadFrom.get().start(it) : Router.openSeries(it, cover)
        }
    }
    HomeRequest { id: recentDownloads; sectionKey: "recentDownloads"; fetch: () => Downloads.savedSeries(true) }
    HomeRequest { id: offlineReady; sectionKey: "offlineReady"; fetch: () => Downloads.savedSeries(false) }
    HomeRequest { id: upcoming; sectionKey: "upcoming"; also: "today"; fetch: () => Upkeep.radar(14) }
    readonly property var coming: {
        const all = []
        for (const day of upcoming.result || []) for (const it of day.items) if (all.length < 24) all.push(it)
        return all
    }
    // What is out today of the shows followed, the next one first.
    property double now: Date.now() / 1000
    Timer { interval: 60000; running: page.visible && Qt.application.active; repeat: true; triggeredOnStart: true; onTriggered: page.now = Date.now() / 1000 }
    readonly property var today: {
        const end = new Date(now * 1000)
        end.setHours(24, 0, 0, 0)
        return coming.filter(it => it.media === "anime" && it.at > now - 1800 && it.at * 1000 < end.getTime())
    }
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
    property var fresh: []
    // Both known: the parts at the top come together.
    property bool historyKnown: false
    property bool freshKnown: false
    readonly property bool ready: historyKnown && freshKnown
    Connections {
        target: page.historyTask
        function onFinished() { page.history = Router.keepTask(page.history, page.historyTask); page.historyKnown = true }
        function onFailed() { page.historyKnown = true }
    }
    Connections {
        target: page.freshTask
        function onFinished() { page.fresh = Router.keepTask(page.fresh, page.freshTask); page.freshKnown = true }
        function onFailed() { page.freshKnown = true }
    }
    // The whole library, only where a shelf shows it.
    property var library: []
    property var libraryTask: null
    readonly property bool libraryWanted: {
        App.dependOn(PageLayout.revision)
        return [["comics", latest], ["novels", novels], ["anime", trending]].some(p => Router.sectionShown(p[0]) && sectionEnabled(p[0])
            && (feed(p[0]) === "library" || !p[1].active || (p[1].requested && !p[1].waiting && !p[1].result)))
    }
    onLibraryWantedChanged: if (libraryWanted && !libraryTask) libraryTask = Library.entries("")
    Component.onCompleted: if (libraryWanted && !libraryTask) libraryTask = Library.entries("")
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
            page.freshTask = Library.fresh(24)
            if (page.libraryWanted) page.libraryTask = Library.entries("")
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
    readonly property int greetingSpace: App.settings.homeSpacing === "compact" ? 0 : App.settings.homeSpacing === "spacious" ? 20 : Theme.compact ? 8 : 20
    // (Hidden, or moved down the page: its buttons stand on their own.)
    readonly property bool greets: sectionEnabled("greeting") && PageLayout.order("home", layout.declared)[0] === "greeting"
    readonly property bool layoutArranged: {
        App.dependOn(PageLayout.revision)
        return PageLayout.isArranged("home")
    }
    function sectionJumpLabel(key) {
        if (key === "resume") return qsTr("Resume")
        if (key === "continue") return qsTr("Continue")
        if (key === "updates") return qsTr("New")
        if (key === "today") return qsTr("Today")
        if (key === "comics") return qsTr("Comics")
        if (key === "novels") return qsTr("Novels")
        if (key === "anime") return qsTranslate("ShowsPage", "Shows")
        if (key === "upcoming") return qsTr("Upcoming")
        if (key === "story") return qsTr("Story")
        if (key === "wtr") return "WTR-LAB"
        if (key === "recentDownloads") return qsTr("Downloads")
        if (key === "offlineReady") return qsTr("Offline")
        return key
    }
    readonly property var jumpSections: {
        App.dependOn(PageLayout.revision, layout.stacked)
        const order = PageLayout.order("home", layout.declared)
        const all = layout.sections()
        const out = []
        for (let i = 0; i < order.length; i++) {
            const key = order[i]
            if (key === "greeting") continue
            let found = null
            for (let j = 0; j < all.length; j++) {
                if (all[j].key === key) { found = all[j]; break }
            }
            if (!found || !found.available || !found.visible) continue
            out.push({ key: key, label: found.label || sectionJumpLabel(key) })
        }
        return out
    }
    function jumpToSection(key) {
        const all = layout.sections()
        let target = null
        for (let i = 0; i < all.length; i++) {
            if (all[i].key === key) { target = all[i]; break }
        }
        if (!target) return
        const pos = target.mapToItem(column, 0, 0)
        const maxScroll = Math.max(0, flick.contentHeight - flick.height)
        const dest = Math.max(0, Math.min(maxScroll, pos.y - 12))
        if (Motion.reduced) {
            flick.contentY = dest
        } else {
            jumpAnim.to = dest
            jumpAnim.restart()
        }
    }
    NumberAnimation {
        id: jumpAnim
        target: flick
        property: "contentY"
        duration: Motion.normal
        easing.type: Easing.OutCubic
    }
    PageArranger {
        id: layout
        page: "home"
        column: column
        editing: page.editing
        removable: true
        defaults: ["greeting", "resume", "continue", "updates", "today", "comics", "novels", "anime", "upcoming", "story", "wtr", "recentDownloads", "offlineReady"]
        groups: [["comics", "novels", "anime"]]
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

        Column {
            id: column
            width: parent.width
            topPadding: page.greets ? 0 : page.greetingSpace

            // Edit page, at the top right whatever comes first.
            Item {
                width: parent.width
                // (A phone: at the page's end.)
                visible: !page.greets && !Theme.compact
                height: visible ? 52 : 0
                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gutter
                    diameter: 44
                    iconSize: 20
                    filled: true
                    iconColor: Theme.text
                    iconName: "sliders-horizontal"
                    tip: qsTr("Edit page")
                    active: page.editing
                    onClicked: page.editing = !page.editing
                }
            }

            PageSection {
                arranger: layout
                key: "greeting"
                label: qsTr("Greeting")
                snug: true
                Column {
                    width: parent.width
                    spacing: 10
                    topPadding: page.greetingSpace
                    // (14 to what follows, with the board's own 10.)
                    bottomPadding: 4
                    Item {
                        width: parent.width
                        height: Math.round(48 * Math.max(1, Theme.textScale))
                        Text {
                            x: Theme.gutter
                            width: Math.max(0, corner.x - x - 12)
                            anchors.verticalCenter: parent.verticalCenter
                            text: page.greeting()
                            // A long greeting of your own shrinks to fit.
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 17
                            elide: Text.ElideRight
                            color: Theme.text
                            font.family: Theme.fontDisplay
                            font.pixelSize: Math.round(28 * Theme.textScale)
                            font.weight: Font.DemiBold
                            font.letterSpacing: -0.3
                        }
                        Row {
                            id: corner
                            x: parent.width - width - Theme.gutter
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: page.width < 380 ? 5 : 8
                            RoundButton {
                                objectName: "homeEdit"
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: "sliders-horizontal"
                                tip: qsTr("Edit page")
                                active: page.editing
                                onClicked: page.editing = !page.editing
                            }
                            // Settings, where nothing else on the screen
                            // leads there (a sidebar and a dock do).
                            RoundButton {
                                objectName: "homeSettings"
                                anchors.verticalCenter: parent.verticalCenter
                                visible: Theme.compact && !Theme.retro
                                iconName: "settings"
                                tip: qsTr("Settings")
                                onClicked: Router.go("settings")
                            }
                            // The account, in the corner: its picture, the
                            // frame going past its edges.
                            RoundButton {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !Account.signedIn && Theme.compact
                                iconName: "user-round"
                                tip: qsTr("Sign in")
                                onClicked: Router.openSettings("account")
                            }
                            Item { visible: account.visible && !!Account.user.frame; width: 1; height: 1 }
                            AbstractButton {
                                id: account
                                objectName: "homeAccount"
                                anchors.verticalCenter: parent.verticalCenter
                                visible: Account.signedIn
                                width: 50
                                height: 50
                                hoverEnabled: !Theme.touch
                                focusPolicy: Qt.TabFocus
                                Accessible.name: qsTr("Account")
                                onClicked: Router.openSettings("account")
                                scale: Motion.pulseScale(pressed)
                                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                                background: Rectangle {
                                    radius: Theme.pill(height)
                                    color: "transparent"
                                    border.width: account.visualFocus ? 2 : 0
                                    border.color: Theme.accent
                                }
                                contentItem: Item {
                                    Loader {
                                        active: Account.signedIn
                                        anchors.fill: parent
                                        sourceComponent: ProfileAvatar {
                                            url: String(Account.user.avatar || "")
                                            name: Account.user.username || Account.user.email || ""
                                            frame: Account.user.frame || ""
                                            // (A moving frame kept Home drawing all the time.)
                                            animate: account.hovered
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // Optional compact daily-goal / streak glance chip when a goal is set.
                    AbstractButton {
                        id: goalGlance
                        readonly property int goalMin: {
                            const v = Number(App.settings.activityGoalMin)
                            return isNaN(v) || v <= 0 ? 0 : Math.min(480, Math.round(v))
                        }
                        property var activityTask: null
                        property int todayMin: 0
                        property int streakDays: 0
                        readonly property int activityRev: {
                            App.dependOn(Activity.revision)
                            return Activity.revision
                        }
                        onActivityRevChanged: if (page.visible && goalMin > 0) refreshGoal()
                        function refreshGoal() {
                            if (goalMin <= 0) return
                            activityTask = Activity.look("week", "")
                        }
                        onGoalMinChanged: if (goalMin > 0) refreshGoal()
                        Component.onCompleted: if (goalMin > 0) refreshGoal()
                        Connections {
                            target: page
                            function onVisibleChanged() { if (page.visible && goalGlance.goalMin > 0) goalGlance.refreshGoal() }
                        }
                        Connections {
                            target: Activity
                            function onChanged() { if (page.visible && goalGlance.goalMin > 0) goalGlance.refreshGoal() }
                        }
                        Connections {
                            target: goalGlance.activityTask
                            function onFinished(result) {
                                if (!result) return
                                goalGlance.streakDays = result.ever ? Number(result.ever.streak || 0) : 0
                                let sec = 0
                                if (result.days) {
                                    const todayKey = Qt.formatDate(new Date(), "yyyy-MM-dd")
                                    const arr = Array.from(result.days)
                                    for (let i = 0; i < arr.length; i++) {
                                        const d = arr[i]
                                        if (d && d.key === todayKey) {
                                            sec += d.comic ? Number(d.comic.seconds || 0) : 0
                                            sec += d.novel ? Number(d.novel.seconds || 0) : 0
                                            sec += d.anime ? Number(d.anime.seconds || 0) : 0
                                            sec += d.music ? Number(d.music.seconds || 0) : 0
                                            break
                                        }
                                    }
                                }
                                goalGlance.todayMin = Math.floor(sec / 60)
                            }
                        }
                        visible: goalMin > 0
                        x: Theme.gutter
                        height: visible ? 28 : 0
                        width: goalGlanceRow.implicitWidth + 20
                        hoverEnabled: !Theme.touch
                        Accessible.name: goalGlanceText.text
                        onClicked: Router.go("activity")
                        scale: Motion.pulseScale(pressed)
                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                        background: Rectangle {
                            radius: 14
                            color: goalGlance.hovered ? Theme.surface3 : Theme.surface2
                            border.width: 1
                            border.color: goalGlance.todayMin >= goalGlance.goalMin ? Theme.alpha(Theme.success, 0.5) : Theme.border
                        }
                        contentItem: Row {
                            id: goalGlanceRow
                            anchors.centerIn: parent
                            spacing: 6
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: goalGlance.todayMin >= goalGlance.goalMin ? "check" : "activity"
                                size: 13
                                color: goalGlance.todayMin >= goalGlance.goalMin ? Theme.success : Theme.accent
                            }
                            Text {
                                id: goalGlanceText
                                anchors.verticalCenter: parent.verticalCenter
                                text: goalGlance.streakDays > 0
                                    ? qsTr("%1 / %2 min · %3d streak").arg(goalGlance.todayMin).arg(goalGlance.goalMin).arg(goalGlance.streakDays)
                                    : qsTr("%1 / %2 min today").arg(goalGlance.todayMin).arg(goalGlance.goalMin)
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.weight: Font.Medium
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
                    // Quick-jump section chips following the user's Home order.
                    ChipRow {
                        id: quickJumpStrip
                        visible: !page.editing && page.jumpSections.length > 1
                        width: parent.width
                        padding: Theme.gutter
                        Repeater {
                            model: page.jumpSections
                            Chip {
                                required property var modelData
                                text: modelData.label
                                onClicked: page.jumpToSection(modelData.key)
                            }
                        }
                    }
                    // Quick-action cards when the user's library has nothing yet.
                    Column {
                        visible: page.ready && page.history.length === 0 && page.fresh.length === 0 && !page.editing
                        x: Theme.gutter
                        width: Math.max(120, parent.width - 2 * Theme.gutter)
                        spacing: 10
                        topPadding: 6
                        Text {
                            text: qsTr("Get started")
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.weight: Font.DemiBold
                        }
                        Flow {
                            width: parent.width
                            spacing: 10
                            Repeater {
                                model: [
                                    { key: "comics", label: qsTr("Browse comics"), detail: qsTr("Discover manga & webtoons"), icon: "book-open", action: "comics" },
                                    { key: "novels", label: qsTr("Browse novels"), detail: qsTr("Explore light & web novels"), icon: "book-text", action: "novels" },
                                    { key: "anime", label: qsTr("Browse shows"), detail: qsTr("Find trending anime"), icon: "tv", action: "anime" },
                                    { key: "extensions", label: qsTr("Extensions"), detail: qsTr("Add sources to read"), icon: "puzzle", action: "extensions" },
                                    { key: "settings", label: qsTr("Settings"), detail: qsTr("Customize your app"), icon: "settings", action: "settings" }
                                ]
                                delegate: AbstractButton {
                                    id: qaCard
                                    required property var modelData
                                    visible: modelData.key === "extensions" || modelData.key === "settings" || Router.sectionShown(modelData.key)
                                    width: page.wide ? Math.min(220, (parent.width - 30) / 4) : Math.max(140, (parent.width - 10) / 2)
                                    height: 68
                                    hoverEnabled: !Theme.touch
                                    focusPolicy: Qt.TabFocus
                                    Accessible.role: Accessible.Button
                                    Accessible.name: modelData.label
                                    scale: Motion.pulseScale(pressed)
                                    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                                    onClicked: {
                                        if (modelData.action === "extensions") Router.openExtensions()
                                        else Router.go(modelData.action)
                                    }
                                    background: Rectangle {
                                        radius: Theme.radiusLg
                                        color: qaCard.hovered ? Theme.surface3 : Theme.surface
                                        border.width: qaCard.visualFocus ? 2 : 1
                                        border.color: qaCard.visualFocus ? Theme.accent : qaCard.hovered ? Theme.borderStrong : Theme.border
                                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                                    }
                                    contentItem: Row {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.margins: 12
                                        spacing: 10
                                        Rectangle {
                                            width: 34
                                            height: 34
                                            radius: 17
                                            anchors.verticalCenter: parent.verticalCenter
                                            color: Theme.alpha(Theme.accent, 0.14)
                                            Icon {
                                                anchors.centerIn: parent
                                                name: qaCard.modelData.icon
                                                size: 16
                                                color: Theme.accent
                                            }
                                        }
                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.max(40, qaCard.width - 68)
                                            spacing: 1
                                            Text {
                                                width: parent.width
                                                text: qaCard.modelData.label
                                                color: Theme.text
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.textSm
                                                font.weight: Font.DemiBold
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                width: parent.width
                                                text: qaCard.modelData.detail
                                                color: Theme.textFaint
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.textXs
                                                elide: Text.ElideRight
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // The latest of them, large; on a wide page the ones before it
            // beside it.
            PageSection {
                arranger: layout
                key: "resume"
                label: qsTr("Last read or watched")
                board: !page.wide
                shown: page.ready && page.history.length > 0
                Item {
                    width: parent.width
                    height: page.pictureHeight
                    Loader {
                        x: Theme.gutter
                        width: page.pictureWidth
                        height: page.pictureHeight
                        active: page.ready && page.history.length > 0
                        sourceComponent: BigTile {
                            item: page.history[0] || ({})
                            desk: page.wide
                            onGoOn: Router.resume(item)
                            onOpened: (it, cover) => { if (desk) Router.openSeries(it, cover) }
                        }
                    }
                    Loader {
                        active: page.beside
                        x: parent.width - Theme.gutter - width
                        width: page.listWidth
                        height: parent.height
                        sourceComponent: Item {
                            id: side
                            readonly property int count: Math.max(1, Math.floor((height - 44) / 64))
                            ShelfHead {
                                // (Its edges are the list's, not the page's.)
                                x: -Theme.gutter
                                width: parent.width + 2 * Theme.gutter
                                title: qsTr("Pick up again")
                                more: qsTr("History")
                                onAction: Router.go("history")
                            }
                            Repeater {
                                model: side.count
                                PickRow {
                                    required property int index
                                    visible: index < page.others.length
                                    item: page.others[index] || ({})
                                    line: Router.handLine(item)
                                    share: Router.handShare(item)
                                    width: side.width
                                    height: (side.height - 44) / side.count
                                    y: 44 + index * height
                                    onOpened: (it) => Router.resume(it)
                                }
                            }
                        }
                    }
                }
            }

            PageSection {
                arranger: layout
                key: "continue"
                label: qsTr("Continue")
                board: !page.wide
                shown: page.ready && page.others.length > 0 && !page.beside
                Shelf {
                    id: going
                    title: qsTr("Continue")
                    items: page.others
                    subtitleFor: (it) => Router.handLine(it)
                    progressFor: (it) => special ? Router.handShare(it) : it.completed ? 1 : (it.percent || 0)
                    onOpened: (it, cover) => Router.resume(it)
                    form: "tiles"
                    formWord: qsTr("Tiles")
                    formBare: true
                    formed: PickTiles {
                        items: going.shownItems
                        lineFor: (it) => going.look && !going.look.subtitles ? "" : going.subtitleFor(it)
                        shareFor: (it) => going.look && !going.look.progress ? -1 : going.progressFor(it)
                        onOpened: (it, cover) => going.opened(it, cover)
                    }
                }
            }

            PageSection {
                arranger: layout
                key: "updates"
                label: qsTr("New in your library")
                board: !page.wide
                shown: page.ready && !!body && !!body.item && body.item.hasContent
                Loader {
                    width: parent.width
                    sourceComponent: page.wide ? newsGrid : newPile
                    Component { id: newPile; NewPile { items: page.fresh } }
                    Component { id: newsGrid; NewsGrid { items: page.fresh } }
                }
            }

            // The next episode out today of a show in the library.
            PageSection {
                arranger: layout
                key: "today"
                label: qsTr("Out today")
                board: true
                shown: page.ready && !page.wide && page.today.length > 0
                Loader {
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    active: page.today.length > 0 && !page.wide
                    sourceComponent: DayTile {
                        item: page.today[0] || ({})
                        others: page.today.length - 1
                        now: page.now
                        onOpened: (it, cover) => Router.openSeries(it, cover)
                    }
                }
            }

            Discovery { key: "comics"; media: "comic"; label: qsTr("Comics"); request: latest }
            Discovery { key: "novels"; media: "novel"; label: qsTr("Novels"); request: novels }
            Discovery { key: "anime"; media: "anime"; label: qsTranslate("ShowsPage", "Shows"); request: trending }

            PageSection {
                arranger: layout
                key: "upcoming"
                label: qsTr("Coming up")
                shown: page.coming.length > 0
                Column {
                    width: parent.width
                    spacing: 4
                    ShelfHead {
                        title: qsTr("Coming up")
                        more: qsTr("Calendar")
                        onAction: Router.push("pages/Upcoming.qml", {})
                    }
                    DayStrip {
                        items: page.coming
                        onOpened: (it, cover) => Router.openSeries(it.media === "anime" ? it : Library.seriesRow(it.seriesId), cover)
                    }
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
                    spacing: 4
                    visible: Story.cards.length > 0
                    ShelfHead { title: qsTr("Continue the story") }
                    ListView {
                        id: stories
                        readonly property real each: page.wide ? 400 : count > 1 ? Math.min(400, page.room - 28) : Math.min(480, page.room)
                        width: parent.width
                        height: Math.round(156 * Math.max(1, Theme.textScale))
                        orientation: ListView.Horizontal
                        leftMargin: Theme.gutter
                        rightMargin: Theme.gutter
                        spacing: 12
                        maximumFlickVelocity: 1
                        SnapRow { flick: stories; stride: stories.each + stories.spacing; most: 2 }
                        boundsBehavior: Flickable.StopAtBounds
                        interactive: contentWidth > width - leftMargin - rightMargin
                        model: Story.cards
                        delegate: StoryCard {
                            required property var modelData
                            entry: modelData
                            width: stories.each
                            onOpen: (e) => {
                                if (e.seriesId) Router.openSeries(Library.seriesRow(e.seriesId), null)
                                else if (e.entry) storyReadFrom.get().start(e.entry)
                            }
                        }
                        RowArrows { parent: stories; visible: !Theme.touch && stories.interactive; row: stories; middle: stories.height / 2; stride: stories.each + stories.spacing }
                    }
                }
            }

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

            // (Without the greeting there is no button at the top.)
            EditPill { visible: Theme.compact && !page.greets && !page.editing; onClicked: page.editing = true }
        }
    }

    BackToTop { flick: flick }
    PullLine {
        flick: flick
        on: !page.editing
        busy: [latest, trending, novels, wtr].some(shelf => !!shelf.task?.loading)
        onPulled: page.refreshHome()
    }
    EditPageBar {
        editing: page.editing
        arrangers: [layout]
        canAdd: true
        arranged: page.layoutArranged
        confirmReset: true
        onDone: page.editing = false
        onAdd: addSection.open()
        onResetConfirmed: Router.toast(qsTr("Home layout reset to default"), "info")
    }
    LazyPanel { id: addSection; AddSectionSheet { arranger: layout } }
}
