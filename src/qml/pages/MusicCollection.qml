import QtQuick
import QtQuick.Controls.Basic
import Scancore

// An album, artist, playlist, radio or mood from a music source with an
// app mode: its cover and name, play, shuffle and radio, its songs, and
// the shelves that go with it (an artist's albums, a mood's playlists).
Item {
    id: page
    // A shelf's item ({kind, title, subtitle, cover, source, raw}).
    property var item: ({})
    property string tab: ""
    property var task: Music.appOpen(item, tab)
    readonly property var info: task && task.ok && !task.result.unsupported ? task.result : null
    readonly property var songs: info ? info.songs : []
    readonly property bool artist: item.kind === "artist"
    readonly property bool mood: item.kind === "category"
    readonly property real side: Theme.gutter
    readonly property real inner: Math.min(width - 2 * side, 1100)

    function startRadio() {
        if (!songs.length) return
        MusicQueue.playList(songs, 0)
        MusicQueue.radioFrom(songs[0], true)
    }

    ListView {
        id: list
        anchors.fill: parent
        model: page.songs
        clip: true
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        Component.onCompleted: GlassScene.track(list)
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}

        header: Column {
            width: list.width
            spacing: 16
            bottomPadding: 6
            PageHeader {
                title: ""
                showBack: true
            }
            // Cover, name and what it is.
            Item {
                x: page.side
                width: page.inner
                readonly property bool stacked: Theme.compact
                readonly property real artSize: page.mood ? 0 : stacked ? Math.min(220, width * 0.62) : 200
                height: stacked ? artSize + (artSize > 0 ? 16 : 0) + about.height : Math.max(artSize, about.height)
                Cover {
                    id: art
                    visible: !page.mood
                    x: parent.stacked ? (parent.width - width) / 2 : 0
                    width: parent.artSize
                    height: width
                    radius: page.artist ? width / 2 : Theme.radiusLg
                    source: (page.info && page.info.cover) || page.item.cover || ""
                    title: page.item.title || ""
                }
                Column {
                    id: about
                    x: parent.stacked || page.mood ? 0 : parent.artSize + 24
                    y: parent.stacked && !page.mood ? parent.artSize + 16 : 0
                    width: parent.width - x
                    spacing: 6
                    Text {
                        width: parent.width
                        horizontalAlignment: parent.parent.stacked && !page.mood ? Text.AlignHCenter : Text.AlignLeft
                        text: (page.info && page.info.title) || page.item.title || ""
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.text3xl
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: text.length > 0
                        width: parent.width
                        horizontalAlignment: parent.parent.stacked && !page.mood ? Text.AlignHCenter : Text.AlignLeft
                        text: (page.info && page.info.subtitle) || page.item.subtitle || ""
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideRight
                    }
                    Text {
                        id: blurb
                        property bool more: false
                        visible: !!page.info && page.info.description.length > 0
                        width: parent.width
                        text: page.info ? page.info.description : ""
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                        maximumLineCount: more ? 40 : 2
                        elide: Text.ElideRight
                        TapHandler { onTapped: blurb.more = !blurb.more }
                    }
                    Item { width: 1; height: 4 }
                    Row {
                        anchors.horizontalCenter: parent.parent.stacked && !page.mood ? parent.horizontalCenter : undefined
                        spacing: 8
                        visible: page.songs.length > 0
                        ScButton {
                            variant: "primary"
                            iconName: "play"
                            text: qsTr("Play")
                            onClicked: MusicQueue.playList(page.songs, 0)
                        }
                        ScButton {
                            iconName: "arrow-right-left"
                            text: qsTr("Shuffle")
                            onClicked: { MusicQueue.shuffle = true; MusicQueue.playList(page.songs, Math.floor(Math.random() * page.songs.length)) }
                        }
                        ScButton {
                            visible: !!page.info && page.info.radio
                            variant: "ghost"
                            iconName: "radio"
                            text: qsTr("Radio")
                            onClicked: page.startRadio()
                        }
                    }
                }
            }
            // A mood's tabs.
            Flickable {
                visible: !!page.info && page.info.tabs.length > 1
                width: parent.width
                height: visible ? 40 : 0
                contentWidth: tabRow.width + 2 * page.side
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Row {
                    id: tabRow
                    x: page.side
                    spacing: 8
                    Repeater {
                        model: page.info ? page.info.tabs : []
                        Chip {
                            required property var modelData
                            text: modelData.title
                            selected: page.info.tab === modelData.id
                            onClicked: { page.tab = modelData.id; page.task = Music.appOpen(page.item, modelData.id) }
                        }
                    }
                }
            }
            StateView {
                width: parent.width
                visible: !page.info
                implicitHeight: 240
                task: page.task
                empty: !!page.task && page.task.ok
                emptyTitle: qsTr("Nothing here")
                emptyIcon: "music"
                onRetry: page.task = Music.appOpen(page.item, page.tab)
            }
            Text {
                visible: page.songs.length > 0
                x: page.side
                text: page.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(page.songs.length)
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.DemiBold
            }
        }
        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            width: list.width
            height: 64
            SongRow {
                x: page.side - 8
                width: page.inner + 16
                song: slot.modelData
                showAnime: !page.item || page.item.kind !== "album"
                onPlayed: MusicQueue.playList(page.songs, slot.index)
            }
        }
        footer: MusicShelves {
            width: list.width
            topPadding: 18
            model: page.info ? page.info.shelves : []
        }
    }
}
