import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One thing to do, or to switch, in a sheet.
AbstractButton {
    id: row
    property string iconName: ""
    property string value: ""
    property bool danger: false
    // Carries a switch, drawn as `checked` says.
    property bool switches: false
    width: parent ? parent.width : 300
    implicitHeight: 52
    opacity: enabled ? 1 : 0.45
    hoverEnabled: true
    Accessible.name: text + (value ? ", " + value : "")
    Accessible.role: switches ? Accessible.CheckBox : Accessible.Button
    background: Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -10
        anchors.rightMargin: -10
        radius: Theme.radiusMd
        color: Theme.alpha(Theme.text, row.pressed ? 0.08 : row.hovered || row.visualFocus ? 0.05 : 0)
    }
    contentItem: Item {
        Icon {
            id: glyph
            visible: row.iconName.length > 0
            anchors.verticalCenter: parent.verticalCenter
            name: row.iconName
            size: 20
            color: row.danger ? Theme.danger : Theme.textMuted
        }
        Text {
            id: label
            x: glyph.visible ? 36 : 0
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - x - (row.switches ? 56 : 0))
            text: row.text
            elide: Text.ElideRight
            color: row.danger ? Theme.danger : Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Math.round(15 * Theme.textScale)
        }
        Text {
            visible: !row.switches && text.length > 0
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, parent.width - label.x - label.width - 16))
            horizontalAlignment: Text.AlignRight
            text: row.value
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        Toggle {
            visible: row.switches
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            checked: row.checked
            focusPolicy: Qt.NoFocus
            // The row is the button.
            enabled: false
            opacity: 1
        }
    }
}
