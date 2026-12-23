import QtQuick
import Scancore

// The speaker or TV songs play on now, under the song's title.
Row {
    id: row
    property real room: 200
    property int size: 12
    spacing: 5
    Icon {
        id: mark
        anchors.verticalCenter: parent.verticalCenter
        name: "cast"
        size: row.size + 1
        color: Theme.accent
    }
    Text {
        width: Math.min(implicitWidth, Math.max(0, row.room - mark.width - row.spacing))
        text: AudioPlayer.deviceName
        color: Theme.accent
        font.family: Theme.fontSans
        font.pixelSize: row.size
        elide: Text.ElideRight
    }
}
