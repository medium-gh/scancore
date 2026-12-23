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
    property var days: []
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
            if (now !== page.digest || !page.days.length) { page.days = result; page.digest = now }
        }
    }
    readonly property var rows: {
        const out = []
        for (const d of days) {
            const series = d.series.filter(s => !media || s.media === media)
            if (series.length) out.push({ day: d.day })
            for (const s of series) out.push({ day: d.day, series: s })
        }
        return out
    }
    readonly property var medias: ["comic", "novel", "anime"].filter(m => days.some(d => d.series.some(s => s.media === m)))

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
        return ago <= 0 ? qsTr("Today") : ago === 1 ? qsTr("Yesterday") : ago < 7 ? Qt.formatDate(d, "dddd") : Qt.formatDate(d, "d MMMM")
    }
    function unitTitle(series, unit) {
        if (series.media === "anime") return unit.title || qsTr("Episode %1").arg(unit.number)
        return unit.title || qsTr("Chapter %1").arg(unit.number)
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
        rightIcon: !about ? "" : about.read ? "eye-off" : "eye"
        leftIcon: about && page.canDownload(about.series) && about.wanted.length > 0 && about.under.length === 0 ? "download" : ""
        onRightDone: Router.markUnits(about.series, about.units, !about.read)
        onLeftDone: page.download(about.series, about.wanted)
    }
    // What can be done with a chapter, or with all of a series' new ones.
    component Doings: Row {
        id: doings
        property var series: ({})
        property var units: []
        property bool shown: true
        readonly property bool read: units.length > 0 && units.every(u => (page.marks[series.id + "\n" + u.key] || u).read)
        readonly property var wanted: units.filter(u => !(page.marks[series.id + "\n" + u.key] || u).downloaded)
        readonly property var states: { App.dependOn(Downloads.revision); return page.canDownload(series) ? Downloads.states(series.id) : ({}) }
        readonly property var under: units.map(u => states[u.key]).filter(d => d && d.status !== "done")
        spacing: 2
        opacity: shown || under.length > 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        Item {
            visible: doings.under.some(d => d.status === "running")
            width: 34
            height: 34
            Spinner { anchors.centerIn: parent; size: 16 }
        }
        IconButton {
            readonly property bool failed: doings.under.some(d => d.status === "failed")
            readonly property bool waiting: doings.under.some(d => d.status === "queued")
            visible: page.canDownload(doings.series) && !doings.under.some(d => d.status === "running")
            iconSize: 16
            iconName: doings.wanted.length === 0 ? "check" : failed ? "triangle-alert" : waiting ? "clock" : "download"
            iconColor: doings.wanted.length === 0 ? Theme.success : failed ? Theme.danger : Theme.textMuted
            tip: doings.wanted.length === 0 ? qsTr("Downloaded") : qsTr("Download")
            enabled: doings.wanted.length > 0 && !waiting
            onClicked: page.download(doings.series, doings.wanted)
        }
        IconButton {
            iconSize: 16
            iconName: doings.read ? "eye-off" : "eye"
            tip: doings.series.media === "anime" ? (doings.read ? qsTr("Mark unwatched") : qsTr("Mark watched"))
                                                 : (doings.read ? qsTr("Mark unread") : qsTr("Mark read"))
            onClicked: Router.markUnits(doings.series, doings.units, !doings.read)
        }
    }

    ListView {
        id: list
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        WheelScroll {}
        anchors.fill: parent
        model: page.rows
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        bottomMargin: 40 + GlassScene.clearance
        Component.onCompleted: GlassScene.track(list)
        ScrollBar.vertical: ScScrollBar {}
        // As in History: at the very top until the reader scrolls.
        property bool touched: false
        onMovementStarted: touched = true
        onModelChanged: if (!touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })

        header: Column {
            width: list.width
            spacing: 14
            onHeightChanged: if (!list.touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
            PageHeader {
                title: qsTr("Updates")
                showBack: true
                keepBeside: Theme.compact
                IconButton {
                    visible: Library.unreadUpdates > 0
                    iconName: "check-check"
                    tip: qsTr("Clear updates")
                    Accessible.name: tip
                    onClicked: Library.markAllSeen()
                }
                IconButton {
                    id: checkButton
                    iconName: "refresh-cw"
                    enabled: !page.checking
                    tip: page.checking ? qsTr("Checking…") : qsTr("Check for updates")
                    Accessible.name: tip
                    onClicked: page.checkTask = Library.checkUpdates()
                    RotationAnimator on rotation {
                        running: page.checking && !Motion.reduced
                        loops: Animation.Infinite
                        from: 0; to: 360; duration: 900
                        onRunningChanged: if (!running) checkButton.rotation = 0
                    }
                }
            }
            Segmented {
                visible: page.medias.length > 1
                x: Theme.gutter
                width: Theme.compact ? parent.width - 2 * Theme.gutter : implicitWidth
                fill: Theme.compact
                options: [{ value: "", label: qsTr("All") }, { value: "comic", label: qsTr("Comics") }, { value: "novel", label: qsTr("Novels") },
                          { value: "anime", label: qsTranslate("ShowsPage", "Shows") }].filter(o => !o.value || page.medias.indexOf(o.value) >= 0)
                value: page.media
                onPicked: (v) => page.media = v
            }
            StateView {
                width: list.width
                height: visible ? 300 : 0
                task: page.days.length === 0 ? page.task : null
                empty: page.task && page.task.ok && page.rows.length === 0
                emptyTitle: qsTr("Nothing new yet")
                emptyIcon: "bell"
                onRetry: page.task = Library.found()
            }
        }

        delegate: Loader {
            required property var modelData
            width: list.width
            sourceComponent: modelData.series ? seriesRow : dayRow
        }

        Component {
            id: dayRow
            Item {
                height: 40
                Text {
                    x: Theme.gutter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    text: parent.parent ? page.dayLabel(parent.parent.modelData.day) : ""
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                }
            }
        }

        Component {
            id: seriesRow
            Column {
                id: block
                readonly property var series: parent ? parent.modelData.series : ({ units: [] })
                readonly property string key: parent ? parent.modelData.day + series.id : ""
                readonly property bool several: series.units.length > 1
                readonly property bool open: several && page.opened[key] === true
                // Its chapters are built once opened out, then kept.
                property bool built: false
                onOpenChanged: if (open) built = true
                Component.onCompleted: if (open) built = true

                AbstractButton {
                    id: item
                    width: block.width
                    height: 76
                    hoverEnabled: true
                    onClicked: block.several ? page.toggle(block.key) : page.open(block.series, block.series.units[0])
                    onPressAndHold: Router.seriesMenu(block.series, item, item.width / 2, item.height / 2)
                    TapHandler {
                        acceptedButtons: Qt.RightButton
                        // Mice only: touch taps ignore acceptedButtons (a tap would open it).
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        onTapped: (point) => Router.seriesMenu(block.series, item, point.position.x, point.position.y)
                    }
                    Swiped { id: itemSwipe; enabled: Theme.touch; about: doings }
                    background: Rectangle {
                        transform: Translate { x: itemSwipe.offset }
                        x: Theme.gutter - 12
                        width: item.width - 2 * Theme.gutter + 24
                        radius: Theme.radiusLg
                        color: item.hovered ? Theme.surface2 : "transparent"
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                    }
                    contentItem: Item {
                        transform: Translate { x: itemSwipe.offset }
                        Cover {
                            id: cover
                            x: Theme.gutter
                            anchors.verticalCenter: parent.verticalCenter
                            width: 42
                            height: 60
                            radius: 7
                            source: block.series.cover || ""
                            title: block.series.title || ""
                            // The cover opens the series.
                            TapHandler { onTapped: Router.openSeries(block.series, cover) }
                        }
                        Column {
                            anchors.left: cover.right
                            anchors.leftMargin: 16
                            anchors.right: doings.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text {
                                width: parent.width
                                text: block.series.title || ""
                                color: doings.read ? Theme.textFaint : Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Row {
                                width: parent.width
                                spacing: 6
                                Text {
                                    width: Math.min(implicitWidth, parent.width - (more.visible ? 20 : 0))
                                    text: !block.several ? page.unitTitle(block.series, block.series.units[0] || ({}))
                                        : block.series.media === "anime" ? qsTr("%1 new episodes").arg(block.series.units.length)
                                        : qsTr("%1 new chapters").arg(block.series.units.length)
                                    color: doings.read ? Theme.textFaint : Theme.textMuted
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textSm
                                    elide: Text.ElideRight
                                }
                                Icon {
                                    id: more
                                    visible: block.several
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "chevron-down"
                                    size: 14
                                    color: Theme.textMuted
                                    rotation: block.open ? 180 : 0
                                    Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                                }
                            }
                        }
                        Doings {
                            id: doings
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.gutter - 6
                            anchors.verticalCenter: parent.verticalCenter
                            series: block.series
                            units: block.series.units
                            shown: item.hovered || Theme.touch
                        }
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
                                id: line
                                required property var modelData
                                width: units.width
                                height: 48
                                hoverEnabled: true
                                onClicked: page.open(block.series, modelData)
                                Swiped { id: lineSwipe; enabled: Theme.touch; about: lineDoings }
                                background: Rectangle {
                                    transform: Translate { x: lineSwipe.offset }
                                    x: Theme.gutter + 46
                                    width: line.width - x - Theme.gutter + 12
                                    radius: Theme.radiusMd
                                    color: line.hovered ? Theme.surface2 : "transparent"
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                }
                                contentItem: Item {
                                    transform: Translate { x: lineSwipe.offset }
                                    Text {
                                        x: Theme.gutter + 58
                                        width: lineDoings.x - x - 12
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: page.unitTitle(block.series, line.modelData)
                                        color: lineDoings.read ? Theme.textFaint : Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.textMd
                                        elide: Text.ElideRight
                                    }
                                    Doings {
                                        id: lineDoings
                                        anchors.right: parent.right
                                        anchors.rightMargin: Theme.gutter - 6
                                        anchors.verticalCenter: parent.verticalCenter
                                        series: block.series
                                        units: [line.modelData]
                                        shown: line.hovered || Theme.touch
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    BackToTop { flick: list }
}
