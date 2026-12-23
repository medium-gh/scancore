import QtQuick
import Scancore

// A few covers one behind another: a list of titles.
Item {
    id: pile
    property var covers: []
    // The front one's; each behind it a little lower and further along.
    property int front: 54
    readonly property int step: Math.round(front * 0.22)
    readonly property int wide: Math.round(front * 0.7)
    property color edge: Theme.surface
    implicitWidth: wide + 2 * step
    implicitHeight: front + 6
    Repeater {
        model: Math.max(1, Math.min(3, pile.covers.length))
        Rectangle {
            id: card
            required property int index
            x: index * pile.step
            y: index * 3
            z: 3 - index
            width: pile.wide + 4
            height: pile.front - index * 6 + 4
            radius: Math.round(9 * Theme.roundness)
            // (Its edge, so that each stands off the next.)
            color: pile.edge
            Cover {
                x: 2
                y: 2
                width: parent.width - 4
                height: parent.height - 4
                radius: Math.round(7 * Theme.roundness)
                source: pile.covers[card.index] || ""
            }
        }
    }
}
