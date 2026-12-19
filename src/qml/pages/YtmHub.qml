import QtQuick
import QtQuick.Controls.Basic
import Scancore

// YouTube Music in the Music tab (Settings: musicMode "ytm"). Home: moods,
// Speed dial, Quick picks and Forgotten favourites from what was played
// here, then YouTube Music's own shelves, more as it scrolls. Explore: new
// releases, charts, moods and genres. Library: what was saved and played,
// kept on this device.
Item {
    id: hub
    property string tab: "home"
    readonly property real side: Theme.gutter
    readonly property real inner: Math.min(width - 2 * side, 1100)

    // ---------------------------------------------------------------- home
    property string mood: ""
    property var homeTask: null
    property var home: null
    property var homeMore: null
    property var moods: []
    function loadHome(m) {
        mood = m
        const t = Music.ytmHome(m)
        homeTask = t
        homeMore = null
        t.finished.connect(r => {
            if (hub.homeTask !== t) return
            if ((r.tabs || []).length) hub.moods = r.tabs.filter(x => x.title !== "Podcasts")
            hub.home = r
            list.touched = false
            list.positionViewAtBeginning()
        })
    }
    function moreHome() {
        if (tab !== "home" || !home || !home.next || (homeMore && homeMore.loading) || (homeTask && homeTask.loading)) return
        const t = Music.ytmHome(mood, home.next)
        homeMore = t
        t.finished.connect(r => {
            if (hub.homeMore !== t) return
            hub.home = Object.assign({}, hub.home, { shelves: hub.home.shelves.concat(r.shelves || []), next: r.next || "" })
        })
    }

    readonly property var history: { App.dependOn(Music.ytmRevision); return Music.ytmHistory() }
    readonly property var savedItems: { App.dependOn(Music.ytmRevision); return Music.ytmSaved() }
    // Quick picks: a radio after the last song played, asked once a visit.
    property var quickTask: null
    property string quickSeed: ""
    function loadQuick() {
        const seed = history.length ? history[0] : null
        if (!seed || !seed.raw) return
        quickSeed = seed.id
        quickTask = Music.ytmRadio({ videoId: seed.raw.videoId })
    }
    readonly property var quick: quickTask && quickTask.ok ? quickTask.result.songs.filter(s => s.id !== quickSeed).slice(0, 20) : []
    // Speed dial: the songs played most, then albums and artists saved.
    readonly property var speedDial: {
        const songs = history.slice().sort((a, b) => (b.plays - a.plays) || (b.playedAt - a.playedAt))
        return songs.slice(0, 9).concat(savedItems).slice(0, 9)
    }
    // Songs played often that haven't been for two weeks.
    readonly property var forgotten: history.filter(s => s.plays >= 3 && Date.now() - s.playedAt > 14 * 864e5).slice(0, 20)
    readonly property bool personal: mood === ""

    // ---------------------------------------------------------------- explore
    property var exploreTask: null
    readonly property var explore: exploreTask && exploreTask.ok ? exploreTask.result : null
    readonly property var doors: explore && explore.shelves.length && explore.shelves[0].items.every(i => i.kind === "page") ? explore.shelves[0].items.filter(i => !/podcast/i.test(i.raw.browseId)) : []
    readonly property var exploreShelves: explore ? explore.shelves.slice(doors.length ? 1 : 0) : []

    // ---------------------------------------------------------------- library
    property string shelf: "songs"
    readonly property var likedSongs: { App.dependOn(Music.libraryRevision); return Music.library().filter(s => s.source === ":ytm") }
    readonly property var libraryItems: savedItems.filter(i => shelf === "albums" ? i.kind === "album" || i.kind === "single"
        : shelf === "artists" ? i.kind === "artist" : shelf === "playlists" ? i.kind === "playlist" || i.kind === "mix" : false)
    readonly property var librarySongs: shelf === "songs" ? likedSongs : shelf === "history" ? history : []

    onTabChanged: {
        if (tab === "explore" && !exploreTask) exploreTask = Music.ytmExplore()
        list.touched = false
        list.positionViewAtBeginning()
    }
    Component.onCompleted: { loadHome(""); loadQuick(); if (tab === "explore") exploreTask = Music.ytmExplore() }

    function playSong(song) {
        MusicQueue.playList([song], 0)
        MusicQueue.radioFrom(song, true)
    }
    function openTile(it) {
        if (it.kind === "song" || !it.kind) playSong(it)
        else Router.openMusicItem(it)
    }

    // ---------------------------------------------------------------- list
    ListView {
        id: list
        anchors.fill: parent
        clip: true
        model: hub.tab === "home" ? (hub.home ? hub.home.shelves : []) : hub.tab === "explore" ? hub.exploreShelves : hub.librarySongs
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        bottomMargin: Math.max(96, GlassScene.clearance + 40)
        cacheBuffer: 1200
        Component.onCompleted: GlassScene.track(list)
        WheelScroll {}
        ScrollBar.vertical: ScScrollBar {}
        // Until it is scrolled, the top stays in view as the header grows.
        property bool touched: false
        onMovementStarted: touched = true
        onModelChanged: if (!touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
        onContentYChanged: if (contentHeight - contentY - height < 900) Qt.callLater(hub.moreHome)
        onCountChanged: if (contentHeight - contentY - height < 900) Qt.callLater(hub.moreHome)

        header: Column {
            width: list.width
            onHeightChanged: if (!list.touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
            topPadding: 6
            spacing: 18
            bottomPadding: 18

            // Moods.
            Flickable {
                visible: hub.tab === "home" && hub.moods.length > 0
                width: parent.width
                height: visible ? 40 : 0
                contentWidth: moodRow.width + 2 * hub.side
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Row {
                    id: moodRow
                    x: hub.side
                    spacing: 8
                    Repeater {
                        model: hub.moods
                        Chip {
                            required property var modelData
                            text: modelData.title
                            selected: hub.mood === modelData.id
                            onClicked: hub.loadHome(hub.mood === modelData.id ? "" : modelData.id)
                        }
                    }
                }
            }

            // Speed dial.
            Column {
                id: dial
                visible: hub.tab === "home" && hub.personal && hub.speedDial.length >= 3
                x: hub.side
                width: hub.inner
                spacing: 10
                readonly property int across: Theme.compact ? 3 : Math.min(9, Math.max(4, Math.floor((width + 10) / 150)))
                readonly property real cell: (width - 10 * (across - 1)) / across
                Text {
                    text: qsTr("Speed dial")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
                Flow {
                    width: parent.width
                    spacing: 10
                    Repeater {
                        // Whole rows only: up to three on phones, two wider.
                        model: dial.visible ? hub.speedDial.slice(0, Math.max(dial.across, Math.min(Theme.compact ? 9 : dial.across * 2, Math.floor(hub.speedDial.length / dial.across) * dial.across))) : []
                        AbstractButton {
                            id: tile
                            required property var modelData
                            width: dial.cell
                            height: width
                            hoverEnabled: !Theme.touch
                            Accessible.name: modelData.title || ""
                            onClicked: hub.openTile(modelData)
                            scale: pressed ? 0.96 : 1
                            Behavior on scale { NumberAnimation { duration: Motion.fast } }
                            Cover {
                                anchors.fill: parent
                                radius: tile.modelData.round ? width / 2 : Theme.radiusLg
                                source: tile.modelData.cover || ""
                                title: tile.modelData.title || ""
                            }
                            Rectangle {
                                visible: !tile.modelData.round
                                anchors.fill: parent
                                radius: Theme.radiusLg
                                gradient: Gradient {
                                    GradientStop { position: 0.45; color: "transparent" }
                                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.72) }
                                }
                            }
                            Text {
                                visible: !tile.modelData.round
                                x: 10
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 8
                                width: parent.width - 20
                                text: tile.modelData.title || ""
                                color: "white"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                font.weight: Font.Bold
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                visible: tile.hovered
                                anchors.centerIn: parent
                                width: 44; height: 44; radius: 22
                                color: Qt.rgba(0, 0, 0, 0.55)
                                Icon { anchors.centerIn: parent; name: tile.modelData.kind === "song" ? "play" : "chevron-right"; size: 20; color: "white" }
                            }
                        }
                    }
                }
            }

            // Quick picks and Forgotten favourites.
            MusicShelves {
                visible: hub.tab === "home" && hub.personal
                width: parent.width
                model: !visible ? [] : [
                    hub.quick.length ? { title: qsTr("Quick picks"), subtitle: "", kind: "songs", items: hub.quick } : null,
                    hub.forgotten.length >= 4 ? { title: qsTr("Forgotten favourites"), subtitle: "", kind: "songs", items: hub.forgotten } : null
                ].filter(x => x)
            }

            // Explore's doors.
            Row {
                visible: hub.tab === "explore" && hub.doors.length > 0
                x: hub.side
                width: hub.inner
                spacing: 10
                Repeater {
                    model: hub.tab === "explore" ? hub.doors : []
                    AbstractButton {
                        id: door
                        required property var modelData
                        required property int index
                        readonly property var look: ({
                            FEmusic_new_releases: { icon: "sparkles", tint: "#ff7a45" },
                            FEmusic_charts: { icon: "activity", tint: "#3d8bff" },
                            FEmusic_moods_and_genres: { icon: "compass", tint: "#b04dff" }
                        })[modelData.raw.browseId] || { icon: "music", tint: Theme.accent }
                        width: (parent.width - 10 * (hub.doors.length - 1)) / hub.doors.length
                        height: Theme.compact ? 86 : 104
                        hoverEnabled: !Theme.touch
                        onClicked: Router.openMusicItem(modelData)
                        scale: pressed ? 0.97 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.fast } }
                        background: Rectangle {
                            radius: Theme.radiusLg
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.alpha(door.look.tint, door.hovered ? 0.42 : 0.3) }
                                GradientStop { position: 1; color: Theme.alpha(door.look.tint, 0.08) }
                            }
                            border.width: 1
                            border.color: Theme.alpha(door.look.tint, 0.35)
                        }
                        Icon { x: 14; y: 14; name: door.look.icon; size: 22; color: Theme.text }
                        Text {
                            x: 14
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 12
                            width: parent.width - 28
                            text: door.modelData.title
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.compact ? Theme.textSm : Theme.textMd
                            font.weight: Font.Bold
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }
                    }
                }
            }

            // Library's shelves.
            Flickable {
                visible: hub.tab === "library"
                width: parent.width
                height: visible ? 40 : 0
                contentWidth: libRow.width + 2 * hub.side
                flickableDirection: Flickable.HorizontalFlick
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                Row {
                    id: libRow
                    x: hub.side
                    spacing: 8
                    Repeater {
                        model: [{ key: "songs", text: qsTr("Songs"), icon: "heart" }, { key: "albums", text: qsTr("Albums"), icon: "square-library" },
                                { key: "artists", text: qsTr("Artists"), icon: "user-round" }, { key: "playlists", text: qsTr("Playlists"), icon: "list" },
                                { key: "history", text: qsTr("History"), icon: "history" }]
                        Chip {
                            required property var modelData
                            iconName: modelData.icon
                            text: modelData.text
                            selected: hub.shelf === modelData.key
                            onClicked: hub.shelf = modelData.key
                        }
                    }
                }
            }
            Item {
                visible: hub.tab === "library" && hub.librarySongs.length > 0
                x: hub.side
                width: hub.inner
                height: visible ? 40 : 0
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: hub.librarySongs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(hub.librarySongs.length)
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    ScButton {
                        visible: hub.shelf === "history"
                        compact: true
                        variant: "ghost"
                        text: qsTr("Clear")
                        onClicked: Music.ytmClearHistory()
                    }
                    ScButton {
                        compact: true
                        iconName: "arrow-right-left"
                        text: qsTr("Shuffle")
                        onClicked: { MusicQueue.shuffle = true; MusicQueue.playList(hub.librarySongs, Math.floor(Math.random() * hub.librarySongs.length)) }
                    }
                    ScButton {
                        compact: true
                        variant: "primary"
                        iconName: "play"
                        text: qsTr("Play")
                        onClicked: MusicQueue.playList(hub.librarySongs, 0)
                    }
                }
            }
            Flow {
                id: grid
                visible: hub.tab === "library" && hub.libraryItems.length > 0
                x: hub.side
                width: hub.inner
                spacing: 14
                readonly property int across: Math.max(2, Math.floor((width + 14) / 170))
                readonly property real cell: (width - 14 * (across - 1)) / across
                Repeater {
                    model: hub.tab === "library" ? hub.libraryItems : []
                    AbstractButton {
                        id: saved
                        required property var modelData
                        width: grid.cell
                        height: width + 50
                        onClicked: Router.openMusicItem(modelData)
                        Cover {
                            width: parent.width
                            height: width
                            radius: saved.modelData.round ? width / 2 : Theme.radiusLg
                            source: saved.modelData.cover || ""
                            title: saved.modelData.title || ""
                        }
                        Column {
                            y: saved.width + 8
                            width: parent.width
                            Text {
                                width: parent.width
                                horizontalAlignment: saved.modelData.round ? Text.AlignHCenter : Text.AlignLeft
                                text: saved.modelData.title || ""
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                horizontalAlignment: saved.modelData.round ? Text.AlignHCenter : Text.AlignLeft
                                text: saved.modelData.subtitle || ""
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }

            // Loading, failing, nothing.
            StateView {
                readonly property var job: hub.tab === "home" ? hub.homeTask : hub.tab === "explore" ? hub.exploreTask : null
                readonly property bool libraryEmpty: hub.tab === "library" && hub.librarySongs.length === 0 && hub.libraryItems.length === 0
                visible: libraryEmpty || (!!job && (job.loading ? (hub.tab !== "home" || !hub.home) : !job.ok))
                width: parent.width
                implicitHeight: 220
                loading: !!job && job.loading
                error: job && !job.loading && !job.ok ? job.error : ""
                empty: libraryEmpty
                emptyTitle: hub.shelf === "history" ? qsTr("Nothing played yet") : qsTr("Nothing saved yet")
                emptyIcon: hub.shelf === "history" ? "history" : hub.shelf === "songs" ? "heart" : "bookmark"
                onRetry: {
                    if (hub.tab === "home") hub.loadHome(hub.mood)
                    else hub.exploreTask = Music.ytmExplore()
                }
            }
        }

        delegate: Item {
            id: slot
            required property var modelData
            required property int index
            width: list.width
            height: hub.tab === "library" ? 64 : shelves.height + 18
            opacity: hub.tab === "home" && hub.homeTask && hub.homeTask.loading ? 0.45 : 1
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            MusicShelves {
                id: shelves
                visible: hub.tab !== "library"
                width: parent.width
                model: hub.tab !== "library" ? [slot.modelData] : []
            }
            SongRow {
                visible: hub.tab === "library"
                x: hub.side - 8
                width: hub.inner + 16
                song: visible ? slot.modelData : ({})
                onPlayed: MusicQueue.playList(hub.librarySongs, slot.index)
                extraActions: hub.shelf === "history" ? [{ text: qsTr("Remove from history"), icon: "x", run: () => Music.ytmForget(slot.modelData.id) }] : []
            }
        }

        footer: Item {
            width: list.width
            readonly property bool busy: !!hub.homeMore && hub.homeMore.loading && hub.tab === "home"
            height: busy ? 72 : 0
            Spinner { anchors.centerIn: parent; visible: parent.busy; size: 22 }
        }
    }
}
