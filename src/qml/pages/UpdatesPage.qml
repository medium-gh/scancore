import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The chapters and episodes that turned up in the library, by the day they
// were found and then by series. A row opens its chapter; a series with
// several opens out to show them.
Item {
    id: page
    readonly property Flickable scroller: list
    readonly property var keeps: ["media"]
    property string media: ""
    property var task: Library.found()
    property var checkTask: null
    readonly property bool checking: !!checkTask && checkTask.loading

    // The rows change only when something was found (or a filter is picked):
    // read marks and downloads come through `marks`, so the list stays put.
    property var found: []
    property var marks: ({})
    property string digest: ""
    Connections {
        target: page.task
        function onFinished(result) {
            const marks = {}, keys = []
            for (const d of result) for (const s of d.series) for (const u of s.units) {
                marks[s.id + "\n" + u.key] = { read: u.read, downloaded: u.downloaded }
                keys.push(d.day, s.id, u.key, u.title)
            }
            page.marks = marks
            const now = keys.join("\n")
            if (now !== page.digest || !page.found.length) { page.found = result; page.digest = now }
        }
    }
    readonly property var days: found.map(d => ({ label: dayLabel(d.day), items: d.series.filter(s => !media || s.media === media).map(s => ({ day: d.day, series: s })) }))
        .filter(d => d.items.length > 0)
    readonly property var medias: ["comic", "novel", "anime"].filter(m => found.some(d => d.series.some(s => s.media === m)))

    property bool libraryStale: false
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; refresh.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.libraryStale = true }
    }
    Timer { id: refresh; interval: 200; onTriggered: page.task = Library.found() }
    Connections {
        target: page.checkTask
        function onFinished(result) {
            if (!(result.newUnits > 0)) Router.toast(qsTr("Everything is up to date"), "info")
        }
        function onFailed(error) { Router.toast(error, "error") }
    }

    property var opened: ({})
    function toggle(key) {
        const next = Object.assign({}, opened)
        if (next[key]) delete next[key]
        else next[key] = true
        opened = next
    }

    function dayLabel(iso) {
        const d = new Date(iso + "T12:00:00"), today = new Date()
        today.setHours(12, 0, 0, 0)
        const ago = Math.round((today - d) / 86400000)
        return ago <= 0 ? qsTr("Today") : ago === 1 ? qsTr("Yesterday") : ago < 7 ? Router.weekday(d) : Router.dayText(d)
    }
    function unitTitle(series, unit) {
        if (series.media === "anime") return Router.unitText(unit.title) || qsTr("Episode %1").arg(unit.number)
        return Router.unitText(unit.title) || qsTr("Chapter %1").arg(unit.number)
    }
    // "Chapters 28 to 31", or how many where they do not follow each other.
    function unitsTitle(series) {
        const n = series.units.map(u => Number(u.number)).sort((a, b) => a - b), anime = series.media === "anime"
        const runs = n.every((v, i) => v > 0 && v % 1 === 0 && (!i || v === n[i - 1] + 1)), last = n[n.length - 1]
        if (!runs) return (anime ? qsTr("%1 new episodes") : qsTr("%1 new chapters")).arg(n.length)
        return n.length === 2 ? (anime ? qsTr("Episodes %1 and %2") : qsTr("Chapters %1 and %2")).arg(n[0]).arg(last)
            : (anime ? qsTr("Episodes %1 to %2") : qsTr("Chapters %1 to %2")).arg(n[0]).arg(last)
    }
    function canDownload(series) { return series.media !== "anime" && !String(series.sourceUrl || "").startsWith("file:") && series.source !== "wtr-lab" }
    function download(series, units) {
        Downloads.enqueue(series, units)
        Router.toast(units.length === 1 ? qsTr("Downloading 1 chapter") : qsTr("Downloading %1 chapters").arg(units.length))
    }
    function open(series, unit) { Library.markSeen(series.id); Router.resume(series, unit.key) }

    // The same, swiped on a touch screen.
    component Swiped: SwipeActions {
        property Doings about
        inset: 0
        enabled: Theme.touch
        rightIcon: !about ? "" : about.read ? "eye-off" : "eye"
        leftIcon: about && page.canDownload(about.series) && about.wanted.length > 0 && about.under.length === 0 ? "download" : ""
        onRightDone: about.turnRead()
        onLeftDone: page.download(about.series, about.wanted)
    }
    // What can be done with a chapter, or with all of a series' new ones.
    component Doings: Row {
        id: doings
        property var series: ({})
        property var units: []
        property bool over: false
        readonly property bool read: units.length > 0 && units.every(u => (page.marks[series.id + "\n" + u.key] || u).read)
        readonly property var wanted: units.filter(u => !(page.marks[series.id + "\n" + u.key] || u).downloaded)
        readonly property var states: { App.dependOn(Downloads.revision); return page.canDownload(series) ? Downloads.states(series.id) : ({}) }
        readonly property var under: units.map(u => states[u.key]).filter(d => d && d.status !== "done")
        readonly property string readText: series.media === "anime" ? (read ? qsTr("Mark unwatched") : qsTr("Mark watched")) : read ? qsTr("Mark unread") : qsTr("Mark read")
        function turnRead() { Router.markUnits(series, units, !read) }
        function rows() {
            return [{ text: readText, icon: read ? "eye-off" : "eye", run: () => turnRead() },
                    page.canDownload(series) && wanted.length && !under.length ? { text: qsTr("Download"), icon: "download", run: () => page.download(series, wanted) } : undefined].filter(Boolean)
        }
        IconButton {
            visible: doings.over && !Theme.touch
            iconSize: 18
            iconName: doings.read ? "eye-off" : "eye"
            tip: doings.readText
            onClicked: doings.turnRead()
        }
        Item {
            visible: doings.under.some(d => d.status === "running")
            width: 40
            height: 40
            Spinner { anchors.centerIn: parent; size: 17 }
        }
        IconButton {
            readonly property bool failed: doings.under.some(d => d.status === "failed")
            readonly property bool waiting: doings.under.some(d => d.status === "queued")
            readonly property bool kept: doings.wanted.length === 0
            visible: page.canDownload(doings.series) && !doings.under.some(d => d.status === "running")
            iconSize: 19
            iconName: kept ? "check" : failed ? "triangle-alert" : waiting ? "clock" : "download"
            iconColor: kept ? Theme.text : failed ? Theme.danger : Theme.textMuted
            tip: kept ? qsTr("Downloaded") : qsTr("Download")
            enabled: !kept && !waiting
            onClicked: page.download(doings.series, doings.wanted)
        }
    }
    ActionMenu { id: menu }

    Arrive { id: comes }
    DayList {
        id: list
        days: page.days
        arrive: comes
        header: Column {
            width: list.width
            topPadding: Theme.compact ? 0 : 20
            TabHead {
                title: qsTr("Updates")
                showBack: true
                RoundButton {
                    visible: Library.unreadUpdates > 0
                    iconName: "check-check"
                    tip: qsTr("Clear updates")
                    onClicked: Library.markAllSeen()
                }
                RoundButton {
                    id: checkButton
                    iconName: "refresh-cw"
                    enabled: !page.checking
                    tip: page.checking ? qsTr("Checking…") : qsTr("Check for updates")
                    onClicked: page.checkTask = Library.checkUpdates()
                    RotationAnimator {
                        target: checkButton.contentItem
                        running: page.checking && !Motion.reduced
                        loops: Animation.Infinite
                        from: 0; to: 360; duration: 900
                        onRunningChanged: if (!running) checkButton.contentItem.rotation = 0
                    }
                }
            }
            Item { width: 1; height: 6 }
            PageWords {
                visible: page.medias.length > 1
                arrive: comes
                options: [{ value: "", label: qsTr("All") }, { value: "comic", label: qsTr("Comics") }, { value: "novel", label: qsTr("Novels") },
                          { value: "anime", label: qsTranslate("ShowsPage", "Shows") }].filter(o => !o.value || page.medias.indexOf(o.value) >= 0)
                value: page.media
                onPicked: value => page.media = value
            }
            Item { width: 1; height: Theme.compact ? 10 : 12 }
            StateView {
                width: list.width
                within: list
                task: page.found.length === 0 ? page.task : null
                empty: page.task && page.task.ok && page.days.length === 0
                emptyTitle: qsTr("Nothing new yet")
                emptyIcon: "bell"
                onRetry: page.task = Library.found()
            }
        }
        cell: Column {
            id: block
            readonly property var series: parent?.entry?.series ?? ({ units: [] })
            readonly property string key: (parent?.entry?.day ?? "") + series.id
            readonly property bool several: series.units.length > 1
            readonly property bool open: several && page.opened[key] === true
            // Its chapters are built once opened out, then kept.
            property bool built: false
            onOpenChanged: if (open) built = true
            Component.onCompleted: if (open) built = true

            Item {
                width: block.width
                height: line.height
                Swiped { id: itemSwipe; about: doings }
                DayLine {
                    id: line
                    width: parent.width
                    transform: Translate { x: itemSwipe.offset }
                    item: block.series
                    count: block.series.units.length
                    spent: doings.read
                    detail: block.several ? page.unitsTitle(block.series) : page.unitTitle(block.series, block.series.units[0] || ({}))
                    menuFor: (item, anchor, x, y) => menu.openAt(anchor, x, y, doings.rows().concat([null,
                        { text: qsTr("Details"), icon: "info", run: () => Router.openSeries(block.series, line.coverItem) },
                        { text: qsTr("More"), icon: "ellipsis", run: () => Qt.callLater(Router.seriesMenu, block.series, line, x, y) }]))
                    onOpened: block.several ? page.toggle(block.key) : page.open(block.series, block.series.units[0])
                    // The cover opens the series.
                    MouseArea {
                        parent: line.coverItem
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Router.openSeries(block.series, line.coverItem)
                        onPressAndHold: (mouse) => line.options(mouse.x, mouse.y)
                    }
                    Doings { id: doings; series: block.series; units: block.series.units; over: line.hovered }
                }
            }
            Item {
                width: block.width
                height: block.open ? units.height : 0
                visible: height > 0
                clip: true
                Behavior on height { enabled: !list.moving; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                Column {
                    id: units
                    width: parent.width
                    Repeater {
                        model: block.built ? block.series.units : []
                        AbstractButton {
                            id: unit
                            required property var modelData
                            width: units.width
                            height: Math.round(48 * Math.max(1, Theme.textScale))
                            hoverEnabled: !Theme.touch
                            focusPolicy: Qt.TabFocus
                            Accessible.name: page.unitTitle(block.series, modelData)
                            onClicked: page.open(block.series, modelData)
                            onPressAndHold: menu.openAt(unit, pressX, pressY, unitDoings.rows())
                            Swiped { id: unitSwipe; about: unitDoings }
                            background: Rectangle {
                                transform: Translate { x: unitSwipe.offset }
                                anchors.fill: parent
                                anchors.leftMargin: 44
                                anchors.rightMargin: -10
                                radius: Theme.radiusMd
                                color: unit.hovered || unit.pressed ? Theme.surface2 : "transparent"
                                border.width: unit.visualFocus ? 2 : 0
                                border.color: Theme.accent
                                Behavior on color { ColorAnimation { duration: Motion.fast } }
                            }
                            contentItem: Item {
                                transform: Translate { x: unitSwipe.offset }
                                Text {
                                    x: 56
                                    width: unitDoings.x - x - 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: page.unitTitle(block.series, unit.modelData)
                                    textFormat: Text.PlainText
                                    color: unitDoings.read ? Theme.textFaint : Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd
                                    elide: Text.ElideRight
                                }
                                Doings {
                                    id: unitDoings
                                    anchors.right: parent.right
                                    anchors.rightMargin: -12
                                    anchors.verticalCenter: parent.verticalCenter
                                    series: block.series
                                    units: [unit.modelData]
                                    over: unit.hovered
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    BackToTop { flick: list }
    PullLine {
        flick: list
        any: true
        busy: page.checking
        onPulled: if (!page.checking) page.checkTask = Library.checkUpdates()
    }
}
