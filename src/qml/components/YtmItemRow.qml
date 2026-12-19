import QtQuick
import QtQuick.Controls.Basic
import Scancore

// An album, artist or playlist in a list (YouTube Music): its cover, round
// for an artist, its name and what it is. Tapping opens it.
AbstractButton {
    id: row
    property var item: ({})
    // Text colour (white over Now Playing).
    property color ink: Theme.text
    implicitHeight: 64
    hoverEnabled: !Theme.touch
    Accessible.name: item.title || ""
    onClicked: Router.openMusicItem(item)
    readonly property string kindName: ({ album: qsTr("Album"), single: qsTr("Single"), artist: qsTr("Artist"),
                                          playlist: qsTr("Playlist"), mix: qsTr("Mix") })[item.kind] || ""

    background: Rectangle {
        radius: Theme.radiusMd
        color: row.hovered || row.activeFocus ? Theme.alpha(row.ink, 0.08) : "transparent"
    }
    contentItem: Item {
        Cover {
            id: art
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 48
            radius: row.item.round ? 24 : Theme.radiusSm
            source: row.item.cover || ""
            title: row.item.title || ""
        }
        Column {
            anchors.left: art.right
            anchors.leftMargin: 12
            anchors.right: chevron.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Text {
                width: parent.width
                text: row.item.title || ""
                color: row.ink
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: [row.kindName, row.item.subtitle || ""].filter((s, i) => s && (i === 0 || s !== row.kindName)).join(" · ")
                color: Theme.alpha(row.ink, 0.65)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Icon {
            id: chevron
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            name: "chevron-right"
            size: 16
            color: Theme.alpha(row.ink, 0.65)
        }
    }
}
