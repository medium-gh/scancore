import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Ten numbers side by side, to give a title a score.
Row {
    id: line
    property int score: 0
    property color ink: Theme.text
    property color cell: Theme.surface2
    property color wash: Theme.alpha(Theme.text, 0.1)
    property color lit: Theme.accent
    property color litInk: Theme.accentInk
    // The one under the pointer: all up to it light up.
    property int over: 0
    signal picked(int score)
    spacing: 4
    height: 40

    Repeater {
        model: 10
        AbstractButton {
            id: number
            required property int index
            readonly property int value: index + 1
            readonly property bool on: value <= line.score
            width: Math.floor((line.width - line.spacing * 9) / 10)
            height: line.height
            hoverEnabled: !App.mobile
            focusPolicy: Qt.TabFocus
            Accessible.name: value + " / 10"
            onHoveredChanged: if (hovered) line.over = value; else if (line.over === value) line.over = 0
            onClicked: line.picked(value)
            background: Rectangle {
                radius: Math.min(Theme.radiusMd, height / 2)
                color: number.on ? line.lit : number.down || number.value <= line.over ? line.wash : line.cell
                border.width: number.visualFocus ? 2 : 0
                border.color: line.ink
                Behavior on color { ColorAnimation { duration: Motion.fast } }
            }
            contentItem: Text {
                text: number.value
                color: number.on ? line.litInk : line.ink
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm + 1
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }
    }
}
