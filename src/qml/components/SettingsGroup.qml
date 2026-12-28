import QtQuick
import Scancore

// A card of SettingRows with an optional small heading above and a note
// below.
Column {
    id: group
    property string title
    property string note
    default property alias rows: body.data

    width: parent ? parent.width : 600
    spacing: 10

    Text {
        visible: group.title.length > 0
        leftPadding: 4
        text: group.title
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd + 1
        font.weight: Font.DemiBold
    }

    Rectangle {
        width: parent.width
        // (A row that comes or goes with a switch does so softly.)
        EasedHeight { id: grown; of: body.height; shown: group.visible }
        height: grown.height
        clip: grown.moving
        radius: Math.round(18 * Theme.roundness)
        // Glass: a card of glass over the wallpaper.
        color: Theme.glass ? "transparent" : Theme.surface
        border.width: Theme.glass ? 0 : 1
        border.color: Theme.border
        GlassCard { radius: parent.radius; tint: 0.5 }
        Column {
            id: body
            width: parent.width
        }
    }

    Text {
        visible: group.note.length > 0
        width: parent.width
        leftPadding: 4
        rightPadding: 4
        text: group.note
        color: Theme.textFaint
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs + 1
        wrapMode: Text.Wrap
    }
}
