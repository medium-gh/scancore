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
    property string category: "all"
    property string sort: "recent"
    readonly property var kinds: [{ value: "comic", label: qsTr("Comics"), icon: "book-open" },
                                  { value: "novel", label: qsTr("Novels"), icon: "book-text" },
                                  { value: "anime", label: qsTranslate("ShowsPage", "Shows"), icon: "tv" }]
    readonly property var sortOptions: [
        { value: "recent", label: media === "anime" ? qsTr("Last watched") : qsTr("Last read") },
        { value: "updates", label: media === "anime" ? qsTr("New episodes first") : qsTr("New chapters first") },
        { value: "added", label: qsTr("Recently added") }, { value: "title", label: qsTr("Title A–Z") }]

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
    readonly property var categories: [{ value: "all", label: qsTr("All") }].concat(Router.libraryCategories(media))
    function countOf(value) {
        return value === "all" ? inMedia.filter(e => outOfAll.indexOf(e.category || "reading") < 0).length
                               : inMedia.filter(e => (e.category || "reading") === value).length
    }
    readonly property var entries: {
        const out = inMedia.filter(e => category === "all" ? outOfAll.indexOf(e.category || "reading") < 0 : (e.category || "reading") === category)
        if (sort === "recent") out.sort((a, b) => (b.progressAt || 0) - (a.progressAt || 0))
        else if (sort === "added") out.sort((a, b) => (b.addedAt || 0) - (a.addedAt || 0))
        else if (sort === "title") out.sort((a, b) => String(a.title || "").localeCompare(String(b.title || "")))
        return out
    }
    function card(e) {
        const anime = e.media === "anime"
        const done = (e.category || "") === "completed"
        const unit = e.unitNumber ? (anime ? "E" : qsTr("Ch. ")) + e.unitNumber : ""
        const total = (e.extra || {}).episodes || e.knownUnits || 0
        return { key: e.id, title: e.title, poster: e.cover || "", referer: anime ? Anime.imageReferer(e.source) : "",
                 badge: done ? qsTr("Done") : unit, badgeDone: done, fresh: e.unread || e.newUnits || 0,
                 progress: !done && total > 0 && e.unitNumber ? Math.min(1, Number(e.unitNumber) / total) : -1,
                 sub: done ? qsTr("Finished") : total > 0 && unit ? qsTr("%1 of %2").arg(unit).arg(total) : unit,
                 entry: e }
    }
    readonly property var cards: entries.map(card)

    // ------------------------------------------------------------ focus
    // "kinds", "sort", "lists" or "grid".
    property string zone: "kinds"
    property int kindAt: Math.max(0, kinds.findIndex(k => k.value === media))
    property int listAt: 0
    readonly property bool wantsBar: zone !== "grid" || grid.currentRow === 0
    readonly property bool ready: task.done

    function focusIn() {
        switch (zone) {
        case "kinds": kindStops.itemAt(kindAt).forceActiveFocus(); break
        case "sort": sortStop.forceActiveFocus(); break
        case "lists": (listStops.itemAt(listAt) || kindStops.itemAt(kindAt)).forceActiveFocus(); break
        default: if (cards.length) grid.forceActiveFocus(); else { zone = "lists"; focusIn() }
        }
    }
    function toTop() { zone = "kinds"; grid.current = 0 }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }
    function enterFromStart() { shownAgain() }
    function setMedia(value) {
        media = value
        App.setSetting("tvLibraryMedia", value)
        category = "all"
        listAt = 0
        grid.current = 0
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
                            color: kindStop.focused ? Tv.focus : kindStop.on ? Tv.surface : "transparent"
                            border.width: kindStop.on && !kindStop.focused ? 1.5 : 0
                            border.color: Tv.borderStrong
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
                onPick: (v) => library.sort = v })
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
                TvControl {
                    id: listStop
                    required property var modelData
                    required property int index
                    readonly property bool on: library.category === modelData.value
                    width: Math.min(library.width - 240, listLabel.implicitWidth + 52)
                    height: 56
                    onActiveFocusChanged: if (activeFocus) { library.zone = "lists"; library.listAt = index; parent.reveal(listStop) }
                    onActivated: { library.category = modelData.value; grid.current = 0 }
                    Rectangle {
                        anchors.fill: parent
                        radius: 28
                        color: listStop.on ? Tv.text : "transparent"
                        border.width: 1.5
                        border.color: listStop.on ? Tv.text : Tv.border
                        Behavior on color { ColorAnimation { duration: Tv.quick } }
                        TvRing { on: listStop.focused; radius: 28 }
                    }
                    Text {
                        id: listLabel
                        width: Math.min(implicitWidth, parent.width - 52)
                        elide: Text.ElideRight
                        anchors.centerIn: parent
                        textFormat: Text.StyledText
                        text: listStop.modelData.label + "&nbsp;&nbsp;<font color='" + (listStop.on ? "#52525b" : "#6c6c75") + "'>" + library.countOf(listStop.modelData.value) + "</font>"
                        color: listStop.on ? Tv.bg : Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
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
            onOpened: (item) => Router.openSeries(item.entry, null)
        }

        Text {
            x: 120
            y: 420
            visible: library.task.done && library.cards.length === 0
            text: library.inMedia.length ? qsTr("Nothing in this list") : qsTr("Nothing saved here yet")
            color: Tv.textFaint
            font.family: Tv.sans
            font.pixelSize: 28
        }
    }

    TvSheet { id: sortSheet }
    function back() { if (sortSheet.visible) { sortSheet.close(); return true } return false }
}
