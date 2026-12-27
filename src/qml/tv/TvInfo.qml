import QtQuick
import Scancore

// All that is known of a title: what it is about, whole, and its facts
// beside that, two to a line.
//   facts: [{ label, value }], those without a value left out.
Item {
    id: info
    property string text
    property string title
    property var facts: []
    property var tv: null
    // As many as its room has.
    property int lines: 14
    readonly property var known: facts.filter(f => f && f.value)
    // Longer than its room: a stop for the remote.
    readonly property alias stop: words.stop
    readonly property alias words: words
    readonly property real side: Math.min(700, Math.round(width * 0.4))
    implicitHeight: Math.max(words.height, grid.height)

    TvAbout {
        id: words
        width: info.width - info.side - 96
        lines: info.lines
        text: info.text
        title: info.title
        tv: info.tv
    }
    Grid {
        id: grid
        x: info.text.length > 0 ? info.width - info.side : 0
        width: info.side
        columns: 2
        columnSpacing: 40
        rowSpacing: 26
        Repeater {
            model: info.known
            Column {
                required property var modelData
                width: Math.floor((grid.width - grid.columnSpacing) / 2)
                spacing: 4
                Text {
                    width: parent.width
                    text: parent.modelData.label
                    color: Tv.textMuted
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 22
                }
                Text {
                    width: parent.width
                    text: String(parent.modelData.value)
                    textFormat: Text.PlainText
                    color: Tv.text
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
        }
    }
}
