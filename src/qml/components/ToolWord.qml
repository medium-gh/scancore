import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A word that opens a choice, in a row of tools: "S1 ⌄".
AbstractButton {
    id: word
    property color ink: Theme.textMuted
    property color lit: Theme.text
    implicitHeight: 40
    implicitWidth: label.implicitWidth + 12 + 4 + 16
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    background: Rectangle {
        anchors.fill: parent
        anchors.topMargin: 3
        anchors.bottomMargin: 3
        radius: Theme.pill(height)
        color: Theme.alpha(word.lit, word.pressed ? 0.12 : word.hovered ? 0.07 : 0)
        border.width: word.visualFocus ? 2 : 0
        border.color: word.lit
    }
    contentItem: Item {
        Text {
            id: label
            x: 6
            anchors.verticalCenter: parent.verticalCenter
            text: word.text
            color: word.hovered ? word.lit : word.ink
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
        Icon {
            anchors.left: label.right
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-down"
            size: 16
            color: label.color
        }
    }
}
