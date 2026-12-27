import QtQuick
import Scancore

// A word to choose among others on the TV (a list, a kind, a range of
// episodes): grey while chosen, white where the remote is.
TvControl {
    id: pill
    property string text
    // How many it holds, after the word.
    property string count
    property string icon
    property bool on: false
    // Opens a list to choose from.
    property bool more: false
    // A dot of this colour before the word (a source's).
    property color dot: "transparent"
    property real most: 600
    implicitHeight: 56
    implicitWidth: Math.min(most, row.implicitWidth + 52)
    Accessible.role: Accessible.RadioButton
    Accessible.name: text
    Accessible.checked: on

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: pill.focused ? Tv.focus : pill.on ? Tv.chosen : "transparent"
        border.width: pill.focused || pill.on ? 0 : 1.5
        border.color: Tv.border
        scale: pill.pressedNow ? 0.96 : 1
        Behavior on color { ColorAnimation { duration: Tv.quick } }
        Behavior on scale { NumberAnimation { duration: Tv.ms(120) } }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: 12
        Rectangle {
            visible: pill.dot.a > 0
            anchors.verticalCenter: parent.verticalCenter
            width: 10
            height: 10
            radius: 5
            color: pill.dot
        }
        Icon {
            visible: pill.icon.length > 0
            anchors.verticalCenter: parent.verticalCenter
            name: pill.icon
            size: 24
            color: pill.focused ? Tv.focusInk : pill.on ? Tv.text : Tv.textMuted
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, pill.most - 52 - (pill.icon ? 36 : 0) - (pill.count ? 40 : 0) - (pill.dot.a > 0 ? 22 : 0) - (pill.more ? 36 : 0))
            text: pill.text
            elide: Text.ElideRight
            color: pill.focused ? Tv.focusInk : pill.on ? Tv.text : Tv.textSoft
            font.family: Tv.sans
            font.pixelSize: 22
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        Text {
            visible: pill.count.length > 0
            anchors.verticalCenter: parent.verticalCenter
            text: pill.count
            color: pill.focused ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.6) : Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 22
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        Icon {
            visible: pill.more
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-down"
            size: 24
            color: pill.focused ? Tv.focusInk : Tv.textMuted
        }
    }
}
