import QtQuick
import Scancore

// Three bars that move with a song (or an audiobook) playing, still while it is paused.
Row {
    id: bars
    property color color: "#ffffff"
    height: 28
    spacing: Math.round(height / 7)
    Repeater {
        model: 3
        Rectangle {
            id: bar
            required property int index
            anchors.bottom: parent.bottom
            width: Math.max(3, Math.round(bars.height / 6))
            height: bars.height
            radius: width / 2
            color: bars.color
            transformOrigin: Item.Bottom
            scale: 1
            // Drawn at full height and squeezed: only the picture moves.
            property real part: 0.35
            transform: Scale { origin.y: bar.height; yScale: bar.part }
            SequentialAnimation on part {
                running: bars.visible && (AudioPlayer.playing || Audiobooks.playing) && !Tv.still
                loops: Animation.Infinite
                NumberAnimation { to: [0.9, 0.6, 1][bar.index]; duration: 300 + bar.index * 80; easing.type: Easing.InOutSine }
                NumberAnimation { to: [0.35, 0.3, 0.45][bar.index]; duration: 300 + bar.index * 80; easing.type: Easing.InOutSine }
            }
        }
    }
}
