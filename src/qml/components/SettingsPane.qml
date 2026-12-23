import QtQuick
import Scancore

// One Settings category's groups; the page it is on shows its name.
Column {
    id: pane
    property string title
    property string iconName
    property color tint: Theme.textMuted
    default property alias groups: body.data

    width: parent ? parent.width : 700

    Column {
        id: body
        width: parent.width
        spacing: 28
    }
}
