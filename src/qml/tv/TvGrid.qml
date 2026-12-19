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
    property int current: 0
    readonly property var currentItem: items[current] || null
    readonly property int rowCount: Math.ceil(items.length / columns)
    readonly property int currentRow: Math.floor(current / columns)
    readonly property real cardHeight: Math.round(cardWidth * 1.5) + (showTitles ? 16 + 29 + 4 + 25 : 0)
    readonly property real rowPitch: cardHeight + rowGap

    signal opened(var item, int index)
    // The arrow went out of the grid: "up" or "left".
    signal leaving(string direction)

    implicitWidth: columns * cardWidth + (columns - 1) * columnGap
    implicitHeight: rowCount * rowPitch

    onItemsChanged: if (current >= items.length) current = Math.max(0, items.length - 1)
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

    Repeater {
        model: grid.items
        TvCard {
            required property var modelData
            required property int index
            x: (index % grid.columns) * (grid.cardWidth + grid.columnGap)
            y: Math.floor(index / grid.columns) * grid.rowPitch
            width: grid.cardWidth
            shape: "poster"
            showTitle: grid.showTitles
            item: modelData
            focused: grid.focused && grid.current === index
            TapHandler {
                onTapped: {
                    grid.forceActiveFocus(Qt.MouseFocusReason)
                    grid.current = parent.index
                    grid.opened(parent.modelData, parent.index)
                }
            }
        }
    }
}
