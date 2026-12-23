import QtQuick
import Scancore

// What is being watched, as wide pictures: a play mark, how far it is, and
// what comes when it is pressed.
ListView {
    id: stills
    property var items: []
    // The picture of one ("": its cover, cut wide; null: not known yet).
    property var pictureFor: (item) => ""
    property var lineFor: (item) => ""
    property var shareFor: (item) => -1
    property int cardWidth: Math.round((width < 720 ? 236 : 252) * Theme.coverScale)
    signal opened(var item, Item coverItem)

    readonly property int stillHeight: Math.round(cardWidth * 9 / 16)
    readonly property int under: 9 + Math.ceil(Theme.textMd * 1.3) + 2 + Math.ceil(Theme.textSm * 1.35)

    implicitHeight: stillHeight + under
    height: implicitHeight
    orientation: ListView.Horizontal
    leftMargin: Theme.gutter
    rightMargin: Theme.gutter
    spacing: width < 720 ? 12 : 16
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 1
    SnapRow { flick: stills; stride: stills.cardWidth + stills.spacing; most: 4 }
    cacheBuffer: Theme.touch ? cardWidth : 600
    model: items
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse
        orientation: Qt.Horizontal
        onWheel: (event) => arrows.go(event.angleDelta.x < 0 ? 1 : -1)
    }
    RowArrows { id: arrows; parent: stills; visible: !Theme.touch; row: stills; middle: stills.stillHeight / 2; stride: stills.cardWidth + stills.spacing }

    delegate: TitleButton {
        id: card
        required property var modelData
        readonly property var wide: stills.pictureFor(modelData)
        readonly property real share: stills.shareFor(modelData)
        item: modelData
        width: stills.cardWidth
        height: stills.height
        radius: Math.round(14 * Theme.roundness)
        onOpened: (it, picture) => stills.opened(it, picture)
        scale: pressed ? 0.98 : 1
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
        background: null
        contentItem: Item {
            Cover {
                id: still
                width: parent.width
                height: stills.stillHeight
                radius: card.radius
                eye: 0.3
                source: card.wide === null ? "" : card.wide || card.item.cover || ""
                referer: card.referer
                keepWhileLoading: true
                title: card.wide === null ? "" : card.item.title || ""
                zoom: card.hovered ? 1.04 : 1
                Behavior on zoom { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                decodeWidth: card.wide ? width : height * 2
            }
            Rectangle {
                x: 10
                y: still.height - height - (track.visible ? 20 : 10)
                width: 34
                height: 34
                radius: Theme.pill(height)
                color: card.hovered || card.pressed ? "#f2f2f3" : "#b30c0c0d"
                Behavior on color { ColorAnimation { duration: Motion.fast } }
                Icon { anchors.centerIn: parent; name: "play-filled"; size: 14; color: card.hovered || card.pressed ? "#0c0c0d" : "#f2f2f3" }
            }
            Rectangle {
                id: track
                visible: card.share >= 0
                x: 10
                y: still.height - 9 - height
                width: parent.width - 20
                height: 3
                radius: Math.min(1.5, Theme.pill(height))
                color: "#990c0c0d"
                Rectangle { width: Math.round(parent.width * Math.max(0.02, Math.min(1, card.share))); height: parent.height; radius: parent.radius; color: "#f2f2f3" }
            }
            Text {
                id: name
                anchors.top: still.bottom
                anchors.topMargin: 9
                width: parent.width
                text: card.item.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                anchors.top: name.bottom
                anchors.topMargin: 2
                width: parent.width
                text: stills.lineFor(card.item)
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }
}
