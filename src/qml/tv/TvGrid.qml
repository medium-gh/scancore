import QtQuick
import Scancore

// Titles in rows of posters on the TV (the library, search's results).
// One stop for the remote: the arrows move inside it; Up from the first
// row and Left from a row's start leave it (the page decides where).
TvControl {
    id: grid
    property var items: []
    property int columns: 6
    property int cardWidth: 248
    property int columnGap: 36
    property int rowGap: 40
    property bool showTitles: true
    // "poster" or "square" (TvCard's).
    property string shape: "poster"
    property int current: 0
    readonly property var currentItem: items[current] || null
    readonly property int rowCount: Math.ceil(items.length / columns)
    readonly property int currentRow: Math.floor(current / columns)
    readonly property real cardHeight: (shape === "square" ? cardWidth : Math.round(cardWidth * 1.5)) + (showTitles ? 16 + 29 + 4 + 25 : 0)
    readonly property real rowPitch: cardHeight + rowGap

    signal opened(var item, int index)
    // Select held on one: its menu.
    property bool menus: false
    signal menu(var item, int index)
    holdable: menus
    onHeld: if (currentItem) menu(currentItem, current)
    // The arrow went out of the grid: "up" or "left".
    signal leaving(string direction)

    implicitWidth: columns * cardWidth + (columns - 1) * columnGap
    implicitHeight: rowCount * rowPitch

    // On the same title, wherever a new order put it (`first` drops it).
    property string currentKey
    property bool still: false
    function first() { currentKey = ""; current = 0 }
    onCurrentChanged: if (!still) currentKey = items[current]?.key || ""
    onItemsChanged: {
        const at = currentKey ? items.findIndex(i => i.key === currentKey) : -1
        still = true
        current = at >= 0 ? at : Math.max(0, Math.min(items.length - 1, current))
        still = false
        currentKey = items[current]?.key || ""
    }
    keys: (event) => {
        const col = current % columns
        switch (event.key) {
        case Qt.Key_Left:
            if (col === 0) { leaving("left"); return true }
            current -= 1
            return true
        case Qt.Key_Right:
            if (col < columns - 1 && current + 1 < items.length) current += 1
            return true
        case Qt.Key_Up:
            if (currentRow === 0) { leaving("up"); return true }
            current -= columns
            return true
        case Qt.Key_Down:
            if (currentRow < rowCount - 1) current = Math.min(items.length - 1, current + columns)
            return true
        }
        return false
    }
    onActivated: if (currentItem) opened(currentItem, current)

    // Only instantiate the rows around the viewport. Search can return
    // several sets of covers in quick succession.
    readonly property int firstRow: Math.max(0, currentRow - 1)
    Repeater {
        model: Math.min(grid.columns * 4, Math.max(0, grid.items.length - grid.firstRow * grid.columns))
        Loader {
            id: slot
            required property int index
            readonly property int at: grid.firstRow * grid.columns + index
            x: (at % grid.columns) * (grid.cardWidth + grid.columnGap)
            y: Math.floor(at / grid.columns) * grid.rowPitch
            width: grid.cardWidth
            asynchronous: true
            sourceComponent: TvCard {
                shape: grid.shape
                showTitle: grid.showTitles
                item: grid.items[slot.at] || ({})
                focused: grid.focused && grid.current === slot.at
                TapHandler {
                    onTapped: {
                        grid.forceActiveFocus(Qt.MouseFocusReason)
                        const at = slot.at
                        grid.current = at
                        grid.opened(grid.items[at], at)
                    }
                }
            }
        }
    }
}
