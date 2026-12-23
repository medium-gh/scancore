import QtQuick
import Scancore

// The novels being read: the last one as an open book, the others as tiles
// under it, or beside it where the page is wide.
Item {
    id: board
    property var items: []
    property var lineFor: (item) => ""
    property var shareFor: (item) => -1
    signal opened(var item, Item picture)

    readonly property bool roomy: width >= 860
    readonly property var others: items.slice(1)
    readonly property bool beside: roomy && others.length > 0
    readonly property real room: width - 2 * Theme.gutter
    readonly property int columns: beside ? Math.max(1, Math.min(2, others.length > 2 ? 2 : 1) + (room >= 1500 && others.length > 4 ? 1 : 0)) : width < 600 ? 2 : 3

    width: parent ? parent.width : 400
    implicitHeight: beside ? book.height : book.height + (others.length ? 10 + tiles.implicitHeight : 0)
    height: implicitHeight

    OpenBook {
        id: book
        x: Theme.gutter
        width: board.beside ? Math.round(Math.max(400, Math.min(560, board.room * 0.44))) : Math.min(board.room, 620)
        height: implicitHeight
        item: board.items[0] || ({})
        onGoOn: Router.resume(item)
        onListen: Router.listen(item)
        onOpened: (it, cover) => Router.openSeries(it, cover)
    }
    PickTiles {
        id: tiles
        x: board.beside ? book.x + book.width + 10 : 0
        y: board.beside ? 0 : book.height + 10
        width: board.width - x
        inset: board.beside ? 0 : Theme.gutter
        insetRight: Theme.gutter
        items: board.others
        columns: board.columns
        // As high as the book.
        rowHeight: board.beside ? (book.height - gap) / 2 : tile
        lineFor: board.lineFor
        shareFor: board.shareFor
        onOpened: (it, cover) => board.opened(it, cover)
    }
}
