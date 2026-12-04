import QtQuick
import Scancore

// In a reader, where a picture the reader hid (PageFilter) would be: says
// so, and shows it here when asked.
Rectangle {
    id: card
    signal show()
    width: row.width + 20
    height: 40
    radius: height / 2
    color: "#1c1c1f"
    border.width: 1
    border.color: "#2e2e33"
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 10
        Icon { anchors.verticalCenter: parent.verticalCenter; name: "eye-off"; size: 15; color: "#8b8b94" }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Hidden picture")
            color: "#a0a0a8"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
        ScButton {
            anchors.verticalCenter: parent.verticalCenter
            compact: true
            variant: "ghost"
            text: qsTr("Show")
            onClicked: card.show()
        }
    }
}
