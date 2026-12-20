import QtQuick
import Scancore

// The focus on the TV: a ring a little way out from the shape, with the
// background's colour between the two so it reads over any picture.
Item {
    id: ring
    property real radius: 16
    property bool on: false
    property color gap: Tv.bg
    // How far out: the gap, then the ring.
    property real gapWidth: 6
    property real ringWidth: 4
    anchors.fill: parent
    anchors.margins: -(gapWidth + ringWidth)
    opacity: on ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: ring.on ? Tv.quick : Tv.ms(100); easing.type: Easing.OutCubic } }

    Rectangle {
        anchors.fill: parent
        radius: ring.radius + ring.gapWidth + ring.ringWidth
        color: "transparent"
        border.width: ring.ringWidth
        border.color: Tv.focus
        antialiasing: true
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: ring.ringWidth
        radius: ring.radius + ring.gapWidth
        color: "transparent"
        border.width: ring.gapWidth
        border.color: ring.gap
        antialiasing: true
    }
}
