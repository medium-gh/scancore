import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A card of what else belongs to a title, one to a row. rows: [{icon,
// label, value, run, visible}].
Rectangle {
    id: card
    property var rows: []
    readonly property var present: Array.from(rows).filter(r => r && r.visible !== false)
    visible: present.length > 0
    implicitHeight: list.height
    radius: Theme.radiusLg
    color: Theme.surface

    Column {
        id: list
        width: parent.width
        Repeater {
            model: card.present
            AbstractButton {
                id: row
                required property var modelData
                required property int index
                width: list.width
                height: 52
                hoverEnabled: true
                Accessible.name: modelData.label + (modelData.value ? ", " + modelData.value : "")
                onClicked: modelData.run(row)
                background: Item {
                    Rectangle {
                        visible: row.index > 0
                        width: parent.width
                        height: 1
                        color: Theme.border
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 4
                        radius: Theme.radiusMd
                        color: Theme.alpha(Theme.text, row.pressed ? 0.08 : 0.04)
                        visible: row.hovered || row.pressed || row.visualFocus
                        border.width: row.visualFocus ? 2 : 0
                        border.color: Theme.accent
                    }
                }
                contentItem: Item {
                    Icon {
                        id: glyph
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.modelData.icon
                        size: 19
                        color: Theme.textMuted
                    }
                    Text {
                        id: label
                        x: 49
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - x - 44)
                        text: row.modelData.label
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(15 * Theme.textScale)
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: next.left
                        anchors.rightMargin: 8
                        width: Math.min(implicitWidth, Math.max(0, next.x - label.x - label.width - 24))
                        text: row.modelData.value || ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                    }
                    Icon {
                        id: next
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: row.modelData.external ? "external-link" : "chevron-right"
                        size: 18
                        color: Theme.textFaint
                    }
                }
            }
        }
    }
}
