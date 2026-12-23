import QtQuick
import Scancore

// A small box, ticked or not; `some` when only part of what it stands for is.
Rectangle {
    id: box
    property bool on: false
    property bool some: false
    readonly property bool full: on || some
    width: 19
    height: 19
    radius: 6
    color: full ? Theme.accent : "transparent"
    border.width: full ? 0 : 1.5
    border.color: Theme.textFaint
    Behavior on color { ColorAnimation { duration: Motion.ms(Motion.fast) } }
    Icon {
        anchors.centerIn: parent
        name: "check"
        size: 13
        color: Theme.accentInk
        opacity: box.on ? 1 : 0
        scale: box.on ? 1 : 0.4
        Behavior on scale { NumberAnimation { duration: Motion.ms(Motion.normal); easing.type: Easing.OutBack; easing.overshoot: 2 } }
        Behavior on opacity { NumberAnimation { duration: Motion.ms(Motion.fast) } }
    }
    Rectangle {
        anchors.centerIn: parent
        visible: box.some
        width: 9
        height: 2
        radius: 1
        color: Theme.accentInk
    }
}
