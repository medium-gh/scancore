import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Playlists, albums or artists side by side: a square picture (an artist's
// is round), the name and a line under it.
// items: [{title, line, cover, covers (a playlist's songs'), round}]
ListView {
    id: cards
    property var items: []
    signal opened(var item)

    readonly property bool round: items.length > 0 && items[0].round === true
    readonly property int side: Math.round((round ? (Theme.compact ? 104 : 120) : Theme.compact ? 144 : 156) * Theme.coverScale)
    readonly property int lines: Math.ceil(Theme.textMd * 1.35) + (round ? 0 : 2 + Math.ceil(Theme.textSm * 1.4))

    width: parent ? parent.width : 400
    implicitHeight: side + 9 + lines
    height: implicitHeight
    orientation: ListView.Horizontal
    leftMargin: Theme.gutter
    rightMargin: Theme.gutter
    spacing: round ? 16 : 12
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: Motion.flickVelocity
    flickDeceleration: Motion.flickDeceleration
    clip: true
    model: items
    Glide { flick: cards }

    delegate: AbstractButton {
        id: card
        required property var modelData
        width: cards.side
        height: cards.height
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        Accessible.name: modelData.title || ""
        onClicked: cards.opened(modelData)
        contentItem: Item {
            Item {
                id: picture
                width: cards.side
                height: width
                scale: card.pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                PlaylistArt {
                    anchors.fill: parent
                    visible: !!card.modelData.covers
                    covers: card.modelData.covers || []
                }
                Cover {
                    anchors.fill: parent
                    visible: !card.modelData.covers
                    radius: cards.round ? width / 2 : Theme.radiusLg
                    source: card.modelData.covers ? "" : card.modelData.cover || ""
                    title: card.modelData.title || ""
                }
                Rectangle {
                    anchors.fill: parent
                    visible: card.hovered || card.visualFocus
                    radius: cards.round ? width / 2 : Theme.radiusLg
                    color: card.hovered ? "#14ffffff" : "transparent"
                    border.width: card.visualFocus ? 2 : 0
                    border.color: Theme.accent
                }
            }
            Text {
                y: cards.side + 9
                width: parent.width
                text: card.modelData.title || ""
                textFormat: Text.PlainText
                horizontalAlignment: cards.round ? Text.AlignHCenter : Text.AlignLeft
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                visible: !cards.round
                y: cards.side + 9 + Math.ceil(Theme.textMd * 1.35) + 2
                width: parent.width
                text: card.modelData.line || ""
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }
}
