import QtQuick
import Scancore

// A profile on the TV: its first letter on its colour.
Rectangle {
    id: avatar
    property var profile: ({})
    property string name: profile.name || qsTr("Main")
    property int size: 200
    width: size
    height: size
    radius: size / 2
    color: profile.color || "#6366f1"
    Behavior on color { ColorAnimation { duration: Tv.move } }
    Text {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: -avatar.size * 0.02
        text: avatar.name.charAt(0).toUpperCase()
        color: "#ffffff"
        font.family: Tv.display
        font.pixelSize: Math.round(avatar.size * 0.44)
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
    }
}
