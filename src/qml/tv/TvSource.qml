import QtQuick
import Scancore

// One source on the TV: what is popular or latest in it, its search with
// the keypad beside what is found, its filters and settings.
TvStage {
    id: page
    property var tv: null
    property string sourceKey
    property string listing: "popular"
    property string query: ""
    property string mediaKind: ""
    readonly property var info: feed.info

    SourceFeed {
        id: feed
        sourceKey: page.sourceKey
        listing: page.listing
        query: page.query
        mediaKind: page.mediaKind
        onFresh: grid.first()
    }
    // Searching: the keypad at the left.
    property bool finding: false
    readonly property var lists: [{ value: "popular", label: qsTr("Popular") }]
        .concat(info.browseLatest ? [{ value: "latest", label: qsTr("Latest") }] : [])
        .concat(feed.listing === "search" ? [{ value: "search", label: feed.query ? "“" + feed.query + "”" : qsTr("Filtered"), icon: feed.query ? "search" : "funnel" }] : [])
    readonly property bool hasLists: !finding && lists.length > 1
    readonly property string site: /^https?:\/\//i.test(info.base || "") ? info.base.replace(/^https?:\/\//, "").replace(/\/.*$/, "") : ""
    readonly property bool busy: !!feed.task && feed.task.loading
    readonly property bool failed: !busy && !feed.shownItems.length && feed.problem.length > 0
    readonly property var cards: feed.shownItems.map(it => ({ key: it.id, title: it.title, poster: it.cover || "", referer: feed.anime ? Anime.imageReferer(page.sourceKey) : "", series: it }))

    // -------------------------------------------------------------- focus
    // "head", "lists", "again", "keys" or "grid".
    property string zone: "grid"
    property int headAt: 0
    readonly property var headStops: [backButton, findButton, filterButton, moreButton].filter(b => b.visible)
    function focusIn() {
        if (panel.open) { panel.focusIn(); return }
        if (zone === "grid" && !cards.length) zone = failed ? "again" : "wait"
        if (zone === "again" && !failed) zone = cards.length ? "grid" : "wait"
        if (zone === "lists" && !hasLists) zone = "head"
        switch (zone) {
        case "keys": pad.focusIn(); break
        case "head": headAt = Math.max(0, Math.min(headStops.length - 1, headAt)); headStops[headAt].forceActiveFocus(); break
        case "lists": listBar.focusIn(); break
        case "again": again.forceActiveFocus(); break
        case "wait": page.forceActiveFocus(); break
        default: grid.forceActiveFocus()
        }
    }
    function go(z) { zone = z; focusIn() }
    // The list landed, or did not.
    function landed() { if (tv && tv.page === page && page.activeFocus && (zone === "wait" || zone === "again")) go("grid") }
    onCardsChanged: Qt.callLater(landed)
    onFailedChanged: Qt.callLater(landed)
    Component.onCompleted: enter(100)
    Keys.onPressed: (event) => {
        const k = event.key
        if (finding && pad.pressed(event)) { event.accepted = true; return }
        if (k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        if (zone === "head") {
            if (k === Qt.Key_Left && headAt > 0) { headAt--; focusIn() }
            else if (k === Qt.Key_Right && headAt < headStops.length - 1) { headAt++; focusIn() }
            else if (k === Qt.Key_Down) go(hasLists ? "lists" : "grid")
        } else if (zone === "lists") {
            if (k === Qt.Key_Up) go("head")
            else if (k === Qt.Key_Down) go("grid")
        } else if (zone === "again" || zone === "wait") {
            if (k === Qt.Key_Up) go(finding ? "keys" : hasLists ? "lists" : "head")
            else if (k === Qt.Key_Left && finding) go("keys")
        }
    }
    function find(on) {
        finding = on
        if (on) { pad.query = ""; go("keys"); return }
        if (feed.listing === "search" && !feed.filterCount) feed.show("popular")
        zone = "grid"
        Qt.callLater(focusIn)
    }
    function back() {
        if (panel.back()) return true
        if (finding && zone !== "keys") { go("keys"); return true }
        if (finding) { find(false); return true }
        return false
    }
    Timer { id: typed; interval: 520; onTriggered: { const q = pad.query.trim(); if (q.length >= 2 && q !== feed.query) feed.search(q) } }

    // -------------------------------------------------------------- menus
    function more() {
        tv.ask({ kicker: qsTr("Source"), title: info.label || "", options: [
            { value: "pin", label: info.pinned ? qsTr("Unpin") : qsTr("Pin"), icon: info.pinned ? "pin-off" : "pin" },
            info.extension ? { value: "settings", label: qsTr("Source settings"), icon: "sliders-horizontal" } : null,
            site && !App.protectedSite(info.base) ? { value: "site", label: qsTr("Open the site"), icon: "globe" } : null,
            site ? { value: "phone", label: qsTr("Open on a phone"), icon: "smartphone" } : null,
            sourceKey !== "local" ? { value: "hide", label: qsTr("Hide source"), icon: "eye-off" } : null].filter(Boolean),
            onPick: (v) => {
                if (v === "pin") Extensions.setPinned(page.sourceKey, page.info.pinned !== true)
                else if (v === "settings") panel.show(settingsPage.createObject(page, { key: page.sourceKey, name: page.info.label }))
                else if (v === "site") Router.openSiteCheck(page.info.base, true)
                else if (v === "phone") page.tv.link(page.info.label, page.info.base)
                else {
                    const hidden = Object.assign({}, App.settings.hiddenSources || {})
                    hidden[page.sourceKey] = page.info.label
                    App.setSetting("hiddenSources", hidden)
                    Router.back()
                }
            } })
    }
    Component { id: settingsPage; TvSourceSettings {} }
    // The filters, changed as they are picked and used when the panel goes.
    Component {
        id: filterPage
        TvPage {
            id: filters
            title: qsTr("Filters")
            property var states: []
            function change(path, value) {
                const next = JSON.parse(JSON.stringify(states))
                let f = next[path[0]]
                if (path.length > 1) f = f.filters[path[1]]
                f.state = value
                states = next
            }
            function changeGroup(i, on, out) {
                const next = JSON.parse(JSON.stringify(states))
                ;(next[i].filters || []).forEach((f, n) => {
                    if (!f) return
                    if (f.type === "checkbox") f.state = on.indexOf(n) >= 0
                    else if (f.type === "tristate") f.state = on.indexOf(n) >= 0 ? 1 : out.indexOf(n) >= 0 ? 2 : 0
                })
                states = next
            }
            function rowsOf(f, path) {
                const name = f.name || "", options = (f.values || []).map((v, i) => ({ value: i, label: String(v) }))
                switch (f.type) {
                case "select": return [{ kind: "choice", label: name, options: options, at: f.state || 0, set: (v) => filters.change(path, v) }]
                case "text": return [{ kind: "text", label: name, value: f.state || "", set: (t) => filters.change(path, t) }]
                case "checkbox": return [{ kind: "toggle", label: name, on: f.state === true, set: (v) => filters.change(path, v) }]
                case "tristate": return [{ kind: "segmented", label: name, labels: [qsTr("Any"), qsTr("Include"), qsTr("Exclude")], at: f.state || 0, set: (i) => filters.change(path, i) }]
                case "sort": return [{ kind: "choice", label: name, options: options, at: f.state ? f.state.index : -1, set: (v) => filters.change(path, { index: v, ascending: !!f.state && f.state.ascending }) },
                                     { kind: "segmented", label: qsTr("Order"), shown: !!f.state, labels: [qsTr("Descending"), qsTr("Ascending")], at: f.state && f.state.ascending ? 1 : 0,
                                       set: (i) => filters.change(path, { index: f.state.index, ascending: i === 1 }) }]
                }
                return []
            }
            function groupRow(f, i) {
                const boxes = f.filters || []
                return { kind: "several", label: f.name || "", none: qsTr("Any"), options: boxes.map((b, n) => ({ value: n, label: b && b.name || "" })), excludable: boxes.some(b => b && b.type === "tristate"),
                         picked: boxes.map((b, n) => b && (b.state === true || b.state === 1) ? n : -1).filter(n => n >= 0), excluded: boxes.map((b, n) => b && b.state === 2 ? n : -1).filter(n => n >= 0),
                         set: (on, out) => filters.changeGroup(i, on, out || []) }
            }
            groups: {
                const changed = feed.changes(states, feed.filterDefaults)
                const out = [{ rows: [{ kind: "action", label: qsTr("Show results"), icon: "check", run: () => panel.close() },
                                      { kind: "action", label: qsTr("Reset"), icon: "rotate-ccw", shown: changed > 0, value: String(changed), run: () => filters.states = JSON.parse(JSON.stringify(feed.filterDefaults)) }] }, { rows: [] }]
                states.forEach((f, i) => {
                    if (!f) return
                    if (f.type === "header") { out.push({ label: f.name || "", rows: [] }); return }
                    if (f.type !== "group") { out[out.length - 1].rows.push(...rowsOf(f, [i])); return }
                    const boxes = f.filters || []
                    if (boxes.every(b => b && (b.type === "checkbox" || b.type === "tristate"))) { out[out.length - 1].rows.push(groupRow(f, i)); return }
                    const own = []
                    boxes.forEach((b, n) => { if (b) own.push(...rowsOf(b, [i, n])) })
                    out.push({ label: f.name || "", rows: own }, { rows: [] })
                })
                return out
            }
        }
    }
    function openFilters() { panel.show(filterPage.createObject(page, { states: JSON.parse(JSON.stringify(feed.filterStates.length ? feed.filterStates : feed.filterDefaults)) })) }

    // --------------------------------------------------------------- head
    readonly property real gridTop: finding ? 120 : hasLists ? 290 : 200
    readonly property real scroll: grid.currentRow > 0 && zone === "grid" ? grid.currentRow * grid.rowPitch + (finding ? 0 : gridTop - 60) : 0
    Item {
        id: content
        width: parent.width
        height: parent.height
        y: -page.scroll
        Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        Item {
            width: parent.width
            height: 160
            visible: opacity > 0
            opacity: page.rise(0) * shown
            property real shown: page.finding ? 0 : 1
            Behavior on shown { NumberAnimation { duration: Tv.move } }
            transform: Translate { y: page.lift(0) }
            TvButton { id: backButton; x: 108; y: 60; icon: "arrow-left"; Accessible.name: qsTr("Back"); onActivated: Router.back(); onActiveFocusChanged: if (activeFocus) { page.zone = "head"; page.headAt = page.headStops.indexOf(backButton) } }
            Column {
                x: 208
                anchors.verticalCenter: backButton.verticalCenter
                width: tools.x - x - 40
                Text {
                    width: parent.width
                    text: page.info.label || ""
                    color: Tv.text
                    elide: Text.ElideRight
                    font.family: Tv.display
                    font.pixelSize: 46
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: [page.info.languageName, page.site].filter(s => s).join(" · ")
                    color: Tv.textMuted
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 24
                }
            }
            Row {
                id: tools
                x: parent.width - 120 - width
                y: 60
                spacing: 14
                TvButton { id: findButton; visible: !feed.wtr; icon: "search"; Accessible.name: qsTr("Search"); onActivated: page.find(true); onActiveFocusChanged: if (activeFocus) { page.zone = "head"; page.headAt = page.headStops.indexOf(findButton) } }
                TvButton {
                    id: filterButton
                    visible: feed.filterDefaults.length > 0
                    icon: "funnel"
                    text: feed.filterCount ? String(feed.filterCount) : ""
                    on: feed.filterCount > 0
                    Accessible.name: qsTr("Filters")
                    onActivated: page.openFilters()
                    onActiveFocusChanged: if (activeFocus) { page.zone = "head"; page.headAt = page.headStops.indexOf(filterButton) }
                }
                TvButton { id: moreButton; icon: "ellipsis"; Accessible.name: qsTr("More"); onActivated: page.more(); onActiveFocusChanged: if (activeFocus) { page.zone = "head"; page.headAt = page.headStops.indexOf(moreButton) } }
            }
        }
        TvPillBar {
            id: listBar
            visible: page.hasLists
            x: 120
            y: 176
            width: parent.width - 240
            options: page.lists
            selected: feed.listing
            opacity: page.rise(60)
            transform: Translate { y: page.lift(60) }
            onActiveFocusChanged: if (activeFocus) page.zone = "lists"
            onPicked: (v) => { if (v !== "search" && v !== feed.listing) feed.show(v) }
        }
        TvGrid {
            id: grid
            x: page.finding ? 690 : 120
            y: page.gridTop
            columns: page.finding ? 4 : 6
            items: page.cards
            menus: true
            opacity: page.rise(140)
            transform: Translate { y: page.lift(140) }
            onActiveFocusChanged: if (activeFocus) page.zone = "grid"
            onCurrentRowChanged: if (rowCount > 0 && currentRow >= rowCount - 3) feed.more()
            onLeaving: (d) => { if (page.finding) { if (d === "left") page.go("keys") } else if (d === "up") page.go(page.hasLists ? "lists" : "head") }
            onOpened: (item) => Router.openSeries(item.series, null)
            onMenu: (item) => page.tv.titleMenu(item)
        }
        // Still loading: shapes where the titles will be.
        Grid {
            visible: page.busy && page.cards.length === 0
            x: grid.x
            y: grid.y
            columns: grid.columns
            columnSpacing: grid.columnGap
            rowSpacing: grid.rowPitch - grid.cardWidth * 1.5
            Repeater {
                model: page.busy && page.cards.length === 0 ? grid.columns * 2 : 0
                Rectangle {
                    width: grid.cardWidth
                    height: grid.cardWidth * 1.5
                    radius: 16
                    color: Tv.surface
                    SequentialAnimation on opacity {
                        running: true
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.6; to: 1; duration: 900; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1; to: 0.6; duration: 900; easing.type: Easing.InOutSine }
                    }
                }
            }
        }
        // More of it on the way, or it stopped there.
        Item {
            x: grid.x
            y: grid.y + grid.implicitHeight
            width: grid.implicitWidth
            height: 80
            visible: page.cards.length > 0
            Spinner { anchors.centerIn: parent; size: 40; visible: page.busy }
        }
        Column {
            x: grid.x
            y: grid.y + (page.finding ? 8 : 40)
            width: grid.implicitWidth
            spacing: 28
            visible: !page.busy && !page.cards.length && !!feed.task && !(page.finding && typed.running)
            Text {
                width: Math.min(parent.width, 1100)
                text: page.failed ? feed.problem : feed.listing === "search" ? qsTr("No matches") : qsTr("Nothing here")
                color: Tv.textMuted
                textFormat: Text.PlainText
                font.family: Tv.sans
                font.pixelSize: 28
                wrapMode: Text.Wrap
                maximumLineCount: 5
                elide: Text.ElideRight
            }
            Row {
                visible: page.failed
                spacing: 16
                TvButton {
                    id: again
                    text: qsTr("Try again")
                    icon: "refresh-cw"
                    onActivated: feed.reload()
                    Keys.onRightPressed: (event) => { if (other.visible) other.forceActiveFocus(); else event.accepted = false }
                }
                TvButton {
                    id: other
                    visible: feed.canChooseSection && !feed.query || feed.alternativeSources.length > 0
                    text: feed.canChooseSection && !feed.query ? qsTr("Choose another section") : qsTr("Try another source")
                    icon: "layout-grid"
                    onActivated: {
                        if (feed.canChooseSection && !feed.query) { page.openFilters(); return }
                        page.tv.ask({ title: qsTr("Try another source"), options: feed.alternativeSources, onPick: (key) => Router.openSource(key, feed.query ? "search" : "popular", feed.query, feed.mediaKind) })
                    }
                    Keys.onLeftPressed: again.forceActiveFocus()
                }
            }
        }
    }
    // Under the keypad nothing scrolls past.
    Rectangle { width: 640; height: parent.height; color: Tv.bg; visible: page.finding && page.scroll > 0 }
    TvKeypad {
        id: pad
        x: 120
        y: 120
        visible: opacity > 0
        enabled: page.finding
        opacity: page.finding ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Tv.move } }
        placeholder: qsTr("Search %1").arg(page.info.label || "")
        onQueryChanged: typed.restart()
        onActiveFocusChanged: if (activeFocus) page.zone = "keys"
        onAccepted: { typed.stop(); if (query.trim()) feed.search(query) }
        onLeaving: (d) => { if (d === "right") page.go("grid") }
    }

    TvPanel {
        id: panel
        onClosed: (p) => {
            if (p && p.states && JSON.stringify(p.states) !== JSON.stringify(feed.filterStates)) {
                if (feed.changes(p.states, feed.filterDefaults) || feed.query) feed.setFilters(p.states)
                else { feed.filterStates = p.states; feed.show("popular") }
                page.zone = "grid"
                Qt.callLater(page.focusIn)
            }
        }
    }
}
