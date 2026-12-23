import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Titles by day: a heading for each, its lines under it, side by side where
// there is room. days: [{label, items}]; `cell` draws one (it reads its item
// as `parent.entry`).
ListView {
    id: list
    property var days: []
    property Component cell
    property Arrive arrive: null
    readonly property int across: 32
    property int columns: width >= 960 ? 3 : width >= 720 ? 2 : 1
    readonly property real cellWidth: Math.floor((width - 2 * Theme.gutter - (columns - 1) * across) / columns)
    readonly property var lines: {
        const out = [], n = columns
        for (const d of days) {
            out.push({ label: d.label, first: out.length === 0 })
            for (let i = 0; i < d.items.length; i += n) out.push({ cells: d.items.slice(i, i + n) })
        }
        return out
    }
    anchors.fill: parent
    model: lines
    clip: true
    maximumFlickVelocity: Motion.flickVelocity
    flickDeceleration: Motion.flickDeceleration
    boundsBehavior: Flickable.StopAtBounds
    bottomMargin: 40 + GlassScene.clearance
    // Rows made a little before they are in sight.
    cacheBuffer: Math.max(0, Math.round(height * 0.6))
    ScrollBar.vertical: ScScrollBar {}
    WheelScroll {}
    Component.onCompleted: GlassScene.track(list)
    // The list arrives after the header is laid out, and a new model left
    // the view below the title: until the reader scrolls, it stays at the
    // very top.
    property bool touched: false
    onMovementStarted: touched = true
    function toTop() { if (!touched) Qt.callLater(() => { if (list && !list.touched) list.positionViewAtBeginning() }) }
    onModelChanged: toTop()
    Connections {
        target: list.headerItem
        function onHeightChanged() { list.toTop() }
    }

    delegate: Loader {
        id: line
        required property var modelData
        width: list.width
        sourceComponent: modelData.cells ? cells : heading
        opacity: list.arrive ? list.arrive.shown : 1
        transform: Translate { x: list.arrive ? list.arrive.dx : 0; y: list.arrive ? list.arrive.dy : 0 }
        Component {
            id: heading
            Item {
                implicitHeight: (line.modelData.first ? 0 : Theme.compact ? 16 : 20) + name.implicitHeight + 4
                Text {
                    id: name
                    x: Theme.gutter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 4
                    text: line.modelData.label
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Math.round(17 * Theme.textScale)
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
            }
        }
        Component {
            id: cells
            Row {
                leftPadding: Theme.gutter
                spacing: list.across
                Repeater {
                    model: line.modelData.cells
                    Loader {
                        required property var modelData
                        readonly property var entry: modelData
                        width: list.cellWidth
                        sourceComponent: list.cell
                    }
                }
            }
        }
    }
}
