import QtQuick
import Scancore

// A group of TV settings rows: its name over a card.
Column {
    id: group
    property string label
    default property alias rows: card.data
    spacing: 14
    Text {
        x: 6
        visible: group.label.length > 0
        text: group.label.toUpperCase()
        color: Tv.textFaint
        font.family: Tv.sans
        font.pixelSize: 17
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
        font.letterSpacing: 17 * 0.12
    }
    Rectangle {
        width: group.width
        height: card.implicitHeight + 16
        radius: 24
        color: Tv.surface
        border.width: 1.5
        border.color: Tv.border
        Column {
            id: card
            x: 8
            y: 8
            width: parent.width - 16
        }
    }
}
