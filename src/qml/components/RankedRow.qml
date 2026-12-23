import QtQuick
import Scancore

// Posters in their order, each with its place standing behind it.
ListView {
    id: ranked
    property var items: []
    property var lineFor: (item) => ""
    property var progressFor: (item) => -1
    property var openTab: null
    property int posterWidth: Math.round(114 * Theme.coverScale)
    signal opened(var item, Item coverItem)

    readonly property int posterHeight: Math.round(posterWidth * 1.5)
    readonly property int figure: Math.round(posterWidth * 0.88)
    readonly property int under: 9 + Math.ceil(Theme.textMd * 1.3) + 2 + Math.ceil(Theme.textSm * 1.35)
    // How far a poster stands to the right of its place.
    function lead(at) { return Math.round(posterWidth * (at < 1 ? 0.37 : at < 9 ? 0.456 : at < 99 ? 0.86 : 1.2)) }

    // (The figures' feet stand a little below the posters.)
    implicitHeight: posterHeight + under + 4
    height: implicitHeight
    orientation: ListView.Horizontal
    leftMargin: Theme.gutter
    rightMargin: Theme.gutter
    spacing: Theme.compact ? 10 : 18
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: Motion.flickVelocity
    flickDeceleration: Motion.flickDeceleration
    Glide { flick: ranked }
    cacheBuffer: Theme.touch ? posterWidth * 2 : 600
    model: items
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse
        orientation: Qt.Horizontal
        onWheel: (event) => arrows.go(event.angleDelta.x < 0 ? 1 : -1)
    }
    RowArrows { id: arrows; parent: ranked; visible: !Theme.touch; row: ranked; middle: ranked.posterHeight / 2; stride: ranked.posterWidth * 1.456 + ranked.spacing }

    delegate: TitleButton {
        id: card
        required property var modelData
        required property int index
        readonly property int side: ranked.lead(index)
        item: modelData
        width: side + ranked.posterWidth
        height: ranked.height
        radius: Theme.radiusCover
        picture: cover
        openTab: ranked.openTab
        onOpened: (it, picture) => ranked.opened(it, picture)
        Accessible.name: (index + 1) + ". " + (item.title || "")
        background: null
        contentItem: Item {
            Text {
                x: card.index < 1 ? 0 : -3
                // Its feet, not its box, stand on the posters' line.
                anchors.baseline: parent.top
                anchors.baselineOffset: ranked.posterHeight - 1
                text: card.index + 1
                color: Theme.glass || Theme.layered ? Theme.alpha(Theme.text, 0.27) : Theme.mix(Theme.base, Theme.text, 0.27)
                font.family: Theme.fontDisplay
                font.pixelSize: ranked.figure
                font.weight: Font.Bold
                font.letterSpacing: -ranked.figure * 0.06
            }
            Rectangle {
                x: cover.x - 4
                y: -4
                width: cover.width + 8
                height: cover.height + 8
                radius: cover.radius + 4
                color: Theme.palette.bg
                visible: !Theme.layered && !Theme.glass
            }
            Cover {
                id: cover
                x: card.side
                width: ranked.posterWidth
                height: ranked.posterHeight
                radius: Theme.radiusCover
                source: card.item.cover || ""
                referer: card.referer
                title: card.item.title || ""
                zoom: card.hovered ? 1.04 : 1
                Behavior on zoom { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                scale: card.pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
            }
            Text {
                id: name
                x: cover.x
                anchors.top: cover.bottom
                anchors.topMargin: 9
                width: cover.width
                text: card.item.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                x: cover.x
                anchors.top: name.bottom
                anchors.topMargin: 2
                width: cover.width
                text: ranked.lineFor(card.item)
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }
}
