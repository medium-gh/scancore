import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A music source's shelves (Music app mode): songs four to a column,
// albums, artists and playlists as covers, and moods as coloured tiles.
// A song plays with its shelf as the queue; anything else opens.
Column {
    id: shelves
    // [{title, subtitle, kind: songs | items | categories, items}]
    property var model: []
    property real side: Theme.gutter
    readonly property real inner: width - 2 * side
    spacing: Theme.sectionGap

    function open(item) { Router.openMusicItem(item) }

    Repeater {
        model: shelves.model
        Column {
            id: shelf
            required property var modelData
            readonly property var s: modelData
            width: shelves.width
            spacing: 2

            // Its name (a lone item's shelf has none).
            ShelfHead {
                readonly property bool leads: !!shelf.s.more && !!shelf.s.more.kind && shelf.s.more.kind !== "search"
                visible: shelf.s.title.length > 0 && shelf.s.kind !== "items"
                title: shelf.s.title
                note: shelf.s.subtitle
                quiet: shelf.s.kind === "songs" && shelf.s.items.length > 4 ? qsTr("Play all") : ""
                more: leads ? qsTr("More") : ""
                onAction: shelves.open(shelf.s.more)
                onQuietAction: MusicQueue.playList(shelf.s.items, 0)
            }

            // Songs: columns of four, sliding sideways.
            SongColumns { songs: shelf.s.kind === "songs" ? shelf.s.items : [] }

            // Albums, artists, playlists.
            Shelf {
                visible: shelf.s.kind === "items"
                width: parent.width
                title: shelf.s.title
                subtitle: shelf.s.subtitle
                coverRatio: shelf.s.wide ? 0.5625 : 1
                cardWidth: Math.round((Theme.compact ? 118 : 156) * Theme.coverScale * (shelf.s.wide ? 1.55 : 1))
                actionText: !!shelf.s.more && !!shelf.s.more.kind && shelf.s.more.kind !== "search" ? qsTr("More") : ""
                onAction: shelves.open(shelf.s.more)
                items: shelf.s.kind === "items" ? shelf.s.items.map((it, i) => ({ id: String(i), title: it.title, cover: it.cover || "" })) : []
                subtitleFor: (item) => {
                    const it = shelf.s.items[Number(item.id)]
                    return !it ? "" : it.kind === "song" ? (it.artists || []).join(", ") : it.subtitle || ({ album: qsTr("Album"), artist: qsTr("Artist"), playlist: qsTr("Playlist"), radio: qsTr("Radio") })[it.kind] || ""
                }
                onOpened: (item) => {
                    const it = shelf.s.items[Number(item.id)]
                    if (it.kind === "song") {
                        const songs = shelf.s.items.filter(x => x.kind === "song")
                        MusicQueue.playList(songs, songs.indexOf(it))
                    }
                    else shelves.open(it)
                }
            }

            // Moods and genres.
            Flow {
                visible: shelf.s.kind === "categories"
                x: shelves.side
                width: shelves.inner
                spacing: 8
                readonly property int across: Math.max(2, Math.floor((width + 8) / 200))
                Repeater {
                    model: shelf.s.kind === "categories" ? shelf.s.items : []
                    AbstractButton {
                        id: mood
                        required property var modelData
                        width: (parent.width - 8 * (parent.across - 1)) / parent.across
                        height: 52
                        hoverEnabled: !Theme.touch
                        Accessible.name: modelData.title
                        onClicked: shelves.open(modelData)
                        background: Rectangle {
                            radius: Theme.radiusMd
                            color: mood.hovered ? Theme.surface3 : Theme.surface2
                            clip: true
                            Rectangle {
                                width: 5
                                height: parent.height
                                color: mood.modelData.color || MusicQueue.sourceColor(mood.modelData.title)
                            }
                        }
                        contentItem: Text {
                            leftPadding: 18
                            rightPadding: 10
                            verticalAlignment: Text.AlignVCenter
                            text: mood.modelData.title
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
