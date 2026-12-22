import QtQuick
import Scancore

// A group of TV settings rows: its name over a card. `under` lies between
// the card and its rows (the plate the focus is, in TvRows).
Column {
    id: group
    property string label
    default property alias rows: card.data
    readonly property alias under: below
    spacing: 14
    // The rows' places now, not a frame later.
    function layoutNow() { card.forceLayout(); group.forceLayout() }
    Text {
        x: 6
        visible: group.label.length > 0
        text: group.label.toUpperCase()
        color: Tv.textMuted
        font.family: Tv.sans
        font.pixelSize: 18
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
        font.letterSpacing: 18 * 0.12
    }
    Item {
        width: group.width
        height: card.implicitHeight + 16
        Rectangle {
            anchors.fill: parent
            radius: 24
            color: Tv.surface
            border.width: 1.5
            border.color: Tv.border
        }
        Item { id: below; anchors.fill: parent }
        Column {
            id: card
            x: 8
            y: 8
            width: parent.width - 16
        }
    }
}
