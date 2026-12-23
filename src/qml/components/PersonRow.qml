import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Someone in a list: their face, their name and a word about them, and what
// can be done with them at the end (its children: buttons).
AbstractButton {
    id: row
    property var person: ({})
    property string detail: "@" + (person.username || "")
    property int face: 44
    default property alias buttons: corner.data
    implicitHeight: Math.round(64 * Math.max(1, Theme.textScale))
    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus
    Accessible.name: [Social.nameOf(person), detail].filter(Boolean).join(", ")
    onClicked: Router.openProfile(person.username)
    background: Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        radius: Theme.radiusLg
        color: row.pressed || row.hovered ? Theme.surface2 : "transparent"
        border.width: row.visualFocus ? 2 : 0
        border.color: Theme.accent
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        ProfileAvatar {
            id: picture
            anchors.verticalCenter: parent.verticalCenter
            width: row.face
            height: width
            url: row.person.avatarUrl || ""
            name: Social.nameOf(row.person)
        }
        Column {
            anchors.left: picture.right
            anchors.leftMargin: 13
            anchors.right: corner.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
                width: parent.width
                text: Social.nameOf(row.person)
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Math.round(15 * Theme.textScale)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                visible: text.length > 0
                text: row.detail
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Row {
            id: corner
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
        }
    }
}
