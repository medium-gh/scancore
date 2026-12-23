import QtQuick
import Scancore

// An episode that is not in the original story.
Rectangle {
    id: mark
    property bool dark: false
    property color ink: dark ? PlayerLook.warning : Theme.eink ? "#000000" : Theme.warning
    width: word.implicitWidth + 14
    height: word.implicitHeight + 4
    radius: Theme.roundness > 0 ? 5 : 0
    color: Theme.alpha(ink, 0.16)
    border.width: Theme.eink && !dark ? 1 : 0
    border.color: ink
    Text {
        id: word
        anchors.centerIn: parent
        text: qsTr("Filler")
        color: mark.ink
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs
        font.weight: Font.Bold
    }
}
