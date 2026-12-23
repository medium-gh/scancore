import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A shared list: a few of its covers, its name and how many it has.
AbstractButton {
    id: tile
    property var list: ({})
    signal options(real x, real y)
    implicitWidth: 214
    implicitHeight: 84
    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus
    Accessible.name: list.title || ""
    onPressAndHold: options(pressX, pressY)
    TapHandler {
        acceptedButtons: Qt.RightButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => tile.options(point.position.x, point.position.y)
    }
    background: Rectangle {
        radius: Math.round(16 * Theme.roundness)
        color: Theme.glass ? "transparent" : tile.hovered || tile.pressed ? Theme.surface2 : Theme.surface
        border.width: tile.visualFocus ? 2 : 0
        border.color: Theme.accent
        GlassCard { radius: parent.radius; hovered: tile.hovered }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        CoverPile {
            id: pile
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            covers: tile.list.covers || []
            edge: Theme.glass ? "transparent" : tile.hovered || tile.pressed ? Theme.surface2 : Theme.surface
        }
        Column {
            anchors.left: pile.right
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                width: parent.width
                text: tile.list.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 2
                wrapMode: Text.Wrap
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
            }
            Text {
                visible: tile.list.count !== undefined
                text: tile.list.count === 1 ? qsTr("1 title") : qsTr("%1 titles").arg(tile.list.count || 0)
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
    }
}
