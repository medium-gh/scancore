import QtQuick
import Scancore

// The library on the TV: comics, novels or shows, a list at a time
// (Reading, Plan to read…), as posters with where each was got to.
TvStage {
    id: library
    anchors.fill: parent

    property var tv: null
    property string section: "library"

    property string media: App.settings.tvLibraryMedia || "anime"
    // The list and the order, kept between starts (the list for each kind).
    readonly property string sort: Router.sortOf("tvLibrarySort", media, category) || "recent"
    readonly property string category: {
        const kept = (App.settings.tvLibraryLists || {})[media] || "all"
        return kept === "all" || kept === "favourites" || Router.libraryCategories(media).some(c => c.value === kept) ? kept : "all"
    }
    function setCategory(value) {
        const all = Object.assign({}, App.settings.tvLibraryLists || {})
        all[media] = value
        App.setSetting("tvLibraryLists", all)
        grid.first()
    }
    readonly property var kinds: [{ value: "comic", label: qsTr("Comics"), icon: "book-open" },
                                  { value: "novel", label: qsTr("Novels"), icon: "book-text" },
                                  { value: "anime", label: qsTranslate("ShowsPage", "Shows"), icon: "tv" }]
    readonly property var sortOptions: [
        { value: "recent", label: media === "anime" ? qsTr("Last watched") : qsTr("Last read") },
        { value: "updates", label: media === "anime" ? qsTr("New episodes first") : qsTr("New chapters first") },
        { value: "added", label: qsTr("Recently added") }, { value: "title", label: qsTr("Title A–Z") },
        { value: "score", label: qsTranslate("ScoreSheet", "Your score") }]

    property var task: Library.entries("", true)
    property var all: []
    Connections { target: library.task; function onFinished() { library.all = Router.keepTask(library.all, library.task); library.firstShelf() } }
    Component.onCompleted: if (task.done) { all = Router.keepTask(all, task); firstShelf() }
    // Never chosen yet: open on a kind that has something in it.
    function firstShelf() {
        if (App.settings.tvLibraryMedia || inMedia.length) return
        const k = kinds.find(k => all.some(e => e.media === k.value))
        if (k) { media = k.value; kindAt = kinds.indexOf(k) }
    }
    Connections {
        target: Library
        function onChanged() { refresh.restart() }
    }
    Timer { id: refresh; interval: 400; onTriggered: library.task = Library.entries("", true) }

    readonly property var outOfAll: Array.from(App.settings.libraryOutOfAll || [])
    readonly property var inMedia: all.filter(e => e.media === media)
    readonly property var categories: [{ value: "all", label: qsTr("All") }]
        .concat(inMedia.some(e => e.favourite) || category === "favourites" ? [{ value: "favourites", label: qsTr("Favourites") }] : [], Router.libraryCategories(media))
    // How many series each list holds. (Rows are read here, not handed to
    // Router's functions: that copies each of thousands.)
    readonly property var counts: {
        const c = { all: 0, favourites: 0 }, out = outOfAll
        for (const e of inMedia) {
            const on = [e.category || "reading"].concat(e.lists ? e.lists.split(",") : [])
            if (!out.length || !on.some(k => out.indexOf(k) >= 0)) c.all += 1
            for (const k of on) if (k) c[k] = (c[k] || 0) + 1
            if (e.favourite) c.favourites += 1
        }
        return c
    }
    function countOf(value) { return counts[value] || 0 }
    readonly property var entries: {
        const list = category, off = outOfAll.map(id => "," + id + ","), mark = "," + list + ","
        const out = inMedia.filter(e => {
            if (list === "favourites") return !!e.favourite
            if (list === "all" && !off.length) return true
            const on = "," + (e.category || "reading") + "," + (e.lists || "")
            return list === "all" ? !off.some(k => on.indexOf(k) >= 0) : on.indexOf(mark) >= 0
        })
        if (sort === "title") return out.map(e => [String(e.title || ""), e]).sort((a, b) => a[0].localeCompare(b[0])).map(r => r[1])
        if (sort === "recent") return out.map(e => [e.progressAt || 0, e]).sort((a, b) => b[0] - a[0]).map(r => r[1])
        if (sort === "added") return out.map(e => [e.addedAt || 0, e]).sort((a, b) => b[0] - a[0]).map(r => r[1])
        if (sort === "score") return out.map(e => [e.ownScore || 0, e.progressAt || 0, e]).sort((a, b) => b[0] - a[0] || b[1] - a[1]).map(r => r[2])
        return out
    }
    function card(e) {
        const anime = e.media === "anime"
        if (e.members) return { key: e.id, title: e.title, poster: e.cover, referer: e.referer, badge: qsTr("%1 in one").arg(e.members.length), badgeDone: false,
                                fresh: e.unread || e.newUnits || 0, progress: Seasons.share(e), sub: Seasons.subtitle(e), entry: e }
        const done = (e.category || "") === "completed"
        const unit = e.unitNumber ? (anime ? "E" : qsTr("Ch. ")) + e.unitNumber : ""
        const total = (e.extra || {}).episodes || e.knownUnits || 0
        return { key: e.id, title: e.title, poster: e.cover || "", referer: anime ? Anime.imageReferer(e.source) : "",
                 // (Where it was got to is under the title.)
                 badge: done ? qsTr("Done") : "", badgeDone: done, fresh: e.unread || e.newUnits || 0,
                 progress: !done && total > 0 && e.unitNumber ? Math.min(1, Number(e.unitNumber) / total) : -1,
                 sub: done ? qsTr("Finished") : total > 0 && unit ? qsTr("%1 of %2").arg(unit).arg(total) : unit,
                 entry: e }
    }
    readonly property var cards: Seasons.gather(entries).map(card)
    // Several in one: which of them.
    function open(e) {
        if (!e.members) { Router.openSeries(e, null); return }
        tv?.ask({ kicker: qsTr("Library"), title: e.title, selected: Seasons.current(e.members).id,
                  options: e.members.map(m => ({ value: m.id, label: m.title, detail: Seasons.subtitle(m) })),
                  onPick: (id) => Router.openSeries(e.members.find(m => m.id === id), null) })
    }

    // ------------------------------------------------------------ focus
    // "kinds", "sort", "lists" or "grid".
    property string zone: "grid"
    property int kindAt: Math.max(0, kinds.findIndex(k => k.value === media))
    property int listAt: Math.max(0, categories.findIndex(c => c.value === category))
    readonly property bool wantsBar: zone !== "grid" || grid.currentRow === 0
    readonly property bool ready: task.done

    function focusIn() {
        switch (zone) {
        case "kinds": kindStops.itemAt(kindAt).forceActiveFocus(); break
        case "sort": sortStop.forceActiveFocus(); break
        case "lists": (listStops.itemAt(listAt) || kindStops.itemAt(kindAt)).forceActiveFocus(); break
        default:
            if (cards.length) grid.forceActiveFocus()
            // Still loading: the page holds the focus until they are in.
            else if (!task.done) library.forceActiveFocus()
            else { zone = "lists"; focusIn() }
        }
    }
    onCardsChanged: if (zone === "grid" && library.activeFocus && !grid.activeFocus) Qt.callLater(() => { if (library.activeFocus) focusIn() })
    // Down from the bar goes to the first title when there is one.
    function toTop() { zone = "grid"; grid.first() }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }
    function enterFromStart() { shownAgain() }
    function setMedia(value) {
        media = value
        App.setSetting("tvLibraryMedia", value)
        listAt = Math.max(0, categories.findIndex(c => c.value === category))
        grid.first()
    }

    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Up:
            if (zone === "kinds" || zone === "sort") { if (tv) tv.toBar() }
            else if (zone === "lists") { zone = "kinds"; focusIn() }
            break
        case Qt.Key_Down:
            if (zone === "kinds" || zone === "sort") { zone = "lists"; focusIn() }
            else if (zone === "lists" && cards.length) { zone = "grid"; focusIn() }
            break
        case Qt.Key_Left:
            if (zone === "kinds" && kindAt > 0) { kindAt--; focusIn() }
            else if (zone === "sort") { zone = "kinds"; focusIn() }
            else if (zone === "lists" && listAt > 0) { listAt--; focusIn() }
            break
        case Qt.Key_Right:
            if (zone === "kinds") { if (kindAt < kinds.length - 1) { kindAt++; focusIn() } else { zone = "sort"; focusIn() } }
            else if (zone === "lists" && listAt < categories.length - 1) { listAt++; focusIn() }
            break
        default: return
        }
        event.accepted = true
    }

    // Scrolled down the grid: the rows above go up out of sight.
    readonly property real scroll: zone === "grid" && grid.currentRow > 0 ? grid.currentRow * grid.rowPitch + 196 : 0
    Item {
        id: content
        width: parent.width
        height: parent.height
        y: -library.scroll
        Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        // Comics | Novels | Shows, and how they are sorted.
        Rectangle {
            x: 120
            y: 190
            width: kindRow.width + 12
            height: 72
            radius: 36
            color: Tv.surface2
            border.width: 1.5
            border.color: Tv.border
            opacity: library.rise(0) * (library.scroll > 0 ? 0 : 1)
            transform: Translate { y: library.lift(0) }
            Behavior on opacity { enabled: library.enterT > 1000; NumberAnimation { duration: Tv.move } }
            Row {
                id: kindRow
                x: 6
                y: 6
                spacing: 4
                Repeater {
                    id: kindStops
                    model: library.kinds
                    TvControl {
                        id: kindStop
                        required property var modelData
                        required property int index
                        readonly property bool on: library.media === modelData.value
                        width: kindLabel.implicitWidth + 24 + 12 + 52
                        height: 57
                        onActiveFocusChanged: if (activeFocus) { library.zone = "kinds"; library.kindAt = index }
                        onActivated: library.setMedia(modelData.value)
                        Rectangle {
                            anchors.fill: parent
                            radius: 29
                            color: kindStop.focused ? Tv.focus : kindStop.on ? Tv.chosen : "transparent"
                            Behavior on color { ColorAnimation { duration: Tv.quick } }
                        }
                        Row {
                            anchors.centerIn: parent
                            spacing: 12
                            Icon { anchors.verticalCenter: parent.verticalCenter; name: kindStop.modelData.icon; size: 24; color: kindStop.focused ? Tv.focusInk : kindStop.on ? Tv.text : Tv.textMuted }
                            Text {
                                id: kindLabel
                                anchors.verticalCenter: parent.verticalCenter
                                text: kindStop.modelData.label
                                color: kindStop.focused ? Tv.focusInk : kindStop.on ? Tv.text : Tv.textMuted
                                font.family: Tv.sans
                                font.pixelSize: 23
                                font.weight: Font.DemiBold
                                font.variableAxes: ({ "wght": 600 })
                            }
                        }
                    }
                }
            }
        }
        TvControl {
            id: sortStop
            anchors.right: parent.right
            anchors.rightMargin: 120
            y: 194
            width: sortRow.implicitWidth + 56
            height: 64
            opacity: library.rise(0) * (library.scroll > 0 ? 0 : 1)
            onActiveFocusChanged: if (activeFocus) library.zone = "sort"
            onActivated: sortSheet.show({
                kicker: qsTr("Library"), title: qsTr("Sort by"), options: library.sortOptions, selected: library.sort,
                onPick: (v) => { Router.setSortOf("tvLibrarySort", library.media, library.category, v); grid.first() } })
            Rectangle {
                anchors.fill: parent
                radius: 32
                color: sortStop.focused ? Tv.focus : "transparent"
                border.width: 1.5
                border.color: sortStop.focused ? Tv.focus : Tv.border
                Behavior on color { ColorAnimation { duration: Tv.quick } }
            }
            Row {
                id: sortRow
                anchors.centerIn: parent
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "arrow-up-down"; size: 24; color: sortStop.focused ? Tv.focusInk : Tv.text }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: (library.sortOptions.find(o => o.value === library.sort) || {}).label || ""
                    color: sortStop.focused ? Tv.focusInk : Tv.text
                    font.family: Tv.sans
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
        }

        // Scroll long custom lists along with the remote.
        Row {
            property real offset: 0
            x: 120 - offset
            Behavior on x { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
            function reveal(stop) {
                const end = stop.x + stop.width - (library.width - 240)
                offset = Math.max(0, Math.min(stop.x, Math.max(offset, end)))
            }
            y: 290
            spacing: 12
            opacity: library.rise(60) * (library.scroll > 0 ? 0 : 1)
            transform: Translate { y: library.lift(60) }
            Behavior on opacity { enabled: library.enterT > 1000; NumberAnimation { duration: Tv.move } }
            Repeater {
                id: listStops
                model: library.categories
                TvPill {
                    id: listStop
                    required property var modelData
                    required property int index
                    text: modelData.label
                    count: String(library.countOf(modelData.value))
                    on: library.category === modelData.value
                    onActiveFocusChanged: if (activeFocus) { library.zone = "lists"; library.listAt = index; parent.reveal(listStop) }
                    onActivated: library.setCategory(modelData.value)
                }
            }
        }

        TvGrid {
            id: grid
            x: 120
            y: 386
            columns: Math.max(4, Math.floor((library.width - 240 + 36) / (248 + 36)))
            items: library.cards
            opacity: library.rise(140)
            transform: Translate { y: library.lift(140) }
            onActiveFocusChanged: if (activeFocus) library.zone = "grid"
            onLeaving: (direction) => { library.zone = "lists"; library.focusIn() }
            onOpened: (item) => library.open(item.entry)
            menus: true
            onMenu: (item) => library.tv?.titleMenu(item)
        }

        Text {
            x: 120
            y: 420
            visible: library.task.done && library.cards.length === 0
            text: library.inMedia.length ? qsTr("Nothing in this list") : qsTr("Nothing saved here yet")
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 28
        }
    }

    TvSheet { id: sortSheet }
    function back() { if (sortSheet.open) { sortSheet.close(); return true } return false }
}
