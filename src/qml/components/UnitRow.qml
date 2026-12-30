import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One chapter in a list: its name over what is known of it, how far it was
// read, and its download.
AbstractButton {
    id: row
    property string thumbnail: ""
    property var unit: ({})
    property string of: ""            // the series' name
    property var progress: null        // {percent, completed}
    property var download: null        // {status, done, total}
    // The one reading goes on with, and where in it.
    property bool current: false
    property string place: ""
    property bool selecting: false
    property bool selected: false
    property bool canDownload: true
    property bool bookmarked: false
    property var sourceGap: null
    // One cell of the chapter grid: a tile, with only the download state at
    // its end (read and download stay in the long-press menu).
    property bool cell: false
    // Its words' distance from its edges.
    property real sides: Theme.gutter
    // One of two columns: a line under it keeps them apart.
    property bool lined: false
    signal toggleRead()
    signal requestDownload()
    signal manageDownload()
    signal stopDownload()
    // A right click or a long press: more actions, at (x, y) in the row.
    signal menuRequested(real x, real y)
    // The same while picking: everything up to this one.
    signal rangeRequested()
    // Swiped on a touch screen: right marks it, left downloads it (or
    // bookmarks one that is on the device already).
    signal swipedRead()
    signal bookmarkRequested()
    property Item swiper: null
    readonly property real slid: swiper ? swiper.offset : 0
    Loader {
        active: Theme.touch && !row.cell
        anchors.fill: parent
        z: -2
        onLoaded: row.swiper = item
        sourceComponent: SwipeActions {
            parent: row
            inset: Math.max(0, row.sides - 8)
            enabled: !row.selecting
            rightIcon: row.done ? "eye-off" : "eye"
            leftIcon: !row.canDownload ? (row.bookmarked ? "bookmark-check" : "bookmark-plus")
                    : row.download?.status === "done" ? "trash" : row.download?.status === "running" || row.download?.status === "queued" ? "" : "download"
            onRightDone: row.swipedRead()
            onLeftDone: !row.canDownload ? row.bookmarkRequested() : row.download?.status === "done" ? row.manageDownload() : row.requestDownload()
        }
    }

    readonly property bool done: progress ? progress.completed === true : false
    readonly property real percent: progress ? (progress.percent || 0) : 0
    readonly property var said: Router.chapterName(unit, of)
    readonly property real edge: cell ? 14 : sides

    // Titles may take two lines.
    implicitHeight: Math.max(cell || lined ? 56 : 60, info.implicitHeight + 18)
    height: implicitHeight
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: (Router.unitText(unit.title) || said.name) + (done ? ", " + qsTr("Read") : "")
    onPressAndHold: selecting ? rangeRequested() : menuRequested(width / 2, height / 2)

    TapHandler {
        acceptedButtons: Qt.RightButton
        // Mice only: touch taps ignore acceptedButtons (a tap would open it).
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => { if (row.selecting) row.rangeRequested(); else row.menuRequested(point.position.x, point.position.y) }
    }

    background: Item {
        transform: Translate { x: row.slid }
        Rectangle {
            x: row.cell ? 3 : row.lined ? -12 : row.sides - 12
            y: row.cell ? 3 : 0
            width: row.width - 2 * x
            height: row.height - 2 * y
            radius: Theme.radiusMd
            color: row.selected ? Theme.alpha(Theme.accent, 0.14)
                 : row.pressed ? Theme.alpha(Theme.text, 0.08)
                 : row.hovered && !App.mobile ? Theme.alpha(Theme.text, row.cell ? 0.07 : 0.04)
                 : row.cell ? Theme.alpha(Theme.text, row.current ? 0.09 : 0.035) : "transparent"
            border.width: row.visualFocus ? 2 : 0
            border.color: Theme.accent
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        Rectangle {
            visible: row.lined
            anchors.bottom: parent.bottom
            width: parent.width
            height: 1
            color: Theme.mix(Theme.base, Theme.border, 0.7)
        }
    }

    contentItem: Item {
        transform: Translate { x: row.slid }
        Rectangle {
            visible: row.selecting
            x: row.edge
            anchors.verticalCenter: parent.verticalCenter
            width: 22
            height: 22
            radius: Theme.pill(22)
            color: row.selected ? Theme.accent : "transparent"
            border.width: row.selected ? 0 : 1.5
            border.color: Theme.borderStrong
            Icon {
                anchors.centerIn: parent
                visible: row.selected
                name: "check"
                size: 13
                color: Theme.accentInk
            }
        }

        Image {
            id: thumb
            visible: !!row.thumbnail && !row.cell && !row.selecting && row.width >= 320
            x: row.edge
            anchors.verticalCenter: parent.verticalCenter
            width: 46
            height: Math.min(44, parent.height - 8)
            asynchronous: true
            sourceSize.width: 120
            source: visible ? row.thumbnail : ""
            fillMode: Image.PreserveAspectCrop
            clip: true
        }
        Column {
            id: info
            x: row.edge + (row.selecting ? 36 : thumb.visible ? 58 : 0)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - (trailing.width > 0 ? trailing.width + 12 : 0) - trailing.anchors.rightMargin
            spacing: row.lined || row.cell ? 1 : 2
            Behavior on x { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
            Text {
                visible: !!row.sourceGap
                width: parent.width
                text: !row.sourceGap ? "" : row.sourceGap.count === 1
                    ? qsTr("Ch. %1 missing from source").arg(row.sourceGap.from)
                    : qsTr("%1 missing from source (Ch. %2–%3)").arg(row.sourceGap.count).arg(row.sourceGap.from).arg(row.sourceGap.to)
                color: Theme.warning
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Text {
                id: title
                width: parent.width
                leftPadding: row.bookmarked ? 20 : 0
                textFormat: Text.StyledText
                // The number quieter than the name.
                text: (row.said.number ? (row.done ? row.said.number : "<font color=\"" + Theme.textFaint + "\">" + row.said.number + "</font>") + "&nbsp;&nbsp;" : "")
                    + (row.said.name || qsTr("Chapter")).replace(/&/g, "&amp;").replace(/</g, "&lt;")
                color: row.done ? Theme.textFaint : Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Math.round((row.lined || row.cell ? 14 : 15) * Theme.textScale)
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                Icon {
                    visible: row.bookmarked
                    y: (title.font.pixelSize * 1.3 - height) / 2
                    name: "bookmark"
                    size: 14
                    color: row.done ? Theme.textFaint : Theme.accent
                }
            }
            Text {
                visible: text.length > 0
                width: parent.width
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: {
                    const parts = []
                    if (row.place) parts.push(row.place)
                    // Taken down by the source; kept as it is downloaded or bookmarked here.
                    if (row.unit.removed) parts.push(qsTr("Removed from source"))
                    if (row.unit.released) parts.push(Router.ago(row.unit.released))
                    if (row.said.volume) parts.push(qsTr("Vol. %1").arg(row.said.volume))
                    if (row.unit.supplemental && row.unit.sourceLabel) parts.push(row.unit.sourceLabel)
                    if (row.unit.scanlator) parts.push(row.unit.scanlator)
                    return parts.join(" · ")
                }
                color: row.done ? Theme.textFaint : Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }

        Row {
            id: trailing
            anchors.right: parent.right
            anchors.rightMargin: row.cell ? 6 : Math.max(0, row.sides - 12)
            anchors.verticalCenter: parent.verticalCenter
            // How far it was read.
            Item {
                visible: !row.done && row.percent > 0.01
                width: (row.cell ? 36 : 56) + (loader.visible ? row.cell ? 6 : 12 : 6)
                height: 3
                anchors.verticalCenter: parent.verticalCenter
                Rectangle {
                    width: row.cell ? 36 : 56
                    height: 3
                    radius: 1.5
                    color: Theme.surface3
                    Rectangle { width: Math.max(3, parent.width * Math.min(1, row.percent)); height: 3; radius: 1.5; color: Theme.accent }
                }
            }
            // With a mouse: read or not, without opening it.
            IconButton {
                visible: !row.cell && !row.selecting && !Theme.touch && row.hovered
                diameter: 36
                iconName: row.done ? "eye-off" : "eye"
                iconSize: 18
                iconColor: Theme.textMuted
                tip: row.done ? qsTr("Mark unread") : qsTr("Mark read")
                anchors.verticalCenter: parent.verticalCenter
                onClicked: row.toggleRead()
            }
            IconButton {
                visible: row.canDownload && !row.selecting && !row.cell
                    && !!row.download && row.download.status === "queued" && row.download.id > 0
                diameter: row.lined ? 36 : 40
                iconSize: 17
                iconName: "arrow-up"
                iconColor: Theme.textMuted
                tip: qsTr("Download next")
                Accessible.name: qsTr("Download next")
                anchors.verticalCenter: parent.verticalCenter
                onClicked: {
                    Downloads.downloadNext(row.download.id)
                    Router.toast(qsTr("Moved to front of queue"))
                }
            }
            IconButton {
                id: loader
                objectName: "chapterDownload"
                readonly property string at: row.download ? row.download.status : ""
                visible: row.canDownload && !row.selecting && (at !== "" || !row.cell)
                diameter: row.cell ? 34 : row.lined ? 40 : 44
                iconSize: row.cell || row.lined ? 18 : 19
                iconName: at === "" ? "download" : at === "done" ? "circle-check" : at === "failed" ? "triangle-alert" : at === "running" ? "" : "clock"
                iconColor: at === "failed" ? Theme.danger : Theme.textFaint
                anchors.verticalCenter: parent.verticalCenter
                tip: at === "" ? qsTr("Download") : at === "done" ? qsTr("Downloaded · manage download")
                   : at === "failed" ? qsTr("Download failed · click to retry") : at === "running" ? qsTr("Downloading: stop") : qsTr("Waiting: stop")
                onClicked: at === "done" ? row.manageDownload() : at === "" || at === "failed" ? row.requestDownload() : row.stopDownload()
                onPressAndHold: if (at === "done") row.manageDownload()
                // Built only while it downloads (a list has hundreds of rows).
                Loader {
                    anchors.centerIn: parent
                    active: loader.at === "running"
                    sourceComponent: Item {
                        width: 20
                        height: 20
                        Spinner { anchors.centerIn: parent; size: 18; color: Theme.textMuted }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 21
                            text: row.download && row.download.total > 0 ? row.download.done + "/" + row.download.total : ""
                            color: Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: 9
                        }
                    }
                }
            }
        }
    }
}
