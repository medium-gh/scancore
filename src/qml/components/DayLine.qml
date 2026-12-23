import QtQuick
import Scancore

// One title in a list that goes by day, by time or by size: its cover, its
// name, what it was, and at the end when or how much, or what can be done
// with it (its children: buttons).
TitleButton {
    id: row
    property string name: item?.title || ""
    property string detail
    property string tail
    // The end is what the list is about (time spent), not a note.
    property bool strong: false
    // How far along, over the cover's foot (0: not said); how many it stands
    // for, at its corner.
    property real part: 0
    property int count: 0
    // A song's or an album's picture.
    property bool square: false
    property bool lit: false
    // Read already: its name steps back.
    property bool spent: false
    readonly property alias coverItem: cover
    default property alias buttons: corner.data
    implicitHeight: Math.round(72 * Math.max(1, Theme.textScale))
    radius: Theme.radiusLg
    picture: cover
    Accessible.name: [name, detail, tail].filter(Boolean).join(", ")

    background: Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        radius: row.radius
        color: row.pressed || row.hovered || row.lit ? Theme.surface2 : "transparent"
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Cover {
            id: cover
            anchors.verticalCenter: parent.verticalCenter
            width: row.square ? 48 : 42
            height: row.square ? 48 : 58
            radius: Math.round(9 * Theme.roundness)
            source: row.item?.cover || ""
            referer: row.referer
            title: row.name
            titleSize: 9
            titleMargin: 5
        }
        // (Clipped to the cover's own corners.)
        Item {
            visible: row.part > 0
            anchors.left: cover.left
            anchors.right: cover.right
            anchors.bottom: cover.bottom
            height: 3
            clip: true
            Rectangle { y: parent.height - height; width: cover.width; height: cover.height; radius: cover.radius; color: "#990c0c0d" }
            Item {
                width: parent.width * Math.max(0.06, Math.min(1, row.part))
                height: parent.height
                clip: true
                Rectangle { y: parent.height - height; width: cover.width; height: cover.height; radius: cover.radius; color: "#f2f2f3" }
            }
        }
        Rectangle {
            visible: row.count > 1
            anchors.right: cover.right
            anchors.top: cover.top
            anchors.rightMargin: -6
            anchors.topMargin: -6
            width: Math.max(20, many.implicitWidth + 10)
            height: 20
            radius: 10
            color: Theme.accent
            Text {
                id: many
                anchors.centerIn: parent
                text: row.count > 99 ? "99+" : row.count
                color: Theme.accentInk
                font.family: Theme.fontSans
                font.pixelSize: 12
                font.weight: Font.Bold
            }
        }
        Column {
            anchors.left: cover.right
            anchors.leftMargin: 14
            anchors.right: end.visible ? end.left : corner.left
            anchors.rightMargin: end.visible ? 12 : 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: row.name
                textFormat: Text.PlainText
                color: row.spent ? Theme.textFaint : Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Math.round(15 * Theme.textScale)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: row.detail
                textFormat: Text.PlainText
                color: row.spent ? Theme.textFaint : Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Text {
            id: end
            visible: text.length > 0
            anchors.right: corner.left
            anchors.rightMargin: corner.width > 0 ? 4 : 0
            anchors.verticalCenter: parent.verticalCenter
            text: row.tail
            textFormat: Text.PlainText
            color: row.strong ? Theme.text : Theme.textFaint
            font.family: row.strong ? Theme.fontDisplay : Theme.fontSans
            font.pixelSize: row.strong ? Math.round(16 * Theme.textScale) : Theme.textSm
            font.weight: row.strong ? Font.DemiBold : Font.Normal
        }
        Row {
            id: corner
            anchors.right: parent.right
            anchors.rightMargin: width > 0 ? -12 : 0
            anchors.verticalCenter: parent.verticalCenter
        }
    }
}
