import QtQuick
import QtQuick.Controls.Basic
import Scancore

// An album, artist, playlist, radio or mood from a music source with an
// app mode: its cover and name, play, shuffle and radio, its songs, and
// the shelves that go with it (an artist's albums, a mood's playlists).
// YouTube Music's add an artist's banner, following and saving (on this
// device), the artists of an album, a long playlist page by page and an
// artist's about.
Item {
    id: page
    // A shelf's item ({kind, title, subtitle, cover, source, raw}).
    property var item: ({})
    property string tab: ""
    property var task: Music.appOpen(item, tab)
    readonly property var info: task && task.ok && !task.result.unsupported ? task.result : null
    readonly property bool ytm: item.source === ":ytm"
    readonly property string kind: info && info.kind ? info.kind : item.kind || ""
    readonly property bool artist: kind === "artist"
    readonly property bool mood: kind === "category" || kind === "mood" || kind === "page"
    readonly property bool hero: ytm && !!info && !!info.banner
    // Its colours go up under a phone's status bar.
    readonly property bool overTop: true
    readonly property real inset: Router.shell?.topInset ?? 0
    readonly property real side: Theme.gutter
    readonly property real inner: Math.min(width - 2 * side, 1100)

    // Songs after the first page (YouTube Music's long playlists).
    property var moreSongs: []
    property string next: ""
    property var moreTask: null
    onInfoChanged: { moreSongs = []; next = info && info.next ? info.next : "" }
    readonly property var songs: info ? info.songs.concat(moreSongs) : []
    function loadMore() {
        if (!ytm || !next || (moreTask && moreTask.loading)) return
        const t = Music.ytmOpen(item, next)
        moreTask = t
        t.finished.connect(r => {
            if (page.moreTask !== t) return
            page.moreSongs = page.moreSongs.concat((r.songs || []).filter(s => s.kind === "song"))
            page.next = r.next || ""
        })
    }

    // The charts of another country; what is there stays until they are.
    property var placeTask: null
    function chartsOf(place) {
        const t = Music.appOpen(Object.assign({}, item, { raw: Object.assign({}, item.raw, { country: place }) }), "")
        placeTask = t
        t.finished.connect(() => { if (page.placeTask === t) { page.task = t; App.setSetting("ytmCharts", place) } })
        t.failed.connect(e => { if (page.placeTask === t) { Router.toast(e, "error"); places.value = ""; places.value = Qt.binding(() => page.info ? page.info.place || "" : "") } })
    }

    readonly property var save: ytm && info ? info.save : null
    readonly property bool saved: { App.dependOn(Music.ytmRevision); return !!save && Music.ytmIsSaved(save.id) }
    function toggleSaved() {
        const now = !saved
        Music.ytmSetSaved(save, now)
        Router.toast(now ? (artist ? qsTr("Following") : qsTr("Saved to your library")) : (artist ? qsTr("Unfollowed") : qsTr("Removed from library")), "success")
    }
    readonly property bool hasRadio: !!info && (ytm ? !!info.radio && !!info.radio.playlistId : info.radio === true)
    function startRadio() {
        if (ytm) { MusicQueue.playRadio(info.radio); return }
        if (!songs.length) return
        MusicQueue.playList(songs, 0, item)
        MusicQueue.radioFrom(songs[0], true, true)
    }
    function shuffleAll() {
        if (ytm && artist && info.shuffle) { MusicQueue.playRadio(info.shuffle); return }
        if (!songs.length) return
        MusicQueue.shuffle = true
        MusicQueue.playList(songs, Math.floor(Math.random() * songs.length), item)
    }
    function openArtist(a) {
        if (a.id) Router.openMusicItem({ kind: "artist", title: a.name, source: ":ytm", sourceName: "YouTube Music", raw: { browseId: a.id, kind: "artist" } })
    }

    // The cover's colours, softly behind the top of the page.
    Item {
        visible: page.ytm && !page.hero && !page.mood
        width: parent.width
        height: 440 + page.inset
        y: Math.min(0, list.originY - list.contentY) - page.inset
        clip: true
        Cover {
            anchors.fill: parent
            source: page.info ? page.info.cover || "" : page.item.cover || ""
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
        model: page.songs
        clip: true
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        Component.onCompleted: GlassScene.track(list)
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}
        onAtYEndChanged: if (atYEnd) page.loadMore()

        header: Column {
            width: list.width
            spacing: 16
            bottomPadding: 6
            PageHeader {
                title: ""
                showBack: true
            }
            // An artist's banner, their name over it.
            Item {
                visible: page.hero
                x: page.side
                width: page.inner
                height: visible ? Math.round(Math.min(Theme.compact ? width * 0.78 : width * 0.42, 420)) : 0
                Cover {
                    anchors.fill: parent
                    radius: Theme.radiusXl
                    source: page.hero ? page.info.banner : ""
                    title: page.info ? page.info.title : ""
                }
                Rectangle {
                    anchors.fill: parent
                    radius: Theme.radiusXl
                    gradient: Gradient {
                        GradientStop { position: 0.35; color: "transparent" }
                        GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.78) }
                    }
                }
                Column {
                    x: 20
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 18
                    width: parent.width - 40
                    spacing: 2
                    Text {
                        width: parent.width
                        text: page.info ? page.info.title : ""
                        color: "white"
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.compact ? 34 : 52
                        font.weight: Font.Black
                        font.letterSpacing: -1
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: text.length > 0
                        width: parent.width
                        text: page.info ? page.info.subscribers || "" : ""
                        color: Qt.rgba(1, 1, 1, 0.8)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideRight
                    }
                }
            }
            // Cover, name and what it is.
            Item {
                visible: !page.hero
                x: page.side
                width: page.inner
                readonly property bool stacked: Theme.compact
                readonly property real artSize: page.mood ? 0 : stacked ? Math.min(220, width * 0.62) : 200
                height: !visible ? 0 : stacked ? artSize + (artSize > 0 ? 16 : 0) + about.height : Math.max(artSize, about.height)
                Cover {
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
                    readonly property bool centred: parent.stacked && !page.mood
                    x: parent.stacked || page.mood ? 0 : parent.artSize + 24
                    y: parent.stacked && !page.mood ? parent.artSize + 16 : 0
                    width: parent.width - x
                    spacing: 6
                    Text {
                        width: parent.width
                        horizontalAlignment: about.centred ? Text.AlignHCenter : Text.AlignLeft
                        text: (page.info && page.info.title) || page.item.title || ""
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.text3xl
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    // Who made it, each a way to their page.
                    Row {
                        visible: page.ytm && !!page.info && (page.info.artistLinks || []).length > 0
                        anchors.horizontalCenter: about.centred ? parent.horizontalCenter : undefined
                        spacing: 8
                        Cover {
                            visible: !!page.info && !!page.info.artistCover
                            width: 24; height: 24; radius: 12
                            source: page.info ? page.info.artistCover || "" : ""
                        }
                        Repeater {
                            model: page.info && page.ytm ? page.info.artistLinks : []
                            Text {
                                id: who
                                required property var modelData
                                required property int index
                                height: 24
                                verticalAlignment: Text.AlignVCenter
                                text: modelData.name + (index < page.info.artistLinks.length - 1 ? "," : "")
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.DemiBold
                                font.underline: whoMouse.containsMouse && !!modelData.id
                                MouseArea {
                                    id: whoMouse
                                    anchors.fill: parent
                                    hoverEnabled: !Theme.touch
                                    cursorShape: who.modelData.id ? Qt.PointingHandCursor : Qt.ArrowCursor
                                    onClicked: page.openArtist(who.modelData)
                                }
                            }
                        }
                    }
                    Text {
                        visible: text.length > 0
                        width: parent.width
                        horizontalAlignment: about.centred ? Text.AlignHCenter : Text.AlignLeft
                        text: [(page.info && page.info.subtitle) || page.item.subtitle || "", page.info ? page.info.second || "" : ""].filter(s => s).join(" · ")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideRight
                    }
                    Row {
                        visible: places.count > 0
                        topPadding: 4
                        spacing: 12
                        Select {
                            id: places
                            title: qsTr("Country")
                            model: page.info && page.info.places ? page.info.places : []
                            value: page.info ? page.info.place || "" : ""
                            onPicked: (v) => page.chartsOf(v)
                        }
                        Spinner {
                            anchors.verticalCenter: places.verticalCenter
                            size: 18
                            visible: !!page.placeTask && page.placeTask.loading
                        }
                    }
                    Text {
                        id: blurb
                        property bool more: false
                        visible: !!page.info && page.info.description.length > 0 && !page.artist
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
                    Loader {
                        anchors.horizontalCenter: about.centred ? parent.horizontalCenter : undefined
                        active: !page.hero
                        sourceComponent: actions
                    }
                }
            }
            Loader {
                x: page.side
                active: page.hero
                visible: active
                sourceComponent: actions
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
                within: list
                task: page.task
                empty: !!page.task && page.task.ok
                emptyTitle: qsTr("Nothing here")
                emptyIcon: "music"
                onRetry: page.task = Music.appOpen(page.item, page.tab)
            }
            Item {
                visible: page.songs.length > 0
                x: page.side
                width: page.inner
                height: 32
                readonly property bool titled: !!page.info && !!page.info.songsTitle
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: parent.titled ? page.info.songsTitle : page.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(page.songs.length)
                    color: parent.titled ? Theme.text : Theme.textMuted
                    font.family: parent.titled ? Theme.fontDisplay : Theme.fontSans
                    font.pixelSize: parent.titled ? Theme.textXl : Theme.textSm
                    font.weight: Font.DemiBold
                }
                ScButton {
                    visible: !!page.info && !!page.info.songsMore && !!page.info.songsMore.kind
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    variant: "ghost"
                    iconName: "chevron-right"
                    iconAfter: true
                    text: qsTr("All")
                    onClicked: Router.openMusicItem(page.info.songsMore)
                }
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
                showAnime: page.kind !== "album" && page.kind !== "single"
                onPlayed: MusicQueue.playList(page.songs, slot.index, page.item)
            }
        }
        footer: Column {
            width: list.width
            topPadding: 18
            spacing: 18
            Item {
                width: parent.width
                height: page.moreTask && page.moreTask.loading ? 56 : 0
                Spinner { anchors.centerIn: parent; visible: parent.height > 0; size: 20 }
            }
            MusicShelves {
                width: parent.width
                model: page.info ? page.info.shelves : []
            }
            // An artist's about.
            Rectangle {
                id: bio
                property bool more: false
                visible: page.artist && !!page.info && (page.info.about || "").length > 0
                x: page.side
                width: page.inner
                height: visible ? bioColumn.height + 32 : 0
                radius: Theme.radiusXl
                color: Theme.glass ? Theme.alpha(Theme.surface, 0.6) : Theme.surface
                border.width: 1
                border.color: Theme.border
                Column {
                    id: bioColumn
                    x: 18
                    y: 16
                    width: parent.width - 36
                    spacing: 6
                    Text {
                        text: qsTr("About")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textXl
                        font.weight: Font.DemiBold
                    }
                    Text {
                        visible: text.length > 0
                        text: page.info ? page.info.aboutStats || "" : ""
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.weight: Font.DemiBold
                    }
                    Text {
                        width: parent.width
                        text: page.info ? page.info.about || "" : ""
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        lineHeight: 1.25
                        wrapMode: Text.Wrap
                        maximumLineCount: bio.more ? 200 : 5
                        elide: Text.ElideRight
                    }
                }
                TapHandler { onTapped: bio.more = !bio.more }
            }
        }
    }

    // Play, shuffle, radio and save.
    Component {
        id: actions
        Row {
            spacing: 8
            visible: page.songs.length > 0 || page.hasRadio
            ScButton {
                visible: page.songs.length > 0 && !page.artist
                variant: "primary"
                iconName: "play"
                text: qsTr("Play")
                onClicked: MusicQueue.playList(page.songs, 0, page.item)
            }
            ScButton {
                visible: page.songs.length > 0 || (page.artist && page.ytm && !!page.info && !!page.info.shuffle)
                variant: page.artist ? "primary" : "secondary"
                iconName: "arrow-right-left"
                text: qsTr("Shuffle")
                onClicked: page.shuffleAll()
            }
            ScButton {
                visible: page.hasRadio
                variant: "ghost"
                iconName: "radio"
                text: qsTr("Radio")
                onClicked: page.startRadio()
            }
            ScButton {
                visible: !!page.save && page.artist
                variant: page.saved ? "secondary" : "ghost"
                iconName: page.saved ? "user-check" : "user-plus"
                text: page.saved ? qsTr("Following") : qsTr("Follow")
                onClicked: page.toggleSaved()
            }
            IconButton {
                visible: !!page.save && !page.artist && !page.mood
                anchors.verticalCenter: parent.verticalCenter
                diameter: 40
                filled: true
                iconName: page.saved ? "bookmark-check" : "bookmark-plus"
                active: page.saved
                tip: page.saved ? qsTr("Remove from library") : qsTr("Save to library")
                Accessible.name: tip
                onClicked: page.toggleSaved()
            }
            KeepButton {
                visible: page.songs.length > 0 && !page.artist && !page.mood
                anchors.verticalCenter: parent.verticalCenter
                songs: page.songs
            }
            IconButton {
                visible: page.songs.length > 0 && !page.artist && !page.mood
                anchors.verticalCenter: parent.verticalCenter
                diameter: 40
                filled: true
                iconName: "list-music"
                tip: qsTr("Add to playlist")
                Accessible.name: tip
                onClicked: Router.addToPlaylist(page.songs)
            }
        }
    }
}
