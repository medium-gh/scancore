import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A page's round button, as the heads of the tabs have them: what it is for,
// and at its corner how many of it are on (below 0: only a dot).
IconButton {
    id: button
    property int count: 0
    // On a picture: dark in every theme.
    property bool over: false
    diameter: 44
    iconSize: 20
    filled: true
    iconColor: over ? "#f2f2f3" : Theme.text
    background: Rectangle {
        radius: Theme.pill(height)
        GlassControl { visible: Theme.glass; radius: parent.radius; pressed: button.pressed; hovered: button.hovered }
        color: Theme.glass ? "transparent"
            : button.over ? (button.hovered || button.active ? "#c026262a" : "#9e0c0c0d")
            : button.hovered || button.active ? Theme.surface3 : Theme.surface2
        border.width: button.visualFocus ? 2 : 0
        border.color: button.over ? "#f2f2f3" : Theme.accent
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    Loader {
        active: button.count !== 0
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: button.count > 0 ? -2 : 3
        sourceComponent: Rectangle {
            width: button.count > 0 ? Math.max(20, amount.implicitWidth + 10) : 9
            height: button.count > 0 ? 20 : 9
            radius: height / 2
            color: Theme.accent
            border.width: 2
            border.color: button.over ? "#151517" : Theme.palette.bg
            Text {
                id: amount
                anchors.centerIn: parent
                visible: button.count > 0
                text: button.count
                color: Theme.accentInk
                font.family: Theme.fontSans
                font.pixelSize: 11
                font.weight: Font.Bold
            }
        }
    }
}
