import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The user's playlists as covers, after the one that makes a new one.
Flow {
    id: grid
    property bool here: true
    readonly property var lists: { App.dependOn(Playlists.revision); return here ? Playlists.all() : [] }
    readonly property int across: Math.max(2, Math.floor((width + 14) / 170))
    readonly property real cell: Math.floor((width - 14 * (across - 1)) / across)
    spacing: 14

    component Tile: AbstractButton {
        id: tile
        property string detail
        default property alias art: picture.data
        width: grid.cell
        height: width + 50
        hoverEnabled: !Theme.touch
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: null
        contentItem: Item {
            Item {
                id: picture
                width: tile.width
                height: width
                scale: tile.pressed ? 0.97 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
            }
            Text {
                y: tile.width + 8
                width: parent.width
                text: tile.text
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                y: tile.width + 28
                width: parent.width
                text: tile.detail
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }
    Tile {
        id: fresh
        text: qsTr("New playlist")
        onClicked: Router.addToPlaylist([])
        Rectangle {
            anchors.fill: parent
            radius: Theme.radiusLg
            color: fresh.hovered ? Theme.surface2 : "transparent"
            border.width: 1
            border.color: Theme.borderStrong
            Icon { anchors.centerIn: parent; name: "plus"; size: 26; color: Theme.textMuted }
        }
    }
    Repeater {
        model: grid.lists
        Tile {
            id: tile
            required property var modelData
            text: modelData.title
            detail: modelData.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(modelData.count)
            onClicked: Router.openPlaylist(modelData)
            PlaylistArt { anchors.fill: parent; covers: tile.modelData.covers }
        }
    }
}
