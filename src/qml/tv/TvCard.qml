import QtQuick
import Scancore

// One title in a TV row: a poster (2:3), or a still (16:9) with a title
// under it. Focused, it grows a little with the ring round it.
//   item: { title, sub, poster, wide, progress (0–1, or -1), badge,
//           badgeDone, fresh }
Item {
    id: card
    property var item: ({})
    // "poster" or "still".
    property string shape: "poster"
    property bool focused: false
    property bool showTitle: shape === "still"
    readonly property real artWidth: width
    readonly property real artHeight: shape === "poster" ? Math.round(width * 1.5) : Math.round(width * 9 / 16)

    implicitHeight: artHeight + (showTitle ? 18 + 31 + (item.sub ? 31 : 0) : 0)

    Item {
        id: art
        width: card.artWidth
        height: card.artHeight
        scale: card.focused ? 1.05 : 1
        Behavior on scale { NumberAnimation { duration: Tv.ms(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        Rectangle {
            anchors.fill: parent
            radius: 16
            color: Tv.surface2
        }
        // A still from a poster (no wide picture): the poster at the
        // left, where it was got to on the right.
        Row {
            visible: card.shape === "still" && !card.item.wide
            anchors.fill: parent
            Cover {
                width: Math.round(parent.height * 2 / 3)
                height: parent.height
                radius: 16
                source: parent.visible ? (card.item.poster || "") : ""
                referer: card.item.referer || ""
                title: card.item.title || ""
                pixelScale: Tv.unit
                tint: Tv.surface3
            }
            Item {
                width: parent.width - parent.height * 2 / 3
                height: parent.height
                Text {
                    anchors.centerIn: parent
                    width: parent.width - 32
                    horizontalAlignment: Text.AlignHCenter
                    text: card.item.unitShort || ""
                    color: Tv.textMuted
                    font.family: Tv.display
                    font.pixelSize: 38
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    elide: Text.ElideRight
                }
            }
        }
        Cover {
            visible: card.shape === "poster" || !!card.item.wide
            anchors.fill: parent
            radius: 16
            source: card.shape === "poster" ? (card.item.poster || "") : (card.item.wide || "")
            referer: card.item.referer || ""
            title: card.item.title || ""
            pixelScale: Tv.unit
            tint: Tv.surface2
            titleSize: card.shape === "poster" ? 26 : 28
            titleMargin: 22
        }

        // Episode, or Done.
        Rectangle {
            visible: !!card.item.badge
            x: 10
            y: 10
            width: badgeText.implicitWidth + 28
            height: 34
            radius: 17
            color: card.item.badgeDone ? "#146447" : Qt.rgba(25 / 255, 28 / 255, 36 / 255, 0.9)
            Text {
                id: badgeText
                anchors.centerIn: parent
                text: card.item.badge || ""
                color: "#ffffff"
                font.family: Tv.sans
                font.pixelSize: 18
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
        // An episode's number, and a tick once watched.
        Rectangle {
            visible: !!card.item.ep
            x: 14
            y: 14
            width: epText.implicitWidth + 24
            height: 32
            radius: 9
            color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.72)
            Text {
                id: epText
                anchors.centerIn: parent
                text: card.item.ep || ""
                color: Tv.text
                font.family: Tv.sans
                font.pixelSize: 16
                font.weight: Font.Bold
                font.variableAxes: ({ "wght": 700 })
                font.letterSpacing: 16 * 0.04
            }
        }
        Rectangle {
            visible: card.item.watched === true
            anchors.right: parent.right
            anchors.rightMargin: 14
            y: 14
            width: 34
            height: 34
            radius: 17
            color: Tv.text
            Icon { anchors.centerIn: parent; name: "check"; size: 20; color: Tv.bg }
        }
        // New episodes or chapters.
        Rectangle {
            visible: (card.item.fresh || 0) > 0
            anchors.right: parent.right
            anchors.rightMargin: 10
            y: 10
            width: Math.max(34, freshText.implicitWidth + 20)
            height: 34
            radius: 17
            color: Tv.text
            Text {
                id: freshText
                anchors.centerIn: parent
                text: String(card.item.fresh || "")
                color: Tv.bg
                font.family: Tv.sans
                font.pixelSize: 18
                font.weight: Font.Bold
                font.variableAxes: ({ "wght": 700 })
            }
        }
        // How far along: a bar inside the bottom edge.
        Rectangle {
            visible: (card.item.progress === undefined ? -1 : card.item.progress) >= 0
            x: 12
            width: parent.width - 24
            y: parent.height - 18
            height: 6
            radius: 3
            color: Qt.rgba(0, 0, 0, 0.5)
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, card.item.progress || 0))
                height: parent.height
                radius: 3
                color: "#ffffff"
            }
        }
        TvRing { on: card.focused; radius: 16 }
    }

    Column {
        visible: card.showTitle
        y: card.artHeight + 18
        width: card.width
        spacing: 6
        Text {
            width: parent.width
            text: card.item.title || ""
            color: card.focused ? Tv.text : Tv.textSoft
            font.family: Tv.sans
            font.pixelSize: card.shape === "still" ? 24 : 22
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            elide: Text.ElideRight
            Behavior on color { ColorAnimation { duration: Tv.quick } }
        }
        Text {
            width: parent.width
            visible: !!card.item.sub
            text: card.item.sub || ""
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: card.shape === "still" ? 21 : 19
            elide: Text.ElideRight
        }
    }
}
