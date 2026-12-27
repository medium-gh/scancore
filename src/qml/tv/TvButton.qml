import QtQuick
import Scancore

// A button on the TV: a 72 px pill (grey, or glassy over pictures), or a
// round icon (`round`). White is the remote's place alone, so the main
// one (primary) only sits a shade above the rest.
TvControl {
    id: button
    property string text
    // Said only while the remote is on it (an icon until then).
    property string hint
    readonly property string said: text || (focused ? hint : "")
    property string icon
    // The icon after the label (Skip intro, Next episode).
    property bool iconAfter: false
    // "primary", "secondary", "glassy", "plain" (an icon on nothing) or "danger".
    property string kind: "secondary"
    property bool round: said.length === 0
    property int size: 72
    property int iconSize: round ? 30 : 26
    // A filled icon (the player's Play and Pause).
    property Component glyph: null
    // On (shuffle, repeat, an open panel).
    property bool on: false

    readonly property color fill: focused ? Tv.focus : on ? Tv.chosen
        : kind === "primary" ? Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.26)
        : kind === "glassy" ? Tv.glassy
        : kind === "plain" ? "transparent" : Tv.surface2
    readonly property color ink: kind === "danger" ? (focused ? "#b91c1c" : Tv.danger) : focused ? Tv.focusInk : Tv.text

    implicitHeight: size
    implicitWidth: round ? size : row.implicitWidth + 72
    opacity: enabled ? 1 : 0.4
    Accessible.name: text || hint
    Behavior on implicitWidth { enabled: button.hint.length > 0; NumberAnimation { duration: Tv.quick; easing.type: Easing.OutCubic } }

    Rectangle {
        id: body
        anchors.fill: parent
        radius: height / 2
        clip: button.hint.length > 0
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
                text: button.said
                color: button.ink
                font.family: Tv.sans
                font.pixelSize: 25
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
    }
}
