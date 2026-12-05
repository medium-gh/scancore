import QtQuick
import Scancore

// A profile's round mark (Profiles): its first letter on its colour.
Rectangle {
    id: mark
    property var profile: ({})
    property int size: 40
    readonly property string label: profile.name || qsTr("Main")
    width: size
    height: size
    radius: size / 2
    color: profile.color || Theme.accent
    Text {
        anchors.centerIn: parent
        text: mark.label.charAt(0).toUpperCase()
        color: "white"
        font.family: Theme.fontDisplay
        font.pixelSize: Math.round(mark.size * 0.44)
        font.weight: Font.DemiBold
    }
}
