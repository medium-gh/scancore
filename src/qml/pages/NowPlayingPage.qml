import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import Scancore

// The song playing, full screen: its cover over a wash of its colours,
// the controls, the lyrics following the song, and the queue. "Video"
// swaps the cover for the song's own video (an anime's creditless opening)
// from the same moment, and back.
Rectangle {
    id: page
    // Its colours go on under the system's bars.
    readonly property bool edgeToEdge: true
    property bool startWithVideo: false
    // Glass on this page shows its blurred cover (GlassScene.backdropFor).
    property Item glassBackdrop: null
    readonly property var song: MusicQueue.current
    readonly property bool wide: width >= 760 && width > height
    // Phones: one of the song, its lyrics or the queue at a time.
    property string tab: cloud && wide ? "queue" : "song"
    property bool video: false
    // YouTube Music: what goes with the song (more like it, its artists).
    readonly property bool ytmSong: !!song && song.source === ":ytm"
    property var relatedTask: null
    property string relatedFor: ""
    function loadRelated() {
        if (!ytmSong || relatedFor === song.id) return
        relatedFor = song.id
        relatedTask = Music.ytmRelated(song)
    }
    onTabChanged: if (tab === "related") loadRelated()
    // Played now, the queue going on after it.
    function playRelated(s) {
        MusicQueue.playNext(s)
        if (!MusicQueue.current || MusicQueue.current.id !== s.id) MusicQueue.next()
    }
    onYtmSongChanged: if (!ytmSong && tab === "related") tab = wide ? "queue" : "song"
    readonly property var relatedRows: {
        if (!relatedTask || !relatedTask.ok) return []
        const out = []
        for (const sh of relatedTask.result.shelves || []) {
            const items = sh.items.filter(i => i.kind === "song" || i.kind === "artist" || i.kind === "album" || i.kind === "playlist").slice(0, 10)
            if (!items.length) continue
            out.push({ type: "heading", title: sh.title })
            const songs = items.filter(i => i.kind === "song")
            for (const i of items) out.push({ type: i.kind === "song" ? "song" : "item", item: i, songs: songs })
        }
        return out
    }
    // Retro follows the theme (Windows Phone's black or white); the usual
    // look is always dark over the cover's colours.
    readonly property bool systemBarsDark: !Theme.retro || Theme.dark
    color: Theme.retro ? Theme.base : "#0b0b0d"

    Component.onCompleted: {
        if (startWithVideo) showVideo(true)
        if (MusicQueue.askFrom) Qt.callLater(openFrom)
    }
    Connections {
        target: MusicQueue
        function onAskFromChanged() { if (MusicQueue.askFrom) page.openFrom() }
        function onSleepMinutesChanged() {
            if (MusicQueue.sleepMinutes <= 0) {
                page.sleepEndsAt = 0
                page.sleepRemainingSec = 0
            } else if (page.sleepEndsAt <= 0) {
                page.sleepEndsAt = Date.now() + MusicQueue.sleepMinutes * 60000
                page.sleepRemainingSec = MusicQueue.sleepMinutes * 60
            }
        }
    }

    // Sleep timer: reuses MusicQueue's shared timer so playback still pauses
    // after leaving this page, while keeping a live remaining-time badge here.
    property double sleepEndsAt: MusicQueue.sleepMinutes > 0 ? Date.now() + MusicQueue.sleepMinutes * 60000 : 0
    property int sleepRemainingSec: MusicQueue.sleepMinutes > 0 ? MusicQueue.sleepMinutes * 60 : 0
    readonly property bool sleepActive: MusicQueue.sleepMinutes > 0
    readonly property var sleepChoices: [0, 15, 30, 45, 60]
    function setSleep(minutes) {
        const m = Number(minutes) || 0
        MusicQueue.sleepAfter(m)
        if (m > 0) {
            sleepEndsAt = Date.now() + m * 60000
            sleepRemainingSec = m * 60
            Router.toast(qsTr("Sleep timer set for %1 min").arg(m), "info")
        } else {
            sleepEndsAt = 0
            sleepRemainingSec = 0
            Router.toast(qsTr("Sleep timer off"), "info")
        }
    }
    Timer {
        id: sleepTick
        interval: 1000
        repeat: true
        running: page.sleepActive && page.visible
        onTriggered: {
            if (page.sleepEndsAt <= 0) {
                page.sleepRemainingSec = 0
                return
            }
            const left = Math.max(0, Math.ceil((page.sleepEndsAt - Date.now()) / 1000))
            page.sleepRemainingSec = left
            if (left <= 0 && page.videoPlayer) {
                page.videoPlayer.paused = true
                MusicQueue.sleepAfter(0)
                Router.toast(qsTranslate("WatchPage", "Paused by the sleep timer"), "info")
            }
        }
    }

    // The same song from another source: each one is asked for its title
    // and artists, and picking one plays it on from the same moment.
    property var fromTasks: []
    function openFrom() {
        MusicQueue.askFrom = false
        if (!song) return
        fromTasks = MusicQueue.askOthers(song)
        fromList.open()
    }
    function matchIn(task) { return MusicQueue.matchIn(song, task) }
    // (The next song plays by itself, from its start.)
    onSongChanged: video = false

    readonly property SongVideo clip: SongVideo { song: page.song }
    function showVideo(on) {
        if (on === video || !song || !clip.can) return
        if (on && !clip.url) { clip.ask(() => page.showVideo(true)); return }
        if (on) {
            videoStart = AudioPlayer.position
            pausedMeanwhile = false
            video = true
        } else {
            const p = videoPlayer, at = p ? p.position : 0
            video = false
            if (p) { AudioPlayer.seek(at); AudioPlayer.play() }
        }
    }
    property real videoStart: 0
    property bool pausedMeanwhile: false
    // The song plays on under its cover until the video has a picture.
    property bool videoReady: false
    readonly property bool videoComing: clip.busy || (video && !videoReady)
    onVideoChanged: if (!video) videoReady = false
    function videoMoved() {
        const p = videoItem ? videoItem.player : null
        if (!p || !video) return
        if (!videoReady && p.loaded && !p.buffering) {
            const at = AudioPlayer.position
            if (pausedMeanwhile) p.paused = true
            AudioPlayer.pause()
            if (Math.abs(p.position - at) > 1) p.seek(at)
            videoReady = true
        } else if (videoReady && p.ended) {
            if (MusicQueue.repeat === "one") { p.seek(0); p.paused = false }
            else if (MusicQueue.hasNext) MusicQueue.next()
        }
    }
    Connections {
        target: page.videoItem ? page.videoItem.player : null
        ignoreUnknownSignals: true
        function onLoadedChanged() { page.videoMoved() }
        function onBufferingChanged() { page.videoMoved() }
        function onEndedChanged() { page.videoMoved() }
    }
    // The song's video, in whichever look is showing.
    property var videoItem: null
    Connections {
        target: page.videoItem
        ignoreUnknownSignals: true
        // One that will not play gives the song back.
        function onFailed(message) { Router.toast(message, "error"); page.showVideo(false) }
    }
    // Whichever is playing: the song, or its video.
    readonly property var videoPlayer: videoReady && videoItem ? videoItem.player : null
    readonly property bool saved: { App.dependOn(Music.libraryRevision); return !!song && Music.isSaved(song.id) }
    readonly property bool cloud: song?.source === ":soundcloud"
    function toggleSaved() {
        if (cloud) App.openUrl(song.permalink)
        else if (song) Music.setSaved(song, !saved)
    }

    readonly property real position: videoPlayer ? videoPlayer.position : AudioPlayer.position
    // The song's own until the player knows it.
    readonly property real duration: videoPlayer ? videoPlayer.duration : AudioPlayer.duration || (MusicQueue.current ? MusicQueue.current.duration || 0 : 0)
    readonly property bool paused: videoPlayer ? videoPlayer.paused || videoPlayer.ended : AudioPlayer.paused
    function seek(t) { videoPlayer ? videoPlayer.seek(t) : AudioPlayer.seek(t) }
    function toggle() {
        if (videoPlayer) { videoPlayer.togglePause(); return }
        pausedMeanwhile = !AudioPlayer.paused
        AudioPlayer.toggle()
    }
    function handleBack() {
        if (video) { showVideo(false); return true }
        return false
    }
    function formatTime(s) {
        s = Math.max(0, Math.floor(s || 0))
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
    }

    Loader {
        anchors.fill: parent
        active: Theme.retro
        sourceComponent: Component { RetroNowPlaying { view: page } }
    }
    Loader {
        anchors.fill: parent
        active: !Theme.retro
        sourceComponent: classicLook
    }
    // Its heart and playlists (SoundCloud: the way to its page there).
    component Marks: Row {
        IconButton {
            visible: !!page.song && !page.cloud
            iconName: "list-music"
            iconSize: 20
            diameter: 42
            iconColor: "#ffffff"
            tip: qsTr("Add to playlist")
            onClicked: Router.addToPlaylist([page.song])
        }
        IconButton {
            visible: !!page.song
            iconName: page.cloud ? "external-link" : page.saved ? "heart-filled" : "heart"
            iconSize: 20
            diameter: 42
            iconColor: page.saved ? PlayerLook.accent : "#ffffff"
            tip: page.cloud ? qsTr("View on SoundCloud") : page.saved ? qsTr("Remove from library") : qsTr("Save to library")
            onClicked: page.toggleSaved()
        }
    }
    function openPlayOn() {
        // The song goes there, not its video.
        if (video) showVideo(false)
        playOn.open()
    }
    PlayOn {
        id: playOn
        x: page.width - width - 12
        y: page.SafeArea.margins.top + 54
    }

    Component {
        id: classicLook
        Item {

            Item {
                id: backdrop
                anchors.fill: parent
                Component.onCompleted: page.glassBackdrop = backdrop
                Component.onDestruction: if (page.glassBackdrop === backdrop) page.glassBackdrop = null
                // Glass: the controls' card shows this (a layer).
                layer.enabled: Theme.glass
                layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
                // The cover's colours, washed out: a tiny copy stretched over the page
                // (no blur effect to run, it is just a 24-pixel picture made big).
                Image {
                    id: wash
                    anchors.fill: parent
                    visible: !Theme.glass
                    source: page.song ? page.song.cover || "" : ""
                    sourceSize.width: Theme.glass ? 400 : 24
                    fillMode: Image.PreserveAspectCrop
                    smooth: true
                    asynchronous: true
                    opacity: status === Image.Ready ? 0.55 : 0
                    Behavior on opacity { NumberAnimation { duration: Motion.slow } }
                }
                // Glass: the cover itself, blurred, as the draft (its shapes
                // still show, a little darker).
                MultiEffect {
                    anchors.fill: parent
                    visible: Theme.glass && wash.status === Image.Ready
                    source: wash
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 1
                    blurMax: 64
                    saturation: 0.3
                    brightness: -0.12
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0; color: Qt.rgba(0.04, 0.04, 0.05, Theme.glass ? 0.1 : 0.35) }
                        GradientStop { position: 1; color: Qt.rgba(0.04, 0.04, 0.05, Theme.glass ? 0.55 : 0.9) }
                    }
                }
            }

            // ------------------------------------------------------------ top
            Item {
                id: top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: page.SafeArea.margins.top
                height: 56
                IconButton {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "chevron-down"
                    iconColor: "#ffffff"
                    tip: qsTr("Close")
                    onClicked: Router.leave(page)
                }
                AbstractButton {
                    id: fromChip
                    anchors.centerIn: parent
                    visible: !!page.song
                    height: 34
                    width: Math.min(parent.width - 210, fromRow.implicitWidth + 28)
                    hoverEnabled: !Theme.touch
                    Accessible.name: fromText.text
                    onClicked: page.openFrom()
                    background: Rectangle {
                        radius: 17
                        color: Qt.rgba(1, 1, 1, fromChip.pressed ? 0.2 : fromChip.hovered || fromList.opened ? 0.16 : 0.1)
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.14)
                    }
                    contentItem: Item {
                        Row {
                            id: fromRow
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width)
                            spacing: 7
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 7; height: 7; radius: 3.5
                                color: MusicQueue.sourceColor(MusicQueue.sourceKey(page.song))
                            }
                            Text {
                                id: fromText
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, fromChip.width - 52)
                                text: page.song ? qsTr("From %1").arg(MusicQueue.sourceName(page.song)) : ""
                                color: "#ffffff"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chevron-down"
                                size: 14
                                color: Qt.rgba(1, 1, 1, 0.7)
                                rotation: fromList.opened ? 180 : 0
                                Behavior on rotation { NumberAnimation { duration: Motion.fast } }
                            }
                        }
                    }
                }
                IconButton {
                    x: 56
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!page.song && !AudioPlayer.device
                    iconName: "sliders-horizontal"
                    iconColor: MusicQueue.soundChanged ? PlayerLook.accent : "#ffffff"
                    tip: qsTr("Sound")
                    onClicked: Router.openSound()
                }
                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 60
                    anchors.verticalCenter: parent.verticalCenter
                    visible: page.clip.can
                    iconName: page.videoComing ? "" : "tv"
                    iconColor: "#ffffff"
                    active: page.video
                    tip: page.video ? qsTr("Back to the song") : qsTr("Watch the video")
                    onClicked: page.showVideo(!page.video)
                    Spinner { anchors.centerIn: parent; size: 18; visible: page.videoComing }
                }
                IconButton {
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !!page.song
                    iconName: "cast"
                    iconColor: AudioPlayer.device ? PlayerLook.accent : "#ffffff"
                    active: AudioPlayer.device !== ""
                    tip: AudioPlayer.device ? AudioPlayer.deviceName : qsTr("Play on a speaker or TV")
                    onClicked: page.openPlayOn()
                }
            }

            // ------------------------------------------------------------ the song
            Item {
                id: songSide
                anchors.left: parent.left
                anchors.top: top.bottom
                anchors.bottom: parent.bottom
                anchors.bottomMargin: page.SafeArea.margins.bottom
                width: page.wide ? parent.width * 0.48 : parent.width

                // The cover, or the video. Phones on the lyrics tab keep a small
                // row instead, so the words have the room.
                Item {
                    id: picture
                    readonly property bool small: !page.wide && page.tab === "lyrics"
                    visible: page.wide || (page.tab !== "queue" && page.tab !== "related")
                    x: small ? 20 : (parent.width - width) / 2
                    y: small ? 8 : Math.max(8, (controls.y - height) / 2 - (Theme.glass ? 16 : 10))
                    width: small ? 56 : Math.min(parent.width - 48, controls.y - (Theme.glass ? 52 : 40), page.videoReady ? 900 : 520)
                    height: page.videoReady && !small ? width * 9 / 16 : width
                    Behavior on width { enabled: !Motion.reduced; NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                    // Over the video until that has something to show.
                    Cover {
                        z: 1
                        anchors.fill: parent
                        visible: !page.videoReady || picture.small
                        radius: Theme.retro ? 0 : (picture.small ? Theme.radiusSm : Theme.radiusXl)
                        source: page.song ? page.song.cover || "" : ""
                        title: page.song ? page.song.anime || page.song.album || "" : ""
                        scale: !page.paused || picture.small ? 1 : 0.94
                        Behavior on scale { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutBack } }
                    }
                    Loader {
                        id: videoLoader
                        anchors.fill: parent
                        active: page.video && !Theme.retro
                        onItemChanged: if (active || !item) page.videoItem = item
                        sourceComponent: NativePlayer {
                            url: page.clip.url
                            startAt: page.videoStart
                            ownControls: false
                            quiet: !page.videoReady
                            Component.onCompleted: player.muted = AudioPlayer.muted
                        }
                    }
                }
                Column {
                    anchors.verticalCenter: picture.verticalCenter
                    x: picture.x + picture.width + 14
                    width: smallMarks.x - x - 8
                    visible: opacity > 0
                    opacity: picture.small ? 1 : 0
                    Behavior on opacity { enabled: picture.small && !Motion.reduced; NumberAnimation { duration: Motion.normal } }
                    spacing: 2
                    Text {
                        width: parent.width
                        text: page.song ? page.song.title : ""
                        color: "#ffffff"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textLg
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: MusicQueue.artistsOf(page.song)
                        color: Qt.rgba(1, 1, 1, 0.7)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideRight
                    }
                }
                Marks {
                    id: smallMarks
                    visible: picture.small
                    anchors.verticalCenter: picture.verticalCenter
                    x: parent.width - width - 10
                }
                // Lyrics under the small cover on phones.
                LyricsView {
                    visible: !page.wide && page.tab === "lyrics"
                    wanted: !page.wide && !page.cloud
                    x: 20
                    y: picture.y + picture.height + 12
                    width: parent.width - 40
                    height: controls.y - y - (Theme.glass ? 24 : 8)
                    song: page.song
                    large: true
                    ink: "#ffffff"
                    position: page.position
                    duration: page.duration
                    onSeekRequested: (t) => page.seek(t)
                }

                // Glass: all of it on one card of glass over the blurred cover;
                // the play button keeps its own white.
                GlassSurface {
                    visible: Theme.glass
                    anchors.fill: parent
                    backdrop: backdrop
                    shapes: [{ x: controls.x - 16, y: controls.y - 16, w: controls.width + 32, h: Math.max(1, controls.height + 24), r: 30 }]
                }
                Column {
                    id: controls
                    // Under the picture, as wide as it is.
                    x: page.wide ? Math.max(24, Math.round((parent.width - Math.max(340, picture.width)) / 2)) : 24
                    width: parent.width - 2 * x
                    y: parent.height - height - 16
                    spacing: 14
                    // Title and who sings it, saving it at the end of the row.
                    Item {
                        visible: page.tab !== "lyrics" || page.wide
                        width: parent.width
                        height: names.height
                    Column {
                        id: names
                        width: parent.width - marks.width - 2
                        spacing: 4
                        Text {
                            width: parent.width
                            text: page.song ? page.song.title : ""
                            color: "#ffffff"
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.compact ? 24 : 28
                            font.weight: Font.Bold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: page.song ? [MusicQueue.artistsOf(page.song), page.song.label].filter(s => s).join(" · ") : ""
                            color: Qt.rgba(1, 1, 1, 0.7)
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            elide: Text.ElideRight
                        }
                    }
                    Marks {
                        id: marks
                        anchors.right: parent.right
                        anchors.rightMargin: -10
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    }
                    // Where it is.
                    Column {
                        id: where
                        width: parent.width
                        spacing: 2
                        ScSlider {
                            id: scrub
                            fill: PlayerLook.accent
                            track: Qt.rgba(1, 1, 1, 0.22)
                            width: parent.width
                            from: 0
                            to: Math.max(1, page.duration)
                            value: pressed ? value : page.position
                            onMoved: if (!pressed) page.seek(value)
                            onPressedChanged: if (!pressed) page.seek(value)
                            Accessible.name: qsTr("Position")
                        }
                        Item {
                            width: parent.width
                            height: 16
                            Text { text: page.formatTime(scrub.pressed ? scrub.value : page.position); color: Qt.rgba(1, 1, 1, 0.6); font.family: Theme.fontSans; font.pixelSize: Theme.textXs }
                            Text { anchors.right: parent.right; text: page.formatTime(page.duration); color: Qt.rgba(1, 1, 1, 0.6); font.family: Theme.fontSans; font.pixelSize: Theme.textXs }
                            DeviceName {
                                anchors.horizontalCenter: parent.horizontalCenter
                                room: parent.width - 100
                                visible: AudioPlayer.device !== "" && !page.video
                            }
                        }
                    }
                    // The buttons.
                    Row {
                        id: buttons
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.compact ? 14 : 22
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "arrow-right-left"
                            iconColor: MusicQueue.shuffle ? PlayerLook.accent : "#ffffff"
                            active: MusicQueue.shuffle
                            tip: MusicQueue.shuffle ? qsTr("Shuffle on") : qsTr("Shuffle off")
                            onClicked: MusicQueue.shuffle = !MusicQueue.shuffle
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "skip-back"
                            iconColor: "#ffffff"
                            iconSize: 24
                            diameter: 48
                            tip: qsTr("Previous")
                            onClicked: MusicQueue.previous()
                        }
                        // Play and pause, big.
                        AbstractButton {
                            width: 68
                            height: 68
                            focusPolicy: Qt.TabFocus
                            Accessible.name: page.paused ? qsTr("Play") : qsTr("Pause")
                            onClicked: page.toggle()
                            background: Rectangle {
                                radius: Theme.retro ? 0 : width / 2
                                color: "#ffffff"
                                scale: parent.pressed ? 0.94 : 1
                                Behavior on scale { NumberAnimation { duration: Motion.fast } }
                            }
                            contentItem: Item {
                                Spinner { anchors.centerIn: parent; visible: !page.videoPlayer && MusicQueue.busy }
                                Icon {
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: page.paused ? 2 : 0
                                    visible: page.videoPlayer || !MusicQueue.busy
                                    name: page.paused ? "play" : "pause"
                                    size: 28
                                    color: "#0b0b0d"
                                }
                            }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "skip-forward"
                            iconColor: "#ffffff"
                            iconSize: 24
                            diameter: 48
                            enabled: MusicQueue.hasNext
                            tip: qsTr("Next")
                            onClicked: MusicQueue.next()
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "rotate-ccw"
                            iconColor: MusicQueue.repeat !== "off" ? PlayerLook.accent : "#ffffff"
                            active: MusicQueue.repeat !== "off"
                            tip: MusicQueue.repeat === "one" ? qsTr("Repeat this song") : MusicQueue.repeat === "all" ? qsTr("Repeat the queue") : qsTr("Repeat off")
                            onClicked: MusicQueue.repeat = ({ off: "all", all: "one", one: "off" })[MusicQueue.repeat]
                            Text {
                                visible: MusicQueue.repeat === "one"
                                anchors.right: parent.right
                                anchors.top: parent.top
                                text: "1"
                                color: PlayerLook.accent
                                font.family: Theme.fontSans
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }
                    }
                    // Sleep timer pill with extend buttons (+5 / +15 min) and Copy song & artist action.
                    Flow {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !!page.song
                        spacing: 6
                        AbstractButton {
                            id: sleepChip
                            height: 28
                            width: sleepChipRow.implicitWidth + 24
                            hoverEnabled: !Theme.touch
                            Accessible.name: page.sleepActive
                                ? qsTr("Sleep timer: %1 remaining").arg(page.formatTime(page.sleepRemainingSec))
                                : qsTr("Sleep timer")
                            onClicked: sleepMenu.open()
                            background: Rectangle {
                                radius: 14
                                color: page.sleepActive
                                    ? Qt.rgba(PlayerLook.accent.r, PlayerLook.accent.g, PlayerLook.accent.b, sleepChip.pressed ? 0.34 : 0.22)
                                    : Qt.rgba(1, 1, 1, sleepChip.pressed ? 0.18 : sleepChip.hovered || sleepMenu.opened ? 0.14 : 0.08)
                                border.width: 1
                                border.color: page.sleepActive ? PlayerLook.accent : Qt.rgba(1, 1, 1, 0.12)
                            }
                            contentItem: Row {
                                id: sleepChipRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "moon"
                                    size: 13
                                    color: page.sleepActive ? PlayerLook.accent : Qt.rgba(1, 1, 1, 0.78)
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: page.sleepActive
                                        ? page.formatTime(page.sleepRemainingSec)
                                        : qsTr("Sleep")
                                    color: page.sleepActive ? "#ffffff" : Qt.rgba(1, 1, 1, 0.78)
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs
                                    font.weight: page.sleepActive ? Font.DemiBold : Font.Medium
                                }
                            }
                        }
                        AbstractButton {
                            id: extendSleep5
                            visible: page.sleepActive
                            height: 28
                            width: extendSleep5Label.implicitWidth + 16
                            hoverEnabled: !Theme.touch
                            Accessible.name: qsTr("Extend sleep timer by 5 minutes")
                            onClicked: page.setSleep(Math.max(1, Math.ceil(page.sleepRemainingSec / 60)) + 5)
                            background: Rectangle {
                                radius: 14
                                color: Qt.rgba(1, 1, 1, extendSleep5.pressed ? 0.22 : extendSleep5.hovered ? 0.16 : 0.10)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.18)
                            }
                            contentItem: Text {
                                id: extendSleep5Label
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("+5m")
                                color: "#ffffff"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.weight: Font.Medium
                            }
                        }
                        AbstractButton {
                            id: extendSleep15
                            visible: page.sleepActive
                            height: 28
                            width: extendSleep15Label.implicitWidth + 16
                            hoverEnabled: !Theme.touch
                            Accessible.name: qsTr("Extend sleep timer by 15 minutes")
                            onClicked: page.setSleep(Math.max(1, Math.ceil(page.sleepRemainingSec / 60)) + 15)
                            background: Rectangle {
                                radius: 14
                                color: Qt.rgba(1, 1, 1, extendSleep15.pressed ? 0.22 : extendSleep15.hovered ? 0.16 : 0.10)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.18)
                            }
                            contentItem: Text {
                                id: extendSleep15Label
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                text: qsTr("+15m")
                                color: "#ffffff"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.weight: Font.Medium
                            }
                        }
                        AbstractButton {
                            id: copySongChip
                            height: 28
                            width: copySongRow.implicitWidth + 20
                            hoverEnabled: !Theme.touch
                            Accessible.name: qsTr("Copy song and artist")
                            onClicked: {
                                if (!page.song) return
                                const title = String(page.song.title || "").trim()
                                const artists = String(MusicQueue.artistsOf(page.song) || "").trim()
                                const text = title && artists ? (title + " — " + artists) : (title || artists)
                                if (!text) return
                                App.copy(text)
                                Router.toast(qsTr("Copied song & artist"))
                            }
                            background: Rectangle {
                                radius: 14
                                color: Qt.rgba(1, 1, 1, copySongChip.pressed ? 0.18 : copySongChip.hovered ? 0.14 : 0.08)
                                border.width: 1
                                border.color: Qt.rgba(1, 1, 1, 0.12)
                            }
                            contentItem: Row {
                                id: copySongRow
                                anchors.centerIn: parent
                                spacing: 5
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "copy"
                                    size: 12
                                    color: Qt.rgba(1, 1, 1, 0.78)
                                }
                                Text {
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: qsTr("Copy")
                                    color: Qt.rgba(1, 1, 1, 0.78)
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs
                                    font.weight: Font.Medium
                                }
                            }
                        }
                    }
                    // Phones: what the space above shows.
                    UnderlineTabs {
                        visible: !page.wide
                        anchors.horizontalCenter: parent.horizontalCenter
                        ink: "#ffffff"
                        model: [{ key: "song", label: qsTr("Song") }, { key: "queue", label: qsTr("Up next") },
                                { key: "lyrics", label: qsTr("Lyrics") }, { key: "related", label: qsTr("Related") }]
                            .filter(t => (!page.cloud || t.key !== "lyrics") && (page.ytmSong || t.key !== "related"))
                        current: page.tab
                        onPicked: (key) => page.tab = key
                    }
                }
            }

            // ------------------------------------------------------------ lyrics / queue
            Item {
                id: sidePanel
                anchors.right: parent.right
                anchors.top: top.bottom
                anchors.bottom: parent.bottom
                anchors.bottomMargin: page.SafeArea.margins.bottom
                width: page.wide ? parent.width * 0.52 - 24 : parent.width
                visible: page.wide || page.tab === "queue" || page.tab === "related"
                // Wide: lyrics or queue, picked here.
                UnderlineTabs {
                    id: sideTabs
                    visible: page.wide && !page.cloud
                    x: 20
                    ink: "#ffffff"
                    model: [{ key: "queue", label: qsTr("Up next") }, { key: "lyrics", label: qsTr("Lyrics") }]
                        .concat(page.ytmSong ? [{ key: "related", label: qsTr("Related") }] : [])
                    current: page.tab === "queue" || page.tab === "related" ? page.tab : "lyrics"
                    onPicked: (key) => page.tab = key
                }
                LyricsView {
                    visible: page.wide && !page.cloud && page.tab !== "queue" && page.tab !== "related"
                    wanted: page.wide && !page.cloud
                    switchesY: -44
                    anchors.fill: parent
                    anchors.topMargin: 48
                    anchors.rightMargin: 24
                    anchors.bottomMargin: 24
                    song: page.song
                    large: true
                    ink: "#ffffff"
                    position: page.position
                    duration: page.duration
                    onSeekRequested: (t) => page.seek(t)
                }
                ListView {
                    id: relatedList
                    visible: page.tab === "related"
                    anchors.fill: parent
                    anchors.topMargin: page.wide ? 48 : 0
                    anchors.bottomMargin: page.wide ? 24 : controls.height + (Theme.glass ? 40 : 32)
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    clip: true
                    model: page.relatedRows
                    maximumFlickVelocity: Motion.flickVelocity
                    flickDeceleration: Motion.flickDeceleration
                    WheelScroll {}
                    footer: Item {
                        width: relatedList.width
                        height: page.relatedTask && page.relatedTask.loading ? 120 : 0
                        Spinner { anchors.centerIn: parent; visible: parent.height > 0; size: 22 }
                    }
                    delegate: Item {
                        id: rel
                        required property var modelData
                        width: relatedList.width
                        height: modelData.type === "heading" ? 44 : 64
                        Text {
                            visible: rel.modelData.type === "heading"
                            x: 8
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 6
                            text: rel.modelData.title || ""
                            color: "#ffffff"
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.textLg
                            font.weight: Font.DemiBold
                        }
                        Loader {
                            active: rel.modelData.type === "song"
                            anchors.fill: parent
                            sourceComponent: SongRow {
                                song: rel.modelData.item
                                ink: "#ffffff"
                                onPlayed: page.playRelated(rel.modelData.item)
                            }
                        }
                        Loader {
                            active: rel.modelData.type === "item"
                            anchors.fill: parent
                            sourceComponent: YtmItemRow { item: rel.modelData.item; ink: "#ffffff" }
                        }
                    }
                }
                ListView {
                    id: queueList
                    visible: page.tab === "queue" || (page.cloud && page.wide)
                    anchors.fill: parent
                    anchors.topMargin: page.wide ? 48 : 0
                    anchors.bottomMargin: page.wide ? 24 : controls.height + (Theme.glass ? 40 : 32)
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    clip: true
                    model: MusicQueue.order.map(i => MusicQueue.songs[i])
                    maximumFlickVelocity: Motion.flickVelocity
                    flickDeceleration: Motion.flickDeceleration
                    WheelScroll {}
                    header: Text {
                        width: queueList.width
                        bottomPadding: 8
                        text: MusicQueue.songs.length === 1 ? qsTr("1 song in the queue") : qsTr("%1 songs in the queue").arg(MusicQueue.songs.length)
                        color: Qt.rgba(1, 1, 1, 0.6)
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                    delegate: SongRow {
                        required property var modelData
                        required property int index
                        width: queueList.width
                        song: modelData
                        ink: "#ffffff"
                        readonly property int slotIndex: MusicQueue.order[index] ?? -1
                        readonly property int playing: MusicQueue.position(MusicQueue.index)
                        extraActions: [
                            {text:qsTr("Move up"),icon:"arrow-up",enabled:index>playing+1,run:()=>MusicQueue.moveUpcoming(slotIndex,-1)},
                            {text:qsTr("Move down"),icon:"arrow-down",enabled:index>playing && index+1<MusicQueue.songs.length,run:()=>MusicQueue.moveUpcoming(slotIndex,1)},
                            {text:qsTr("Remove from queue"),icon:"x",enabled:index!==playing,run:()=>MusicQueue.removeAt(slotIndex)}
                        ]
                        onPlayed: MusicQueue.go(slotIndex)
                    }
                }
            }
        }
    }

    Popup {
        id: fromList
        x: Math.round((page.width - width) / 2)
        y: page.SafeArea.margins.top + 52
        width: Math.min(360, page.width - 24)
        padding: 8
        // A press beside it only closes it.
        modal: true
        dim: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }
        background: Rectangle {
            radius: 20
            color: Qt.rgba(0.09, 0.09, 0.1, 0.97)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }
        contentItem: Column {
            spacing: 2
            Text {
                leftPadding: 10
                topPadding: 4
                bottomPadding: 6
                text: qsTr("Play from")
                color: Qt.rgba(1, 1, 1, 0.55)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.weight: Font.DemiBold
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.8
            }
            // Where it plays from now.
            Item {
                width: parent.width
                height: 48
                Rectangle { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: MusicQueue.sourceColor(MusicQueue.sourceKey(page.song)) }
                Text {
                    x: 30
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 70
                    text: page.song ? MusicQueue.sourceName(page.song) : ""
                    color: "#ffffff"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Icon { anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "check"; size: 16; color: PlayerLook.accent }
            }
            Repeater {
                model: page.fromTasks
                AbstractButton {
                    id: other
                    required property var modelData
                    readonly property var task: modelData.task
                    readonly property var match: task.loading ? null : page.matchIn(task)
                    width: parent.width
                    height: 54
                    enabled: !!match
                    hoverEnabled: !Theme.touch
                    onClicked: { MusicQueue.swapCurrent(match.song); fromList.close() }
                    background: Rectangle { radius: 14; color: other.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent" }
                    Rectangle { x: 12; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: MusicQueue.sourceColor(other.modelData.key); opacity: other.enabled || other.task.loading ? 1 : 0.4 }
                    Column {
                        x: 30
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 70
                        Text {
                            width: parent.width
                            text: other.modelData.name
                            color: other.enabled || other.task.loading ? "#ffffff" : Qt.rgba(1, 1, 1, 0.5)
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            text: other.task.loading ? qsTr("Searching…") : !other.task.ok ? qsTr("Not answering")
                                : !other.match ? qsTr("Not found") : other.match.same ? qsTr("Same song")
                                : [other.match.song.title, MusicQueue.artistsOf(other.match.song)].filter(x => x).join(" · ")
                            color: Qt.rgba(1, 1, 1, 0.55)
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideRight
                        }
                    }
                    Spinner { visible: other.task.loading; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; size: 16; color: Qt.rgba(1, 1, 1, 0.6) }
                    Icon { visible: other.enabled; anchors.right: parent.right; anchors.rightMargin: 14; anchors.verticalCenter: parent.verticalCenter; name: "play"; size: 16; color: "#ffffff" }
                }
            }
            Text {
                visible: page.fromTasks.length === 0
                width: parent.width
                padding: 10
                text: qsTr("No other sources")
                color: Qt.rgba(1, 1, 1, 0.55)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
    }

    Popup {
        id: sleepMenu
        x: Math.round((page.width - width) / 2)
        y: Math.max(page.SafeArea.margins.top + 52, Math.round((page.height - height) / 2))
        width: Math.min(280, page.width - 32)
        padding: 8
        modal: true
        dim: false
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast } }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }
        background: Rectangle {
            radius: 20
            color: Qt.rgba(0.09, 0.09, 0.1, 0.97)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.12)
        }
        contentItem: Column {
            spacing: 2
            Text {
                leftPadding: 10
                topPadding: 4
                bottomPadding: 6
                text: qsTr("Sleep timer")
                color: Qt.rgba(1, 1, 1, 0.55)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs
                font.weight: Font.DemiBold
                font.capitalization: Font.AllUppercase
                font.letterSpacing: 0.8
            }
            Repeater {
                model: page.sleepChoices
                AbstractButton {
                    id: sleepOpt
                    required property int modelData
                    readonly property bool chosen: MusicQueue.sleepMinutes === modelData
                    width: parent.width
                    height: 44
                    hoverEnabled: !Theme.touch
                    onClicked: {
                        page.setSleep(sleepOpt.modelData)
                        sleepMenu.close()
                    }
                    background: Rectangle {
                        radius: 12
                        color: sleepOpt.hovered ? Qt.rgba(1, 1, 1, 0.08) : "transparent"
                    }
                    contentItem: Item {
                        Text {
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            text: sleepOpt.modelData === 0 ? qsTr("Off") : qsTr("%1 min").arg(sleepOpt.modelData)
                            color: "#ffffff"
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: sleepOpt.chosen ? Font.DemiBold : Font.Normal
                        }
                        Icon {
                            visible: sleepOpt.chosen
                            anchors.right: parent.right
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            name: "check"
                            size: 16
                            color: PlayerLook.accent
                        }
                    }
                }
            }
        }
    }
}
