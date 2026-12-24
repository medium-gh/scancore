import QtQuick
import Scancore

// A book's chapters on the TV: two to a line, in one long list the remote
// goes through, with one plate that moves. Those read are dimmed.
//   rows: [{ unit, index }] as the page orders and filters them.
TvControl {
    id: list
    property var rows: []
    property var progress: ({})
    property var bookmarks: ({})
    property var downloads: ({})
    property int columns: 2
    property int gap: 24
    property int rowHeight: 92
    property int current: 0
    readonly property int pitch: rowHeight + 8
    readonly property int line: Math.floor(current / columns)
    readonly property int lines: Math.ceil(rows.length / columns)
    readonly property var currentRow: rows[current] || null

    signal opened(var row)
    signal menu(var row)
    signal leaving()

    holdable: true
    onActivated: if (currentRow) opened(currentRow)
    onHeld: if (currentRow) menu(currentRow)
    // On the same chapter when the order or a filter changes.
    property string currentKey
    property bool still: false
    function jump(i) {
        still = true
        current = Math.max(0, Math.min(rows.length - 1, i))
        Qt.callLater(() => still = false)
    }
    onCurrentChanged: currentKey = rows[current]?.unit.key || ""
    onRowsChanged: {
        const at = currentKey ? rows.findIndex(r => r.unit.key === currentKey) : -1
        jump(at >= 0 ? at : current)
        currentKey = rows[current]?.unit.key || ""
    }
    keys: (event) => {
        const col = current % columns
        switch (event.key) {
        case Qt.Key_Left: if (col > 0) current--; return true
        case Qt.Key_Right: if (col < columns - 1 && current + 1 < rows.length) current++; return true
        case Qt.Key_Up: if (line === 0) leaving(); else current -= columns; return true
        case Qt.Key_Down: if (line < lines - 1) current = Math.min(rows.length - 1, current + columns); return true
        }
        return false
    }
    readonly property real cellWidth: (width - gap * (columns - 1)) / columns

    ListView {
        id: view
        anchors.fill: parent
        clip: true
        interactive: false
        model: list.lines
        cacheBuffer: list.pitch * 3
        reuseItems: true
        // The line the remote is on, with one more showing past it.
        readonly property real most: Math.max(0, list.lines * list.pitch - height + 48)
        contentY: Math.max(0, Math.min(most, (list.line - 3) * list.pitch))
        Behavior on contentY {
            enabled: !list.still
            NumberAnimation { duration: Tv.ms(300); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide }
        }
        Rectangle {
            parent: view.contentItem
            x: (list.current % list.columns) * (list.cellWidth + list.gap)
            y: list.line * list.pitch
            width: list.cellWidth
            height: list.rowHeight
            radius: 22
            color: Tv.focus
            opacity: list.focused ? 1 : 0
            scale: list.pressedNow ? 0.985 : 1
            Behavior on x { enabled: !list.still; NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Behavior on y { enabled: !list.still; NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Behavior on opacity { NumberAnimation { duration: Tv.quick } }
            Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
        }
        delegate: Item {
            id: rowItem
            required property int index
            width: view.width
            height: list.pitch
            z: 1
            Repeater {
                model: list.columns
                Item {
                    id: cell
                    required property int index
                    readonly property int at: rowItem.index * list.columns + index
                    readonly property var row: list.rows[at] || null
                    readonly property var unit: row ? row.unit : ({})
                    readonly property var state: list.progress[unit.key] || null
                    readonly property bool read: !!(state && state.completed)
                    readonly property real part: state && !state.completed ? state.percent || 0 : 0
                    readonly property bool lit: list.focused && list.current === at
                    readonly property var job: list.downloads[unit.key] || null
                    readonly property color ink: lit ? Tv.focusInk : read ? Tv.textMuted : Tv.text
                    readonly property color faint: lit ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.62) : Tv.textMuted
                    visible: row !== null
                    x: index * (list.cellWidth + list.gap)
                    width: list.cellWidth
                    height: list.rowHeight
                    Column {
                        x: 26
                        width: parent.width - 52 - marks.width - 16
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Text {
                            width: parent.width
                            text: Router.unitText(cell.unit.title) || qsTr("Chapter %1").arg(cell.unit.number || "")
                            color: cell.ink
                            elide: Text.ElideRight
                            font.family: Tv.sans
                            font.pixelSize: 26
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                        }
                        Text {
                            width: parent.width
                            visible: text.length > 0
                            text: [cell.part > 0.02 ? Math.round(cell.part * 100) + "%" : "",
                                   cell.unit.released ? Router.ago(cell.unit.released) : "", cell.unit.scanlator || ""].filter(Boolean).join(" · ")
                            color: cell.faint
                            elide: Text.ElideRight
                            font.family: Tv.sans
                            font.pixelSize: 22
                        }
                    }
                    Row {
                        id: marks
                        anchors.right: parent.right
                        anchors.rightMargin: 26
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 14
                        Icon { visible: list.bookmarks[cell.unit.key] === true; name: "bookmark-check"; size: 26; color: cell.faint }
                        Icon { visible: !!cell.job && cell.job.status === "done"; name: "download"; size: 26; color: cell.faint }
                        Icon { visible: cell.read; name: "check"; size: 28; color: cell.faint }
                    }
                    TapHandler {
                        onTapped: { list.forceActiveFocus(Qt.MouseFocusReason); list.current = cell.at; list.opened(cell.row) }
                        onLongPressed: { list.forceActiveFocus(Qt.MouseFocusReason); list.current = cell.at; list.menu(cell.row) }
                    }
                }
            }
        }
    }
}
