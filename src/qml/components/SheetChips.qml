import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A few choices in a sheet, side by side under their name. options:
// [{text, on, run, enabled}].
Column {
    id: group
    property string label: ""
    property var options: []
    readonly property var present: options.filter(o => o && o.visible !== false)
    width: parent ? parent.width : 300
    topPadding: 4
    spacing: 8
    visible: present.length > 0
    Text {
        visible: text.length > 0
        text: group.label
        color: Theme.textFaint
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
    }
    Flow {
        width: parent.width
        spacing: 8
        Repeater {
            // (By place: the one pressed keeps its button, and its press is
            // seen to the end.)
            model: group.present.length
            AbstractButton {
                id: chip
                required property int index
                readonly property var option: group.present[index] || ({})
                readonly property bool on: option.on === true
                implicitHeight: Math.round(36 * Math.max(1, Theme.textScale))
                implicitWidth: words.implicitWidth + 28
                enabled: option.enabled !== false
                opacity: enabled ? 1 : 0.45
                hoverEnabled: true
                Accessible.name: option.text || ""
                Accessible.role: Accessible.CheckBox
                Accessible.checked: on
                onClicked: option.run()
                background: Rectangle {
                    radius: Theme.pill(height)
                    color: chip.on ? Theme.accent : Theme.glass ? "transparent" : Theme.surface3
                    scale: chip.pressed ? 0.95 : 1
                    border.width: chip.visualFocus ? 2 : 0
                    border.color: Theme.text
                    GlassControl { visible: Theme.glass && !chip.on; radius: parent.radius; pressed: chip.pressed; hovered: chip.hovered }
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        color: chip.on ? Theme.accentInk : Theme.text
                        opacity: chip.hovered && !App.mobile ? 0.06 : 0
                    }
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                }
                contentItem: Item {
                    Text {
                        id: words
                        anchors.centerIn: parent
                        text: chip.option.text || ""
                        color: chip.on ? Theme.accentInk : Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.Medium
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                    }
                }
            }
        }
    }
}
