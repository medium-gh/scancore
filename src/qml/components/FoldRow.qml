import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Those before the one watched, in one row: pressed, they are listed again.
AbstractButton {
    id: fold
    property bool open: false
    // There are some.
    property bool there: true
    // All of them finished.
    property bool done: true
    property bool dark: false
    property color ink: dark ? PlayerLook.quiet : Theme.textFaint
    property color wash: dark ? PlayerLook.text : Theme.text
    property real sides: Theme.gutter
    height: there ? 44 : 0
    visible: height > 0
    opacity: there ? 1 : 0
    clip: height < 44
    enabled: there
    Behavior on height { enabled: fold.settled; NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
    Behavior on opacity { enabled: fold.settled; NumberAnimation { duration: Motion.normal } }
    // (Not as its page opens.)
    property bool settled: false
    Timer { interval: 600; running: !fold.settled; onTriggered: fold.settled = true }
    hoverEnabled: true
    background: Rectangle {
        anchors.fill: parent
        anchors.leftMargin: fold.sides - 12
        anchors.rightMargin: fold.sides - 12
        radius: Theme.radiusMd
        color: Theme.alpha(fold.wash, fold.pressed ? 0.08 : fold.hovered || fold.visualFocus ? 0.05 : 0)
    }
    contentItem: Item {
        Icon {
            id: tick
            x: fold.sides
            anchors.verticalCenter: parent.verticalCenter
            name: fold.done ? "check" : "list"
            size: 16
            color: fold.ink
        }
        Text {
            anchors.left: tick.right
            anchors.leftMargin: 10
            anchors.right: way.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            // (Its last words stay as it goes.)
            property string says: ""
            Binding on says { when: fold.text.length > 0; value: fold.text; restoreMode: Binding.RestoreNone }
            text: says
            elide: Text.ElideRight
            color: fold.ink
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        Icon {
            id: way
            anchors.right: parent.right
            anchors.rightMargin: fold.sides
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-down"
            size: 18
            color: fold.ink
            rotation: fold.open ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        }
    }
}
