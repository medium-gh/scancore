import QtQuick
import Scancore

// A button over the picture: a plain white sign, lit under a pointer.
IconButton {
    id: button
    diameter: 38
    iconSize: 20
    iconColor: PlayerLook.text
    background: Rectangle {
        radius: width / 2
        color: button.pressed ? PlayerLook.held : button.active || (button.hovered && !App.mobile) ? PlayerLook.wash : "transparent"
        border.width: button.visualFocus ? 2 : 0
        border.color: PlayerLook.text
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
}
