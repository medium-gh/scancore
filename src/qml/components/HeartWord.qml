import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A small heart on something a friend did, and how many it has. On one's
// own it only counts.
AbstractButton {
    id: heart
    property bool on: false
    property int count: 0
    property bool own: false
    signal turned(bool on)
    visible: !own || count > 0
    enabled: !own
    opacity: 1
    implicitWidth: Math.max(40, shape.width + (many.visible ? many.implicitWidth + 5 : 0) + 20)
    implicitHeight: 40
    hoverEnabled: !Theme.touch
    focusPolicy: own ? Qt.NoFocus : Qt.TabFocus
    Accessible.name: own ? qsTr("%1 hearts").arg(count) : on ? qsTr("Remove heart") : qsTr("Heart")
    Accessible.checkable: !own
    Accessible.checked: on
    onClicked: { if (!on) beat.restart(); turned(!on) }
    background: Rectangle {
        radius: Theme.pill(height)
        color: Theme.alpha(Theme.text, heart.pressed ? 0.12 : heart.hovered ? 0.07 : 0)
        border.width: heart.visualFocus ? 2 : 0
        border.color: Theme.accent
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Row {
            anchors.centerIn: parent
            spacing: 5
            Icon {
                id: shape
                name: heart.on || heart.own ? "heart-filled" : "heart"
                size: 17
                color: heart.on ? Theme.text : Theme.textFaint
            }
            Text {
                id: many
                visible: heart.count > 0
                anchors.verticalCenter: parent.verticalCenter
                text: heart.count
                color: heart.on ? Theme.text : Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
            }
        }
    }
    SequentialAnimation {
        id: beat
        NumberAnimation { target: shape; property: "scale"; to: 0.7; duration: Motion.instant; easing.type: Easing.OutQuad }
        NumberAnimation { target: shape; property: "scale"; to: 1; duration: Motion.slow; easing.type: Easing.OutBack; easing.overshoot: 3.2 }
    }
}
