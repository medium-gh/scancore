import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The chapters of the open audiobook, the one being heard marked; a book of
// many files has its files here.
ListView {
    id: list
    property color ink: Theme.text
    property color accent: Theme.accent
    readonly property var rows: Array.from(Audiobooks.chapters)
    signal picked()
    // The one being heard, in the middle.
    function find() { positionViewAtIndex(Audiobooks.chapter, ListView.Center) }

    clip: true
    currentIndex: -1
    reuseItems: true
    model: rows.length
    maximumFlickVelocity: Motion.flickVelocity
    flickDeceleration: Motion.flickDeceleration
    WheelScroll {}
    delegate: AbstractButton {
        id: row
        required property int index
        readonly property var chapter: list.rows[index] || ({})
        readonly property bool here: index === Audiobooks.chapter
        width: list.width
        height: Math.round(52 * Math.max(1, Theme.textScale))
        hoverEnabled: true
        Accessible.name: chapter.title || ""
        onClicked: { Audiobooks.goToChapter(index); list.picked() }
        background: Rectangle {
            radius: Theme.retro ? 0 : Theme.radiusMd
            color: Theme.alpha(list.ink, row.pressed ? 0.12 : row.here ? 0.1 : row.hovered || row.visualFocus ? 0.06 : 0)
        }
        contentItem: Item {
            Text {
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                width: length.x - x - 12
                text: row.chapter.title || ""
                textFormat: Text.PlainText
                color: row.here ? list.accent : list.ink
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: row.here ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
            }
            Text {
                id: length
                x: parent.width - width - 12
                anchors.verticalCenter: parent.verticalCenter
                text: row.chapter.seconds > 0 ? Audiobooks.clock(row.chapter.seconds) : ""
                color: Theme.alpha(list.ink, 0.6)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.features: ({ "tnum": 1 })
            }
        }
    }
}
