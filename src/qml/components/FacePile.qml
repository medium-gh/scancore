import QtQuick
import Scancore

// Faces one over the other, for a line that says who.
Row {
    id: pile
    property var people: []
    property int size: 26
    property int most: 3
    property color edge: Theme.base
    spacing: -Math.round(size * 0.3)
    Repeater {
        model: pile.people.slice(0, pile.most)
        Rectangle {
            required property var modelData
            required property int index
            z: pile.most - index
            width: pile.size + 4
            height: width
            radius: width / 2
            color: Theme.glass ? "transparent" : pile.edge
            ProfileAvatar {
                anchors.centerIn: parent
                width: pile.size
                height: width
                url: parent.modelData.avatarUrl || ""
                name: Social.nameOf(parent.modelData)
            }
        }
    }
}
