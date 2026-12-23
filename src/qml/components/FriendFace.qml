import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A friend as a round face with their name under it: a way to them, or (with
// `picks`) one to choose.
AbstractButton {
    id: face
    property var person: ({})
    property int size: 64
    property bool picks: false
    property bool on: false
    implicitWidth: size + 8
    implicitHeight: size + 7 + word.implicitHeight
    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus
    checkable: false
    Accessible.name: Social.nameOf(person)
    Accessible.checkable: picks
    Accessible.checked: on
    background: null
    contentItem: Item {
        Item {
            id: picture
            anchors.horizontalCenter: parent.horizontalCenter
            width: face.size
            height: width
            scale: face.pressed ? 0.94 : 1
            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
            ProfileAvatar {
                anchors.fill: parent
                url: face.person.avatarUrl || ""
                name: Social.nameOf(face.person)
                opacity: face.picks && !face.on ? 0.62 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }
            Rectangle {
                anchors.fill: parent
                anchors.margins: -4
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: Theme.accent
                visible: opacity > 0
                opacity: face.on || face.visualFocus ? 1 : face.hovered && !face.picks ? 0.35 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: -2
                width: 22
                height: 22
                radius: 11
                color: Theme.accent
                border.width: 2
                border.color: Theme.surface
                scale: face.on ? 1 : 0
                visible: scale > 0
                Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutBack } }
                Icon { anchors.centerIn: parent; name: "check"; size: 12; color: Theme.accentInk }
            }
        }
        Text {
            id: word
            y: picture.height + 7
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: Social.nameOf(face.person)
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: face.picks && !face.on ? Theme.textMuted : Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.Medium
        }
    }
}
