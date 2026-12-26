import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Bottom navigation for phones: a capsule of tabs floating over the page
// (which runs on under it, GlassScene.clearance) with a search orb beside
// it. The current tab is an accent pill holding its icon and name; the
// pill's two edges ride their own springs, the one in the direction of
// travel quicker, so it stretches on its way, and the tabs' widths settle
// with a little overshoot. A sideways swipe on the capsule changes tab.
// Scrolling down folds the capsule to the current page (GlassScene
// .barMinimized); music that is playing floats above the bar and, once it
// has folded, pours into the room left beside it; a tap opens it out in
// place into a sheet with the larger controls. The orb stretches into a
// search field (the capsule folding to make room) and a panel rises above
// it: recent searches and every page without a tab. On the page of a comic
// or a novel its next chapter takes the middle: the tabs fold to one, which
// opens them again, and music becomes a round cover beside it once the page
// is scrolled. Corners follow Settings → Interface → Tab bar corners, else
// Corners. The bar steps out of the way while the keyboard is up for
// anything else. In Glass its pieces are one liquid surface, the pill a
// lens in it.
Item {
    id: bar
    // Its springs move only while it shows, and not while the window is
    // still finding its size at launch (the pieces slid into place).
    readonly property bool springsLive: visible && (!Router.shell || Router.shell.settled === true)
    property string current: "home"
    signal navigate(string section)

    // Home, the media the reader chose (Settings → Interface) and Library:
    // five at most. Everything else is in search.
    readonly property var tabs: [
        { key: "home", label: qsTr("Home"), icon: "house" },
        { key: "comics", label: qsTr("Comics"), icon: "book-open" },
        { key: "novels", label: qsTr("Novels"), icon: "book-text" },
        { key: "anime", label: qsTranslate("ShowsPage", "Shows"), icon: "tv" },
        { key: "music", label: qsTr("Music"), icon: "music" },
        { key: "library", label: qsTr("Library"), icon: "library" }
    ].filter(t => Router.sectionShown(t.key)
                  // Music waits in search while all three other media show.
                  && (t.key !== "music" || Array.from(App.settings.shownMedia || ["comic", "novel", "anime"]).length < 3))
    // -1 on a page that has no tab (History, Settings…).
    readonly property int currentIndex: tabs.findIndex(t => t.key === current)
    // What the folded capsule shows on a page without a tab.
    readonly property var pageIcons: ({ history: "history", activity: "activity", feed: "rss", latest: "flame",
                                        downloads: "download", settings: "settings", music: "music" })
    readonly property string currentIcon: currentIndex >= 0 ? tabs[currentIndex].icon : pageIcons[current] || "house"

    // Sizes (the design's): a 64 px capsule and orb, 14 from the sides and
    // 18 from the bottom, 10 apart; the player 58 px, 10 above.
    // A little less room around it on phones under 360 px, for the name.
    readonly property real side: width < 360 ? 10 : 14
    readonly property real gap: width < 360 ? 8 : 10
    readonly property real barH: 64
    readonly property real pad: 5
    readonly property real accH: 58
    readonly property real baseY: height - 18
    readonly property real capFull: width - 2 * side - barH - gap
    readonly property real inner: capFull - 2 * pad
    readonly property real roundness: {
        const scales = { square: 0, subtle: 0.5, default: 1, round: 1.6 }
        const v = App.settings.barRoundness
        return Theme.retro ? 0 : scales.hasOwnProperty(v) ? scales[v] : Theme.roundness
    }
    function round(h) { return Math.min(h / 2, h / 2 * roundness) }
    readonly property real radius: round(barH)
    readonly property real innerRadius: Math.max(0, radius - pad)

    // ------------------------------------------------------------ folding
    // The capsule folds at once and the player pours down a beat later; on
    // the way back the player lifts off first and the capsule follows.
    // (While an audiobook is open the song waits: MiniPlayer has the book.)
    readonly property bool music: MusicQueue.active && !Audiobooks.active
    readonly property bool folded: GlassScene.barMinimized
    property bool capFolded: false
    property bool docked: false
    readonly property int beat: Motion.ms(140)
    onFoldedChanged: {
        if (folded) {
            capFolded = true
            capBeat.stop()
            dockBeat.restart()
        } else {
            dockBeat.stop()
            // (From beside Continue it is not in the capsule's way.)
            const inWay = docked && !orbed
            docked = false
            if (inWay && beat > 0) capBeat.restart()
            else capFolded = false
        }
    }
    onMusicChanged: if (!music) { docked = false; closePlayer() }
    // (With the capsule folded already there is nothing to wait for.)
    Timer { id: dockBeat; interval: bar.goes ? 1 : Math.max(1, bar.beat); onTriggered: bar.docked = bar.music && bar.folded && !bar.playerOpen }
    Timer { id: capBeat; interval: Math.max(1, bar.beat); onTriggered: bar.capFolded = bar.folded }
    // A new page starts at its top: the bar opens again.
    onCurrentChanged: { GlassScene.barMinimized = false; closeSearch(); closePlayer() }
    // Folded by scrolling, or making room for the search field or for what
    // the page goes on with.
    readonly property bool shrunk: capFolded || searching || goes

    // ------------------------------------------------------------ going on
    // The page in front goes on with something ({icon, title, short, detail,
    // share, busy, run}): it is the bar's middle, and the tabs fold to one.
    readonly property Item front: Router.shell?.front ?? null
    readonly property var going: front?.carriesOn ?? null
    readonly property bool goes: !!going && !tabsOpen
    // Asked for all the same: until the page is scrolled, or another opens.
    property bool tabsOpen: false
    onFrontChanged: tabsOpen = false
    Connections {
        target: bar.tabsOpen ? bar.front?.scroller ?? null : null
        function onMovementStarted() { bar.tabsOpen = false }
    }
    // Music beside it: the cover alone, round.
    readonly property bool orbed: docked && goes && !playerOpen
    // A long way for something that ends as a circle: a bounce there would
    // squeeze it flat, and one on the way back run it off the screen.
    property bool calm: false
    onOrbedChanged: calm = true
    Connections { target: accW; function onMovingChanged() { if (!accW.moving && !bar.orbed) bar.calm = false } }
    // The page has a white button of its own: the tab's pill is quieter.
    readonly property bool quiet: front?.ownsWhite === true
    readonly property color pillColor: quiet ? Theme.mix(Theme.surface, Theme.text, 0.12) : Theme.accent
    readonly property color pillInk: Theme.glass ? (quiet ? "white" : glassInk) : quiet ? Theme.text : Theme.accentInk
    // Glass: what is on it is white (GlassInk makes it dark over a light
    // page); an accent that is a colour stays one.
    readonly property color glassInk: Theme.accent.hsvSaturation * Theme.accent.hsvValue > 0.3 ? Theme.accent : "white"
    readonly property color ink: Theme.glass ? "white" : Theme.text
    readonly property color inkMuted: Theme.glass ? "#ccffffff" : Theme.textMuted
    // What the glass itself adds to what is behind it.
    readonly property real tint: glassGround.item ? glassGround.item.tint : 0.12
    readonly property color tintColor: glassGround.item ? glassGround.item.tintColor : "white"
    readonly property color dot: Theme.glass ? glassInk : Theme.accent
    LiquidSpring { live: bar.springsLive; id: goR; stiffness: 300; damping: 25; target: bar.width - bar.side - bar.barH - bar.gap - (bar.orbed ? bar.barH + bar.gap : 0) }

    // What the pages leave clear below them (Main hands it to GlassScene).
    readonly property real clearance: barH + 18 + 12 + (music && !docked ? accH + gap : 0)

    // ------------------------------------------------------------ tab widths
    // The current tab takes its icon and name (two and a half shares at
    // least); the rest share what is left. Folded: the current tab alone, a
    // circle. On a narrow phone the name still fits: the other tabs give up
    // room (40, then 34, then 30 px each) and the name steps down from 14 to
    // 12 px. Only a name too long even then (a long translation on a very
    // narrow screen) leaves the pill its icon alone.
    FontMetrics { id: label14; font.family: Theme.fontSans; font.pixelSize: 14; font.weight: Font.DemiBold }
    FontMetrics { id: label13; font.family: Theme.fontSans; font.pixelSize: 13; font.weight: Font.DemiBold }
    FontMetrics { id: label12; font.family: Theme.fontSans; font.pixelSize: 12; font.weight: Font.DemiBold }
    function labelWidth(text, size) {
        return Math.ceil((size >= 14 ? label14 : size === 13 ? label13 : label12).advanceWidth(text))
    }
    // Icon, gap and the pill's padding around them.
    readonly property real pillChrome: 22 + 6 + 20
    // {size, min}: the name's size and the other tabs' least width.
    readonly property var fit: {
        const n = tabs.length
        if (currentIndex < 0 || n <= 1) return { size: 14, min: 40 }
        const text = tabs[currentIndex].label
        for (const min of [40, 34, 30])
            for (const size of [14, 13, 12])
                if (pillChrome + labelWidth(text, size) <= inner - (n - 1) * min) return { size: size, min: min }
        return { size: 12, min: 30 }
    }
    readonly property real activeW: {
        const n = tabs.length
        if (currentIndex < 0 || n === 0) return 0
        if (n === 1) return inner
        const natural = pillChrome + labelWidth(tabs[currentIndex].label, fit.size)
        return Math.min(Math.max(natural, inner / (n + 1.5) * 2.5), inner - (n - 1) * fit.min)
    }
    readonly property real otherW: {
        const n = tabs.length
        if (n === 0) return 0
        return currentIndex < 0 ? inner / n : (inner - activeW) / Math.max(1, n - 1)
    }
    function widthOf(i) {
        if (shrunk) return i === currentIndex || (currentIndex < 0 && i === 0) ? barH - 2 * pad : 0
        return i === currentIndex ? activeW : otherW
    }
    function leftOf(i) {
        let x = 0
        for (let j = 0; j < i; ++j) x += widthOf(j)
        return x
    }

    // ------------------------------------------------------------ springs
    // Stiffness and damping at mass 1, as the design gives them.
    LiquidSpring { live: bar.springsLive; id: capW; stiffness: 170; damping: 22; target: bar.shrunk ? bar.barH : bar.capFull }
    // The pill's edges, in the capsule's inner coordinates.
    property bool towardRight: true
    property int lastIndex: -1
    onCurrentIndexChanged: {
        if (currentIndex >= 0 && lastIndex >= 0) towardRight = currentIndex > lastIndex
        if (currentIndex >= 0) lastIndex = currentIndex
    }
    readonly property bool pillShown: currentIndex >= 0 || shrunk
    readonly property real pillIndex: currentIndex >= 0 ? currentIndex : 0
    LiquidSpring { live: bar.springsLive;
        id: pillL
        stiffness: bar.towardRight ? 170 : 420
        damping: bar.towardRight ? 22 : 30
        target: bar.leftOf(bar.pillIndex)
    }
    LiquidSpring { live: bar.springsLive;
        id: pillR
        stiffness: bar.towardRight ? 420 : 170
        damping: bar.towardRight ? 30 : 22
        target: bar.leftOf(bar.pillIndex) + bar.widthOf(bar.pillIndex)
    }
    // The finger's drag along the capsule, and the pill leaning with it.
    property real drag: 0
    LiquidSpring { live: bar.springsLive; id: lean; stiffness: 420; damping: 30; target: bar.drag * 0.3 }
    LiquidSpring { live: bar.springsLive; id: orbPress; stiffness: 520; damping: 20 }

    // ------------------------------------------------------------ player
    // Above the bar, docked beside the folded capsule, or opened out in
    // place into a sheet while the bar steps down behind it.
    property bool playerOpen: false
    function openPlayer() {
        if (!music || playerOpen) return
        closeSearch()
        dockBeat.stop()
        docked = false
        playerOpen = true
        sheetBeat.restart()
        sheetFresh = true
        freshBeat.restart()
    }
    function closePlayer() {
        if (!playerOpen) return
        sheetBeat.stop()
        sheetIn = false
        playerOpen = false
        if (folded) dockBeat.restart()
    }
    // Just opened: its seek bar comes up where the small player was, right
    // under a second tap on that, and moved the song. For a moment the
    // sheet takes none.
    property bool sheetFresh: false
    Timer { id: freshBeat; interval: 450; onTriggered: bar.sheetFresh = false }
    // What is on the sheet comes once it has opened out (design: 220 ms).
    property bool sheetIn: false
    Timer { id: sheetBeat; interval: Math.max(1, Motion.ms(220)); onTriggered: bar.sheetIn = bar.playerOpen }
    readonly property real dockX: side + barH + gap
    readonly property real dockW: width - 2 * (side + barH + gap)
    readonly property real sheetH: Math.min(448, height - 40)
    // Sideways bouncy, up and down soft, as the design has them.
    LiquidSpring { live: bar.springsLive; id: accX; stiffness: 300; damping: bar.calm ? 30 : 18; target: bar.playerOpen ? 10 : bar.orbed ? bar.width - bar.side - 2 * bar.barH - bar.gap : bar.docked ? bar.dockX : bar.side }
    LiquidSpring { live: bar.springsLive; id: accW; stiffness: 300; damping: bar.calm ? 30 : 18; target: bar.playerOpen ? bar.width - 20 : bar.orbed ? bar.barH : bar.docked ? bar.dockW : bar.width - 2 * bar.side }
    LiquidSpring { live: bar.springsLive;
        id: accY
        stiffness: 170; damping: 22
        target: bar.playerOpen ? bar.height - 10 - bar.sheetH : bar.docked ? bar.baseY - bar.barH : bar.baseY - bar.barH - bar.gap - bar.accH
    }
    LiquidSpring { live: bar.springsLive; id: accH2; stiffness: 170; damping: 22; target: bar.playerOpen ? bar.sheetH : bar.docked ? bar.barH : bar.accH }
    LiquidSpring { live: bar.springsLive; id: accShow; stiffness: 260; damping: 24; target: bar.music && !bar.searching ? 1 : 0 }
    // The cover: at the left, round when docked, large on the sheet.
    LiquidSpring { live: bar.springsLive; id: coverX; stiffness: 300; damping: 18; target: bar.playerOpen ? (bar.width - 20 - 220) / 2 : bar.orbed ? 8 : bar.docked ? 12 : 9 }
    LiquidSpring { live: bar.springsLive; id: coverY; stiffness: 170; damping: 22; target: bar.playerOpen ? 40 : bar.orbed ? 8 : bar.docked ? 12 : 9 }
    LiquidSpring { live: bar.springsLive; id: coverS; stiffness: 300; damping: 18; target: bar.playerOpen ? 220 : bar.orbed ? 48 : 40 }
    LiquidSpring { live: bar.springsLive; id: textL; stiffness: 300; damping: 18; target: bar.docked ? 62 : 60 }
    LiquidSpring { live: bar.springsLive; id: textR; stiffness: 170; damping: 22; target: bar.docked ? 56 : 104 }
    LiquidSpring { live: bar.springsLive; id: nextW; stiffness: 170; damping: 22; target: bar.docked ? 0 : 44 }
    LiquidSpring { live: bar.springsLive; id: sheetY; stiffness: 170; damping: 22; target: bar.sheetIn ? 0 : 20 }
    LiquidSpring { live: bar.springsLive; id: barHide; stiffness: 170; damping: 22; target: bar.playerOpen ? 1 : 0 }
    function clock(s) {
        const t = Math.max(0, Math.floor(s || 0))
        return Math.floor(t / 60) + ":" + String(t % 60).padStart(2, "0")
    }

    readonly property color fill: Theme.layered ? Theme.alpha(Theme.sidebar, 0.94) : Theme.alpha(Theme.surface, 0.97)
    readonly property color ground: Theme.glass ? "transparent" : fill

    // ------------------------------------------------------------ search
    property bool searching: false
    property string query: ""
    // The search keeps above the keyboard by itself (lift): Main leaves it.
    readonly property bool keyboardAware: true
    function openSearch() {
        if (searching) return
        query = ""
        field.text = ""
        searching = true
        focusBeat.restart()
    }
    function closeSearch() {
        if (!searching) return
        focusBeat.stop()
        field.focus = false
        Qt.inputMethod.hide()
        closing.restart()
        searching = false
    }
    // The keyboard comes once the field has opened out (design: 360 ms).
    Timer { id: focusBeat; interval: Math.max(1, Motion.ms(360)); onTriggered: { field.forceActiveFocus(); Qt.inputMethod.show() } }
    // The last searches made here, newest first (none in Incognito).
    readonly property var recent: App.settings.incognito ? [] : Array.from(App.settings.barSearches || []).map(String)
    function remember(text) {
        const t = String(text).trim()
        if (App.settings.incognito || !t || /^https?:\/\//.test(t)) return
        const lower = t.toLowerCase()
        App.setSetting("barSearches", [t].concat(recent.filter(x => x.toLowerCase() !== lower)).slice(0, 8))
    }
    // A section's own search, as the command palette runs it.
    function searchIn(section, text) {
        remember(text)
        closeSearch()
        Router.go(section)
        Qt.callLater(() => {
            const stack = Router.shell.stackFor(section)
            if (stack && stack.depth > 1) stack.pop(null)
            const page = stack ? stack.get(0) : null
            if (page && page.search) page.search(text)
        })
    }
    function jump(key) {
        closeSearch()
        bar.navigate(key)
    }
    // The library's and the history's titles that match.
    property var found: []
    property var findTask: null
    onQueryChanged: {
        if (query.trim()) look.restart()
        else { look.stop(); found = [] }
    }
    Timer { id: look; interval: 60; onTriggered: bar.findTask = Library.find(bar.query, 3) }
    Connections {
        target: bar.findTask
        function onFinished(result) { if (bar.query.trim()) bar.found = Array.from(result) }
    }
    // As many rows as fit between the top and the keyboard.
    readonly property int rowRoom: Math.max(3, Math.floor((baseY - barH - gap - lift - SafeArea.margins.top - 110) / 44))
    // Typed: what is yours by that title, a search in each media section (the
    // one open first), then the recent searches that match. Empty: the recent
    // searches, to fill in.
    readonly property var rows: {
        const q = query.trim()
        const lower = q.toLowerCase()
        const out = []
        if (q) {
            for (const e of found)
                out.push({ cover: e.cover || "", icon: e.media === "anime" ? "tv" : e.media === "novel" ? "book-text" : "book-open", label: e.title,
                           detail: !e.unitKey ? "" : e.media === "anime" ? VideoPrefs.unitLine(e) : Router.unitDetail(e),
                           run: () => { bar.closeSearch(); Router.openSeries(e, null) } })
            const media = [
                { key: "comics", label: qsTr("Search comics for “%1”").arg(q) },
                { key: "novels", label: qsTr("Search novels for “%1”").arg(q) },
                { key: "anime", label: qsTr("Search shows for “%1”").arg(q) }
            ].filter(m => Router.sectionShown(m.key))
            media.sort((a, b) => (b.key === current) - (a.key === current))
            for (const m of media) out.push({ icon: "search", label: m.label, run: () => bar.searchIn(m.key, q) })
        }
        for (const r of recent)
            if (r.toLowerCase() !== lower && (!lower || r.toLowerCase().includes(lower)))
                out.push({ icon: "history", label: r, fill: true, run: () => { field.text = r; field.cursorPosition = r.length } })
        return out.slice(0, q ? Math.min(6, rowRoom) : 3)
    }
    // Every page that has no tab.
    readonly property var chips: {
        const lower = query.trim().toLowerCase()
        const all = [
            { key: "notifications", label: qsTr("Notifications"), icon: "bell", dot: Notifications.unread > 0 },
            { key: "history", label: qsTr("History"), icon: "history" },
            { key: "downloads", label: qsTr("Downloads"), icon: "download" },
            { key: "music", label: qsTr("Music"), icon: "music" },
            { key: "latest", label: qsTr("Latest"), icon: "flame" },
            { key: "feed", label: qsTr("Feed"), icon: "rss" },
            { key: "activity", label: qsTr("Activity"), icon: "activity" },
            { key: "settings", label: qsTr("Settings"), icon: "settings" }
        ]
        return all.filter(c => (c.key !== "music" || (Router.sectionShown("music") && !tabs.some(t => t.key === "music")))
                               && (!lower || c.label.toLowerCase().includes(lower)))
    }

    // How open the search is: the panel and field (bouncy, as the design's
    // 560 ms), and the field a beat behind the orb's stretch.
    LiquidSpring { live: bar.springsLive; id: openness; stiffness: 300; damping: 18; target: bar.searching ? 1 : 0 }
    LiquidSpring { live: bar.springsLive; id: boxW; stiffness: 300; damping: 18; target: bar.searching ? bar.capFull : bar.barH }
    LiquidSpring { live: bar.springsLive; id: fieldIn; stiffness: 170; damping: 22 }
    Timer { id: fieldBeat; interval: Math.max(1, Motion.ms(140)); onTriggered: fieldIn.target = 1 }
    onSearchingChanged: {
        if (searching) fieldBeat.restart()
        else { fieldBeat.stop(); fieldIn.target = 0 }
    }
    // The panel's rows have come in: new ones (as the query changes) appear
    // at once rather than staggering again.
    readonly property bool settled: searching && openness.value > 0.9

    // ------------------------------------------------------------ keyboard
    // Up for another field: the bar steps down out of the way. Up for the
    // search field: the bar and panel sit on top of it wherever the system
    // leaves the window (lifted by what the keyboard still covers).
    readonly property bool keyboardUp: App.keyboardVisible && App.keyboardRect.height > 0
    // The keyboard the search had takes a moment to go: not a reason to step away.
    Timer { id: closing; interval: 600 }
    LiquidSpring { live: bar.springsLive; id: away; stiffness: 300; damping: 30; target: (bar.keyboardUp && !bar.searching && !closing.running) || bar.front?.takesBar === true ? 1 : 0 }
    readonly property real covered: {
        if (!keyboardUp || !searching) return 0
        const bottom = bar.mapToItem(null, 0, bar.height).y
        return Math.max(0, bottom - App.keyboardRect.y / Screen.devicePixelRatio)
    }
    property real lift: covered
    Behavior on lift { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(220); easing.type: Easing.OutCubic } }

    // ------------------------------------------------------------ search panel
    // The page dims behind it; a tap there closes the search.
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: -(Router.shell?.topInset ?? 0)
        anchors.bottomMargin: -(Router.shell?.bottomInset ?? 0)
        color: Theme.overlay
        opacity: Math.max(0, Math.min(1, openness.value))
        visible: opacity > 0.01
        MouseArea { anchors.fill: parent; enabled: bar.searching; onClicked: bar.closeSearch() }
    }
    Shadow { target: panel; visible: panel.visible && !Theme.glass; lift: 0.8; opacity: strength * panel.opacity }
    SurfacePanel {
        id: panel
        pours: false
        x: bar.side
        width: bar.width - 2 * bar.side
        height: panelColumn.implicitHeight + 30
        y: bar.baseY - bar.barH - bar.gap - height - bar.lift
        radius: Math.min(28, 28 * bar.roundness)
        fill: bar.fill
        border.width: 1
        border.color: Theme.borderStrong
        visible: opacity > 0.01
        opacity: bar.searching ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.ms(bar.searching ? 200 : 160); easing.type: Easing.OutCubic } }
        // Grows out of the orb's corner.
        transform: Scale {
            origin.x: panel.width * 0.85
            origin.y: panel.height
            xScale: 0.94 + 0.06 * Math.min(1.04, openness.value)
            yScale: xScale
        }

        Column {
            id: panelColumn
            x: 12
            y: 16 + (1 - Math.min(1, openness.value)) * 18
            width: parent.width - 24
            spacing: 0

            Text {
                visible: bar.rows.length > 0
                x: 6
                bottomPadding: 4
                text: bar.query.trim() ? qsTr("Results") : qsTr("Recent")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.7
            }
            Repeater {
                model: bar.rows
                delegate: AbstractButton {
                    id: row
                    required property var modelData
                    required property int index
                    width: panelColumn.width
                    height: 44
                    LiquidSpring { live: bar.springsLive; id: rowIn; stiffness: 300; damping: 18 }
                    Timer { id: rowBeat; interval: Math.max(1, Motion.ms(150 + row.index * 35)); onTriggered: rowIn.target = 1 }
                    Component.onCompleted: {
                        if (bar.settled || Motion.reduced) rowIn.snap(1)
                        else if (bar.searching) rowBeat.start()
                    }
                    Connections {
                        target: bar
                        function onSearchingChanged() {
                            if (bar.searching) rowBeat.restart()
                            else { rowBeat.stop(); rowIn.target = 0 }
                        }
                    }
                    opacity: Math.max(0, Math.min(1, rowIn.value))
                    transform: Translate { y: (1 - rowIn.value) * 14 }
                    // Taps leave the focus (and the keyboard) on the field: taking it
                    // drops the keyboard, and the panel with it, under the finger.
                    focusPolicy: Qt.TabFocus
                    Accessible.name: modelData.label
                    onClicked: modelData.run()
                    background: Rectangle {
                        radius: Math.min(12, 12 * bar.roundness)
                        color: row.pressed ? Theme.surface3 : "transparent"
                    }
                    contentItem: Item {
                        Icon {
                            id: rowIcon
                            x: 6
                            anchors.verticalCenter: parent.verticalCenter
                            name: row.modelData.icon
                            size: 18
                            color: Theme.textMuted
                            visible: !row.modelData.cover
                        }
                        Loader {
                            x: 2
                            anchors.verticalCenter: parent.verticalCenter
                            active: !!row.modelData.cover
                            sourceComponent: Cover { width: 26; height: 36; radius: 5; source: row.modelData.cover }
                        }
                        Text {
                            id: rowDetail
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, 110)
                            text: row.modelData.detail || ""
                            color: Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                        Text {
                            anchors.left: rowIcon.right
                            anchors.leftMargin: 12
                            anchors.right: rowDetail.text ? rowDetail.left : fillIcon.left
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData.label
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: 15
                            font.weight: Font.Medium
                            elide: Text.ElideRight
                        }
                        // A recent search goes into the field first.
                        Icon {
                            id: fillIcon
                            anchors.right: parent.right
                            anchors.rightMargin: 6
                            anchors.verticalCenter: parent.verticalCenter
                            name: "arrow-up-left"
                            size: 16
                            color: Theme.textMuted
                            visible: row.modelData.fill === true
                        }
                    }
                }
            }

            Text {
                visible: bar.chips.length > 0
                x: 6
                topPadding: bar.rows.length > 0 ? 14 : 0
                bottomPadding: 8
                text: qsTr("Jump to")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.DemiBold
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.7
            }
            Flow {
                width: parent.width
                spacing: 8
                Repeater {
                    model: bar.chips
                    delegate: AbstractButton {
                        id: chip
                        required property var modelData
                        required property int index
                        height: 44
                        width: chipRow.implicitWidth + 26
                        LiquidSpring { live: bar.springsLive; id: chipIn; stiffness: 300; damping: 18 }
                        Timer { id: chipBeat; interval: Math.max(1, Motion.ms(230 + chip.index * 28)); onTriggered: chipIn.target = 1 }
                        Component.onCompleted: {
                            if (bar.settled || Motion.reduced) chipIn.snap(1)
                            else if (bar.searching) chipBeat.start()
                        }
                        Connections {
                            target: bar
                            function onSearchingChanged() {
                                if (bar.searching) chipBeat.restart()
                                else { chipBeat.stop(); chipIn.target = 0 }
                            }
                        }
                        opacity: Math.max(0, Math.min(1, chipIn.value))
                        transform: [
                            Scale { origin.x: chip.width / 2; origin.y: chip.height / 2
                                    xScale: 0.8 + 0.2 * chipIn.value; yScale: xScale },
                            Translate { y: (1 - chipIn.value) * 22 }
                        ]
                        scale: pressed ? 0.94 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                        focusPolicy: Qt.TabFocus
                        Accessible.name: modelData.label
                        onClicked: bar.jump(modelData.key)
                        background: Rectangle {
                            radius: bar.round(44)
                            color: chip.pressed ? Theme.surface3 : Theme.surface2
                        }
                        contentItem: Item {
                            Row {
                                id: chipRow
                                anchors.centerIn: parent
                                spacing: 8
                                Item {
                                    width: 17
                                    height: 17
                                    anchors.verticalCenter: parent.verticalCenter
                                    Icon { anchors.centerIn: parent; name: chip.modelData.icon; size: 17; color: Theme.textMuted }
                                    Rectangle {
                                        visible: chip.modelData.dot === true
                                        x: parent.width - 4; y: -2
                                        width: 7; height: 7; radius: 3.5
                                        color: Theme.accent
                                    }
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: chip.modelData.label
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // ------------------------------------------------------------ the bar
    // Behind the open player the page dims; a tap there closes it.
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: -(Router.shell?.topInset ?? 0)
        anchors.bottomMargin: -(Router.shell?.bottomInset ?? 0)
        color: Theme.overlay
        opacity: bar.playerOpen ? 1 : 0
        Behavior on opacity { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(300) } }
        visible: opacity > 0.01
        MouseArea { anchors.fill: parent; enabled: bar.playerOpen; onClicked: bar.closePlayer() }
    }

    // Steps down out of the way while the keyboard is up for another field.
    Item {
        id: deck
        width: bar.width
        height: bar.height
        y: away.value * (bar.barH + 40) - bar.lift
        opacity: 1 - Math.min(1, away.value)
        visible: opacity > 0.01
        enabled: away.target === 0

        // The page goes away behind the bar, rather than showing between its
        // pieces. (Over a wallpaper there is no colour for it to go into.)
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: -(Router.shell?.bottomInset ?? 0)
            width: parent.width
            height: bar.clearance + 34 + (Router.shell?.bottomInset ?? 0)
            Behavior on height { enabled: !Motion.reduced && bar.springsLive; NumberAnimation { duration: Motion.slow; easing.type: Motion.decelerate } }
            visible: !Theme.layered && !Theme.glass && !Theme.eink
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(Theme.base, 0) }
                GradientStop { position: 0.62; color: Theme.alpha(Theme.base, 0.92) }
                GradientStop { position: 1; color: Theme.alpha(Theme.base, 0.92) }
            }
        }

        // Glass: one surface under the capsule, the orb, the player and
        // whatever they are turning into; near each other they flow
        // together. No taller than what shows.
        Loader {
            id: glassGround
            active: Theme.glass
            width: parent.width
            height: Math.min(parent.height, (bar.playerOpen || accH2.value > bar.barH + 1 ? bar.sheetH : bar.barH + bar.gap + bar.accH) + 70)
            y: parent.height - height
            sourceComponent: GlassSurface {
                id: glass
                readonly property real lower: bar.height - height
                // The bar goes into the player as that opens out.
                readonly property real there: 1 - Math.min(1, Math.max(0, barHide.value))
                readonly property real open: 1 - there
                readonly property real shown: Math.max(0, Math.min(1.1, accShow.value))
                property real corner: bar.playerOpen ? Math.min(48, 34 * bar.roundness) : bar.round(bar.docked ? bar.barH : bar.accH)
                Behavior on corner { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(420); easing.type: Easing.InOutQuad } }
                property real lit: bar.pillShown && !bar.goes ? 1 : 0
                Behavior on lit { NumberAnimation { duration: Motion.fast } }
                readonly property real stretch: 1 + 0.12 * Math.min(1, Math.abs(capW.velocity) / 2200)
                readonly property real pillW: Math.max(0, Math.abs(pillR.value - pillL.value)) * lit * there
                readonly property real pillH: (bar.barH - 2 * bar.pad) / Math.sqrt(1 + 0.4 * Math.min(1, Math.abs(pillL.velocity + pillR.velocity) / 4000)) * Math.max(0.5, lit) * there
                readonly property real pillX: bar.side + bar.pad + Math.min(pillL.value, pillR.value) + lean.value
                readonly property real squash: orbPress.value * 0.1
                merge: 14
                // The sheet has lines of text on it: more blur and the
                // theme's own colour, as the menus' glass.
                // (So has the small player, a little: as the cards'.)
                readonly property real written: Math.max(0, Math.min(1, accShow.value)) * (bar.orbed ? 0 : 1)
                tint: 0.12 + 0.26 * written + 0.16 * open
                tintColor: Theme.mix(Qt.rgba(1, 1, 1, 1), Theme.alpha(Theme.surface, 1), Math.min(1, written + open))
                blurPx: 3 + 4 * written + 5 * open
                shapes: [
                    { x: bar.side, y: bar.baseY - bar.barH / 2 - bar.barH / stretch * there / 2 - lower, w: capW.value * (there > 0.02 ? 1 : 0), h: bar.barH / stretch * there,
                      r: bar.radius, lift: Math.min(1, Math.abs(capW.velocity) / 1500) },
                    { x: pillX, y: bar.baseY - bar.barH / 2 - pillH / 2 - lower, w: pillW, h: pillH, r: Math.min(bar.innerRadius, pillH / 2),
                      lift: Math.min(1, Math.abs(pillL.velocity + pillR.velocity) / 2400), inset: true },
                    { x: box.x - box.width * squash / 2, y: bar.baseY - bar.barH / 2 - bar.barH * (1 - squash) * there / 2 - lower, w: box.width * (1 + squash) * (there > 0.02 ? 1 : 0), h: bar.barH * (1 - squash) * there,
                      r: bar.radius, lift: orbPress.value },
                    { x: accX.value + accW.value * (1 - shown) / 2, y: accY.value + accH2.value * (1 - shown) / 2 + (1 - Math.min(1, shown)) * 12 - lower,
                      w: shown > 0.02 ? accW.value * shown : 0, h: accH2.value * shown, r: corner, lift: Math.min(1, Math.abs(accY.velocity) / 900) }
                ]
            }
        }

        // ------------------------------------------------------------ player
        // Keep the springs outside the optional subtree. Start with the
        // first track, and keep the player through its closing animation.
        Loader {
            anchors.fill: parent
            active: bar.music || accShow.value > 0.01 || bar.playerOpen
            z: accH2.value > bar.barH + 1 ? 2 : 0
            sourceComponent: Item {
                Shadow { target: player; visible: player.visible && !Theme.glass; z: player.z; lift: 0.6; opacity: strength * 0.8 * player.opacity }
                Rectangle {
                    id: player
                    visible: accShow.value > 0.01
                    // Over the bar while it opens out into the sheet.
                    z: height > bar.barH + 1 ? 2 : 0
                    opacity: Math.min(1, accShow.value)
                    x: accX.value
                    y: accY.value + (1 - accShow.value) * 12
                    width: accW.value
                    height: accH2.value
                    transform: Scale {
                        origin.x: player.width / 2
                        origin.y: player.height / 2
                        xScale: 0.92 + 0.08 * Math.min(1, accShow.value)
                        yScale: xScale
                    }
                    radius: corner
                    property real corner: bar.playerOpen ? Math.min(48, 34 * bar.roundness) : bar.round(bar.docked ? bar.barH : bar.accH)
                    Behavior on corner { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(420); easing.type: Easing.InOutQuad } }
                    color: Theme.glass ? "transparent" : Theme.layered ? bar.fill : Theme.surface
                    border.width: Theme.glass ? 0 : 1
                    border.color: Theme.borderStrong
                    clip: true
                    readonly property var song: MusicQueue.current
                    readonly property string title: song ? song.title || "" : ""
                    readonly property string subtitle: song ? MusicQueue.artistsOf(song) || song.anime || song.album || "" : ""
                    // The small player's face fades as the sheet opens; its second
                    // line and Next as it docks.
                    property real miniO: bar.playerOpen ? 0 : 1
                    Behavior on miniO { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(200) } }
                    property real faceO: bar.orbed ? 0 : 1
                    Behavior on faceO { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(200) } }
                    property real subO: bar.docked ? 0 : 1
                    Behavior on subO { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(200) } }
                    property real sheetO: bar.sheetIn ? 1 : 0
                    Behavior on sheetO { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(260) } }
                    Accessible.role: Accessible.Button
                    Accessible.name: title ? qsTr("Now playing: %1").arg(title) : ""

                    // Every touch on it ends here: a tap that was only
                    // listened to went on to the page behind and started the
                    // song lying there.
                    MouseArea { anchors.fill: parent; onClicked: if (!bar.playerOpen) bar.openPlayer() }
                    // Up opens the sheet; down closes it.
                    DragHandler {
                        target: null
                        xAxis.enabled: false
                        // (Its distance reads 0 once the finger is up.)
                        property real went: 0
                        property real speed: 0
                        onActiveTranslationChanged: if (active) { went = activeTranslation.y; speed = centroid.velocity.y }
                        onActiveChanged: {
                            if (active) { went = 0; speed = 0; return }
                            if (!bar.playerOpen && (went < -40 || (went < -12 && speed < -400))) bar.openPlayer()
                            else if (bar.playerOpen && (went > 60 || (went > 16 && speed > 500))) bar.closePlayer()
                        }
                    }

                    Cover {
                        id: art
                        x: coverX.value
                        y: coverY.value
                        width: coverS.value
                        height: width
                        // 12 at rest, round when docked, 22 on the sheet (default corners).
                        property real cornerBase: bar.playerOpen ? 22 : bar.orbed ? 24 : bar.docked ? 20 : 12
                        Behavior on cornerBase { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(420); easing.type: Easing.InOutQuad } }
                        radius: Math.min(width / 2, cornerBase * bar.roundness)
                        source: player.song ? player.song.cover || "" : ""
                        title: player.song ? player.song.anime || player.song.album || player.song.title || "" : ""
                        // Alone, it says that it plays.
                        Rectangle {
                            anchors.fill: parent
                            radius: art.radius
                            color: "black"
                            opacity: 0.42 * (1 - player.faceO)
                            visible: opacity > 0.01
                        }
                        Loader {
                            anchors.centerIn: parent
                            active: player.faceO < 1
                            sourceComponent: PlayingBars { tall: 14; color: "white"; opacity: 1 - player.faceO; running: visible && AudioPlayer.playing }
                        }
                    }

                    // ---- the small player
                    GlassInk {
                        on: Theme.glass && visible
                        tint: bar.tint
                        tintColor: bar.tintColor
                        width: player.width
                        height: Math.min(player.height, 64)
                        opacity: player.miniO * player.faceO
                        visible: opacity > 0.01
                        enabled: !bar.playerOpen && !bar.orbed
                        Column {
                            x: textL.value
                            width: Math.max(0, player.width - textL.value - textR.value)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Row {
                                width: parent.width
                                spacing: 8
                                Text {
                                    id: miniTitle
                                    width: Math.min(implicitWidth, parent.width - (eq.visible ? eq.width + 8 : 0))
                                    text: player.title
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                // Docked: three bars that dance while it plays.
                                Row {
                                    id: eq
                                    visible: bar.docked && !bar.orbed
                                    anchors.verticalCenter: miniTitle.verticalCenter
                                    spacing: 2
                                    Repeater {
                                        model: [{ ms: 900, lead: 0 }, { ms: 700, lead: 300 }, { ms: 1100, lead: 500 }]
                                        delegate: Rectangle {
                                            id: eqBar
                                            required property var modelData
                                            width: 3
                                            height: 12
                                            radius: Math.min(1.5, 2 * bar.roundness)
                                            color: Theme.accent
                                            property real t: 0
                                            NumberAnimation on t {
                                                from: 0; to: 1
                                                duration: eqBar.modelData.ms
                                                loops: Animation.Infinite
                                                running: eq.visible && !Motion.reduced
                                                paused: running && !AudioPlayer.playing
                                            }
                                            transform: Scale {
                                                origin.y: 12
                                                yScale: 0.3 + 0.7 * (0.5 - 0.5 * Math.cos(2 * Math.PI * (eqBar.t + eqBar.modelData.lead / eqBar.modelData.ms)))
                                            }
                                        }
                                    }
                                }
                            }
                            Text {
                                visible: !AudioPlayer.device
                                width: parent.width
                                opacity: player.subO
                                text: player.subtitle
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 12
                                elide: Text.ElideRight
                            }
                            DeviceName { visible: AudioPlayer.device !== ""; opacity: player.subO; room: parent.width }
                        }
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            IconButton {
                                iconName: MusicQueue.busy ? "loader-circle" : AudioPlayer.paused ? "play" : "pause"
                                iconSize: 22
                                iconColor: Theme.text
                                diameter: 44
                                tip: AudioPlayer.paused ? qsTr("Play") : qsTr("Pause")
                                onClicked: AudioPlayer.toggle()
                            }
                            // Next folds away as it docks.
                            IconButton {
                                visible: width > 1
                                width: nextW.value
                                opacity: player.subO * (enabled ? 1 : 0.35)
                                iconName: "skip-forward"
                                iconSize: 20
                                iconColor: Theme.text
                                diameter: 44
                                enabled: MusicQueue.hasNext
                                tip: qsTr("Next")
                                onClicked: MusicQueue.next()
                            }
                        }
                    }

                    // ---- the sheet
                    MouseArea { anchors.fill: parent; z: 1; visible: bar.playerOpen && bar.sheetFresh }
                    Item {
                        width: player.width
                        height: bar.sheetH
                        opacity: player.sheetO
                        visible: opacity > 0.01
                        enabled: bar.playerOpen
                        transform: Translate { y: sheetY.value }

                        // The grab handle: a tap (or pulling down) closes it.
                        AbstractButton {
                            x: (parent.width - width) / 2
                            width: 64
                            height: 36
                            Accessible.name: qsTr("Close player")
                            onClicked: bar.closePlayer()
                            background: null
                            contentItem: Item {
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 36
                                    height: 5
                                    radius: 2.5
                                    color: Theme.alpha(Theme.text, 0.25)
                                }
                            }
                        }
                        IconButton {
                            x: 10
                            y: 6
                            iconName: "square"
                            iconSize: 16
                            tip: qsTr("Stop")
                            onClicked: { bar.closePlayer(); MusicQueue.clear() }
                        }
                        IconButton {
                            x: parent.width - width - 10
                            y: 6
                            iconName: "maximize"
                            iconSize: 16
                            tip: qsTr("Open Now Playing")
                            onClicked: { bar.closePlayer(); Router.openNowPlaying() }
                        }
                        Column {
                            x: 24
                            y: 278
                            width: parent.width - 48
                            spacing: 2
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: player.title
                                color: Theme.text
                                font.family: Theme.fontDisplay
                                font.pixelSize: 22
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                text: player.subtitle
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 14
                                elide: Text.ElideRight
                            }
                        }
                        Item {
                            id: seekBar
                            x: 32
                            y: 342
                            width: parent.width - 64
                            height: 24
                            // Where the finger is: the song goes there when it lifts.
                            property real held: -1
                            readonly property real done: held >= 0 ? held : AudioPlayer.duration > 0 ? Math.min(1, AudioPlayer.position / AudioPlayer.duration) : 0
                            Rectangle {
                                width: parent.width
                                height: 4
                                radius: Math.min(2, 2 * bar.roundness)
                                color: Theme.alpha(Theme.text, 0.12)
                                Rectangle {
                                    width: parent.width * seekBar.done
                                    height: 4
                                    radius: parent.radius
                                    color: Theme.accent
                                }
                            }
                            Text {
                                y: 10
                                text: bar.clock(seekBar.held >= 0 ? seekBar.held * AudioPlayer.duration : AudioPlayer.position)
                                color: seekBar.held >= 0 ? Theme.text : Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                            Text {
                                y: 10
                                anchors.right: parent.right
                                text: AudioPlayer.duration > 0 ? bar.clock(AudioPlayer.duration) : ""
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: 11
                            }
                            DeviceName {
                                y: 10
                                anchors.horizontalCenter: parent.horizontalCenter
                                visible: AudioPlayer.device !== ""
                                room: parent.width - 96
                                size: 11
                            }
                            MouseArea {
                                y: -20
                                width: parent.width
                                height: 44
                                enabled: AudioPlayer.duration > 0
                                preventStealing: true
                                function at(x) { return Math.max(0, Math.min(1, x / width)) }
                                onPressed: (m) => seekBar.held = at(m.x)
                                onPositionChanged: (m) => { if (pressed) seekBar.held = at(m.x) }
                                onReleased: { if (seekBar.held >= 0) AudioPlayer.seek(seekBar.held * AudioPlayer.duration); seekBar.held = -1 }
                                onCanceled: seekBar.held = -1
                            }
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 374
                            spacing: 28
                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: "skip-back"
                                iconSize: 24
                                iconColor: Theme.text
                                diameter: 48
                                enabled: MusicQueue.hasPrevious
                                tip: qsTr("Previous")
                                onClicked: MusicQueue.previous()
                            }
                            AbstractButton {
                                id: bigPlay
                                width: 64
                                height: 64
                                Accessible.name: AudioPlayer.paused ? qsTr("Play") : qsTr("Pause")
                                onClicked: AudioPlayer.toggle()
                                background: Rectangle { radius: bar.round(64); color: Theme.accent }
                                contentItem: Item {
                                    Icon {
                                        anchors.centerIn: parent
                                        scale: bigPlay.pressed ? 0.86 : 1
                                        Behavior on scale { enabled: !Motion.reduced; NumberAnimation { duration: Motion.ms(160); easing.type: Easing.OutBack } }
                                        name: MusicQueue.busy ? "loader-circle" : AudioPlayer.paused ? "play" : "pause"
                                        size: 26
                                        color: Theme.accentInk
                                    }
                                }
                            }
                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                iconName: "skip-forward"
                                iconSize: 24
                                iconColor: Theme.text
                                diameter: 48
                                enabled: MusicQueue.hasNext
                                tip: qsTr("Next")
                                onClicked: MusicQueue.next()
                            }
                        }
                    }
                }
            }
        }

        // The bar steps down behind the open player.
        Item {
            id: barGroup
            width: bar.width
            height: bar.height
            opacity: 1 - Math.min(1, barHide.value * 1.4)
            visible: opacity > 0.01
            enabled: !bar.playerOpen
            transform: [
                Scale { origin.x: bar.width / 2; origin.y: bar.baseY; xScale: 1 - 0.05 * barHide.value; yScale: xScale },
                Translate { y: 16 * barHide.value }
            ]

            // The rim round the buttons and the strip under the bar are the
            // bar's too: a tap there opened the cover lying behind it.
            MouseArea {
                x: capsule.x
                y: capsule.y
                width: capsule.width
                height: bar.height - y
                onClicked: (mouse) => {
                    const at = tabRow.childAt(Math.max(1, Math.min(tabRow.width - 1, mouse.x - tabRow.x)), tabRow.height / 2)
                    if (at) at.click()
                }
            }
            MouseArea {
                x: box.x
                y: box.y
                width: box.width
                height: bar.height - y
                onClicked: if (!bar.searching) bar.openSearch()
            }

            // ------------------------------------------------------------ going on
            // It comes out from behind the capsule as that folds, and is
            // pushed back out of sight as it opens.
            Loader {
                id: goSlot
                // (Kept until it has gone.)
                property var way: ({})
                readonly property var now: bar.going
                onNowChanged: if (now) way = now
                readonly property real from: capsule.x + capsule.width + bar.gap
                // It stays while the capsule pushes it out of sight, and goes at
                // once for the search or from a page without one. Only where it
                // was: a bar opening on any other page has none to push.
                property bool kept: false
                readonly property bool asked: bar.goes && !bar.searching
                readonly property bool leaves: bar.searching || (bar.capFolded && !bar.goes)
                onAskedChanged: if (asked) kept = true; else if (!visible) kept = false
                onLeavesChanged: if (leaves) kept = false
                onVisibleChanged: if (!visible && !asked) kept = false
                property real stays: asked || kept ? 1 : 0
                Behavior on stays { enabled: !Motion.reduced; NumberAnimation { duration: Motion.fast } }
                active: bar.goes || opacity > 0
                x: from
                y: bar.baseY - bar.barH
                width: Math.max(0, goR.value - from)
                height: bar.barH
                visible: opacity > 0.01
                opacity: stays * Math.max(0, Math.min(1, (width - 30) / 70))
                sourceComponent: AbstractButton {
                    id: go
                    readonly property var way: goSlot.way
                    // Where it comes to rest: its words are laid out for that.
                    readonly property real full: goR.target - (bar.side + bar.barH + bar.gap)
                    readonly property real least: full - 32 - mark.width - 12
                    readonly property bool brief: bar.orbed || longer.implicitWidth > least
                    // 0: the whole of it, 1: the short of it.
                    property real cut: brief ? 1 : 0
                    Behavior on cut { enabled: !Motion.reduced; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                    enabled: bar.goes && !bar.searching
                    hoverEnabled: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: (way.title || "") + (way.detail ? ", " + way.detail : "")
                    onClicked: way.run()
                    background: Item {
                        Shadow { target: ground; lift: 0.6 }
                        Rectangle {
                            id: ground
                            anchors.fill: parent
                            radius: bar.radius
                            color: Theme.accent
                            scale: go.pressed ? 0.975 : 1
                            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                            // How far along it is: the same shape again, seen
                            // only along its lower edge.
                            Item {
                                visible: go.way.share > 0
                                anchors.bottom: parent.bottom
                                width: parent.width * Math.min(1, go.way.share || 0)
                                height: 3
                                clip: true
                                Rectangle {
                                    y: parent.height - height
                                    width: ground.width
                                    height: ground.height
                                    radius: ground.radius
                                    color: Theme.mix(Theme.accent, Theme.accentInk, 0.55)
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                radius: parent.radius
                                color: Theme.accentInk
                                opacity: go.pressed ? 0.12 : go.hovered && !App.mobile ? 0.06 : 0
                                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                            }
                            border.width: go.visualFocus ? 2 : 0
                            border.color: Theme.text
                        }
                    }
                    contentItem: Item {
                        clip: true
                        Item {
                            // As wide as what it says now, in the middle.
                            readonly property real words: Math.max(Math.min(longer.implicitWidth, go.least) * (1 - go.cut) + Math.min(shorter.implicitWidth, go.least) * go.cut, under.visible ? under.width : 0)
                            width: mark.width + 12 + words
                            height: parent.height
                            x: (parent.width - width) / 2
                            opacity: Math.max(0, Math.min(1, (go.width - go.full * 0.55) / (go.full * 0.3)))
                            Item {
                                id: mark
                                width: 20
                                height: 20
                                anchors.verticalCenter: parent.verticalCenter
                                Icon { anchors.centerIn: parent; visible: !go.way.busy; name: go.way.icon || "book-open"; size: 20; color: Theme.accentInk }
                                Loader { anchors.centerIn: parent; active: go.way.busy === true; sourceComponent: Spinner { size: 18; color: Theme.accentInk } }
                            }
                            Item {
                                id: lines
                                x: mark.width + 12
                                width: parent.words
                                height: longer.height + (under.visible ? under.height + 1 : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                Text {
                                    id: longer
                                    width: Math.min(implicitWidth, go.least)
                                    // (One goes before the other comes.)
                                    opacity: Math.max(0, 1 - go.cut * 2.4)
                                    text: go.way.title || ""
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.accentInk
                                    font.family: Theme.fontSans
                                    font.pixelSize: 15
                                    font.weight: Font.DemiBold
                                }
                                Text {
                                    id: shorter
                                    width: Math.min(implicitWidth, go.least)
                                    opacity: Math.max(0, go.cut * 1.8 - 0.8)
                                    visible: opacity > 0
                                    text: go.way.short || go.way.title || ""
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.accentInk
                                    font: longer.font
                                }
                                Text {
                                    id: under
                                    visible: text.length > 0
                                    anchors.top: longer.bottom
                                    anchors.topMargin: 1
                                    width: Math.min(implicitWidth, go.least)
                                    text: go.way.detail || ""
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: Theme.alpha(Theme.accentInk, 0.68)
                                    font.family: Theme.fontSans
                                    font.pixelSize: 12
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }
                }
                // (Just under it is its own too.)
                MouseArea {
                    anchors.top: parent.bottom
                    width: parent.width
                    height: 18
                    enabled: bar.goes && !bar.searching
                    onClicked: goSlot.way.run()
                }
            }

            // ------------------------------------------------------------ capsule
            Shadow { target: capsule; lift: 0.6; visible: !Theme.glass }
            Rectangle {
                id: capsule
                x: bar.side
                y: bar.baseY - bar.barH
                width: capW.value
                height: bar.barH
                radius: bar.radius
                color: bar.ground
                border.width: Theme.glass ? 0 : 1
                border.color: Theme.borderStrong
                clip: true

                // The pill: under the current tab, stretching between tabs.
                // (Glass: a lens in the surface under all this.)
                Rectangle {
                    visible: !Theme.glass
                    // Inside the capsule, which opens slower than the pill
                    // runs to a far tab: its end was cut off flat.
                    readonly property real wide: Math.abs(pillR.value - pillL.value)
                    readonly property real ends: Math.min(Math.max(pillL.value, pillR.value) + lean.value, capsule.width - 2 * bar.pad)
                    readonly property real begins: Math.min(Math.min(pillL.value, pillR.value) + lean.value, ends - Math.min(wide, height))
                    x: bar.pad + begins
                    y: bar.pad
                    width: Math.max(0, ends - begins)
                    height: bar.barH - 2 * bar.pad
                    radius: bar.innerRadius
                    color: bar.pillColor
                    opacity: bar.pillShown && !bar.goes ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                    Behavior on color { ColorAnimation { duration: Motion.normal } }
                }

                GlassInk {
                anchors.fill: parent
                on: Theme.glass
                tint: bar.tint
                tintColor: bar.tintColor
                keepColour: true
                Row {
                    id: tabRow
                    x: bar.pad
                    y: bar.pad
                    height: bar.barH - 2 * bar.pad
                    Repeater {
                        model: bar.tabs
                        delegate: AbstractButton {
                            id: tab
                            required property var modelData
                            required property int index
                            readonly property bool isCurrent: index === bar.currentIndex
                            // Folded on a page without a tab, the first tab stands in for it.
                            readonly property bool standIn: bar.shrunk && bar.currentIndex < 0 && index === 0
                            readonly property bool lit: isCurrent || standIn
                            readonly property bool labelled: isCurrent && !bar.shrunk
                                && bar.activeW - bar.pillChrome >= bar.labelWidth(modelData.label, bar.fit.size)
                            LiquidSpring { live: bar.springsLive; id: tabW; stiffness: 300; damping: 18; target: bar.widthOf(tab.index) }
                            // Coming back: one after another, out from the current tab.
                            LiquidSpring { live: bar.springsLive; id: tabShow; stiffness: 300; damping: 22 }
                            readonly property bool shown: !bar.shrunk || tab.lit
                            Timer {
                                id: showBeat
                                interval: Math.max(1, Motion.ms(45 * Math.abs(tab.index - Math.max(0, bar.currentIndex))))
                                onTriggered: tabShow.target = 1
                            }
                            onShownChanged: {
                                if (!shown) { showBeat.stop(); tabShow.target = 0 }
                                else if (Motion.reduced) tabShow.target = 1
                                else showBeat.restart()
                            }
                            Component.onCompleted: tabShow.snap(shown ? 1 : 0)

                            width: Math.max(0, tabW.value)
                            height: parent.height
                            visible: width > 0.5
                            opacity: Math.max(0, Math.min(1, tabShow.value))
                            clip: true
                            focusPolicy: Qt.TabFocus
                            Accessible.name: bar.goes && lit ? qsTr("Show the tabs") : modelData.label
                            onClicked: {
                                if (bar.dragged) { bar.dragged = false; return }
                                if (bar.searching) { bar.closeSearch(); return }
                                if (bar.goes) {
                                    GlassScene.barMinimized = false
                                    bar.tabsOpen = true
                                    return
                                }
                                if (bar.capFolded) {
                                    GlassScene.barMinimized = false
                                    if (isCurrent || standIn) return
                                }
                                bar.navigate(modelData.key)
                            }
                            background: null
                            // A press springs the content in a little; becoming
                            // current pops the icon.
                            contentItem: Item {
                                Row {
                                    id: face
                                    anchors.centerIn: parent
                                    spacing: 6 * Math.min(1, name.width / 16)
                                    scale: tab.pressed ? 0.86 : 1
                                    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                                    Item {
                                        width: 22
                                        height: 22
                                        anchors.verticalCenter: parent.verticalCenter
                                        Icon {
                                            id: icon
                                            anchors.centerIn: parent
                                            name: tab.standIn ? bar.currentIcon : tab.modelData.icon
                                            size: 22
                                            color: bar.goes ? bar.ink : tab.lit ? bar.pillInk : bar.inkMuted
                                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                                        }
                                        Rectangle {
                                            readonly property int count: tab.modelData.key === "library" ? Library.unreadUpdates : 0
                                            visible: count > 0 && !tab.lit
                                            x: parent.width - 4
                                            y: -2
                                            width: 8; height: 8; radius: 4
                                            color: bar.dot
                                        }
                                    }
                                    // The name opens out beside the icon.
                                    Item {
                                        id: name
                                        LiquidSpring { live: bar.springsLive; id: nameW; stiffness: 170; damping: 22; target: tab.labelled ? Math.ceil(label.implicitWidth) : 0 }
                                        width: Math.max(0, nameW.value)
                                        height: label.implicitHeight
                                        anchors.verticalCenter: parent.verticalCenter
                                        clip: true
                                        visible: width > 0.5
                                        Text {
                                            id: label
                                            opacity: tab.labelled ? Math.min(1, name.width / Math.max(1, implicitWidth)) : 0
                                            text: tab.modelData.label
                                            color: bar.pillInk
                                            Behavior on color { ColorAnimation { duration: Motion.normal } }
                                            font.family: Theme.fontSans
                                            font.pixelSize: bar.fit.size
                                            font.weight: Font.DemiBold
                                        }
                                    }
                                }
                            }
                            SequentialAnimation {
                                id: pop
                                NumberAnimation { target: icon; property: "scale"; to: 0.78; duration: Motion.ms(150); easing.type: Easing.OutCubic }
                                NumberAnimation { target: icon; property: "scale"; to: 1.15; duration: Motion.ms(180); easing.type: Easing.OutCubic }
                                NumberAnimation { target: icon; property: "scale"; to: 1; duration: Motion.ms(190); easing.type: Easing.InOutCubic }
                            }
                            onIsCurrentChanged: if (isCurrent && !Motion.reduced && bar.ready) pop.restart()
                        }
                    }
                }
                }

                // A sideways swipe moves to the next or previous tab; the pill
                // leans with the finger on the way. Over the tabs, so it sees the
                // press first (it takes no tap: a tap goes on to the tab).
                Item {
                    anchors.fill: parent
                    DragHandler {
                        enabled: !bar.shrunk && bar.tabs.length > 1 && bar.currentIndex >= 0
                        target: null
                        yAxis.enabled: false
                        onTranslationChanged: if (active) bar.drag = Math.max(-70, Math.min(70, translation.x))
                        onActiveChanged: {
                            if (active) return
                            const d = bar.drag
                            bar.drag = 0
                            if (Math.abs(d) < 36) return
                            bar.dragged = true
                            const next = Math.max(0, Math.min(bar.tabs.length - 1, bar.currentIndex + (d < 0 ? 1 : -1)))
                            if (next !== bar.currentIndex) bar.navigate(bar.tabs[next].key)
                        }
                    }
                }
            }

            // ------------------------------------------------------------ search
            // The orb, stretching to the left into the search field.
            Shadow { target: box; lift: 0.6; visible: !Theme.glass }
            Rectangle {
                id: box
                x: bar.width - bar.side - width
                y: bar.baseY - bar.barH
                // Never over the capsule as it folds beside it.
                width: Math.max(bar.barH, Math.min(boxW.value, bar.width - 2 * bar.side - capW.value - bar.gap))
                height: bar.barH
                radius: bar.radius
                color: bar.ground
                border.width: Theme.glass ? 0 : 1
                border.color: Theme.borderStrong
                clip: true
                scale: 1 - 0.1 * orbPress.value

                AbstractButton {
                    id: orb
                    anchors.right: parent.right
                    width: bar.barH
                    height: bar.barH
                    enabled: !bar.searching
                    focusPolicy: Qt.TabFocus
                    Accessible.name: qsTr("Search")
                    onPressedChanged: orbPress.target = pressed ? 1 : 0
                    onClicked: bar.openSearch()
                    background: null
                    // Spins away as the field comes.
                    opacity: Math.max(0, 1 - 2.2 * openness.value)
                    contentItem: GlassInk {
                        on: Theme.glass && orb.opacity > 0
                        tint: bar.tint
                        tintColor: bar.tintColor
                        keepColour: true
                        scale: 1 - 0.6 * Math.min(1, openness.value)
                        rotation: -40 * openness.value
                        Icon {
                            anchors.centerIn: parent
                            name: "search"
                            size: 23
                            color: bar.ink
                        }
                        // Unread notifications: a dot (they are in search).
                        Rectangle {
                            visible: Notifications.unread > 0
                            x: parent.width / 2 + 7
                            y: parent.height / 2 - 15
                            width: 8; height: 8; radius: 4
                            color: bar.dot
                        }
                    }
                }

                GlassInk {
                    id: fieldRow
                    on: Theme.glass && visible
                    tint: bar.tint
                    tintColor: bar.tintColor
                    keepColour: true
                    anchors.fill: parent
                    visible: opacity > 0.01
                    opacity: Math.max(0, Math.min(1, fieldIn.value))
                    enabled: bar.searching
                    transform: Translate { x: (1 - fieldIn.value) * 30 }
                    Icon {
                        id: fieldIcon
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        name: "search"
                        size: 20
                        color: bar.inkMuted
                    }
                    TextInput {
                        id: field
                        anchors.left: fieldIcon.right
                        anchors.leftMargin: 10
                        anchors.right: closeButton.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        clip: true
                        color: bar.ink
                        selectionColor: Theme.glass ? "#4dffffff" : Theme.accent
                        selectedTextColor: Theme.glass ? "white" : Theme.accentInk
                        cursorDelegate: Rectangle { width: 2; color: bar.dot; visible: field.cursorVisible }
                        font.family: Theme.fontSans
                        font.pixelSize: 16
                        font.weight: Font.Medium
                        inputMethodHints: Qt.ImhNoPredictiveText
                        Accessible.name: qsTr("Search everything")
                        // With what the keyboard is still composing (Android holds a
                        // word back until it is done).
                        onDisplayTextChanged: bar.query = displayText
                        onAccepted: {
                            const first = bar.rows[0]
                            if (first && !first.fill) first.run()
                        }
                        Keys.onPressed: (event) => {
                            if (event.key === Qt.Key_Escape || event.key === Qt.Key_Back) {
                                bar.closeSearch()
                                event.accepted = true
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !field.displayText
                            text: qsTr("Search everything")
                            color: Theme.glass ? "#b3ffffff" : Theme.textFaint
                            font: field.font
                        }
                    }
                    AbstractButton {
                        id: closeButton
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 46
                        height: 46
                        focusPolicy: Qt.TabFocus
                        Accessible.name: qsTr("Close search")
                        onClicked: bar.closeSearch()
                        scale: pressed ? 0.9 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                        background: Rectangle { radius: bar.round(46); color: Theme.glass ? "#26ffffff" : Theme.surface2 }
                        contentItem: Item {
                            Icon { anchors.centerIn: parent; name: "x"; size: 18; color: bar.ink }
                        }
                    }
                }
            }
        }
    }

    // A swipe that ends over a tab must not also tap it.
    property bool dragged: false
    onDraggedChanged: if (dragged) Qt.callLater(() => bar.dragged = false)

    // No pop on the first frame.
    property bool ready: false
    Component.onCompleted: Qt.callLater(() => ready = true)
}
