import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One chapter or episode in a details list.
AbstractButton {
    id: row
    property string thumbnail: ""
    property var unit: ({})
    property var progress: null        // {percent, completed}
    property var download: null        // {status, done, total}
    property bool current: false
    property bool selecting: false
    property bool selected: false
    property bool canDownload: true
    property bool bookmarked: false
    property var sourceGap: null
    // One cell of the chapter grid: a tile, with only the download state at
    // its end (read and download stay in the long-press menu).
    property bool cell: false
    signal toggleRead()
    signal requestDownload()
    signal manageDownload()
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

    // Titles may take two lines.
    implicitHeight: Math.max(cell ? 58 : 54, info.implicitHeight + 18)
    height: implicitHeight
    hoverEnabled: true
    onPressAndHold: selecting ? rangeRequested() : menuRequested(width / 2, height / 2)

    TapHandler {
        acceptedButtons: Qt.RightButton
        // Mice only: touch taps ignore acceptedButtons (a tap would open it).
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => { if (row.selecting) row.rangeRequested(); else row.menuRequested(point.position.x, point.position.y) }
    }

    background: Rectangle {
        x: row.cell ? 3 : Theme.gutter - 12
        y: row.cell ? 3 : 0
        width: row.cell ? row.width - 6 : row.width - 2 * Theme.gutter + 24
        height: row.cell ? row.height - 6 : row.height
        transform: Translate { x: row.slid }
        radius: Theme.radiusMd
        color: row.selected ? Theme.alpha(Theme.accent, 0.14)
             : row.current ? Theme.alpha(Theme.text, 0.08)
             : row.hovered ? Theme.alpha(Theme.text, row.cell ? 0.07 : 0.04)
             : row.cell ? Theme.alpha(Theme.text, 0.035) : "transparent"
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }

    contentItem: Item {
        transform: Translate { x: row.slid }
        Rectangle {
            visible: row.selecting
            x: row.cell ? 12 : Theme.gutter
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            radius: 5
            color: row.selected ? Theme.accent : "transparent"
            border.width: row.selected ? 0 : 1.5
            border.color: Theme.borderStrong
            Icon {
                anchors.centerIn: parent
                visible: row.selected
                name: "check"
                size: 12
                color: Theme.accentInk
            }
        }

        Image {
            id: thumb
            visible: !!row.thumbnail && !row.cell && !row.selecting && row.width >= 320
            x: Theme.gutter
            anchors.verticalCenter: parent.verticalCenter
            width: 46
            height: Math.min(42, parent.height - 6)
            asynchronous: true
            sourceSize.width: 120
            source: visible ? row.thumbnail : ""
            fillMode: Image.PreserveAspectCrop
            clip: true
        }
        Column {
            id: info
            x: (row.cell ? 12 : Theme.gutter) + (row.selecting ? 32 : thumb.visible ? 56 : 0)
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x - (row.cell ? 8 : Theme.gutter) - trailing.width - (trailing.width > 0 ? 12 : 0)
            spacing: 3
            Behavior on x { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
            Text {
                visible: !!row.sourceGap
                width: parent.width
                text: !row.sourceGap ? "" : row.sourceGap.count === 1
                    ? qsTr("Ch. %1 missing from source").arg(row.sourceGap.from)
                    : qsTr("%1 missing from source (Ch. %2–%3)").arg(row.sourceGap.count).arg(row.sourceGap.from).arg(row.sourceGap.to)
                color: Theme.accent
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                leftPadding: row.bookmarked ? 20 : 0
                text: row.unit.title || (qsTr("Chapter ") + (row.unit.number || ""))
                color: row.done ? Theme.textFaint : Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: row.current ? Font.DemiBold : Font.Normal
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                Icon {
                    visible: row.bookmarked
                    y: (parent.font.pixelSize * 1.25 - height) / 2
                    name: "bookmark"
                    size: 14
                    color: Theme.accent
                }
            }
            Row {
                spacing: 8
                visible: subtitle.text.length > 0 || progressBar.visible
                Rectangle {
                    id: progressBar
                    visible: !row.done && row.percent > 0.01
                    width: 60
                    height: 3
                    radius: 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.surface3
                    Rectangle {
                        width: parent.width * row.percent
                        height: parent.height
                        radius: 2
                        color: Theme.accent
                    }
                }
                Text {
                    id: subtitle
                    width: Math.min(implicitWidth, info.width - (progressBar.visible ? 68 : 0))
                    elide: Text.ElideRight
                    text: {
                        const parts = []
                        // Taken down by the source; kept as it is downloaded or bookmarked here.
                        if (row.unit.removed) parts.push(qsTr("Removed from source"))
                        if (row.unit.released) parts.push(App.relativeTime(row.unit.released))
                        if (row.unit.supplemental && row.unit.sourceLabel) parts.push(row.unit.sourceLabel)
                        if (row.unit.scanlator) parts.push(row.unit.scanlator)
                        if (row.done) parts.push(qsTr("Read"))
                        return parts.join(" · ")
                    }
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs + 1
                }
            }
        }

        Row {
            id: trailing
            anchors.right: parent.right
            anchors.rightMargin: row.cell ? 4 : Theme.gutter - 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2

            // Built only while it downloads (a list has hundreds of rows).
            Loader {
                active: row.download !== null && row.download.status === "running"
                visible: active
                sourceComponent: Item {
                    width: 34
                    height: 34
                    Spinner { anchors.centerIn: parent; size: 16 }
                    Text {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: 16
                        text: row.download ? row.download.done + "/" + row.download.total : ""
                        color: Theme.textFaint
                        font.pixelSize: 9
                    }
                }
            }
            IconButton {
                objectName: "chapterDownload"
                visible: row.canDownload && (row.cell ? row.download !== null : (row.hovered || Theme.touch || row.download !== null))
                         && !(row.download && row.download.status === "running")
                iconName: row.download && row.download.status === "done" ? "check"
                        : row.download && row.download.status === "failed" ? "triangle-alert"
                        : row.download && row.download.status === "queued" ? "clock" : "download"
                iconColor: row.download && row.download.status === "done" ? Theme.success
                         : row.download && row.download.status === "failed" ? Theme.danger : Theme.textMuted
                iconSize: 16
                tip: row.download && row.download.status === "done" ? qsTr("Downloaded · manage download")
                   : row.download && row.download.status === "failed" ? qsTr("Download failed · click to retry") : qsTr("Download")
                onClicked: row.download?.status === "done" ? row.manageDownload() : row.requestDownload()
                onPressAndHold: if (row.download?.status === "done") row.manageDownload()
            }
            IconButton {
                visible: !row.cell && (row.hovered || Theme.touch)
                iconName: row.done ? "eye-off" : "eye"
                iconSize: 16
                tip: row.done ? qsTr("Mark unread") : qsTr("Mark read")
                onClicked: row.toggleRead()
            }
        }
    }
}
