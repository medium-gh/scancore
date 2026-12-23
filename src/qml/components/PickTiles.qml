import QtQuick
import Scancore

// What you are in the middle of, as tiles: as many as fill the rows, the
// others a swipe to the side, a screenful at a time.
Item {
    id: tiles
    property var items: []
    property int columns: width < 600 ? 2 : width < 900 ? 3 : 4
    property int rows: 2
    property int gap: 10
    property var lineFor: (item) => ""
    property var shareFor: (item) => -1
    property bool square: false
    property bool hasMenu: true
    property var menuFor: null
    signal opened(var item, Item picture)

    readonly property int page: columns * rows
    readonly property int all: items ? items.length : 0
    readonly property int screens: Math.ceil(all / page)
    // Several to a row: whole rows of them, not one alone along the next.
    readonly property int count: screens === 1 && columns > 2 && all > columns ? all - all % columns : all
    // From the page's edges; beside something else, from that.
    property int inset: Theme.gutter
    property int insetRight: inset
    readonly property real room: Math.max(1, width - inset - insetRight)
    readonly property int tile: Math.round(64 * Math.max(1, Theme.textScale))
    property int rowHeight: tile
    readonly property int lines: screens > 1 ? rows : Math.ceil(count / columns)
    readonly property bool hasContent: count > 0

    width: parent ? parent.width : 400
    implicitHeight: lines > 0 ? lines * rowHeight + (lines - 1) * gap : 0
    height: implicitHeight
    visible: count > 0

    ListView {
        id: list
        anchors.fill: parent
        orientation: ListView.Horizontal
        leftMargin: tiles.inset
        rightMargin: tiles.insetRight
        clip: tiles.inset === 0
        spacing: tiles.gap
        interactive: tiles.screens > 1
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: 1
        SnapRow { flick: list; stride: tiles.room + tiles.gap }
        cacheBuffer: 1
        model: tiles.screens
        delegate: Item {
            id: screen
            required property int index
            // The last one ends where its tiles do.
            readonly property int remaining: tiles.count - index * tiles.page
            width: tiles.screens > 1 && remaining < tiles.columns ? remaining * (list.tile + tiles.gap) - tiles.gap : tiles.room
            height: list.height
            Repeater {
                model: tiles.page
                PickTile {
                    required property int index
                    readonly property int row: Math.floor(index / tiles.columns)
                    // Where they all fit, the last row's share its width.
                    readonly property int beside: tiles.screens > 1 ? tiles.columns : Math.max(1, Math.min(tiles.columns, tiles.count - row * tiles.columns))
                    readonly property var one: index < screen.remaining && tiles.items[screen.index * tiles.page + index] || null
                    visible: !!one
                    item: one || ({})
                    line: one ? tiles.lineFor(one) : ""
                    share: one ? tiles.shareFor(one) : -1
                    square: tiles.square
                    hasMenu: tiles.hasMenu
                    menuFor: tiles.menuFor
                    width: (tiles.room - (beside - 1) * tiles.gap) / beside
                    height: tiles.rowHeight
                    x: (index % tiles.columns) * (width + tiles.gap)
                    y: row * (tiles.rowHeight + tiles.gap)
                    onOpened: (it, picture) => tiles.opened(it, picture)
                }
            }
        }
        readonly property real tile: (tiles.room - (tiles.columns - 1) * tiles.gap) / tiles.columns
        WheelHandler {
            enabled: list.interactive
            acceptedDevices: PointerDevice.Mouse
            orientation: Qt.Horizontal
            onWheel: (event) => arrows.go(event.angleDelta.x < 0 ? 1 : -1)
        }
    }
    RowArrows { id: arrows; visible: list.interactive && !Theme.touch; row: list; middle: height / 2; stride: tiles.room + tiles.gap }
}
