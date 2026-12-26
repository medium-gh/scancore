import QtQuick
import Scancore

// The song playing on the TV: its cover, the time and the buttons, with
// its words, what plays next or what goes with it at the right. Left
// alone, only the cover, the name and the words stay.
TvStage {
    id: page
    // (TvShell: opened once.)
    readonly property bool nowPlaying: true
    property var tv: null
    property bool startWithVideo: false
    readonly property var song: MusicQueue.current
    readonly property bool cloud: !!song && song.source === ":soundcloud"
    readonly property bool ytm: !!song && song.source === ":ytm"

    // "lyrics", "queue" or "related".
    property string side: App.settings.tvMusicSide || "lyrics"
    readonly property string shownSide: side === "lyrics" && cloud || side === "related" && !ytm ? "queue" : side
    function show(which) {
        side = which
        App.setSetting("tvMusicSide", which === "related" ? "queue" : which)
        if (which === "related") loadRelated()
    }
    onSongChanged: { if (!song && tv && tv.page === page) tv.back(); else if (side === "related") loadRelated(); video = false }

    // ------------------------------------------------------------ playing
    property bool video: false
    property real videoFrom: 0
    // The song plays on, on its own page, until the video has a picture.
    property bool videoReady: false
    property bool pausedMeanwhile: false
    onVideoChanged: if (!video) videoReady = false
    readonly property var videoPlayer: videoReady && picture.item ? picture.item.player : null
    function videoMoved() {
        const p = picture.item ? picture.item.player : null
        if (!p || !video) return
        if (!videoReady && p.loaded && !p.buffering) {
            const at = AudioPlayer.position
            if (pausedMeanwhile) p.paused = true
            AudioPlayer.pause()
            if (Math.abs(p.position - at) > 1) p.seek(at)
            videoReady = true
            go("buttons")
        } else if (videoReady && p.ended) {
            if (MusicQueue.repeat === "one") { p.seek(0); p.paused = false }
            else if (MusicQueue.hasNext) MusicQueue.next()
        }
    }
    Connections {
        target: picture.item ? picture.item.player : null
        ignoreUnknownSignals: true
        function onLoadedChanged() { page.videoMoved() }
        function onBufferingChanged() { page.videoMoved() }
        function onEndedChanged() { page.videoMoved() }
    }
    readonly property real playedAt: videoPlayer ? videoPlayer.position : AudioPlayer.position
    readonly property real duration: videoPlayer ? videoPlayer.duration : AudioPlayer.duration
    readonly property bool paused: videoPlayer ? videoPlayer.paused || videoPlayer.ended : AudioPlayer.paused
    function seek(t) { if (videoPlayer) videoPlayer.seek(t); else AudioPlayer.seek(t) }
    function toggle() {
        if (videoPlayer) { videoPlayer.togglePause(); return }
        pausedMeanwhile = !AudioPlayer.paused
        AudioPlayer.toggle()
    }
    // The song's own video from the same moment, and back.
    readonly property SongVideo clip: SongVideo { song: page.song }
    function showVideo(on) {
        if (on === video || on && !clip.can) return
        if (on && !clip.url) { clip.ask(() => page.showVideo(true)); return }
        if (on) { videoFrom = AudioPlayer.position; pausedMeanwhile = false; video = true; return }
        const p = videoPlayer, at = p ? p.position : 0
        video = false
        if (p) { AudioPlayer.seek(at); AudioPlayer.play() }
    }
    readonly property bool saved: { App.dependOn(Music.libraryRevision); return !!song && Music.isSaved(song.id) }

    readonly property var upNext: { const from = MusicQueue.position(MusicQueue.index) + 1; return MusicQueue.order.slice(from).map(i => MusicQueue.songs[i]).filter(Boolean) }
    function queueIndex(row) { return MusicQueue.order[MusicQueue.position(MusicQueue.index) + 1 + row] }

    property var relatedTask: null
    property string relatedFor: ""
    function loadRelated() {
        if (!ytm || relatedFor === song.id) return
        relatedFor = song.id
        relatedTask = Music.ytmRelated(song)
    }
    readonly property var related: {
        if (!relatedTask || !relatedTask.ok) return []
        const out = []
        for (const s of relatedTask.result.shelves || [])
            for (const i of s.items.filter(i => ["song", "artist", "album", "playlist"].indexOf(i.kind) >= 0).slice(0, 10)) out.push(i)
        return out
    }

    // --------------------------------------------------------------- scrub
    property bool scrubbing: false
    property real scrubTo: 0
    property int repeats: 0
    readonly property real shownAt: scrubbing ? scrubTo : playedAt
    function scrub(d, again) {
        if (duration <= 0) return
        if (!scrubbing) { scrubTo = playedAt; scrubbing = true; repeats = 0 }
        repeats = again ? repeats + 1 : 0
        scrubTo = Math.max(0, Math.min(duration - 1, scrubTo + d * Math.min(40, 10 * (1 + Math.floor(repeats / 8)))))
        settleScrub.restart()
    }
    function commitScrub() { settleScrub.stop(); if (scrubbing) { scrubbing = false; seek(scrubTo) } }
    Timer { id: settleScrub; interval: 900; onTriggered: page.commitScrub() }

    // --------------------------------------------------------------- focus
    // "side", "bar" or "buttons".
    property string zone: "buttons"
    property int button: 3
    readonly property var stops: [shuffleButton, repeatButton, backButton, playButton, nextButton, saveButton, lyricsButton, queueButton, moreButton]
    readonly property Item sideStop: shownSide === "lyrics" ? (words.item && words.item.stop ? words.item : null)
        : (shownSide === "queue" ? upNext : related).length ? sideList : null
    function focusIn() {
        if (zone === "side" && (video || !sideStop)) zone = "bar"
        if (zone === "side") sideStop.forceActiveFocus()
        else if (zone === "bar") bar.forceActiveFocus()
        else {
            while (button < stops.length - 1 && !stops[button].visible) button++
            stops[button].forceActiveFocus()
        }
    }
    function go(z) { zone = z; focusIn() }
    function step(d) {
        for (let i = button + d; i >= 0 && i < stops.length; i += d)
            if (stops[i].visible && stops[i].enabled) { button = i; focusIn(); return }
    }
    Keys.onPressed: (event) => {
        const k = event.key
        if (k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        if (zone === "buttons") {
            if (k === Qt.Key_Left) step(-1)
            else if (k === Qt.Key_Right) step(1)
            else if (k === Qt.Key_Up) go("bar")
        } else if (zone === "bar") {
            if (k === Qt.Key_Left || k === Qt.Key_Right) scrub(k === Qt.Key_Left ? -1 : 1, event.isAutoRepeat)
            else { commitScrub(); go(k === Qt.Key_Up ? "side" : "buttons") }
        }
    }
    function back() {
        if (sideList.carrying) { sideList.carrying = false; return true }
        if (scrubbing) { settleScrub.stop(); scrubbing = false; return true }
        if (video) { showVideo(false); return true }
        return false
    }
    // Left alone: the buttons step away, and the next key brings them back.
    property bool awake: true
    function wake() { awake = true; rest.restart() }
    Timer {
        id: rest
        interval: page.videoReady ? 5000 : 15000
        running: page.visible
        onTriggered: {
            if (page.paused || page.scrubbing || page.zone === "side" || !page.tv || page.tv.page !== page || !page.activeFocus) { restart(); return }
            page.awake = false
            sleeper.forceActiveFocus()
        }
    }
    Connections { target: page.Window.window; function onActiveFocusItemChanged() { if (!sleeper.activeFocus) page.wake() } }
    Item {
        id: sleeper
        width: 1
        height: 1
        activeFocusOnTab: true
        readonly property bool tvOwnFocus: true
        Keys.onPressed: (event) => {
            if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) return
            event.accepted = true
            page.wake()
            page.focusIn()
        }
    }

    Component.onCompleted: { enter(100); if (startWithVideo) Qt.callLater(() => showVideo(true)) }

    // ---------------------------------------------------------------- song
    Item {
        anchors.fill: parent
        visible: !page.videoReady
        opacity: page.rise(0)
        Cover {
            x: 120
            y: 112
            width: 500
            height: 500
            radius: 24
            source: page.song ? page.song.cover || "" : ""
            title: page.song ? page.song.anime || page.song.album || page.song.title || "" : ""
            pixelScale: Tv.unit
            tint: Tv.surface2
            scale: page.paused ? 0.96 : 1
            Behavior on scale { NumberAnimation { duration: Tv.settle; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        }
        // The right side: the words, the queue, or more like it.
        Item {
            x: 940
            y: 88
            width: 864
            height: 690
            Loader {
                id: words
                anchors.fill: parent
                active: page.shownSide === "lyrics"
                sourceComponent: TvLyrics {
                    song: page.song
                    position: page.playedAt
                    duration: page.duration
                    onActiveFocusChanged: if (activeFocus) page.zone = "side"
                    onChosen: (t) => page.seek(t)
                    onLeaving: (d) => page.go("bar")
                }
            }
            Text {
                visible: page.shownSide !== "lyrics"
                x: 14
                y: 24
                text: page.shownSide === "related" ? qsTr("Related") : qsTr("Up next")
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 32
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            TvSongs {
                id: sideList
                visible: page.shownSide !== "lyrics"
                y: 86
                width: parent.width
                height: parent.height - y
                foot: 0
                rows: page.shownSide === "lyrics" ? [] : page.shownSide === "related" ? page.related : page.upNext
                onActiveFocusChanged: { if (activeFocus) page.zone = "side"; else carrying = false }
                onLeaving: (d) => page.go(d === "left" ? "buttons" : "bar")
                onPlayed: (i) => {
                    if (page.shownSide === "queue") { const at = page.queueIndex(i); if (at !== undefined) MusicQueue.go(at); return }
                    const it = page.related[i]
                    if (it.kind !== "song") { Router.openMusicItem(it); return }
                    MusicQueue.playNext(it)
                    if (!page.song || page.song.id !== it.id) MusicQueue.next()
                }
                onMenu: (i) => {
                    if (page.shownSide === "related") { if (page.related[i].kind === "song") page.tv.songMenu(page.related[i]); return }
                    page.tv.songMenu(page.upNext[i], [
                        { label: qsTr("Move"), icon: "arrow-up-down", run: () => sideList.carrying = true },
                        { label: qsTr("Remove from queue"), icon: "x", run: () => MusicQueue.removeAt(page.queueIndex(i)) }], true)
                }
                onMoved: (by) => MusicQueue.moveUpcoming(page.queueIndex(current), by)
            }
            Text {
                visible: page.shownSide !== "lyrics" && sideList.rows.length === 0
                anchors.centerIn: parent
                text: page.shownSide === "related" && page.relatedTask && page.relatedTask.loading ? "" : qsTr("Nothing next")
                color: Tv.textFaint
                font.family: Tv.display
                font.pixelSize: 40
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
        }
    }
    Loader {
        id: picture
        // Beside the screen until it has something to show.
        x: page.videoReady ? 0 : -2 * page.width
        // At the screen's own size, not the canvas's.
        width: page.tv ? page.tv.width : page.width
        height: page.tv ? page.tv.height : page.height
        scale: 1 / Tv.unit
        transformOrigin: Item.TopLeft
        active: page.video
        sourceComponent: NativePlayer {
            url: page.clip.url
            startAt: page.videoFrom
            ownControls: false
            quiet: !page.videoReady
            // One that will not play gives the song back.
            onFailed: (message) => { Router.toast(message, "error"); page.showVideo(false) }
        }
    }
    Rectangle {
        visible: page.videoReady
        anchors.bottom: parent.bottom
        width: parent.width
        height: 520
        opacity: controls.opacity
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.82) }
        }
    }

    Column {
        x: 120
        y: 640
        width: page.videoReady ? 1400 : 760
        visible: !page.videoReady || controls.opacity > 0
        opacity: page.rise(60) * (page.videoReady ? controls.opacity : 1)
        transform: Translate { y: page.lift(60) }
        Text {
            width: parent.width
            text: page.song ? page.song.title : ""
            color: Tv.text
            elide: Text.ElideRight
            font.family: Tv.display
            font.pixelSize: 56
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -1
        }
        Text {
            width: parent.width
            topPadding: 6
            text: page.song ? [MusicQueue.artistsOf(page.song), page.song.label, page.song.anime || page.song.album].filter(Boolean).join(" · ") : ""
            color: Tv.textMuted
            elide: Text.ElideRight
            font.family: Tv.sans
            font.pixelSize: 26
        }
    }

    Item {
        id: controls
        width: parent.width
        height: parent.height
        opacity: page.awake ? page.rise(120) : 0
        transform: Translate { y: page.lift(120) }
        Behavior on opacity { NumberAnimation { duration: Tv.settle } }

        TvControl {
            id: bar
            x: 120
            y: 792
            width: parent.width - 240
            height: 46
            Accessible.role: Accessible.Slider
            Accessible.name: qsTr("Position")
            onActiveFocusChanged: { if (activeFocus) page.zone = "bar"; else page.commitScrub() }
            onActivated: { if (page.scrubbing) page.commitScrub(); else page.toggle() }
            readonly property real part: page.duration > 0 ? Math.max(0, Math.min(1, page.shownAt / page.duration)) : 0
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Tv.clock(page.shownAt)
                color: Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 22
                font.features: ({ "tnum": 1 })
            }
            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: page.duration > 0 ? Tv.clock(page.duration) : ""
                color: Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 22
                font.features: ({ "tnum": 1 })
            }
            Item {
                id: line
                x: 84
                width: parent.width - 168
                height: parent.height
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: bar.focused ? 10 : 6
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.18)
                    Rectangle { width: parent.width * bar.part; height: parent.height; radius: height / 2; color: bar.focused ? Tv.focus : Tv.textSoft }
                }
                Rectangle {
                    visible: bar.focused
                    x: line.width * bar.part - 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    radius: 14
                    color: Tv.focus
                }
            }
        }
        Row {
            x: 120
            y: 876
            spacing: 12
            TvButton { id: shuffleButton; anchors.verticalCenter: parent.verticalCenter; icon: "shuffle"; kind: "plain"; on: MusicQueue.shuffle; Accessible.name: qsTr("Shuffle"); onActiveFocusChanged: if (activeFocus) page.button = 0; onActivated: MusicQueue.shuffle = !MusicQueue.shuffle }
            TvButton { id: repeatButton; anchors.verticalCenter: parent.verticalCenter; icon: MusicQueue.repeat === "one" ? "repeat-1" : "repeat"; kind: "plain"; on: MusicQueue.repeat !== "off"; Accessible.name: qsTr("Repeat"); onActiveFocusChanged: if (activeFocus) page.button = 1
                       onActivated: MusicQueue.repeat = MusicQueue.repeat === "off" ? "all" : MusicQueue.repeat === "all" ? "one" : "off" }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 868
            spacing: 18
            TvButton { id: backButton; anchors.verticalCenter: parent.verticalCenter; icon: "skip-back"; Accessible.name: qsTr("Previous"); onActiveFocusChanged: if (activeFocus) page.button = 2; onActivated: MusicQueue.previous() }
            TvButton { id: playButton; size: 88; iconSize: 36; icon: page.paused && !MusicQueue.busy ? "play" : "pause"; kind: "primary"; Accessible.name: page.paused ? qsTr("Play") : qsTr("Pause"); onActiveFocusChanged: if (activeFocus) page.button = 3; onActivated: page.toggle() }
            TvButton { id: nextButton; anchors.verticalCenter: parent.verticalCenter; icon: "skip-forward"; enabled: MusicQueue.hasNext; Accessible.name: qsTr("Next"); onActiveFocusChanged: if (activeFocus) page.button = 4; onActivated: MusicQueue.next() }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 120
            y: 876
            spacing: 12
            TvButton { id: saveButton; visible: !page.cloud; icon: "heart"; kind: "plain"; on: page.saved; Accessible.name: page.saved ? qsTr("Remove from library") : qsTr("Save to library"); onActiveFocusChanged: if (activeFocus) page.button = 5; onActivated: Music.setSaved(page.song, !page.saved) }
            TvButton { id: lyricsButton; visible: !page.cloud && !page.videoReady; icon: "mic-vocal"; kind: "plain"; on: page.shownSide === "lyrics"; Accessible.name: qsTr("Lyrics"); onActiveFocusChanged: if (activeFocus) page.button = 6; onActivated: page.show("lyrics") }
            TvButton { id: queueButton; visible: !page.videoReady; icon: "list-music"; kind: "plain"; on: page.shownSide === "queue"; Accessible.name: qsTr("Up next"); onActiveFocusChanged: if (activeFocus) page.button = 7; onActivated: page.show("queue") }
            TvButton {
                id: moreButton
                icon: "ellipsis"
                kind: "plain"
                Accessible.name: qsTr("More")
                onActiveFocusChanged: if (activeFocus) page.button = 8
                onActivated: page.tv.songMenu(page.song, [
                    words.item && words.item.sheet.canSpell ? { label: words.item.sheet.spelled ? qsTr("Original letters") : qsTr("Latin letters"), icon: "type", run: () => words.item.sheet.toggleSpelled() } : null,
                    words.item && words.item.sheet.canTranslate ? { label: words.item.sheet.translated ? qsTr("Original lyrics") : qsTr("Translate lyrics"), icon: "languages", run: () => words.item.sheet.toggleTranslated() } : null,
                    page.ytm ? { label: qsTr("Related"), icon: "sparkles", run: () => page.show("related") } : null,
                    page.video ? { label: qsTr("Back to the song"), icon: "music", run: () => page.showVideo(false) }
                        : page.clip.can ? { label: qsTr("Watch the video"), icon: "tv", run: () => page.showVideo(true) } : null,
                    { label: qsTr("Play from another source"), icon: "arrow-right-left", run: () => page.askFrom() },
                    { label: qsTranslate("WatchPage", "Sleep timer"), icon: "moon", run: () => page.askSleep() }].filter(Boolean), true)
            }
        }
    }

    function askSleep() {
        tv.ask({ title: qsTranslate("WatchPage", "Sleep timer"),
                 options: [0, 15, 30, 45, 60, 90].map(n => ({ value: n, label: n ? qsTranslate("WatchPage", "%1 minutes").arg(n) : qsTranslate("WatchPage", "Off"), detail: "" })),
                 onPick: (n) => MusicQueue.sleepAfter(n) })
    }
    // The same song elsewhere: asked of every other source, then chosen.
    property var asked: []
    readonly property bool asking: asked.some(a => a.task.loading)
    onAskingChanged: if (!asking && asked.length) offerFrom()
    Timer { id: askWait; interval: 7000; onTriggered: if (page.asked.length) page.offerFrom() }
    function askFrom() {
        asked = MusicQueue.askOthers(song)
        if (!asked.length) { Router.toast(qsTr("No other source"), "info"); return }
        Router.toast(qsTr("Looking on your other sources…"), "info")
        askWait.restart()
    }
    function offerFrom() {
        askWait.stop()
        const hits = asked.map(a => ({ name: a.name, match: MusicQueue.matchIn(song, a.task) })).filter(a => a.match)
        asked = []
        if (!hits.length) { Router.toast(qsTr("Not found on another source"), "info"); return }
        tv.ask({ kicker: song.title, title: qsTr("Play from"), options: hits.map((h, i) => ({ value: i, label: h.name, detail: h.match.same ? "" : h.match.song.title })),
                 onPick: (i) => MusicQueue.swapCurrent(hits[i].match.song) })
    }
}
