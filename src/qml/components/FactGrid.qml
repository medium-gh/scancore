import QtQuick
import Scancore

// What is known of a title, two to a line. facts: [{label, value, links:
// [{text, run}]}]; those without a value are left out.
Grid {
    id: grid
    property var facts: []
    readonly property var known: facts.filter(f => f && (!!f.value || (f.links && f.links.length > 0)))
    property real valueSize: Math.round(15 * Theme.textScale)
    readonly property real cell: Math.floor((width - columnSpacing) / 2)
    columns: 2
    columnSpacing: 16
    rowSpacing: 14
    visible: known.length > 0

    Repeater {
        model: grid.known
        Column {
            id: fact
            required property var modelData
            width: grid.cell
            spacing: 2
            Text {
                text: fact.modelData.label
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Math.round(12 * Theme.textScale)
            }
            Text {
                visible: !fact.modelData.links
                width: parent.width
                text: fact.modelData.value || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: grid.valueSize
                font.weight: Font.Medium
            }
            Flow {
                visible: !!fact.modelData.links
                width: parent.width
                Repeater {
                    model: fact.modelData.links || []
                    Text {
                        id: link
                        required property var modelData
                        required property int index
                        width: Math.min(implicitWidth, fact.width)
                        text: modelData.text + (index < fact.modelData.links.length - 1 ? ", " : "")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: grid.valueSize
                        font.weight: Font.Medium
                        font.underline: over.hovered || activeFocus
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Link
                        Accessible.name: modelData.text
                        Accessible.onPressAction: modelData.run()
                        Keys.onReturnPressed: modelData.run()
                        HoverHandler { id: over; cursorShape: Qt.PointingHandCursor }
                        TapHandler { onTapped: link.modelData.run() }
                    }
                }
            }
        }
    }
}
