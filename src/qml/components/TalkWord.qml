import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Something to do with what was said, as a word (and a sign before it).
AbstractButton {
    id: word
    property var look
    property string iconName: ""
    property bool strong: false
    property color ground: "transparent"
    property color ink: hovered || strong ? look.ink : look.faint
    implicitHeight: 32
    implicitWidth: (glyph.visible ? 16 + 6 : 0) + label.implicitWidth + 16
    containmentMask: Theme.touch ? TouchArea.around(width, height) : null
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    opacity: enabled ? 1 : 0.45
    background: Rectangle {
        radius: Theme.pill(height)
        color: word.pressed ? Theme.alpha(word.look.ink, 0.1) : word.ground
        border.width: word.visualFocus ? 2 : 0
        border.color: word.look.ink
    }
    contentItem: Item {
        Icon {
            id: glyph
            visible: word.iconName.length > 0
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            name: word.iconName
            size: 16
            color: word.ink
        }
        Text {
            id: label
            x: glyph.visible ? 30 : 8
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - x - 8)
            text: word.text
            elide: Text.ElideRight
            color: word.ink
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
        }
    }
}
