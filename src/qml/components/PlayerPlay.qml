import QtQuick
import Scancore

// Play and pause, one turning into the other; the spinner while it waits.
PlayerButton {
    id: button
    property bool playing: false
    property bool waiting: false
    tip: playing ? qsTr("Pause") : qsTr("Play")
    Repeater {
        model: ["play-filled", "pause-filled"]
        Icon {
            required property string modelData
            readonly property bool here: !button.waiting && (modelData === "pause-filled") === button.playing
            anchors.centerIn: parent
            // (A triangle's middle is not its box's.)
            anchors.horizontalCenterOffset: modelData === "play-filled" ? button.iconSize * 0.04 : 0
            name: modelData
            size: button.iconSize
            color: PlayerLook.text
            opacity: here ? 1 : 0
            scale: here ? (button.pressed ? 0.88 : 1) : 0.6
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutBack } }
        }
    }
    Spinner {
        anchors.centerIn: parent
        visible: button.waiting
        size: Math.round(button.iconSize * 0.9)
        color: PlayerLook.text
    }
}
