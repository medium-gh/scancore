import QtQuick
import Scancore

// A playlist's cover: its first four songs' together, the first one's while
// it has fewer, a mark while it has none.
Item {
    id: art
    property var covers: []
    property real radius: Theme.radiusLg
    readonly property bool four: covers.length >= 4
    readonly property real half: Math.floor((width - 3) / 2)
    Rectangle {
        anchors.fill: parent
        visible: art.covers.length === 0
        radius: art.radius
        color: Theme.surface2
        Icon {
            anchors.centerIn: parent
            name: "list-music"
            size: Math.max(18, Math.round(art.width * 0.26))
            color: Theme.textFaint
        }
    }
    Repeater {
        model: art.four ? 4 : Math.min(1, art.covers.length)
        Cover {
            required property int index
            x: index % 2 ? art.width - width : 0
            y: index > 1 ? art.height - height : 0
            width: art.four ? art.half : art.width
            height: width
            radius: art.four ? Math.min(art.radius, Math.round(art.width * 0.05)) : art.radius
            source: art.covers[index] || ""
        }
    }
}
