import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The one white button of a details page: goes on with it. How far along
// that is runs along its lower edge.
AbstractButton {
    id: pill
    property string iconName: "play"
    property string detail
    // 0..1; below 0: nothing begun.
    property real share: -1
    property bool busy: false
    // The detail under the words instead of after them.
    property bool twoLines: false
    // A TV's remote lands here when the page opens.
    readonly property bool remoteFirst: true

    implicitHeight: 52
    implicitWidth: words.implicitWidth + 18 + 10 + 44 + (twoLines || !detail ? 0 : more.implicitWidth + 10)
    hoverEnabled: true
    Accessible.name: text + (detail ? ", " + detail : "")
    font.family: Theme.fontSans
    font.pixelSize: Math.round(15 * Theme.textScale)
    font.weight: Font.DemiBold

    background: Rectangle {
        radius: Theme.pill(height)
        color: Theme.accent
        scale: Motion.pulseScale(pill.pressed, 0.975)
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
        // The same shape again, seen only along its lower edge.
        Item {
            visible: pill.share > 0
            anchors.bottom: parent.bottom
            width: parent.width * Math.min(1, pill.share)
            height: 3
            clip: true
            Rectangle {
                y: parent.height - height
                width: pill.width
                height: pill.height
                radius: Theme.pill(height)
                color: Theme.mix(Theme.accent, Theme.accentInk, 0.55)
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.accentInk
            opacity: pill.pressed ? 0.12 : pill.hovered ? 0.06 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
        Rectangle {
            visible: pill.visualFocus
            anchors.fill: parent
            anchors.margins: 2
            radius: Theme.pill(height)
            color: "transparent"
            border.width: 1.5
            border.color: Theme.alpha(Theme.accentInk, 0.7)
        }
    }
    contentItem: Item {
        Row {
            id: line
            anchors.centerIn: parent
            spacing: pill.twoLines ? 12 : 10
            readonly property real mark: pill.twoLines ? 20 : 18
            readonly property real room: pill.width - 28 - mark - spacing
            Item {
                width: line.mark
                height: line.mark
                anchors.verticalCenter: parent.verticalCenter
                Icon { anchors.centerIn: parent; visible: !pill.busy; name: pill.iconName; size: line.mark; color: Theme.accentInk }
                Spinner { anchors.centerIn: parent; visible: pill.busy; size: 16; color: Theme.accentInk }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    id: words
                    width: Math.min(implicitWidth, line.room - (more.visible ? more.width + line.spacing : 0))
                    text: pill.text
                    elide: Text.ElideRight
                    font: pill.font
                    color: Theme.accentInk
                }
                Text {
                    visible: pill.twoLines && text.length > 0
                    width: Math.min(implicitWidth, line.room)
                    text: pill.detail
                    elide: Text.ElideRight
                    color: Theme.alpha(Theme.accentInk, 0.68)
                    font.family: Theme.fontSans
                    font.pixelSize: Math.round(12 * Theme.textScale)
                    font.weight: Font.Medium
                }
            }
            Text {
                id: more
                // Only when both fit.
                visible: !pill.twoLines && text.length > 0 && words.implicitWidth + implicitWidth + line.spacing <= line.room
                anchors.verticalCenter: parent.verticalCenter
                text: pill.detail
                color: Theme.alpha(Theme.accentInk, 0.68)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
            }
        }
    }
}
