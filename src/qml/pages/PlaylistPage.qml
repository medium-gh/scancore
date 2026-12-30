import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtCore
import Scancore

// One of the user's playlists: its songs in their order, dragged about by
// their handles while it is being arranged.
Item {
    id: page
    // Its colours go up under a phone's status bar.
    readonly property bool overTop: true
    readonly property real inset: Router.shell?.topInset ?? 0
    property string playlistId
    property string title
    readonly property var info: { App.dependOn(Playlists.revision); return Playlists.get(playlistId) }
    readonly property bool gone: !info.id
    readonly property var songs: info.songs || []
    readonly property var covers: {
        const out = []
        for (const s of songs) if (s.cover && out.indexOf(s.cover) < 0 && out.push(s.cover) === 4) break
        return out
    }
    readonly property real side: Theme.gutter
    readonly property real inner: Math.min(width - 2 * side, 1100)
    property bool arranging: false
    onSongsChanged: if (songs.length < 2) arranging = false

    // The list is made anew with each change: back to where it was.
    function inPlace(change) {
        const y = list.contentY
        change()
        list.forceLayout()
        list.contentY = Math.max(list.originY, Math.min(y, list.originY + list.contentHeight + list.bottomMargin - list.height))
    }
    function takeOut(song) {
        const before = songs
        inPlace(() => Playlists.remove(playlistId, song.id))
        Router.toast(qsTr("%1 taken out").arg(song.title || ""), "info", { label: qsTr("Undo"), life: 7000, run: () => page.inPlace(() => Playlists.setSongs(page.playlistId, before)) })
    }
    function drop() {
        const id = playlistId, name = info.title
        Router.back()
        Playlists.drop(id)
        Router.toast(qsTr("%1 deleted").arg(name), "info", { label: qsTr("Undo"), life: 7000, run: () => Playlists.putBack(id) })
    }
    readonly property var asPick: ({ kind: "playlist", source: ":own", id: playlistId, title: info.title || title || "", cover: info.cover || "" })
    function shuffle() {
        MusicQueue.shuffle = true
        MusicQueue.playList(songs, Math.floor(Math.random() * songs.length), asPick)
    }
    function formatTracklist(data) {
        if (!data || !data.songs || !data.songs.length) return ""
        const lines = []
        if (data.title) lines.push(String(data.title))
        for (let i = 0; i < data.songs.length; ++i) {
            const s = data.songs[i] || {}
            const name = String(s.title || qsTr("Untitled"))
            const artists = Array.isArray(s.artists) ? s.artists.join(", ") : String(s.artist || s.artists || "")
            const dur = Number(s.seconds || s.duration || 0) > 0 ? " (" + MusicQueue.lengthText(Number(s.seconds || s.duration || 0)) + ")" : ""
            lines.push((i + 1) + ". " + name + (artists ? " — " + artists : "") + dur)
        }
        return lines.join("\n")
    }
    function copyTracklist() {
        const text = formatTracklist(Playlists.get(page.playlistId))
        if (!text) return
        App.copy(text)
        Router.toast(qsTr("Tracklist copied"), "success")
    }
    function openMenu(from) {
        menu.openAt(from, from.width / 2, from.height, [
            { text: qsTr("Rename"), icon: "pencil", run: () => Router.renamePlaylist(page.info) },
            page.songs.length ? { text: qsTr("Add to queue"), icon: "list", run: () => MusicQueue.addToQueue(page.songs) } : null,
            page.songs.length ? { text: qsTr("Copy tracklist"), icon: "copy", run: () => page.copyTracklist() } : null,
            page.songs.length ? { text: qsTr("Save as a file"), icon: "download", run: () => { saver.active = true; saver.item.show() } } : null,
            { text: qsTr("Delete"), icon: "trash", danger: true, run: () => page.drop() }
        ].filter(x => x))
    }
    ActionMenu { id: menu }
    Loader {
        id: saver
        active: false
        sourceComponent: FileDialog {
            fileMode: FileDialog.SaveFile
            defaultSuffix: "csv"
            nameFilters: ["CSV (*.csv)"]
            function show() {
                const folder = App.mobile ? "" : String(StandardPaths.writableLocation(StandardPaths.DocumentsLocation))
                const name = (page.info.title || "Playlist").replace(/[\\\/:*?"<>|]/g, " ").trim() + ".csv"
                if (folder) currentFolder = folder
                selectedFile = folder ? folder + "/" + encodeURIComponent(name) : name
                open()
            }
            onAccepted: {
                const ok = Playlists.saveAs(page.playlistId, selectedFile)
                Router.toast(ok ? qsTr("Saved") : qsTr("Could not save there"), ok ? "success" : "error")
            }
        }
    }

    // Its covers' colours, softly behind the top. (Glass has its wallpaper
    // there, and this would end in an edge over it.)
    Item {
        visible: page.covers.length > 0 && !Theme.glass
        width: parent.width
        height: 440 + page.inset
        y: Math.min(0, list.originY - list.contentY) - page.inset
        clip: true
        Cover {
            anchors.fill: parent
            source: page.covers[0] || ""
            zoom: 1.8
            radius: 0
            opacity: Theme.dark ? 0.32 : 0.22
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(Theme.base, 0.35) }
                GradientStop { position: 1; color: Theme.base }
            }
        }
    }

    ListView {
        id: list
        anchors.fill: parent
        // (How many, not the songs: thousands would be copied at each change.)
        model: page.songs.length
        clip: true
        interactive: !hold.on
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        Component.onCompleted: GlassScene.track(list)
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}

        header: Column {
            width: list.width
            spacing: 16
            bottomPadding: 10
            PageHeader {
                title: ""
                showBack: true
            }
            Item {
                id: top
                x: page.side
                width: page.inner
                readonly property bool stacked: Theme.compact
                readonly property real artSize: stacked ? Math.min(220, width * 0.62) : 200
                height: stacked ? artSize + 16 + about.height : Math.max(artSize, about.height)
                PlaylistArt {
                    x: top.stacked ? (top.width - width) / 2 : 0
                    width: top.artSize
                    height: width
                    covers: page.covers
                }
                Column {
                    id: about
                    x: top.stacked ? 0 : top.artSize + 24
                    y: top.stacked ? top.artSize + 16 : Math.max(0, (top.artSize - height) / 2)
                    width: top.width - x
                    spacing: 6
                    Text {
                        width: parent.width
                        horizontalAlignment: top.stacked ? Text.AlignHCenter : Text.AlignLeft
                        text: page.info.title || page.title
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.text3xl
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        horizontalAlignment: top.stacked ? Text.AlignHCenter : Text.AlignLeft
                        text: [page.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(page.songs.length), MusicQueue.lengthText(page.info.seconds || 0)].filter(t => t).join(" · ")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                    }
                    Item { width: 1; height: 4 }
                    Row {
                        anchors.horizontalCenter: top.stacked ? parent.horizontalCenter : undefined
                        spacing: 8
                        ScButton {
                            visible: page.songs.length > 0
                            variant: "primary"
                            iconName: "play"
                            text: qsTr("Play")
                            onClicked: { MusicQueue.shuffle = false; MusicQueue.playList(page.songs, 0, page.asPick) }
                        }
                        ScButton {
                            visible: page.songs.length > 1
                            iconName: "arrow-right-left"
                            text: qsTr("Shuffle")
                            onClicked: page.shuffle()
                        }
                        IconButton {
                            visible: page.songs.length > 1
                            anchors.verticalCenter: parent.verticalCenter
                            diameter: 40
                            filled: true
                            active: page.arranging
                            iconName: page.arranging ? "check" : "arrow-up-down"
                            tip: page.arranging ? qsTr("Done") : qsTr("Arrange")
                            Accessible.name: tip
                            onClicked: page.arranging = !page.arranging
                        }
                        KeepButton { anchors.verticalCenter: parent.verticalCenter; songs: page.songs }
                        IconButton {
                            id: moreButton
                            anchors.verticalCenter: parent.verticalCenter
                            diameter: 40
                            filled: true
                            iconName: "ellipsis"
                            tip: qsTr("More")
                            Accessible.name: tip
                            onClicked: page.openMenu(moreButton)
                        }
                    }
                }
            }
            StateView {
                visible: page.songs.length === 0
                width: parent.width
                within: list
                empty: true
                emptyTitle: qsTr("No songs yet")
                emptyIcon: "list-music"
            }
        }

        delegate: Item {
            id: slot
            required property int index
            readonly property var modelData: page.songs[index] || ({})
            readonly property bool held: hold.on && hold.from === index
            width: list.width
            height: 64
            z: held ? 2 : 1
            Item {
                id: mover
                x: page.side - 8
                width: page.inner + 16
                height: parent.height
                y: slot.held ? hold.shift : !hold.on ? 0
                    : slot.index > hold.from && slot.index <= hold.to ? -64 : slot.index < hold.from && slot.index >= hold.to ? 64 : 0
                Behavior on y { enabled: hold.on && !slot.held; NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                Rectangle {
                    anchors.fill: parent
                    visible: slot.held
                    radius: Theme.radiusMd
                    color: Theme.surface3
                }
                SongRow {
                    width: parent.width - (page.arranging ? 44 : 0)
                    song: slot.modelData
                    onPlayed: if (!page.arranging) MusicQueue.playList(page.songs, slot.index, page.asPick)
                    extraActions: [{ text: qsTr("Take out of this playlist"), icon: "x", run: () => page.takeOut(slot.modelData) }]
                }
                Item {
                    visible: page.arranging
                    anchors.right: parent.right
                    width: 48
                    height: parent.height
                    Icon { anchors.centerIn: parent; name: "grip-vertical"; size: 18; color: slot.held ? Theme.text : Theme.textFaint }
                    MouseArea {
                        anchors.fill: parent
                        enabled: page.arranging
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        preventStealing: true
                        onPressed: (m) => hold.take(slot.index, mapToItem(page, m.x, m.y).y)
                        onPositionChanged: (m) => hold.follow(mapToItem(page, m.x, m.y).y)
                        onReleased: hold.release()
                        onCanceled: hold.release()
                    }
                }
            }
        }
    }

    // The song being dragged: from its place, to where it would go.
    QtObject {
        id: hold
        property bool on: false
        property int from: -1
        property int to: -1
        property real shift: 0
        property real startY: 0   // the finger, in the list
        property real lastY: 0    // the finger, on the page
        function take(index, y) {
            from = index
            to = index
            shift = 0
            lastY = y
            startY = y + list.contentY
            on = true
        }
        function follow(y) {
            lastY = y
            shift = Math.max(-from * 64, Math.min((page.songs.length - 1 - from) * 64, y + list.contentY - startY))
            to = Math.max(0, Math.min(page.songs.length - 1, from + Math.round(shift / 64)))
        }
        function release() {
            const a = from, b = to
            on = false
            from = -1
            to = -1
            if (a >= 0 && a !== b) page.inPlace(() => Playlists.move(page.playlistId, a, b))
        }
    }
    // Held near an edge: the list goes along.
    FrameAnimation {
        readonly property real pull: !hold.on ? 0 : hold.lastY < 90 ? -(90 - hold.lastY) : hold.lastY > page.height - 130 ? hold.lastY - (page.height - 130) : 0
        running: pull !== 0
        onTriggered: {
            const max = list.originY + list.contentHeight + list.bottomMargin - list.height
            list.contentY = Math.max(list.originY, Math.min(max, list.contentY + pull * 8 * frameTime))
            hold.follow(hold.lastY)
        }
    }
    onGoneChanged: if (gone && visible && playlistId) Qt.callLater(() => { if (page.gone && page.visible) Router.back() })
}
