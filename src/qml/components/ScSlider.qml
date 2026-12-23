import QtQuick
import QtQuick.Controls.Basic
import Scancore

Slider {
    id: control
    implicitWidth: 200
    implicitHeight: 26
    hoverEnabled: true
    property color fill: Theme.accent
    property color track: Theme.surface3

    background: Rectangle {
        x: control.leftPadding
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: control.availableWidth
        height: control.hovered || control.pressed ? 6 : 4
        radius: height / 2
        color: control.track
        Behavior on height { NumberAnimation { duration: Motion.fast } }
        Rectangle {
            width: control.visualPosition * parent.width
            height: parent.height
            radius: height / 2
            color: control.fill
        }
    }
    handle: Rectangle {
        x: control.leftPadding + control.visualPosition * (control.availableWidth - width)
        y: control.topPadding + control.availableHeight / 2 - height / 2
        width: control.pressed ? 18 : 16
        height: width
        radius: width / 2
        color: "#ffffff"
        border.width: 1
        border.color: Theme.borderStrong
        Behavior on width { NumberAnimation { duration: Motion.fast } }
    }
}
