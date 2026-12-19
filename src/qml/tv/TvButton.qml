import QtQuick
import Scancore

// A button on the TV: a 72 px pill (primary white, secondary grey, glassy
// over pictures), or a round icon (`round`).
TvControl {
    id: button
    property string text
    property string icon
    // The icon after the label (Skip intro, Next episode).
    property bool iconAfter: false
    // "primary", "secondary", "glassy", "plain" (an icon on nothing) or "danger".
    property string kind: "secondary"
    property bool round: text.length === 0
    property int size: 72
    property int iconSize: round ? 30 : 26
    // A filled icon (the player's Play and Pause).
    property Component glyph: null
    property color ringGap: Tv.bg

    readonly property color fill: kind === "primary" ? Tv.text
        : kind === "glassy" ? Tv.glassy
        : kind === "plain" ? "transparent" : Tv.surface2
    readonly property color ink: kind === "primary" ? Tv.bg : kind === "danger" ? Tv.danger : Tv.text

    implicitHeight: size
    implicitWidth: round ? size : row.implicitWidth + 72
    opacity: enabled ? 1 : 0.4

    Rectangle {
        id: body
        anchors.fill: parent
        radius: height / 2
        color: button.fill
        scale: button.pressedNow ? 0.95 : 1
        Behavior on scale { NumberAnimation { duration: Tv.ms(140); easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: Tv.quick } }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 14
            layoutDirection: button.iconAfter ? Qt.RightToLeft : Qt.LeftToRight
            Loader {
                anchors.verticalCenter: parent.verticalCenter
                active: button.glyph !== null
                sourceComponent: button.glyph
            }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                visible: button.icon.length > 0 && !button.glyph
                name: button.icon
                size: button.iconSize
                color: button.ink
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0
                text: button.text
                color: button.ink
                font.family: Tv.sans
                font.pixelSize: 25
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
        TvRing { on: button.focused; radius: body.radius; gap: button.ringGap }
    }
}
