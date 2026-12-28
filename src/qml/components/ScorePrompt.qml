import QtQuick
import Scancore

// A show is over: what it was worth, from 1 to 10 (WatchPage.askScore).
Item {
    id: prompt
    required property var watch
    property bool offered: watch.askScore
    property real room: 400
    width: Math.min(400, room)
    height: 104
    property real there: offered ? 1 : 0
    Behavior on there { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
    visible: there > 0.01
    enabled: offered
    opacity: there
    transform: Translate { x: (1 - prompt.there) * 18 }

    Rectangle {
        anchors.fill: parent
        radius: PlayerLook.radius
        color: PlayerLook.ink
        border.width: 1
        border.color: PlayerLook.line
    }
    // (Nothing under it is pressed.)
    MouseArea { anchors.fill: parent; hoverEnabled: true }
    Text {
        x: 16
        y: 8
        width: parent.width - 16 - 48
        height: 36
        verticalAlignment: Text.AlignVCenter
        text: qsTr("How was it?")
        color: PlayerLook.text
        elide: Text.ElideRight
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        font.weight: Font.DemiBold
    }
    PlayerButton {
        anchors.right: parent.right
        anchors.rightMargin: 8
        y: 8
        diameter: 36
        iconSize: 18
        iconName: "x"
        tip: qsTr("Not now")
        onClicked: prompt.watch.dropScore()
    }
    ScoreRow {
        x: 12
        y: 50
        width: parent.width - 24
        height: 42
        ink: PlayerLook.text
        cell: PlayerLook.wash
        wash: PlayerLook.held
        onPicked: (score) => prompt.watch.giveScore(score)
    }
}
