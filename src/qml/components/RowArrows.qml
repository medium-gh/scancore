import QtQuick
import Scancore

// A row's way on for a mouse: an arrow over each edge with more behind it,
// while the pointer is on the row.
Item {
    id: arrows
    property Flickable row
    // What the arrows stand in the middle of (the covers, not their titles).
    property real middle: height / 2
    // How far one press goes: whole cards, as many as show.
    property real stride: 0
    anchors.fill: parent
    z: 3

    readonly property real start: row ? row.originX - row.leftMargin : 0
    readonly property real finish: row ? row.originX + row.contentWidth + row.rightMargin - row.width : 0
    function go(way) {
        const step = stride > 0 ? Math.max(1, Math.floor((row.width - row.leftMargin - row.rightMargin + 1) / stride)) * stride : row.width * 0.8
        const from = glide.running ? glide.to : row.contentX
        glide.to = Math.max(start, Math.min(finish, from + way * step))
        glide.restart()
    }
    NumberAnimation {
        id: glide
        target: arrows.row
        property: "contentX"
        duration: Motion.page
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasized
    }
    HoverHandler { id: over }

    component Arrow: IconButton {
        property bool wanted
        diameter: 40
        iconSize: 20
        y: Math.round(arrows.middle - height / 2)
        iconColor: Theme.text
        focusPolicy: Qt.NoFocus
        opacity: wanted && over.hovered ? 1 : 0
        visible: opacity > 0
        scale: wanted && over.hovered ? 1 : 0.9
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
        background: Rectangle {
            radius: Theme.pill(height)
            color: parent.hovered ? Theme.palette.surface3 : Theme.palette.surface2
            border.width: 1
            border.color: Theme.borderStrong
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
    }
    Arrow {
        x: Theme.gutter - 20
        wanted: !!arrows.row && arrows.row.contentX > arrows.start + 2
        iconName: "chevron-left"
        onClicked: arrows.go(-1)
    }
    Arrow {
        x: arrows.width - Theme.gutter - 20
        wanted: !!arrows.row && arrows.row.contentX < arrows.finish - 2
        iconName: "chevron-right"
        onClicked: arrows.go(1)
    }
}
