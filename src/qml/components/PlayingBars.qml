import QtQuick
import Scancore

// Something plays: three bars going up and down.
Row {
    id: bars
    property real tall: 16
    property color color: Theme.text
    property bool running: true
    height: tall
    spacing: 3
    Repeater {
        model: [0.55, 1, 0.7]
        Rectangle {
            id: beat
            required property real modelData
            required property int index
            property real level: 1
            anchors.bottom: parent.bottom
            width: 3
            height: Math.max(3, bars.tall * modelData * level)
            radius: 1.5
            color: bars.color
            SequentialAnimation on level {
                running: bars.running && !Motion.reduced
                loops: Animation.Infinite
                NumberAnimation { to: 0.35; duration: 380 + beat.index * 90; easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: 420 + beat.index * 70; easing.type: Easing.InOutSine }
            }
        }
    }
}
