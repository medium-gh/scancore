import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One of a few choices in the player: a server, a speed, a size.
AbstractButton {
    id: chip
    property bool selected: false
    property string iconName
    property bool more: false   // opens a list
    implicitHeight: 34
    // (From the label's own width, not the row's: that one follows this.)
    readonly property real around: 28 + (iconName ? 21 : 0) + (more ? 20 : 0)
    implicitWidth: Math.ceil(label.implicitWidth) + around
    containmentMask: Theme.touch ? TouchArea.around(width, height) : null
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    background: Rectangle {
        radius: PlayerLook.pill(height)
        color: chip.selected ? PlayerLook.text : chip.pressed ? PlayerLook.held : chip.hovered && !App.mobile ? Qt.rgba(1, 1, 1, 0.13) : PlayerLook.wash
        border.width: chip.visualFocus ? 2 : 0
        border.color: PlayerLook.accent
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Row {
            id: line
            anchors.centerIn: parent
            spacing: 6
            Icon {
                visible: chip.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                name: chip.iconName
                size: 15
                color: label.color
            }
            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, Math.max(0, chip.width - chip.around))
                text: chip.text
                color: chip.selected ? "#0b0b0c" : PlayerLook.text
                elide: Text.ElideRight
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
                font.features: { "tnum": 1 }
            }
            Icon {
                visible: chip.more
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-down"
                size: 14
                color: PlayerLook.dim
            }
        }
    }
}
