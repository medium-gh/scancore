import QtQuick
import Scancore

// A row of titles on the TV under its name. The one the remote is on
// stays at the row's start and the row glides under it, as TV apps do;
// the one before peeks in at the screen's edge. One stop for the remote:
// Left and Right move inside it.
TvControl {
    id: rail
    property string title
    property string note
    property var items: []
    property bool loading: false
    // "poster", "still", "square" or "tile" (TvCard's).
    property string shape: "poster"
    property int cardWidth: ({ poster: 216, still: 368, square: 248, tile: 300 })[shape]
    property int gap: shape === "poster" || shape === "square" ? 28 : shape === "tile" ? 20 : 32
    property bool showTitles: shape === "still" || shape === "square"
    readonly property int artHeight: shape === "poster" ? Math.round(cardWidth * 1.5) : shape === "square" ? cardWidth : shape === "tile" ? 112 : Math.round(cardWidth * 9 / 16)
    property int current: 0
    readonly property var currentItem: items.length ? items[Math.min(current, items.length - 1)] : null
    readonly property int pitch: cardWidth + gap
    // The title line (Space Grotesk 32 at its normal line height) and 22 below it.
    property bool untitled: false
    readonly property int head: untitled ? 0 : 63
    // Its names, faded with the page around it.
    property real named: 1

    signal opened(var item, int index)
    // On past its first or last one (-1, 1).
    signal past(int direction)
    // Select held on one: its menu.
    property bool menus: false
    signal menu(var item, int index)
    holdable: menus
    onHeld: if (currentItem) menu(currentItem, current)

    implicitHeight: head + artHeight + (showTitles ? 80 : 0)

    function moveTo(i) {
        if (!items.length) return false
        const n = Math.max(0, Math.min(items.length - 1, i))
        if (n === current) return false
        current = n
        return true
    }
    // A list that comes back in another order (a show just watched moves to
    // the front): on the same title, wherever it is now.
    property string currentKey
    property bool still: false
    onCurrentChanged: if (!still) currentKey = items[current]?.key || ""
    onItemsChanged: {
        const at = currentKey ? items.findIndex(i => i.key === currentKey) : -1
        still = true
        current = at >= 0 ? at : Math.max(0, Math.min(items.length - 1, current))
        still = false
        currentKey = items[current]?.key || ""
    }
    keys: (event) => {
        const step = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
        if (step) {
            if (!moveTo(current + step) && items.length && !event.isAutoRepeat) past(step)
            return true
        }
        return false
    }
    onActivated: if (currentItem) opened(currentItem, current)

    Row {
        spacing: 16
        visible: !rail.untitled
        Text {
            text: rail.title
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 32
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        Text {
            anchors.baseline: parent.children[0].baseline
            visible: rail.note.length > 0
            text: rail.note
            color: Tv.textFaint
            font.family: Tv.sans
            font.pixelSize: 22
        }
    }

    ListView {
        id: list
        y: rail.head
        width: rail.width
        height: rail.height - rail.head
        orientation: ListView.Horizontal
        interactive: false
        spacing: rail.gap
        cacheBuffer: rail.pitch * 3
        // Keep the slots alive when sync updates progress or refreshes the same list.
        model: rail.items.length
        contentX: rail.current * rail.pitch
        Behavior on contentX {
            enabled: !rail.still
            NumberAnimation { duration: Tv.ms(380); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide }
        }
        delegate: Loader {
            id: slot
            required property int index
            readonly property var modelData: rail.items[index] || ({})
            width: rail.cardWidth
            height: list.height
            asynchronous: true
            sourceComponent: TvCard {
                item: slot.modelData
                shape: rail.shape
                showTitle: rail.showTitles
                named: rail.named
                focused: rail.focused && slot.index === rail.current
            }
            // Those gone past dim a little at the edge.
            opacity: index < rail.current ? 0.5 : 1
            Behavior on opacity { NumberAnimation { duration: Tv.move } }
            TapHandler {
                onTapped: {
                    rail.forceActiveFocus(Qt.MouseFocusReason)
                    rail.current = parent.index
                    rail.opened(parent.modelData, parent.index)
                }
                onLongPressed: {
                    if (!rail.menus) return
                    rail.forceActiveFocus(Qt.MouseFocusReason)
                    rail.current = parent.index
                    rail.menu(parent.modelData, parent.index)
                }
            }
        }
    }

    // Still loading: shapes where the titles will be.
    Row {
        y: rail.head
        visible: rail.items.length === 0 && rail.loading
        spacing: rail.gap
        Repeater {
            model: rail.items.length === 0 && rail.loading ? 7 : 0
            Rectangle {
                width: rail.cardWidth
                height: rail.artHeight
                radius: 16
                color: Tv.surface
                SequentialAnimation on opacity {
                    running: parent?.visible ?? false
                    loops: 10
                    NumberAnimation { from: 0.6; to: 1; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1; to: 0.6; duration: 900; easing.type: Easing.InOutSine }
                }
            }
        }
    }
}
