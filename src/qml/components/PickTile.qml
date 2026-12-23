import QtQuick
import Scancore

// Something you are in the middle of, small: its cover, its name, where you
// are in it, and how far along that is as its lower edge.
TitleButton {
    id: tile
    property string line
    // 0..1; below 0: nothing begun.
    property real share: -1
    // Music: a square picture.
    property bool square: false
    readonly property int coverWidth: Math.round(square ? height : height * 46 / 64)
    // A whole number of the screen's own pixels.
    readonly property real edge: Math.round(2.5 * Screen.devicePixelRatio) / Screen.devicePixelRatio

    implicitHeight: Math.round(64 * Math.max(1, Theme.textScale))
    picture: cover
    scale: pressed ? 0.98 : 1
    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }

    background: Rectangle {
        radius: tile.radius
        color: Theme.glass ? "transparent" : tile.hovered || tile.pressed ? Theme.surface2 : Theme.surface
        GlassCard { radius: parent.radius; hovered: tile.hovered || tile.pressed }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: cover
            width: tile.coverWidth
            height: parent.height
            radius: tile.radius
            square: Qt.vector4d(0, 1, 1, 0)
            eye: 0.3
            source: tile.item.cover || ""
            referer: tile.referer
        }
        Column {
            anchors.left: cover.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: tile.item.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: tile.line
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        // The tile's own shape again, seen only along its lower edge: the
        // corner cuts it as it cuts the tile.
        Item {
            id: foot
            visible: tile.share >= 0
            anchors.bottom: parent.bottom
            x: tile.coverWidth
            width: parent.width - x
            height: tile.edge
            clip: true
            component Edge: Rectangle { x: -tile.coverWidth; y: tile.edge - height; width: tile.width; height: tile.height; radius: tile.radius }
            Edge { color: Theme.surface3 }
            Item {
                width: parent.width * Math.max(0.02, Math.min(1, tile.share))
                height: parent.height
                clip: true
                Edge { color: Theme.accent }
            }
        }
    }
}
