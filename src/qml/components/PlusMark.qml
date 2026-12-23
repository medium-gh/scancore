import QtQuick
import Scancore

// Beside the name of someone with Plus.
Rectangle {
    id: mark
    property int textSize: Theme.textXs
    implicitWidth: label.implicitWidth + 14
    implicitHeight: label.implicitHeight + 5
    radius: Theme.pill(height)
    color: Theme.accent
    Text {
        id: label
        anchors.centerIn: parent
        text: qsTr("Plus")
        color: Theme.accentInk
        font.family: Theme.fontSans
        font.pixelSize: mark.textSize
        font.weight: Font.Bold
    }
}
