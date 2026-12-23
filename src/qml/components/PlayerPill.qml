import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Where the episode plays from: its source and quality, and pressed, what
// else there is.
AbstractButton {
    id: pill
    required property var watch
    // Under the picture on a phone: it fills its row.
    property bool big: false
    property string detail: watch.placeDetail
    readonly property bool more: watch.canChoosePlace
    readonly property real lead: (big ? 16.5 : 14) + (big ? 17 : 16) + (big ? 10 : 9)
    readonly property real tail: more ? (big ? 14 + 17 + 10 : 12 + 15 + 9) : 16
    readonly property real apart: detail ? (big ? 6 : 8) : 0
    text: watch.placeName
    enabled: more
    implicitHeight: big ? 44 : 38
    implicitWidth: Math.ceil(lead + name.implicitWidth + apart + quality.implicitWidth + tail)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: qsTr("Playing from") + ": " + [text, detail].filter(Boolean).join(", ")
    onClicked: watch.openPanel("from", pill)

    background: Rectangle {
        radius: PlayerLook.pill(height)
        color: pill.pressed ? PlayerLook.held : pill.hovered && !App.mobile ? Qt.rgba(1, 1, 1, 0.13) : PlayerLook.wash
        border.width: pill.visualFocus ? 2 : 0
        border.color: PlayerLook.text
        Behavior on color { ColorAnimation { duration: Motion.fast } }
    }
    contentItem: Item {
        Icon {
            x: pill.big ? 16.5 : 14
            anchors.verticalCenter: parent.verticalCenter
            name: "server"
            size: pill.big ? 17 : 16
            color: PlayerLook.soft
        }
        Text {
            id: name
            x: pill.lead
            // (The quality is the shorter one: it is what stays.)
            width: Math.min(implicitWidth, Math.max(0, pill.width - pill.lead - pill.tail - pill.apart - quality.width))
            anchors.verticalCenter: parent.verticalCenter
            text: pill.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: PlayerLook.text
            font.family: Theme.fontSans
            font.pixelSize: pill.big ? Theme.textMd : Theme.textSm
            font.weight: Font.DemiBold
        }
        Text {
            id: quality
            anchors.left: name.right
            anchors.leftMargin: pill.apart
            anchors.baseline: name.baseline
            width: Math.min(implicitWidth, (pill.width - pill.lead - pill.tail) * 0.55)
            text: pill.detail
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: PlayerLook.soft
            font.family: Theme.fontSans
            font.pixelSize: name.font.pixelSize
            font.weight: Font.Medium
            font.features: { "tnum": 1 }
        }
        Icon {
            visible: pill.more
            anchors.right: parent.right
            anchors.rightMargin: pill.big ? 14 : 12
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-down"
            size: pill.big ? 17 : 15
            color: PlayerLook.soft
        }
    }
}
