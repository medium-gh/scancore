import QtQuick
import Scancore

// Where a list comes: its rows, with nothing written on them yet.
Column {
    id: rows
    property int count: 6
    property real rowHeight: 60
    property real sides: Theme.gutter
    readonly property real room: Math.min(520, width - 2 * sides)
    width: parent ? parent.width : 400
    Accessible.role: Accessible.StaticText
    Accessible.name: qsTr("Loading")
    Repeater {
        model: rows.visible ? rows.count : 0
        Item {
            required property int index
            readonly property real above: Math.round((height - 29) / 2)
            width: rows.width
            height: rows.rowHeight
            Shimmer { x: rows.sides; y: parent.above; width: Math.round(rows.room * (0.4 + parent.index * 7 % 5 * 0.07)); height: 11; radius: 5.5 }
            Shimmer { x: rows.sides; y: parent.above + 20; width: 64 + parent.index * 5 % 3 * 14; height: 9; radius: 4.5 }
        }
    }
}
