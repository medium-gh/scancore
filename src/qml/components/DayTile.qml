import QtQuick
import Scancore

// The next episode out today of a show in the library, and when.
TitleButton {
    id: tile
    readonly property real at: Number(item.at) || 0
    property double now: Date.now() / 1000
    // How many more come out today.
    property int others: 0

    implicitHeight: Math.round(64 * Math.max(1, Theme.textScale))
    radius: Math.round(16 * Theme.roundness)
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
            width: height
            height: parent.height
            radius: tile.radius
            square: Qt.vector4d(0, 1, 1, 0)
            eye: 0.2
            source: tile.item.cover || ""
            referer: tile.referer
        }
        Column {
            anchors.left: cover.right
            anchors.leftMargin: 12
            anchors.right: clock.left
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
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: [tile.item.unit ? qsTr("Episode %1").arg(tile.item.unit) : "", Router.untilText(tile.at, tile.now),
                       tile.others > 0 ? qsTr("%1 more today").arg(tile.others) : ""].filter(Boolean).join(" · ")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Text {
            id: clock
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            text: Qt.formatTime(new Date(tile.at * 1000), Qt.locale().timeFormat(Locale.ShortFormat))
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textXl
            font.weight: Font.DemiBold
        }
    }
}
