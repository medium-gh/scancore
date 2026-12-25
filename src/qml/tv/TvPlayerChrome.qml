import QtQuick
import Scancore

// The player's controls on a TV, over SCANCORE's own player: the title at
// the top, the timeline and its controls at the bottom, Skip intro and the
// next episode on offer at the right. The remote on the video plays and
// pauses (Select) and scrubs (Left, Right); Up or Down brings the
// controls. WatchPage keeps the playing, the saving and the next episode;
// this is how a remote reaches them.
FocusScope {
    id: chrome
    anchors.fill: parent

    property Item watch: null
    // NativePlayer, and its MpvPlayer.
    property Item np: null
    readonly property var mpv: np ? np.player : null
    readonly property real duration: mpv ? mpv.duration : 0
    readonly property real playedAt: mpv ? mpv.position : 0
    property date wallClock: new Date()
    Timer {
        interval: 10000
        running: chrome.visible && chrome.shown
        repeat: true
        triggeredOnStart: true
        onTriggered: chrome.wallClock = new Date()
    }
    readonly property real remaining: duration > 0 && playedAt < duration
                                     ? (duration - playedAt) / Math.max(0.1, mpv.speed || 1) : 0
    readonly property bool paused: !!mpv && (mpv.paused || mpv.ended)
    readonly property bool waiting: !mpv || !mpv.loaded || mpv.buffering

    // --------------------------------------------------------------- shown
    // Woken by the remote, for a few seconds; paused stays up unless Back
    // put the controls away.
    property bool awake: true
    property bool putAway: false
    readonly property bool menusOpen: settingsSheet.open || episodesOpen
    readonly property bool shown: awake || menusOpen || scrubbing || (paused && !putAway) || !mpv || !mpv.loaded
    // Skip and the next episode stand alone while the rest is away.
    readonly property bool offerSkip: !!watch && watch.showSkip
    readonly property bool offerNext: !!watch && watch.nextOffered && watch.hasNext
    function wake() {
        awake = true
        putAway = false
        idle.restart()
        if (watch) watch.wake()
    }
    Timer {
        id: idle
        interval: 5000
        onTriggered: if (!chrome.scrubbing && !chrome.menusOpen) chrome.awake = false
    }
    // Playing at last (or again): the controls go a few seconds on, with no
    // key pressed (they stayed over the picture until one was).
    readonly property bool playing: !!mpv && mpv.loaded && !mpv.paused && !mpv.ended
    onPlayingChanged: if (playing && awake) idle.restart()
    onShownChanged: {
        if (shown) { reveal.restart(); return }
        zone = "video"
        chrome.forceActiveFocus()
    }
    // The controls come up together, a beat apart (header, timeline, row).
    property real revealT: 1
    NumberAnimation { id: reveal; target: chrome; property: "revealT"; from: 0; to: 1; duration: Tv.ms(620) }
    function rise(delay) { return Tv.still ? 1 : Tv.phase(revealT * 620, delay, 420, Tv.arrive) }

    // Subtitles sit above the controls while they show.
    readonly property real coverHeight: shown ? 260 * Tv.unit : offerSkip || offerNext ? 200 * Tv.unit : 0

    // --------------------------------------------------------------- focus
    // "video" (nothing lit), "skip", "bar" or "row".
    property string zone: "video"
    property int at: 3
    // (The two at the left as the user has them.)
    readonly property bool subsFirst: { const all = VideoPrefs.buttons("right"); return all.indexOf("settings") < all.indexOf("episodes") }
    readonly property var rowStops: subsFirst ? [subsButton, epsButton, backButton, playButton, forwardButton, nextButton]
                                              : [epsButton, subsButton, backButton, playButton, forwardButton, nextButton]
    function stopVisible(i) { const s = rowStops[i]; return !!s && s.visible }
    function focusRow(i) {
        let n = Math.max(0, Math.min(rowStops.length - 1, i))
        while (n < rowStops.length && !stopVisible(n)) n++
        if (n >= rowStops.length) n = 3
        at = n
        zone = "row"
        rowStops[n].forceActiveFocus()
    }
    function stepRow(d) {
        for (let i = at + d; i >= 0 && i < rowStops.length; i += d)
            if (stopVisible(i)) { focusRow(i); return }
    }
    function focusZone(z) {
        if (z === "skip" && !skipButton.visible) z = "bar"
        zone = z
        if (z === "skip") skipButton.forceActiveFocus()
        else if (z === "bar") timeline.forceActiveFocus()
        else if (z === "row") focusRow(at)
        else chrome.forceActiveFocus()
    }
    function takeFocus() { if (!menusOpen) focusZone(shown ? zone : "video") }

    // --------------------------------------------------------------- scrub
    // Left and Right move a marker along the timeline with the frame there
    // above it; Select (or a moment's rest) jumps to it.
    property bool scrubbing: false
    property real scrubTo: 0
    property int repeats: 0
    readonly property real shownAt: scrubbing ? scrubTo : playedAt
    function scrub(d, repeat) {
        if (duration <= 0) return
        if (!scrubbing) { scrubTo = playedAt; scrubbing = true; repeats = 0 }
        repeats = repeat ? repeats + 1 : 0
        // Held: faster the longer it is held, as far as a minute a step.
        const step = Math.min(60, 10 * (1 + Math.floor(repeats / 6)))
        scrubTo = Math.max(0, Math.min(duration - 1, scrubTo + d * step))
        settleScrub.restart()
        wake()
    }
    function commitScrub() {
        settleScrub.stop()
        if (!scrubbing) return
        scrubbing = false
        if (np) { np.manuallySeeking(); np.seek(scrubTo) }
        wake()
    }
    function cancelScrub() { settleScrub.stop(); scrubbing = false }
    Timer { id: settleScrub; interval: 1100; onTriggered: chrome.commitScrub() }

    function seekBy(s) { if (np) np.seekBy(s); wake() }
    function togglePause() {
        if (!np || !mpv) return
        np.togglePause()
        putAway = false
        wake()
    }

    // --------------------------------------------------------------- back
    // Back: a scrub undone, then the controls away, then the countdown to
    // the next episode stopped; false leaves the player.
    function back() {
        if (settingsSheet.open) { settingsSheet.close(); return true }
        if (episodesOpen) { closeEpisodes(); return true }
        if (scrubbing) { cancelScrub(); return true }
        if (shown) {
            awake = false
            putAway = true
            idle.stop()
            focusZone("video")
            return true
        }
        if (offerNext) { watch.cancelNext(); return true }
        return false
    }

    Keys.onPressed: (event) => {
        const k = event.key
        const select = k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Select
        if (k === Qt.Key_Escape) {
            if (!back() && watch) watch.leave()
            event.accepted = true
            return
        }
        if (zone === "video" || !shown) {
            if (select) {
                if (event.isAutoRepeat) { event.accepted = true; return }
                if (offerSkip) watch.pressSkip()
                else if (offerNext) watch.nextEpisode()
                else togglePause()
            } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
                focusZone("bar")
                scrub(k === Qt.Key_Left ? -1 : 1, event.isAutoRepeat)
            } else if (k === Qt.Key_Up || k === Qt.Key_Down) {
                wake()
                if (offerSkip) focusZone("skip")
                else if (offerNext) focusRow(5)
                else focusRow(3)
            } else return
            event.accepted = true
            return
        }
        wake()
        switch (zone) {
        case "skip":
            if (k === Qt.Key_Down) focusZone("bar")
            else if (k !== Qt.Key_Up && k !== Qt.Key_Left && k !== Qt.Key_Right) return
            break
        case "bar":
            if (k === Qt.Key_Left || k === Qt.Key_Right) scrub(k === Qt.Key_Left ? -1 : 1, event.isAutoRepeat)
            else if (select) { if (!event.isAutoRepeat) { if (scrubbing) commitScrub(); else togglePause() } }
            else if (k === Qt.Key_Down) { commitScrub(); focusRow(at) }
            else if (k === Qt.Key_Up) { commitScrub(); if (skipButton.visible) focusZone("skip") }
            else return
            break
        case "row":
            if (k === Qt.Key_Left) stepRow(-1)
            else if (k === Qt.Key_Right) stepRow(1)
            else if (k === Qt.Key_Up) focusZone("bar")
            else if (k !== Qt.Key_Down) return
            break
        }
        event.accepted = true
    }

    // --------------------------------------------------------------- menus
    // Audio, subtitles, quality, speed: the player's own settings, a list
    // and then the choices of the one picked.
    function openSettings() {
        if (!np || !np.settingsSections) return
        const sections = np.settingsSections().filter(s => s.choices && s.choices.length)
        const order = ["audio", "subtitles", "quality", "speed", "chapters", "fit", "turn", "sharpen"]
        const place = (s) => order.includes(s.key) ? order.indexOf(s.key) : order.length
        sections.sort((a, b) => place(a) - place(b))
        const tracks = sections.some(s => s.key === "audio" || s.key === "subtitles")
        settingsSheet.show({ kicker: qsTr("Watching"), title: tracks ? qsTr("Audio and subtitles") : qsTr("Playback"),
                             options: sections.filter(s => !s.under).map(s => ({ label: s.label, value: s.key, icon: s.icon, detail: s.value || "" })),
                             onPick: (key) => Qt.callLater(() => openChoices(sections.find(s => s.key === key), sections)) })
    }
    // A section's choices, then those that belong under it (subtitle size).
    function openChoices(section, all) {
        if (!section) return
        const nested = all.filter(s => s.under === section.key)
        const chosen = section.choices.findIndex(c => c.selected)
        settingsSheet.show({ kicker: qsTr("Watching"), title: section.label,
                             options: section.choices.map((c, i) => ({ label: c.label, value: i, detail: c.detail || "" }))
                                 .concat(nested.map((s, i) => ({ label: s.label, value: section.choices.length + i, icon: s.icon, detail: s.value || "" }))),
                             selected: chosen >= 0 ? chosen : undefined,
                             onPick: (i) => {
                                 chrome.wake()
                                 if (i >= section.choices.length) { Qt.callLater(() => openChoices(nested[i - section.choices.length], all)); return }
                                 section.choices[i].pick()
                                 // A timing or a size: again, from what it is now.
                                 if (section.keep && !section.choices[i].closes) Qt.callLater(() => {
                                     const now = np.settingsSections()
                                     openChoices(now.find(s => s.key === section.key), now)
                                 })
                             } })
    }

    property bool episodesOpen: false
    property real episodesT: 0
    Behavior on episodesT { NumberAnimation { duration: Tv.ms(460); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive } }
    function openEpisodes() {
        if (!watch || watch.episodes.length < 2) return
        episodes.current = watch.index
        episodesOpen = true
        episodesT = 1
        episodes.forceActiveFocus()
    }
    // Back to the button that opened them, once the row is back in view.
    property bool restoreRow: false
    function closeEpisodes() {
        episodesOpen = false
        episodesT = 0
        at = 0
        if (controls.visible && stopVisible(0)) { focusRow(0); return }
        restoreRow = true
        chrome.forceActiveFocus()
    }
    readonly property var episodeCards: {
        if (!watch || !episodesOpen) return []
        const progress = watch.progress || {}
        const cover = (watch.series && watch.series.cover) || (watch.media && watch.media.cover) || ""
        return watch.episodes.map((e, i) => {
            const p = progress[e.key] || {}
            const started = !p.completed && (p.percent || 0) > 0.02
            const n = watch.numberOf(e)
            return { title: Router.episodeName(e) || qsTr("Episode %1").arg(n), filler: !!e.filler,
                     sub: i === watch.index ? qsTr("Playing") : "", ep: n.startsWith("S") ? n : "EP " + n, unitShort: n.startsWith("S") ? n : "E" + n,
                     wide: e.image || "", poster: cover, watched: !!p.completed, progress: started ? p.percent : -1 }
        })
    }

    function formatTime(s) {
        s = Math.max(0, Math.floor(s || 0))
        const h = Math.floor(s / 3600)
        const m = Math.floor(s / 60) % 60
        const sec = String(s % 60).padStart(2, "0")
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec
    }

    // ------------------------------------------------------------- canvas
    Item {
        id: canvas
        width: chrome.width / Tv.unit
        height: 1080
        scale: Tv.unit
        transformOrigin: Item.TopLeft

        // Shade where the controls are, top and bottom: plain darkening,
        // so the white reads over a bright frame.
        Rectangle {
            width: parent.width
            height: 300
            opacity: chrome.shown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tv.ms(chrome.shown ? 260 : 420) } }
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.7) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 520
            opacity: chrome.shown ? 1 : (chrome.offerSkip || chrome.offerNext) ? 0.55 : 0
            Behavior on opacity { NumberAnimation { duration: Tv.ms(chrome.shown ? 260 : 420) } }
            gradient: Gradient {
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.55; color: Qt.rgba(0, 0, 0, 0.55) }
                GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.88) }
            }
        }

        // Loading or waiting for the stream.
        Spinner {
            anchors.centerIn: parent
            visible: chrome.waiting && !!chrome.watch && chrome.watch.currentUrl.length > 0
            size: 56
            color: "#f2f2f3"
        }

        // ---------------------------------------------------------- header
        Row {
            x: 96
            y: 64
            spacing: 24
            visible: opacity > 0.01
            opacity: chrome.shown ? chrome.rise(0) : 0
            Behavior on opacity { enabled: !chrome.shown; NumberAnimation { duration: Tv.ms(300) } }
            transform: Translate { y: -16 * (1 - (chrome.shown ? chrome.rise(0) : 1)) }
            Rectangle {
                width: 72
                height: 72
                radius: 36
                color: Qt.rgba(0.95, 0.95, 0.95, 0.14)
                Icon { anchors.centerIn: parent; name: "arrow-left"; size: 30; color: "#f2f2f3" }
                TapHandler { onTapped: if (chrome.watch) chrome.watch.leave() }
            }
            Item {
                visible: corner.ready
                width: corner.width
                height: 72
                TitleLogo {
                    id: corner
                    anchors.verticalCenter: parent.verticalCenter
                    of: chrome.watch ? VideoPrefs.logoOf(chrome.watch.media.anilistId || chrome.watch.media.extra ? chrome.watch.media : chrome.watch.series) : null
                    here: chrome.shown && !!chrome.watch && chrome.watch.visible && !chrome.watch.tvNote
                    mostWidth: 340
                    mostHeight: 84
                    area: 19000
                    patience: 0
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    visible: !corner.ready
                    text: chrome.watch ? (chrome.watch.series.title || chrome.watch.media.title || "") : ""
                    color: "#f2f2f3"
                    font.family: Tv.display
                    font.pixelSize: 34
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    width: Math.min(implicitWidth, canvas.width - 600)
                    elide: Text.ElideRight
                }
                Text {
                    readonly property var e: chrome.watch ? chrome.watch.episode : ({})
                    readonly property string name: e.title && !String(e.title).startsWith("Episode") ? e.title : ""
                    visible: !!chrome.watch && !chrome.watch.film
                    topPadding: corner.ready ? 0 : 4
                    // An own file's name says its season and number already.
                    readonly property bool numbered: /^S\d+ E\d+/.test(name)
                    readonly property string said: chrome.watch ? chrome.watch.numberOf(e) : ""
                    text: (corner.rest ? corner.rest + " · " : "") + (numbered ? name : (said.startsWith("S") ? said : "E" + said) + (name ? " · " + name : ""))
                    color: "#d4d4d8"
                    font.family: Tv.sans
                    font.pixelSize: 22
                    width: Math.min(implicitWidth, canvas.width - 600)
                    elide: Text.ElideRight
                }
            }
        }

        Column {
            anchors.right: parent.right
            anchors.rightMargin: 96
            y: 64
            opacity: chrome.shown ? chrome.rise(0) : 0
            spacing: 4
            Text {
                anchors.right: parent.right
                font.family: Tv.display
                font.pixelSize: 32
                color: "#f2f2f3"
                text: Router.clock(chrome.wallClock)
            }
            Text {
                anchors.right: parent.right
                font.family: Tv.sans
                font.pixelSize: 22
                color: "#d4d4d8"
                visible: chrome.remaining > 0 && isFinite(chrome.remaining) && !chrome.waiting
                text: visible ? qsTr("Ends at %1").arg(Router.clock(new Date(chrome.wallClock.getTime()
                      + chrome.remaining * 1000))) : ""
            }
        }

        // ------------------------------------------------------------ skip
        TvButton {
            id: skipButton
            anchors.right: parent.right
            anchors.rightMargin: 120
            y: 770
            kind: "glassy"
            text: chrome.watch ? chrome.watch.skipLabel : ""
            icon: "skip-forward"
            iconAfter: true
            visible: opacity > 0.01
            opacity: chrome.offerSkip && !chrome.episodesOpen ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Tv.ms(320) } }
            transform: Translate { x: 30 * (1 - skipButton.opacity) }
            onActiveFocusChanged: if (activeFocus) chrome.zone = "skip"
            onActivated: if (chrome.watch) chrome.watch.pressSkip()
            // Gone while focused (the intro ended): to the timeline.
            onVisibleChanged: if (!visible && chrome.zone === "skip") chrome.focusZone(chrome.shown ? "bar" : "video")
        }

        // -------------------------------------------------------- timeline
        TvControl {
            id: timeline
            x: 120
            y: 880
            width: canvas.width - 240
            height: 56
            visible: opacity > 0.01
            opacity: chrome.shown && !chrome.episodesOpen ? chrome.rise(60) : 0
            Behavior on opacity { enabled: !chrome.shown || chrome.episodesOpen; NumberAnimation { duration: Tv.ms(300) } }
            transform: Translate { y: 24 * (1 - (chrome.shown && !chrome.episodesOpen ? chrome.rise(60) : 1)) }
            onActiveFocusChanged: if (activeFocus) chrome.zone = "bar"
            readonly property real fraction: chrome.duration > 0 ? Math.min(1, chrome.shownAt / chrome.duration) : 0
            readonly property real playedFraction: chrome.duration > 0 ? Math.min(1, chrome.playedAt / chrome.duration) : 0

            Rectangle {
                id: track
                width: parent.width
                height: timeline.focused ? 10 : 6
                y: 10 - height / 2
                radius: height / 2
                color: Qt.rgba(0.95, 0.95, 0.95, 0.25)
                Behavior on height { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                // Downloaded ahead.
                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    width: chrome.mpv && chrome.duration > 0 ? Math.min(1, (chrome.playedAt + (chrome.mpv.buffered || 0)) / chrome.duration) * parent.width : 0
                    color: Qt.rgba(0.95, 0.95, 0.95, 0.4)
                }
                // Played, and while scrubbing the stretch to where it will go.
                Rectangle {
                    height: parent.height
                    radius: parent.radius
                    width: timeline.playedFraction * parent.width
                    color: "#f2f2f3"
                    opacity: chrome.scrubbing ? 0.55 : 1
                }
                Rectangle {
                    visible: chrome.scrubbing
                    height: parent.height
                    radius: parent.radius
                    x: Math.min(timeline.playedFraction, timeline.fraction) * parent.width
                    width: Math.abs(timeline.fraction - timeline.playedFraction) * parent.width
                    color: "#f2f2f3"
                }
            }
            Rectangle {
                id: knob
                property real size: timeline.focused ? 30 : 20
                width: size
                height: size
                radius: size / 2
                x: timeline.fraction * track.width - size / 2
                y: 10 - size / 2
                color: "#f2f2f3"
                Behavior on size { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                Behavior on x { enabled: chrome.scrubbing; NumberAnimation { duration: Tv.ms(140); easing.type: Easing.OutCubic } }
            }
            Text {
                y: 32
                text: chrome.formatTime(chrome.shownAt)
                color: "#d4d4d8"
                font.family: Tv.sans
                font.pixelSize: 22
                font.features: { "tnum": 1 }
            }
            Text {
                anchors.right: parent.right
                y: 32
                text: "−" + chrome.formatTime(Math.max(0, chrome.duration - chrome.shownAt))
                color: "#d4d4d8"
                font.family: Tv.sans
                font.pixelSize: 22
                font.features: { "tnum": 1 }
            }

            // The frame where the scrub is (sources with preview tiles), or
            // the time alone.
            Item {
                id: preview
                readonly property bool on: chrome.scrubbing && timeline.focused
                width: 320
                height: frame.visible ? 180 + 48 : 48
                x: Math.max(0, Math.min(timeline.width - width, timeline.fraction * timeline.width - width / 2))
                y: -height - 34
                opacity: on ? 1 : 0
                scale: on ? 1 : 0.94
                transformOrigin: Item.Bottom
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Tv.ms(200) } }
                Behavior on scale { NumberAnimation { duration: Tv.ms(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive } }
                Behavior on x { NumberAnimation { duration: Tv.ms(140); easing.type: Easing.OutCubic } }

                readonly property string handle: chrome.np && chrome.np.sourceKey.startsWith("aniyomi:") && chrome.np.video?.id
                    ? chrome.np.sourceKey + "/" + chrome.np.video.id : ""
                property var manifest: null
                property var request: null
                readonly property var tile: {
                    const list = manifest?.result || []
                    const ms = chrome.scrubTo * 1000
                    let lo = 0, hi = list.length
                    while (lo < hi) {
                        const mid = (lo + hi) >> 1
                        if (list[mid].ms <= ms) lo = mid + 1
                        else hi = mid
                    }
                    return lo ? list[lo - 1] : null
                }
                onHandleChanged: {
                    if (manifest?.loading) manifest.cancel()
                    manifest = null
                }
                onOnChanged: if (on) tileTimer.restart()
                onTileChanged: tileTimer.restart()
                Timer {
                    id: tileTimer
                    interval: 120
                    onTriggered: {
                        if (!preview.on || !preview.handle) return
                        if (!preview.manifest) preview.manifest = Anime.videoThumbnails(chrome.np.sourceKey, chrome.np.video.id)
                        else if (preview.tile) {
                            if (preview.request?.loading) preview.request.cancel()
                            preview.request = Anime.previewTile(chrome.np.sourceKey, preview.tile)
                        }
                    }
                }
                Connections {
                    target: preview.manifest
                    ignoreUnknownSignals: true
                    function onFinished() { tileTimer.restart() }
                }
                Component.onDestruction: {
                    if (manifest?.loading) manifest.cancel()
                    if (request?.loading) request.cancel()
                }

                Rectangle {
                    id: frame
                    visible: still.status === Image.Ready
                    width: 320
                    height: 180
                    radius: 14
                    color: "#000000"
                    border.width: 3
                    border.color: "#f2f2f3"
                    Image {
                        id: still
                        anchors.fill: parent
                        anchors.margins: 3
                        cache: false
                        source: preview.request?.result || ""
                        fillMode: Image.PreserveAspectCrop
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    text: chrome.formatTime(chrome.scrubTo)
                    color: "#f2f2f3"
                    font.family: Tv.sans
                    font.pixelSize: frame.visible ? 24 : 30
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    font.features: { "tnum": 1 }
                    style: Text.Outline
                    styleColor: Qt.rgba(0, 0, 0, 0.35)
                }
            }
        }

        // ------------------------------------------------------- controls
        Item {
            id: controls
            x: 120
            y: 950
            width: canvas.width - 240
            height: 88
            visible: opacity > 0.01 || nextButton.floating
            onVisibleChanged: if (visible && chrome.restoreRow) { chrome.restoreRow = false; chrome.focusRow(chrome.at) }
            opacity: chrome.shown && !chrome.episodesOpen ? chrome.rise(120) : 0
            Behavior on opacity { enabled: !chrome.shown || chrome.episodesOpen; NumberAnimation { duration: Tv.ms(300) } }
            transform: Translate { y: 24 * (1 - (chrome.shown && !chrome.episodesOpen ? chrome.rise(120) : 1)) }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 16
                layoutDirection: chrome.subsFirst ? Qt.RightToLeft : Qt.LeftToRight
                TvButton {
                    id: epsButton
                    kind: "glassy"
                    icon: "list"
                    visible: !!chrome.watch && chrome.watch.episodes.length > 1 && VideoPrefs.hasButton("episodes")
                    onActiveFocusChanged: if (activeFocus) { chrome.zone = "row"; chrome.at = chrome.subsFirst ? 1 : 0 }
                    onActivated: chrome.openEpisodes()
                }
                TvButton {
                    id: subsButton
                    kind: "glassy"
                    icon: "captions"
                    onActiveFocusChanged: if (activeFocus) { chrome.zone = "row"; chrome.at = chrome.subsFirst ? 0 : 1 }
                    onActivated: chrome.openSettings()
                }
            }
            Row {
                anchors.centerIn: parent
                spacing: 28
                // (Play stays in the middle when one of its two is left out.)
                Item { visible: !backButton.visible && forwardButton.visible; width: forwardButton.width; height: 1 }
                TvButton {
                    id: backButton
                    visible: VideoPrefs.hasButton("back")
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "plain"
                    icon: "rotate-ccw"
                    onActiveFocusChanged: if (activeFocus) { chrome.zone = "row"; chrome.at = 2 }
                    onActivated: chrome.seekBy(-10)
                }
                // Play and pause: a disc, its mark changing in place.
                TvControl {
                    id: playButton
                    width: 88
                    height: 88
                    onActiveFocusChanged: if (activeFocus) { chrome.zone = "row"; chrome.at = 3 }
                    onActivated: chrome.togglePause()
                    Rectangle {
                        anchors.fill: parent
                        radius: 44
                        readonly property color ink: playButton.focused ? Tv.focusInk : Tv.text
                        id: playDisc
                        color: playButton.focused ? Tv.focus : Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.26)
                        Behavior on color { ColorAnimation { duration: Tv.quick } }
                        scale: playButton.pressedNow ? 0.92 : 1
                        Behavior on scale { NumberAnimation { duration: Tv.ms(140) } }
                        Item {
                            anchors.centerIn: parent
                            width: 34
                            height: 34
                            Row {
                                anchors.centerIn: parent
                                spacing: 8
                                opacity: chrome.paused ? 0 : 1
                                scale: chrome.paused ? 0.6 : 1
                                Behavior on opacity { NumberAnimation { duration: Tv.ms(160) } }
                                Behavior on scale { NumberAnimation { duration: Tv.ms(220); easing.type: Easing.OutBack } }
                                Rectangle { width: 9; height: 28; radius: 2.5; color: playDisc.ink }
                                Rectangle { width: 9; height: 28; radius: 2.5; color: playDisc.ink }
                            }
                            Icon {
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: 3
                                name: "play"
                                size: 34
                                color: playDisc.ink
                                opacity: chrome.paused ? 1 : 0
                                scale: chrome.paused ? 1 : 0.6
                                Behavior on opacity { NumberAnimation { duration: Tv.ms(160) } }
                                Behavior on scale { NumberAnimation { duration: Tv.ms(220); easing.type: Easing.OutBack } }
                            }
                        }
                    }
                }
                TvButton {
                    id: forwardButton
                    visible: VideoPrefs.hasButton("ahead")
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "plain"
                    icon: "rotate-cw"
                    onActiveFocusChanged: if (activeFocus) { chrome.zone = "row"; chrome.at = 4 }
                    onActivated: chrome.seekBy(10)
                }
                Item { visible: backButton.visible && !forwardButton.visible; width: backButton.width; height: 1 }
            }
        }

        // The next episode: in the row with the rest, and on its own in the
        // credits with the countdown filling it.
        TvButton {
            id: nextButton
            readonly property bool floating: chrome.offerNext && !chrome.shown
            readonly property real countLeft: chrome.watch ? chrome.watch.nextLeft : 0
            anchors.right: parent.right
            anchors.rightMargin: 120
            y: 958
            kind: chrome.offerNext ? "primary" : "glassy"
            text: chrome.offerNext && chrome.watch.askContinue ? qsTr("Play next") : qsTr("Next episode")
            icon: "skip-forward"
            iconAfter: true
            visible: !!chrome.watch && chrome.watch.hasNext && opacity > 0.01 && (chrome.offerNext || VideoPrefs.hasButton("next"))
            opacity: floating ? 1 : chrome.shown && !chrome.episodesOpen ? chrome.rise(120) : 0
            Behavior on opacity { enabled: !chrome.shown || chrome.episodesOpen; NumberAnimation { duration: Tv.ms(300) } }
            onActiveFocusChanged: if (activeFocus) { chrome.zone = "row"; chrome.at = 5 }
            onActivated: if (chrome.watch) chrome.watch.nextEpisode()
            // The countdown: a band across the button, running out.
            Rectangle {
                visible: nextButton.countLeft > 0
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                x: 36
                width: (parent.width - 72) * nextButton.countLeft
                height: 4
                radius: 2
                color: nextButton.ink
                opacity: 0.5
            }
        }

        // -------------------------------------------------------- episodes
        Item {
            id: episodesLayer
            width: parent.width
            height: parent.height
            visible: chrome.episodesT > 0.01
            opacity: chrome.episodesT
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.3; color: "transparent" }
                    GradientStop { position: 0.62; color: Qt.rgba(0, 0, 0, 0.82) }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.94) }
                }
            }
            TvRail {
                id: episodes
                x: 120
                y: 640 + 40 * (1 - chrome.episodesT)
                width: canvas.width - 120
                title: qsTr("Episodes")
                note: chrome.watch && chrome.watch.episodes.length ? chrome.watch.episodes.length + "" : ""
                shape: "still"
                cardWidth: 400
                items: chrome.episodeCards
                onOpened: (card, i) => {
                    chrome.closeEpisodes()
                    if (chrome.watch && i !== chrome.watch.index) chrome.watch.load(i)
                }
                keys: (event) => {
                    if (event.key === Qt.Key_Left) { moveTo(current - 1); return true }
                    if (event.key === Qt.Key_Right) { moveTo(current + 1); return true }
                    if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) return true
                    return false
                }
            }
        }

        TvSheet {
            id: settingsSheet
            onDismissed: Qt.callLater(chrome.wake)
        }
    }
}
