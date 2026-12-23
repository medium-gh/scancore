import QtQuick
import Scancore

// Titles picked for the reader, each told in a few words: its cover, why it
// is here, what it is about. The next one looks in at the edge.
ListView {
    id: deck
    property var items: []
    property var openTab: null
    signal opened(var item, Item coverItem)

    readonly property real by: Math.max(1, Theme.textScale)
    readonly property bool roomy: width >= 720
    readonly property real cardWidth: roomy ? Math.round(400 * by) : Math.min(400, width - 2 * Theme.gutter - 34)

    implicitHeight: Math.round(204 * by)
    height: implicitHeight
    orientation: ListView.Horizontal
    leftMargin: Theme.gutter
    rightMargin: Theme.gutter
    spacing: roomy ? 16 : 12
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 1
    SnapRow { flick: deck; stride: deck.cardWidth + deck.spacing; most: 3 }
    cacheBuffer: Theme.touch ? cardWidth : 600
    model: items
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse
        orientation: Qt.Horizontal
        onWheel: (event) => arrows.go(event.angleDelta.x < 0 ? 1 : -1)
    }
    RowArrows { id: arrows; parent: deck; visible: !Theme.touch; row: deck; middle: deck.height / 2; stride: deck.cardWidth + deck.spacing }

    delegate: TitleButton {
        id: card
        required property var modelData
        item: modelData
        width: deck.cardWidth
        height: deck.height
        radius: Math.round(18 * Theme.roundness)
        picture: cover
        openTab: deck.openTab
        onOpened: (it, picture) => deck.opened(it, picture)
        scale: pressed ? 0.985 : 1
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
        background: Rectangle {
            radius: card.radius
            color: Theme.glass ? "transparent" : card.hovered || card.pressed ? Theme.surface2 : Theme.surface
            GlassCard { radius: parent.radius; hovered: card.hovered || card.pressed }
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        contentItem: Item {
            Cover {
                id: cover
                width: Math.round(parent.height / 1.5)
                height: parent.height
                radius: card.radius
                square: Qt.vector4d(0, 1, 1, 0)
                source: card.item.cover || ""
                referer: card.referer
                title: card.item.title || ""
            }
            Item {
                id: told
                anchors.left: cover.right
                anchors.leftMargin: 16
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.top: parent.top
                anchors.topMargin: 16
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 16
                Text {
                    id: why
                    width: parent.width
                    height: text ? implicitHeight : 0
                    text: card.item.because ? qsTr("Because you read %1").arg(card.item.because) : ""
                    textFormat: Text.PlainText
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
                Text {
                    id: name
                    anchors.top: why.bottom
                    anchors.topMargin: why.text ? 4 : 0
                    width: parent.width
                    text: card.item.title || ""
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Math.round(18 * Theme.textScale)
                    font.weight: Font.DemiBold
                    lineHeightMode: Text.FixedHeight
                    lineHeight: Math.round(22 * Theme.textScale)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Text {
                    id: about
                    readonly property int line: Math.round(19 * Theme.textScale)
                    readonly property int fit: Math.floor((facts.y - 6 - name.y - name.height - 8) / line)
                    anchors.top: name.bottom
                    anchors.topMargin: 8
                    width: parent.width
                    visible: fit > 0
                    text: Router.plainWords(card.item.description, 260)
                    textFormat: Text.PlainText
                    color: Theme.mix(Theme.text, Theme.textMuted, 0.35)
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    lineHeightMode: Text.FixedHeight
                    lineHeight: line
                    wrapMode: Text.Wrap
                    maximumLineCount: Math.max(1, Math.min(4, fit))
                    elide: Text.ElideRight
                }
                Text {
                    id: facts
                    anchors.bottom: parent.bottom
                    width: parent.width
                    text: Router.factsLine(card.item)
                    textFormat: Text.PlainText
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
            }
        }
    }
}
