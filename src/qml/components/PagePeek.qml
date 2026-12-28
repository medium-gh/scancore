import QtQuick
import Scancore

// The page a finger or the pointer is at on the reader's progress bar, small
// beside it. Only of pages that are here already: looking costs no data.
Item {
    id: peek
    required property ReaderProgress bar
    required property var comic
    // What lies along the bottom (the reader's buttons): it stays above.
    property real below: 0

    readonly property int page: bar.preview >= 0 ? bar.preview : bar.hovered
    // The one shown: a little behind a bar that is slid along, and it stays
    // while the card goes.
    property int shown: -1
    readonly property bool on: page >= 0 && card.known
    onPageChanged: if (page >= 0) settle.running ? settle.next = true : settle.take()
    Timer {
        id: settle
        property bool next: false
        interval: 70
        onTriggered: if (next) take()
        function take() { next = false; peek.shown = peek.page >= 0 ? peek.page : peek.shown; restart() }
    }

    Rectangle {
        id: card
        readonly property var panel: peek.shown >= 0 ? peek.comic.panels[peek.shown] ?? null : null
        readonly property bool known: !!panel && Comics.pageHere(panel.url || "")
        readonly property real wide: Theme.compact ? 116 : 148
        // From a finger a little further than from a pointer.
        readonly property real away: Theme.touch ? 40 : 16
        readonly property real along: peek.bar.placeOf(peek.page >= 0 ? peek.page : peek.shown)
        width: wide + 8
        height: Math.round(wide * 1.46) + 8 + number.implicitHeight + 6
        x: peek.bar.horizontal ? Math.max(12, Math.min(peek.width - width - 12, along - width / 2))
            : peek.bar.edge === "right" ? peek.width - width - peek.bar.reachOut - away : peek.bar.reachOut + away
        y: peek.bar.horizontal ? peek.height - Math.max(peek.below, peek.bar.insetBottom + peek.bar.reachOut + away) - height
            : Math.max(peek.bar.inset + 12, Math.min(peek.height - Math.max(peek.below, peek.bar.insetBottom) - height - 12, along - height / 2))
        radius: Theme.radiusMd
        color: Theme.surface
        border.width: 1
        border.color: Theme.border
        opacity: peek.on ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }

        Rectangle {
            id: box
            x: 4
            y: 4
            width: card.wide
            height: Math.round(card.wide * 1.46)
            radius: Theme.radiusSm
            color: Theme.surface2
            clip: true
            PanelImage {
                id: picture
                readonly property real ratio: sourceWidth > 0 ? sourceHeight / sourceWidth : 1.46
                // A tall strip shows its start, a wide page all of itself.
                width: parent.width
                height: width * ratio
                y: Math.max(0, (parent.height - height) / 2)
                maxDecodeWidth: 480
                source: card.known ? card.panel.url : ""
                referer: peek.comic.referer
                cropBorders: peek.comic.crop
                filter: peek.comic.imageFilter
                opacity: hidden || status !== PanelImage.Ready ? 0 : 1
            }
            Icon {
                anchors.centerIn: parent
                visible: picture.hidden
                name: "eye-off"
                size: 20
                color: Theme.textFaint
            }
        }
        Text {
            id: number
            anchors.horizontalCenter: parent.horizontalCenter
            y: box.y + box.height + 4
            text: (peek.shown + 1) + " / " + peek.bar.count
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textXs
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
    }
}
