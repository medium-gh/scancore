import QtQuick
import Scancore

// Something you are in the middle of, as a row beside the large picture.
TitleButton {
    id: row
    property string line
    property real share: -1
    radius: Theme.radiusLg
    picture: cover
    background: Rectangle {
        anchors.fill: parent
        anchors.margins: 2
        anchors.leftMargin: -8
        anchors.rightMargin: -8
        radius: row.radius
        color: row.hovered || row.pressed ? Theme.surface2 : "transparent"
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: cover
            anchors.verticalCenter: parent.verticalCenter
            width: 34
            height: 48
            radius: Math.round(7 * Theme.roundness)
            source: row.item.cover || ""
            referer: row.referer
        }
        Column {
            anchors.left: cover.right
            anchors.leftMargin: 13
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: row.item.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: row.line
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
            Item { width: 1; height: 6; visible: row.share >= 0 }
            Rectangle {
                visible: row.share >= 0
                width: parent.width
                height: 2.5
                radius: 1.25
                color: Theme.surface3
                Rectangle {
                    width: parent.width * Math.max(0.02, Math.min(1, row.share))
                    height: parent.height
                    radius: parent.radius
                    color: Theme.accent
                }
            }
        }
    }
}
