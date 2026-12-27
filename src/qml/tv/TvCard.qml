import QtQuick
import Scancore

// One title in a TV row: a poster (2:3), or a still (16:9) with a title
// under it, a square cover (music), or a plain tile with its name (a mood).
// Focused, it grows a little with the ring round it.
//   item: { title, sub, poster, wide, progress (0–1, or -1), badge,
//           badgeDone, fresh, round, tint, playing }
Item {
    id: card
    property var item: ({})
    // "poster", "still", "square" or "tile".
    property string shape: "poster"
    property bool focused: false
    property bool showTitle: shape === "still" || shape === "square"
    property real named: 1
    readonly property real artWidth: width
    readonly property real artHeight: shape === "poster" ? Math.round(width * 1.5) : shape === "square" ? width : shape === "tile" ? 112 : Math.round(width * 9 / 16)
    readonly property real corner: item.round ? width / 2 : 16

    implicitHeight: artHeight + (showTitle ? 18 + 31 + (item.sub ? 31 : 0) : 0)

    Item {
        id: art
        width: card.artWidth
        height: card.artHeight
        scale: card.focused ? 1.05 : 1
        Behavior on scale { NumberAnimation { duration: Tv.ms(220); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        Rectangle {
            anchors.fill: parent
            radius: card.corner
            color: Tv.surface2
        }
        // A mood: its colour at the left, its name.
        Loader {
            active: card.shape === "tile"
            anchors.fill: parent
            sourceComponent: Item {
                Rectangle { x: 20; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 48; radius: 4; color: card.item.tint || Tv.textMuted }
                Text {
                    x: 46
                    width: parent.width - 66
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.item.title || ""
                    color: Tv.text
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
        }
        // A still from a poster (no wide picture): the poster at the
        // left, where it was got to on the right.
        Row {
            visible: card.shape === "still" && !card.item.wide
            anchors.fill: parent
            Cover {
                visible: !!card.item.poster
                width: visible ? Math.round(parent.height * 2 / 3) : 0
                height: parent.height
                radius: 16
                source: parent.visible ? (card.item.poster || "") : ""
                referer: card.item.referer || ""
                title: card.item.title || ""
                pixelScale: Tv.unit
                tint: Tv.surface3
            }
            Item {
                width: parent.width - (card.item.poster ? parent.height * 2 / 3 : 0)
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
            visible: card.shape === "poster" || card.shape === "square" || card.shape === "still" && !!card.item.wide
            anchors.fill: parent
            radius: card.corner
            source: !visible ? "" : card.shape === "still" ? card.item.wide || "" : card.item.poster || ""
            referer: card.item.referer || ""
            title: card.item.icon ? "" : card.item.title || ""
            pixelScale: Tv.unit
            tint: Tv.surface2
            titleSize: card.shape === "poster" ? 26 : 28
            titleMargin: 22
        }
        // One that is no title but does something.
        Icon { visible: !!card.item.icon; anchors.centerIn: parent; name: card.item.icon || ""; size: 48; color: Tv.textMuted }

        // Episode, or Done.
        Rectangle {
            visible: !!card.item.badge
            x: 10
            y: 10
            width: badgeText.implicitWidth + 28
            height: 38
            radius: 19
            color: card.item.badgeDone ? "#146447" : Qt.rgba(25 / 255, 28 / 255, 36 / 255, 0.9)
            Text {
                id: badgeText
                anchors.centerIn: parent
                text: card.item.badge || ""
                color: "#ffffff"
                font.family: Tv.sans
                font.pixelSize: 22
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
        // An episode's number, if it is a filler, and a tick once watched.
        Rectangle {
            visible: card.item.filler === true
            x: number.x + number.width + 8
            y: 14
            width: fillerText.implicitWidth + 24
            height: 38
            radius: 11
            color: "#fbbf24"
            Text {
                id: fillerText
                anchors.centerIn: parent
                text: qsTr("Filler")
                color: "#1c1400"
                font.family: Tv.sans
                font.pixelSize: 22
                font.weight: Font.Bold
                font.variableAxes: ({ "wght": 700 })
            }
        }
        Rectangle {
            id: number
            visible: !!card.item.ep
            x: 14
            y: 14
            width: epText.implicitWidth + 24
            height: 38
            radius: 11
            color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.72)
            Text {
                id: epText
                anchors.centerIn: parent
                text: card.item.ep || ""
                color: Tv.text
                font.family: Tv.sans
                font.pixelSize: 22
                font.weight: Font.Bold
                font.variableAxes: ({ "wght": 700 })
            }
        }
        Rectangle {
            // (On a round one, somebody picked: below, where there is room.)
            readonly property bool picked: !!card.item.round
            visible: card.item.watched === true
            z: picked ? 1 : 0
            anchors.right: parent.right
            anchors.rightMargin: picked ? 8 : 14
            y: picked ? parent.height - height - 8 : 14
            width: picked ? 48 : 38
            height: width
            radius: width / 2
            color: picked ? Tv.text : Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.72)
            Icon { anchors.centerIn: parent; name: "check"; size: parent.picked ? 28 : 22; color: parent.picked ? Tv.bg : Tv.text }
        }
        // New episodes or chapters.
        Rectangle {
            visible: (card.item.fresh || 0) > 0
            anchors.right: parent.right
            anchors.rightMargin: 10
            y: 10
            width: Math.max(38, freshText.implicitWidth + 22)
            height: 38
            radius: 19
            color: Tv.chosen
            Text {
                id: freshText
                anchors.centerIn: parent
                text: String(card.item.fresh || "")
                color: Tv.text
                font.family: Tv.sans
                font.pixelSize: 22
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
        // The title whose page this is.
        Rectangle {
            visible: card.item.here === true
            anchors.fill: parent
            radius: card.corner
            color: "transparent"
            border.width: 3
            border.color: Tv.textMuted
        }
        // The song playing.
        Rectangle {
            visible: card.item.playing === true
            anchors.fill: parent
            radius: card.corner
            color: Qt.rgba(0, 0, 0, 0.4)
            TvBars { anchors.centerIn: parent; height: 48 }
        }
        TvRing { on: card.focused; radius: card.corner }
    }

    Column {
        visible: card.showTitle && opacity > 0
        opacity: card.named
        y: card.artHeight + 18
        width: card.width
        spacing: 6
        Text {
            width: parent.width
            horizontalAlignment: card.item.round ? Text.AlignHCenter : Text.AlignLeft
            text: card.item.title || ""
            color: card.focused ? Tv.text : Tv.textSoft
            font.family: Tv.sans
            font.pixelSize: card.shape === "poster" ? 22 : 24
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            elide: Text.ElideRight
            Behavior on color { ColorAnimation { duration: Tv.quick } }
        }
        Text {
            width: parent.width
            horizontalAlignment: card.item.round ? Text.AlignHCenter : Text.AlignLeft
            visible: !!card.item.sub
            text: card.item.sub || ""
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 22
            elide: Text.ElideRight
        }
    }
}
