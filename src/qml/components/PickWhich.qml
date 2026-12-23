import QtQuick
import Scancore

// Which rows of a list to pick at once, in one line. choices: [{text, run,
// visible}].
Item {
    id: row
    property var choices: []
    width: parent ? parent.width : 400
    height: line.height + 20
    ChipRow {
        id: line
        y: 10
        Repeater {
            model: row.choices.filter(c => c && c.visible !== false)
            Chip {
                required property var modelData
                text: modelData.text
                onClicked: modelData.run()
            }
        }
    }
}
