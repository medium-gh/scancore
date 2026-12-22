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
    // "poster" or "still".
    property string shape: "poster"
    property int cardWidth: shape === "poster" ? 216 : 368
    property int gap: shape === "poster" ? 28 : 32
    property bool showTitles: shape === "still"
    property int current: 0
    readonly property var currentItem: items.length ? items[Math.min(current, items.length - 1)] : null
    readonly property int pitch: cardWidth + gap
    // The title line (Space Grotesk 32 at its normal line height) and 22 below it.
    readonly property int head: 63

    signal opened(var item, int index)

    implicitHeight: head + (shape === "poster" ? Math.round(cardWidth * 1.5) + (showTitles ? 80 : 0)
                                             : Math.round(cardWidth * 9 / 16) + 80)

    function moveTo(i) {
        if (!items.length) return false
        const n = Math.max(0, Math.min(items.length - 1, i))
        if (n === current) return false
        current = n
        return true
    }
    onItemsChanged: if (current >= items.length) current = Math.max(0, items.length - 1)
    keys: (event) => {
        if (event.key === Qt.Key_Left) { moveTo(current - 1); return true }
        if (event.key === Qt.Key_Right) { moveTo(current + 1); return true }
        return false
    }
    onActivated: if (currentItem) opened(currentItem, current)

    Row {
        spacing: 16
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
                height: rail.shape === "poster" ? Math.round(rail.cardWidth * 1.5) : Math.round(rail.cardWidth * 9 / 16)
                radius: 16
                color: Tv.surface
                SequentialAnimation on opacity {
                    running: parent?.visible ?? false
                    loops: Animation.Infinite
                    NumberAnimation { from: 0.6; to: 1; duration: 900; easing.type: Easing.InOutSine }
                    NumberAnimation { from: 1; to: 0.6; duration: 900; easing.type: Easing.InOutSine }
                }
            }
        }
    }
}
