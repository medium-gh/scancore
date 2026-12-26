import QtQuick
import Scancore

// Twenty seconds back or on in the audiobook: the arrow turns the way it goes.
IconButton {
    id: jump
    property bool ahead: false
    readonly property int by: ahead ? 20 : -20
    iconName: ahead ? "rotate-cw" : "rotate-ccw"
    tip: ahead ? qsTr("Forward 20 seconds") : qsTr("Back 20 seconds")
    onClicked: { turn.restart(); Audiobooks.jump(by) }
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: jump.iconSize > 26 ? 1 : 0.5
        text: "20"
        color: jump.iconColor
        font.family: Theme.fontSans
        font.pixelSize: Math.max(8, Math.round(jump.iconSize * 0.32))
        font.weight: Font.Bold
    }
    SequentialAnimation {
        id: turn
        NumberAnimation { target: jump.contentItem; property: "rotation"; to: jump.ahead ? 50 : -50; duration: Motion.fast; easing.type: Easing.OutCubic }
        NumberAnimation { target: jump.contentItem; property: "rotation"; to: 0; duration: Motion.slow; easing.type: Easing.OutBack }
    }
}
