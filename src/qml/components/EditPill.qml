import QtQuick
import QtQuick.Controls.Basic
import Scancore

// At the end of a page whose parts can be arranged: its way to do that.
Item {
    id: foot
    signal clicked()
    width: parent ? parent.width : 400
    height: visible ? 26 + 44 : 0
    AbstractButton {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        height: 44
        width: line.width + 40
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        Accessible.name: label.text
        onClicked: foot.clicked()
        scale: Motion.pulseScale(pressed, 0.97)
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
        background: Rectangle {
            radius: Theme.pill(height)
            color: Theme.glass ? "transparent" : pill.hovered ? Theme.surface2 : Theme.surface
            GlassCard { radius: parent.radius; hovered: pill.hovered || pill.pressed }
            border.width: pill.visualFocus ? 2 : 0
            border.color: Theme.accent
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
        contentItem: Item {
            Row {
                id: line
                anchors.centerIn: parent
                spacing: 9
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "sliders-horizontal"; size: 18; color: Theme.textMuted }
                Text {
                    id: label
                    text: qsTr("Edit page")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
