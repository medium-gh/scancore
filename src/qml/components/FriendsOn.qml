import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The friends who read or watch this title, in a line; a press lists them.
AbstractButton {
    id: line
    property string media: "comic"
    // Its names: friends may have it under another one.
    property var titles: []
    readonly property string title: titles[0] || ""
    readonly property var list: Social.readersOf(media, title)
    visible: list.length > 0
    implicitHeight: 48
    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus
    Accessible.name: Social.readersText(list)
    onClicked: list.length === 1 ? Router.openProfile(list[0].user.username) : Router.showPeople("readers", list)
    function look() { if (title) Social.lookUp(media, titles) }
    // (Asked once the friends themselves are known.)
    readonly property string about: Social.sends && Social.friends.length > 0 ? media + title : ""
    onAboutChanged: if (about) Qt.callLater(look)
    Component.onCompleted: if (about) Qt.callLater(look)
    background: Rectangle {
        radius: Theme.pill(height)
        color: Theme.glass ? "transparent" : line.pressed || line.hovered ? Theme.surface2 : Theme.surface
        border.width: line.visualFocus ? 2 : 0
        border.color: Theme.accent
        GlassControl { visible: Theme.glass; radius: parent.radius; pressed: line.pressed; hovered: line.hovered }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        FacePile {
            id: faces
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            people: line.list.map(f => f.user)
            edge: Theme.surface
        }
        Text {
            anchors.left: faces.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: 18
            anchors.verticalCenter: parent.verticalCenter
            text: Social.readersText(line.list)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.Medium
        }
    }
}
