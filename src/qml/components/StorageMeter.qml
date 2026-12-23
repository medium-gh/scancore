import QtQuick
import Scancore

// How much of an account's sync storage is used.
Column {
    id: meter
    property real used: 0
    property real total: 1
    readonly property bool over: used > total
    readonly property real share: Math.min(1, used / Math.max(1, total))

    width: parent ? parent.width : 300
    spacing: 9
    Accessible.role: Accessible.ProgressBar
    Accessible.name: label.text + ", " + figure.text

    Item {
        width: parent.width
        height: figure.implicitHeight
        Text {
            id: label
            width: parent.width - figure.width - 12
            anchors.baseline: figure.baseline
            text: qsTr("Sync storage")
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            elide: Text.ElideRight
        }
        Text {
            id: figure
            anchors.right: parent.right
            text: qsTr("%1 of %2").arg(App.formatBytes(meter.used)).arg(App.formatBytes(meter.total))
            color: meter.over ? Theme.danger : Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.DemiBold
        }
    }
    Rectangle {
        width: parent.width
        height: 8
        radius: Theme.pill(height)
        color: Theme.glass ? Theme.alpha(Theme.text, 0.14) : Theme.surface3
        Rectangle {
            width: meter.used > 0 ? Math.max(height, parent.width * meter.share) : 0
            height: parent.height
            radius: parent.radius
            color: meter.over ? Theme.danger : Theme.accent
            Behavior on width { NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate } }
        }
    }
}
