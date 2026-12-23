import QtQuick
import Scancore

// Songs four to a column: one column and the edge of the next on a phone, as
// many side by side as fit elsewhere. A song plays with all of them as the
// queue.
ListView {
    id: columns
    property var songs: []
    property int rows: 4

    readonly property int gap: 18
    readonly property int rowHeight: Math.round(62 * Math.max(1, Theme.textScale))
    readonly property real room: width - 2 * Theme.gutter
    readonly property int count4: Math.ceil(songs.length / rows)
    readonly property int across: Math.max(1, Math.round((room + gap) / (316 * Math.max(1, Theme.textScale) + gap)))
    readonly property real column: count4 < 2 ? Math.min(room, 560)
        : across > 1 ? (room - (across - 1) * gap) / across : Math.min(400, room - 64)

    width: parent ? parent.width : 400
    implicitHeight: Math.min(rows, songs.length) * rowHeight
    height: implicitHeight
    visible: songs.length > 0
    orientation: ListView.Horizontal
    leftMargin: Theme.gutter
    rightMargin: Theme.gutter
    spacing: gap
    interactive: contentWidth > room + 1
    boundsBehavior: Flickable.StopAtBounds
    maximumFlickVelocity: 1
    SnapRow { flick: columns; stride: columns.column + columns.gap; most: 3 }
    cacheBuffer: Theme.touch ? Math.max(0, column) : 600
    model: count4
    WheelHandler {
        enabled: columns.interactive
        acceptedDevices: PointerDevice.Mouse
        orientation: Qt.Horizontal
        onWheel: (event) => columns.contentX = Math.max(columns.originX - columns.leftMargin, Math.min(columns.originX + columns.contentWidth + columns.rightMargin - columns.width, columns.contentX - event.angleDelta.x))
    }
    delegate: Column {
        id: four
        required property int index
        width: columns.column
        Repeater {
            model: columns.rows
            SongRow {
                required property int index
                readonly property int at: four.index * columns.rows + index
                visible: at < columns.songs.length
                plain: true
                // (Its own edge is 8 out, for the light under it.)
                x: -8
                width: four.width + 16
                height: columns.rowHeight
                song: columns.songs[at] || ({})
                onPlayed: MusicQueue.playList(columns.songs, at)
            }
        }
    }
}
