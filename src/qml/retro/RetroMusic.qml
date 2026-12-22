import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Music in the Retro mode: a hub like Windows Phone's music one, panned
// sideways under a huge title. "collection" lists your music by artist,
// album and song, saved songs and extensions. "now
// playing" shows the current song.
Item {
    id: hub

    // Your files (from the folders chosen on the full music page) and the
    // songs you saved.
    readonly property var folders: Array.from(App.settings.musicFolders || [])
    property var localTask: folders.length ? Music.localSongs() : null
    readonly property var local: localTask && localTask.ok ? localTask.result : []
    readonly property var saved: { App.dependOn(Music.libraryRevision); return Music.library() }
    readonly property var collection: {
        const seen = {}, out = []
        for (const s of local.concat(saved))
            if (s && !seen[s.id]) { seen[s.id] = true; out.push(s) }
        return out
    }
    readonly property var providers: { App.dependOn(Extensions.revision); return Music.sources() }
    readonly property var sources: providers.filter(s => s.key !== ":soundcloud")

    readonly property int playlistCount: { App.dependOn(Playlists.revision); return Playlists.all().length }
    function count(list, key) {
        const seen = {}
        for (const s of list) {
            const values = key === "artists" ? (s.artists || []) : [s.album || ""]
            for (const v of values) if (v) seen[v] = true
        }
        return Object.keys(seen).length
    }
    function open(kind, extra) {
        Router.push("retro/RetroMusicList.qml", Object.assign({ kind: kind }, extra || {}))
    }
    // Open the full music page for a source.
    function full(from) {
        if (from) App.setSetting("musicFrom", from)
        Router.push("pages/MusicPage.qml", {})
    }

    Panorama {
        id: pano
        anchors.fill: parent
        focus: true
        title: qsTr("music")
        gradientTitle: Retro.gradientTitle
        upperCase: Retro.upperCase
        sections: [{ key: "collection", label: qsTr("collection") },
                   { key: "playing", label: qsTr("now playing") }]
        pages: ({ collection: collectionPage, playing: playingPage })
    }

    // A big light link, as the hub's lists are.
    component Link: AbstractButton {
        id: link
        property string label
        property string detail
        width: parent ? parent.width : 300
        height: linkText.implicitHeight + 12
        background: null
        contentItem: Row {
            spacing: 10
            Text {
                id: linkText
                text: link.label
                color: link.pressed ? Theme.tile : link.enabled ? Theme.text : Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.compact ? 30 : 32
                font.weight: Font.Light
            }
            Text {
                visible: link.detail.length > 0
                anchors.baseline: linkText.baseline
                text: link.detail
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
    }

    Component {
        id: collectionPage
        Item {
            property string sectionKey
            property bool current
            SmoothFlickable {
                anchors.fill: parent
                contentHeight: links.height + 120
                Column {
                    id: links
                    width: parent.width
                    spacing: 2
                    Link { label: qsTr("artists"); detail: hub.collection.length ? String(hub.count(hub.collection, "artists")) : ""; onClicked: hub.open("artists") }
                    Link { label: qsTr("albums"); detail: hub.collection.length ? String(hub.count(hub.collection, "albums")) : ""; onClicked: hub.open("albums") }
                    Link { label: qsTr("songs"); detail: hub.collection.length ? String(hub.collection.length) : ""; onClicked: hub.open("songs") }
                    Link { label: qsTr("playlists"); detail: hub.playlistCount ? String(hub.playlistCount) : ""; onClicked: hub.open("playlists") }
                    Link { label: qsTr("saved"); detail: hub.saved.length ? String(hub.saved.length) : ""; onClicked: hub.open("saved") }
                    Link { visible: hub.providers.some(s => s.key === ":soundcloud"); label: "SoundCloud"; onClicked: hub.full(":soundcloud") }
                    Link { visible: hub.sources.length > 0; label: qsTr("radio"); detail: String(hub.sources.length); onClicked: hub.full("extensions") }
                    Item { width: 1; height: 18 }
                    // Nothing of your own yet: where folders are chosen.
                    Text {
                        visible: hub.collection.length === 0
                        width: parent.width
                        text: qsTr("Add music folders on the music page.")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.WordWrap
                    }
                    Link {
                        label: qsTr("all music")
                        onClicked: hub.full("")
                    }
                }
            }
        }
    }

    Component {
        id: playingPage
        Item {
            id: playing
            property string sectionKey
            property bool current
            Column {
                width: parent.width
                spacing: 12
                AbstractButton {
                    visible: MusicQueue.active
                    width: Math.min(parent.width, 320)
                    height: width
                    background: Rectangle { color: Theme.tile }
                    onClicked: Router.openNowPlaying()
                    contentItem: Image {
                        source: MusicQueue.current && MusicQueue.current.cover ? App.image(MusicQueue.current.cover) : ""
                        sourceSize.width: Math.ceil(width * Screen.devicePixelRatio)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                    }
                }
                Text {
                    width: parent.width
                    text: MusicQueue.active ? MusicQueue.current.title : qsTr("nothing playing")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.compact ? 26 : 28
                    font.weight: Font.Light
                    elide: Text.ElideRight
                }
                Text {
                    visible: MusicQueue.active
                    width: parent.width
                    text: MusicQueue.artistsOf(MusicQueue.current)
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    elide: Text.ElideRight
                }
                Link {
                    label: MusicQueue.active ? qsTr("open now playing") : qsTr("shuffle my music")
                    enabled: MusicQueue.active || hub.collection.length > 0
                    onClicked: {
                        if (MusicQueue.active) { Router.openNowPlaying(); return }
                        const list = hub.collection
                        MusicQueue.shuffle = true
                        MusicQueue.playList(list, Math.floor(Math.random() * list.length))
                    }
                }
            }
        }
    }
}
