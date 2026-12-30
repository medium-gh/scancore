import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Selectable pill used for filters and source pickers.
AbstractButton {
    id: chip
    property bool selected: checked
    // A filter turned around ("not downloaded"): outlined in the accent,
    // struck through.
    property bool excluded: false
    property string iconName
    property string detail
    // After the label, as a menu's chevron.
    property string trailingIcon
    // A colour dot before the label (theme presets).
    property color dot: "transparent"

    // As the pages' rows of them are: higher, and with a small dot.
    property bool roomy: false

    checkable: false
    hoverEnabled: true
    implicitHeight: roomy ? 40 : 32
    containmentMask: Theme.touch ? TouchArea.around(width, height) : null
    implicitWidth: row.implicitWidth + (!roomy ? 26 : text ? 30 : 22)
    font.family: Theme.fontSans
    font.pixelSize: roomy ? Theme.textMd : Theme.textSm
    font.weight: roomy ? (selected ? Font.DemiBold : Font.Medium) : Font.Medium
    opacity: enabled ? 1 : 0.45

    readonly property bool glassy: Theme.glass && !selected && !excluded
    background: Rectangle {
        radius: Theme.pill(height)
        // Glass: chips are glass (the chosen one keeps the accent).
        color: chip.glassy ? "transparent" : chip.selected ? Theme.accent : chip.excluded ? Theme.alpha(Theme.accent, 0.14)
            : chip.hovered ? Theme.surface3 : Theme.surface2
        border.width: chip.excluded ? 1.5 : chip.selected || chip.glassy || chip.roomy ? 0 : 1
        border.color: chip.excluded ? Theme.accent : Theme.border
        scale: Motion.pulseScale(chip.pressed && !chip.glassy)
        GlassControl { visible: chip.glassy; radius: parent.radius; pressed: chip.pressed; hovered: chip.hovered }
        Behavior on color { ColorAnimation { duration: Motion.fast } }
        Behavior on scale { NumberAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        implicitWidth: row.implicitWidth
        implicitHeight: row.implicitHeight
        Row {
            id: row
            anchors.centerIn: parent
            spacing: chip.roomy ? 7 : 6
            Rectangle {
                visible: chip.dot.a > 0
                width: chip.roomy ? 8 : 12
                height: width
                radius: width / 2
                color: chip.dot
                border.width: chip.roomy ? 0 : 1
                border.color: Theme.alpha(chip.selected ? Theme.accentInk : Theme.text, 0.3)
                anchors.verticalCenter: parent.verticalCenter
            }
            Icon {
                visible: chip.iconName.length > 0
                name: chip.iconName
                size: chip.roomy ? (chip.text ? 16 : 18) : 14
                color: chip.selected ? Theme.accentInk : chip.excluded ? Theme.accent : chip.roomy ? Theme.text : Theme.textMuted
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                text: chip.text
                font.family: chip.font.family
                font.pixelSize: chip.font.pixelSize
                font.weight: chip.font.weight
                font.strikeout: chip.excluded
                color: chip.selected ? Theme.accentInk : chip.excluded ? Theme.accent : Theme.text
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: chip.detail.length > 0
                text: chip.detail
                font.family: Theme.fontSans
                font.pixelSize: chip.roomy ? Math.round(12.5 * Theme.textScale) : Theme.textXs
                color: chip.selected ? Theme.alpha(Theme.accentInk, 0.7) : chip.roomy ? Theme.textMuted : Theme.textFaint
                anchors.verticalCenter: parent.verticalCenter
            }
            Icon {
                visible: chip.trailingIcon.length > 0
                name: chip.trailingIcon
                size: 14
                color: chip.selected ? Theme.accentInk : Theme.textMuted
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
