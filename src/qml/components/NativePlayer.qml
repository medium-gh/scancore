import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Plays a video from an anime extension with SCANCORE's own player (libmpv,
// MpvPlayer), with controls along the bottom: play, episodes, seek, time,
// volume, the settings panel (WatchPage's PlayerPanel, from
// settingsSections()) and full screen. It shows the same face to WatchPage
// as the web players (url, seek(), time(), interacted(), key()).
// Phones: a tap shows or hides the controls; a double tap seeks 10 s on the
// sides and pauses in the middle; holding plays at 2×; swiping up or down
// sets the brightness (left half) or the volume (right half), and sideways
// seeks (Settings → Anime → Gestures).
Item {
    id: root
    property string url
    readonly property bool pictureInPicture: pip.visible
    property real pipResumePosition: 0
    property bool pipWasPaused: false
    property real returnPosition: -1
    property bool returnPaused: false
    property bool returnPending: false
    function togglePictureInPicture() {
        if (pip.visible) {
            returnPosition = pipMpv.position
            returnPaused = pipMpv.paused
            returnPending = true
            pip.hide()
        }
        else if (App.platform === "windows" && player.available) {
            pipResumePosition = player.position
            pipWasPaused = player.paused
            pip.show()
            pip.raise()
        }
    }
    Window {
        id: pip
        title: qsTr("Picture in picture")
        flags: Qt.Window | Qt.FramelessWindowHint | Qt.WindowStaysOnTopHint
        transientParent: null
        width: 384
        height: 216
        minimumWidth: 1
        minimumHeight: 1
        color: "black"
        Item {
            id: pipSurface
            anchors.fill: parent
            MpvPlayer {
                id: pipMpv
                anchors.fill: parent
                source: pip.visible ? root.url : ""
                headers: root.video.headers || ({})
                options: root.video.mpvArgs || ({})
                subtitles: root.video.subtitles || []
                audio: root.video.audio || []
                startAt: root.pipResumePosition
                preferredHeight: VideoPrefs.height
                audioLanguages: root.trackPrefs.audioLanguage || VideoPrefs.audioLanguages
                subtitleChoice: root.trackPrefs.subtitleLanguage || App.settings.subtitleChoice || ""
                look: ({ subtitleScale: Number(App.settings.subtitleScale) || 1, subtitleOutline: Number(App.settings.subtitleOutline),
                         subtitleColor: App.settings.subtitleColor || "#ffffff", subtitleBox: App.settings.subtitleBox === true,
                         sharpen: App.settings.animeSharpen || "off", fit: App.settings.playerFit || "fit" })
                subtitlePosition: 100
                onLoadedChanged: if (loaded) { paused = root.pipWasPaused; root.applyTitlePrefs() }
                onPositionChanged: if (pip.visible) root.time(position, duration, ended ? "Ended" : paused ? "Paused" : "Playing")
                onFinished: if (pip.visible) root.time(duration, duration, "Ended")
                onErrorChanged: if (error) root.failed(error)
            }
        }
        onClosing: close => { close.accepted = false; root.togglePictureInPicture() }
        MouseArea {
            anchors.fill: parent
            onPressed: mouse => {
                const margin = Math.min(7, width / 4, height / 4)
                const sides = (mouse.x < margin ? Qt.LeftEdge : mouse.x > width - margin ? Qt.RightEdge : 0)
                            | (mouse.y < margin ? Qt.TopEdge : mouse.y > height - margin ? Qt.BottomEdge : 0)
                if (sides) pip.startSystemResize(sides)
                else pip.startSystemMove()
            }
            onDoubleClicked: root.togglePictureInPicture()
        }
        HoverHandler { id: pipHover }
        Row {
            visible: pipHover.hovered
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 7
            IconButton { iconName: "skip-back"; iconColor: "white"; tip: qsTr("Back 5 seconds"); onClicked: root.seekBy(-5) }
            IconButton { iconName: pipMpv.paused ? "play" : "pause"; iconColor: "white"; tip: qsTr("Play or pause"); onClicked: root.togglePause() }
            IconButton { iconName: "skip-forward"; iconColor: "white"; tip: qsTr("Forward 5 seconds"); onClicked: root.seekBy(5) }
            IconButton { iconName: "minimize"; iconColor: "white"; tip: qsTr("Return to player"); onClicked: root.togglePictureInPicture() }
        }
    }
    // The video as Anime.videos() gives it: headers, subtitles, audio,
    // mpvArgs.
    property var video: ({})
    property string sourceKey: ""
    property string seriesId: ""
    property var trackPrefs: ({})
    onSeriesIdChanged: trackPrefs = seriesId ? Library.seriesSettings(seriesId) : ({})
    property int subtitleOffset: 0
    function setOffset(ms) {
        subtitleOffset = Math.max(-30000, Math.min(30000, ms))
        player.adjustSubtitleDelay(subtitleOffset)
        rememberForTitle("subtitleDelay", subtitleOffset)
    }
    // Subtitle timing from the speech (MpvPlayer.syncSubtitles).
    property var syncTask: null
    function syncToSpeech() {
        if (syncTask && syncTask.loading) return
        syncTask = player.syncSubtitles()
        Router.toast(qsTr("Listening…"))
    }
    Connections {
        target: root.syncTask
        function onFinished(r) {
            root.player.setSubtitleSpeed(r.speed)
            root.setOffset(r.delayMs)
            Router.toast(Math.abs(r.delayMs) < 100 ? qsTr("Subtitles already match")
                         : r.delayMs > 0 ? qsTr("Subtitles %1 s later").arg((r.delayMs / 1000).toFixed(1))
                                         : qsTr("Subtitles %1 s earlier").arg((-r.delayMs / 1000).toFixed(1)), "success")
        }
        function onFailed(error) { Router.toast(error, "error") }
    }
    // This title's own speed and subtitle timing, kept for its next episode.
    function rememberForTitle(key, value) {
        if ((trackPrefs[key] ?? 0) === value) return
        trackPrefs = Object.assign({}, trackPrefs, { [key]: value })
        if (seriesId && !App.settings.incognito)
            Library.setSeriesSetting(seriesId, key, value)
    }
    function applyTitlePrefs() {
        player.speed = Number(trackPrefs.speed || App.settings.playerSpeed || 1)
        const delay = Number(trackPrefs.subtitleDelay || 0)
        if (delay) { subtitleOffset = delay; player.adjustSubtitleDelay(delay) }
    }
    onUrlChanged: subtitleOffset = 0
    onPlayerChanged: subtitleOffset = 0
    function selectLanguage(type, track) {
        if (type === "sub" && subtitleOffset) setOffset(0)
        player.setTrack(type, track ? track.id : 0)
        const key = type === "audio" ? "audioLanguage" : "subtitleLanguage"
        const choice = track ? (track.lang || (type === "sub" ? track.title : "") || "")
                             : (type === "sub" ? "off" : "")
        trackPrefs = Object.assign({}, trackPrefs, { [key]: choice })
        if (seriesId && !App.settings.incognito)
            Library.setSeriesSetting(seriesId, key, choice)
    }
    property real startAt: 0
    // WatchPage's chrome: the controls show and hide with it.
    property bool chromeShown: true
    // False: another's controls over the video (the TV's), these hidden;
    // subtitles then keep subtitleLift pixels above the bottom.
    property bool ownControls: true
    property bool canLock: false
    property bool controlsLocked: false
    signal lockRequested()
    onControlsLockedChanged: if (controlsLocked) {
        clickDelay.stop()
        touch.resetGesture()
    }
    property real subtitleLift: 0
    // The same server's other videos ([{id, label, height, current}]),
    // offered beside the stream's own variants under Quality.
    property var alternatives: []
    readonly property bool phone: App.mobile
    readonly property var player: pip.visible ? pipMpv : mpv
    // Playing now (WatchPage keeps the screen on meanwhile).
    readonly property bool playing: player.loaded && !player.paused && !player.ended
    // The settings panel is open (WatchPage): the controls stay.
    property bool panelOpen: false
    property bool hasPrev: false
    // Full screen now (WatchPage: phones in landscape, desktops' window).
    property bool fullScreen: false
    property bool hasNext: false
    readonly property bool controlsShown: !controlsLocked && (chromeShown || player.paused || player.buffering || seekBar.pressed || panelOpen)

    signal time(real seconds, real total, string status)
    signal interacted()
    signal manuallySeeking()
    signal key(var press)
    signal unsupported()
    signal failed(string message)
    signal fullScreenRequested()
    signal alternativePicked(string id)
    signal settingsRequested()
    signal previousRequested()
    signal nextRequested()
    // A tap on the picture (phones): WatchPage shows or hides its chrome.
    signal tapped()

    function seek(seconds) { player.seek(seconds) }
    function togglePause() { player.togglePause(); interacted() }
    // A watch party's host playing or paused.
    function setPlaying(on) { if (player.loaded && !player.ended && on === player.paused) player.togglePause() }
    function seekBy(seconds) {
        manuallySeeking()
        if (phone && player.duration > 0)
            player.seek(Math.max(0, Math.min(player.duration, player.position + seconds)))
        else
            player.seekBy(seconds)
        interacted()
    }
    function changeVolume(delta) {
        const v = Math.max(0, Math.min(130, Math.round(player.volume + delta)))
        player.volume = v
        App.setSetting("playerVolume", v)
        interacted()
    }

    // Quality, Audio, Subtitles, Speed and Fit for the settings panel
    // (PlayerPanel's sections), as they are now.
    function settingsSections() {
        const out = []
        const variants = player.tracks.filter(t => t.type === "video" && t.height > 0)
            .sort((a, b) => b.height - a.height || (b.bitrate || 0) - (a.bitrate || 0))
        const others = root.alternatives.length > 1 ? root.alternatives : []
        if (variants.length > 1 || others.length > 0) {
            const rate = (t) => t.bitrate > 0 ? (t.bitrate >= 1e6 ? (t.bitrate / 1e6).toFixed(1) + " Mb/s" : Math.round(t.bitrate / 1e3) + " kb/s") : ""
            const choices = variants.length > 1 ? variants.map(t => ({ label: t.height + "p", detail: rate(t), selected: t.selected, pick: () => player.setTrack("video", t.id) })) : []
            for (const o of others)
                choices.push({ label: o.label, selected: o.current, pick: () => root.alternativePicked(o.id) })
            const now = choices.find(c => c.selected)
            out.push({ key: "quality", icon: "sliders-horizontal", label: qsTr("Quality"), value: now ? now.label : "", choices: choices })
        }
        const audio = player.tracks.filter(t => t.type === "audio")
        if (audio.length > 0) {
            const name = (t) => t.title || t.lang || qsTr("Track ") + t.id
            const now = audio.find(t => t.selected)
            out.push({ key: "audio", icon: "languages", label: qsTr("Audio"), value: now ? name(now) : "",
                       choices: [{ label: qsTr("Off"), selected: !now, pick: () => root.selectLanguage("audio", null) }]
                           .concat(audio.map(t => ({ label: name(t), selected: t.selected, pick: () => root.selectLanguage("audio", t) }))) })
        }
        const subs = player.tracks.filter(t => t.type === "sub")
        if (subs.length > 0) {
            const name = (t) => t.title || t.lang || qsTr("Track ") + t.id
            const now = subs.find(t => t.selected)
            out.push({ key: "subtitles", icon: "captions", label: qsTr("Subtitles"), value: now ? name(now) : qsTr("Off"),
                       choices: [{ label: qsTr("Off"), selected: !now, pick: () => root.selectLanguage("sub", null) }]
                           .concat(subs.map(t => ({ label: name(t), selected: t.selected,
                                                    pick: () => root.selectLanguage("sub", t) }))) })
            if (now) out.push({ key: "subtitleTiming", icon: "captions", label: qsTr("Subtitle timing"),
                value: subtitleOffset + " ms", choices: (now.external ? [{ label: root.syncTask && root.syncTask.loading ? qsTr("Listening…") : qsTr("Match the speech"),
                                                                           pick: () => root.syncToSpeech() }] : [])
                    .concat([-500, -100, 0, 100, 500].map(delta => ({
                    label: !delta ? qsTr("Reset") : delta < 0 ? qsTr("%1 ms earlier").arg(-delta) : qsTr("%1 ms later").arg(delta),
                    pick: () => { if (!delta) root.player.setSubtitleSpeed(1); root.setOffset(delta ? root.subtitleOffset + delta : 0) }
                }))) })
        }
        const speeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
        const speedName = (v) => Math.abs(v - 1) < 0.01 ? qsTr("Normal") : v + "×"
        out.push({ key: "speed", icon: "gauge", label: qsTr("Speed"), value: speedName(player.speed),
                   choices: speeds.map(v => ({ label: speedName(v), selected: Math.abs(player.speed - v) < 0.01,
                                               pick: () => { player.speed = v; App.setSetting("playerSpeed", v); root.rememberForTitle("speed", v) } })) })
        const fits = [{ value: "fit", label: qsTr("Fit"), detail: qsTr("The whole picture") },
                      { value: "crop", label: qsTr("Crop to fill"), detail: qsTr("No black bars") },
                      { value: "stretch", label: qsTr("Stretch"), detail: qsTr("Fills the screen, out of shape") },
                      { value: "original", label: qsTr("Original size"), detail: qsTr("Its own pixels") }]
        const fit = App.settings.playerFit || "fit"
        out.push({ key: "fit", icon: "crop", label: qsTr("Fit"), value: (fits.find(f => f.value === fit) || fits[0]).label,
                   choices: fits.map(f => ({ label: f.label, detail: f.detail, selected: f.value === fit, pick: () => App.setSetting("playerFit", f.value) })) })
        // Anime4K, to compare while watching (also in Settings → Anime).
        const sharpens = [{ value: "off", label: qsTr("Off") },
                          { value: "fast", label: qsTr("Fast"), detail: root.phone ? "" : qsTr("Most graphics cards") }]
            .concat(root.phone ? [] : [{ value: "hq", label: qsTr("Best"), detail: qsTr("Needs a strong graphics card") }])
        const sharpen = root.phone && App.settings.animeSharpen === "hq" ? "fast" : App.settings.animeSharpen || "off"
        out.push({ key: "sharpen", icon: "sparkles", label: qsTr("Sharpen (Anime4K)"), value: (sharpens.find(s => s.value === sharpen) || sharpens[0]).label,
                   choices: sharpens.map(s => ({ label: s.label, detail: s.detail || "", selected: s.value === sharpen, pick: () => App.setSetting("animeSharpen", s.value) })) })
        return out
    }

    function keyHint(action) {
        const keys = Keymap.labels(action)
        return keys.length ? " (" + keys[0] + ")" : ""
    }

    function formatTime(s) {
        s = Math.max(0, Math.floor(s || 0))
        const h = Math.floor(s / 3600)
        const m = Math.floor(s / 60) % 60
        const sec = String(s % 60).padStart(2, "0")
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + sec : m + ":" + sec
    }

    MpvPlayer {
        id: mpv
        parent: root
        anchors.fill: parent
        source: pip.visible ? "" : root.url
        headers: root.video.headers || ({})
        options: root.video.mpvArgs || ({})
        subtitles: root.video.subtitles || []
        look: ({ subtitleScale: Number(App.settings.subtitleScale) || 1, subtitleOutline: Number(App.settings.subtitleOutline),
                 subtitleColor: App.settings.subtitleColor || "#ffffff", subtitleBox: App.settings.subtitleBox === true,
                 sharpen: App.settings.animeSharpen || "off", fit: App.settings.playerFit || "fit" })
        audio: root.video.audio || []
        startAt: root.returnPending ? root.returnPosition : root.startAt
        // Settings → Anime: the variant and audio language to start with.
        preferredHeight: VideoPrefs.height
        audioLanguages: root.trackPrefs.audioLanguage || VideoPrefs.audioLanguages
        subtitleChoice: root.trackPrefs.subtitleLanguage || App.settings.subtitleChoice || ""
        // Above the controls while they show.
        subtitlePosition: !root.ownControls ? (root.subtitleLift > 0 ? Math.round(100 - root.subtitleLift / Math.max(1, root.height) * 100) : 100)
            : root.controlsShown && bar.visible ? Math.round(100 - (bar.height + 6) / Math.max(1, root.height) * 100) : 100
        Component.onCompleted: {
            volume = Number(App.settings.playerVolume ?? 100)
            speed = Number(App.settings.playerSpeed || 1)
        }
        onLoadedChanged: {
            if (loaded) root.applyTitlePrefs()
            if (loaded && root.returnPending) {
                paused = root.returnPaused
                root.returnPending = false
            }
        }
        onPositionChanged: if (!pip.visible) root.time(position, duration, ended ? "Ended" : paused ? "Paused" : "Playing")
        onFinished: if (!pip.visible) root.time(duration, duration, "Ended")
        onErrorChanged: if (error) root.failed(error)
    }

    // Desktop: a click pauses, a double click goes full screen. Phones: the
    // gestures above. The first tap on hidden controls only shows them.
    MouseArea {
        id: touch
        objectName: "playerGestures"
        enabled: !root.controlsLocked && root.ownControls
        readonly property bool holdSeek: swipes && App.settings.playerHoldSeek === true
        property real seekStart: 0
        function resetGesture() {
            holdTimer.stop()
            if (gesture === "hold") player.speed = speedBefore
            gesture = ""
        }
        anchors.fill: parent
        anchors.bottomMargin: bar.visible ? bar.height : 0
        acceptedButtons: Qt.LeftButton
        // What a press turned into: "" (still a tap), "seek", "brightness",
        // "volume" or "hold" (2× while held).
        property string gesture: ""
        property point start
        property real startLevel: 0
        property real level: 0
        property real seekTo: 0
        property real speedBefore: 1
        readonly property bool swipes: root.phone && App.settings.playerSwipes !== false
        Timer { id: clickDelay; interval: 240; property real x: 0; onTriggered: root.phone ? root.tapped() : root.togglePause() }
        Timer {
            id: holdTimer
            interval: 450
            onTriggered: {
                if (!root.phone || !touch.enabled || !touch.pressed || touch.gesture !== "" || !player.loaded) return
                if (App.settings.playerHoldSpeed === false || player.paused) {
                    if (touch.holdSeek) touch.gesture = "ready"
                    return
                }
                touch.gesture = "hold"
                touch.speedBefore = player.speed
                player.speed = 2
                clickDelay.stop()
            }
        }
        onPressed: (mouse) => {
            resetGesture()
            start = Qt.point(mouse.x, mouse.y)
            holdTimer.restart()
        }
        onPositionChanged: (mouse) => {
            const dx = mouse.x - start.x, dy = mouse.y - start.y
            const held = gesture === "hold" || gesture === "ready"
            if ((gesture === "" || (held && holdSeek && Math.abs(dx) > Math.abs(dy))) &&
                    swipes && Math.max(Math.abs(dx), Math.abs(dy)) > 18) {
                holdTimer.stop()
                if (Math.abs(dx) > Math.abs(dy)) {
                    if (gesture === "hold") player.speed = speedBefore
                    gesture = player.duration > 0 && (!holdSeek || held) ? "seek" : "ignore"
                    seekStart = player.position
                } else if (start.x < width / 2 && App.screenBrightness() >= 0) {
                    gesture = "brightness"
                    startLevel = App.screenBrightness()
                } else {
                    gesture = "volume"
                    startLevel = App.mediaVolume()
                }
            }
            if (gesture === "seek") {
                // The width of the screen is a minute and a half.
                seekTo = Math.max(0, Math.min(player.duration, seekStart + dx / width * 90))
            } else if (gesture === "brightness" || gesture === "volume") {
                level = Math.max(0, Math.min(1, startLevel - dy / (height * 0.8)))
                if (gesture === "brightness") App.setScreenBrightness(level)
                else App.setMediaVolume(level)
            }
        }
        onReleased: {
            holdTimer.stop()
            if (gesture === "seek") { root.manuallySeeking(); player.seek(seekTo) }
            if (gesture === "hold") player.speed = speedBefore
            if (gesture !== "") root.interacted()
        }
        onCanceled: resetGesture()
        onClicked: (mouse) => {
            if (gesture !== "") { gesture = ""; return }
            clickDelay.x = mouse.x
            clickDelay.restart()
        }
        onDoubleClicked: (mouse) => {
            clickDelay.stop()
            if (gesture !== "") { gesture = ""; return }
            if (!root.phone) { root.fullScreenRequested(); return }
            const third = width / 3
            if (mouse.x > third && mouse.x < 2 * third) root.togglePause()
            else if (App.settings.playerDoubleTapSeek !== false) root.seekBy(mouse.x < third ? -10 : 10)
            else root.togglePause()
        }
    }

    // What a gesture does, while it does it.
    Rectangle {
        anchors.centerIn: parent
        visible: touch.gesture === "seek"
        width: seekText.implicitWidth + 32
        height: 52
        radius: 26
        color: Qt.rgba(0, 0, 0, 0.6)
        Text {
            id: seekText
            anchors.centerIn: parent
            readonly property real delta: touch.seekTo - player.position
            text: (delta < 0 ? "−" : "+") + root.formatTime(Math.abs(delta)) + "   " + root.formatTime(touch.seekTo) + " / " + root.formatTime(player.duration)
            color: "white"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
    }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: touch.gesture === "brightness" ? 32 : parent.width - width - 32
        visible: touch.gesture === "brightness" || touch.gesture === "volume"
        width: 44
        height: Math.min(200, parent.height * 0.6)
        radius: 22
        color: Qt.rgba(0, 0, 0, 0.6)
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: levelIcon.top
            anchors.bottomMargin: 10
            width: 4
            height: parent.height - 60
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.25)
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: parent.height * touch.level
                radius: 2
                color: "white"
            }
        }
        Icon {
            id: levelIcon
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            name: touch.gesture === "brightness" ? "sun" : touch.level === 0 ? "volume-x" : "volume-2"
            size: 18
            color: "white"
        }
    }
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 24
        visible: touch.gesture === "hold"
        width: holdText.implicitWidth + 28
        height: 36
        radius: 18
        color: Qt.rgba(0, 0, 0, 0.6)
        Text {
            id: holdText
            anchors.centerIn: parent
            text: qsTr("2× speed")
            color: "white"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
        }
    }

    Spinner {
        anchors.centerIn: parent
        visible: player.buffering && !player.error
        size: 34
        color: "#e4e4e7"
    }

    // Keep the controls clear of the timeline on a short portrait video.
    Row {
        id: centerControls
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(0, Math.min((root.height - height) / 2, bar.y - height - 4))
        spacing: 18
        visible: root.phone && root.controlsShown && root.ownControls && !root.panelOpen &&
                 player.loaded && !player.buffering && !player.error && !touch.pressed && bar.y >= height
        IconButton {
            objectName: "playerBack10"
            anchors.verticalCenter: parent.verticalCenter
            iconName: "rotate-ccw"
            iconColor: "white"
            diameter: 46
            tip: qsTr("Back 10 seconds")
            background: Rectangle { radius: 23; color: "#78000000" }
            onClicked: root.seekBy(-10)
        }
        IconButton {
            objectName: "playerPause"
            iconName: player.paused || player.ended ? "play" : "pause"
            iconColor: "white"
            diameter: 58
            iconSize: 28
            tip: player.paused || player.ended ? qsTr("Play") : qsTr("Pause")
            background: Rectangle { radius: 29; color: "#88000000" }
            onClicked: player.ended ? player.seek(0) : root.togglePause()
        }
        IconButton {
            objectName: "playerForward10"
            anchors.verticalCenter: parent.verticalCenter
            iconName: "rotate-cw"
            iconColor: "white"
            diameter: 46
            tip: qsTr("Forward 10 seconds")
            background: Rectangle { radius: 23; color: "#78000000" }
            onClicked: root.seekBy(10)
        }
    }

    IconButton {
        anchors.centerIn: parent
        visible: !centerControls.visible && !root.controlsLocked && player.paused && !player.buffering && player.loaded && !player.ended
        diameter: 64
        iconSize: 30
        iconName: "play"
        iconColor: "white"
        background: Rectangle { radius: 32; color: Qt.rgba(0, 0, 0, 0.55) }
        onClicked: root.togglePause()
    }

    Column {
        anchors.centerIn: parent
        width: Math.min(440, parent.width - 48)
        spacing: 10
        visible: player.error.length > 0 || !player.available
        Icon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: "tv-minimal"
            size: 30
            color: "#a1a1aa"
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: !player.available ? qsTr("This copy of SCANCORE has no video player for shows from extensions.") : player.error
            color: "#d4d4d8"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
    }

    // ------------------------------------------------------------ controls
    Rectangle {
        id: bar
        anchors.bottom: parent.bottom
        width: parent.width
        height: root.phone ? 64 : 76
        // A phone on its side: clear of the screen's rounded corners, the same both sides.
        readonly property real edge: root.phone && root.fullScreen ? 20 : 0
        visible: !root.controlsLocked && opacity > 0.01 && player.available && root.ownControls
        opacity: root.controlsShown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }
        gradient: Gradient {
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.85) }
        }
        HoverHandler { id: barHover }

        // Seek bar with what is downloaded already.
        Slider {
            id: seekBar
            x: 12 + bar.edge
            width: parent.width - 24 - 2 * bar.edge
            y: root.phone ? 6 : 12
            height: 22
            from: 0
            to: Math.max(1, player.duration)
            hoverEnabled: true
            // Follows the video unless it is being dragged.
            Binding on value { when: !seekBar.pressed; value: player.position }
            onPressedChanged: if (!pressed && !root.controlsLocked) { root.manuallySeeking(); player.seek(value) }
            background: Rectangle {
                x: seekBar.leftPadding
                y: seekBar.topPadding + seekBar.availableHeight / 2 - height / 2
                width: seekBar.availableWidth
                height: seekBar.hovered || seekBar.pressed ? 6 : 4
                radius: height / 2
                color: Qt.rgba(1, 1, 1, 0.18)
                Rectangle {
                    width: Math.min(1, (player.position + player.buffered) / Math.max(1, player.duration)) * parent.width
                    height: parent.height
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.28)
                }
                Rectangle {
                    width: seekBar.visualPosition * parent.width
                    height: parent.height
                    radius: height / 2
                    color: Theme.accent
                }
            }
            handle: Rectangle {
                x: seekBar.leftPadding + seekBar.visualPosition * (seekBar.availableWidth - width)
                y: seekBar.topPadding + seekBar.availableHeight / 2 - height / 2
                width: seekBar.pressed || seekBar.hovered ? 14 : 0
                height: width
                radius: width / 2
                color: "white"
                Behavior on width { NumberAnimation { duration: Motion.fast } }
            }
            // Ask only when seeking. Older hosts and sources without tiles
            // keep the timestamp, as does any failed or invalid image.
            Rectangle {
                id: preview
                visible: (seekBar.pressed || (seekBar.hovered && !root.phone)) && player.duration > 0
                readonly property real at: seekBar.pressed ? seekBar.position :
                    Math.max(0, Math.min(1, hoverPoint.point.position.x / Math.max(1, seekBar.width)))
                readonly property string handle: root.sourceKey.startsWith("aniyomi:") && root.video?.id
                    ? root.sourceKey + "/" + root.video.id : ""
                property var manifest: null
                property var request: null
                readonly property var tile: {
                    const list = manifest?.result || []
                    const ms = at * player.duration * 1000
                    let lo = 0, hi = list.length
                    while (lo < hi) {
                        const mid = (lo + hi) >> 1
                        if (list[mid].ms <= ms) lo = mid + 1
                        else hi = mid
                    }
                    return lo ? list[lo - 1] : null
                }
                function resetImage() {
                    if (request?.loading) request.cancel()
                    request = null
                    loadPreview.restart()
                }
                onHandleChanged: {
                    if (manifest?.loading) manifest.cancel()
                    manifest = null
                    resetImage()
                }
                onVisibleChanged: resetImage()
                onTileChanged: resetImage()
                Timer {
                    id: loadPreview
                    interval: 120
                    onTriggered: {
                        if (!preview.visible || !preview.handle) return
                        if (!preview.manifest)
                            preview.manifest = Anime.videoThumbnails(root.sourceKey, root.video.id)
                        else if (preview.tile)
                            preview.request = Anime.previewTile(root.sourceKey, preview.tile)
                    }
                }
                Component.onDestruction: {
                    if (manifest?.loading) manifest.cancel()
                    if (request?.loading) request.cancel()
                }
                x: Math.max(0, Math.min(seekBar.width - width, at * seekBar.width - width / 2))
                y: -height - 4
                width: still.visible ? 168 : hoverTime.implicitWidth + 12
                height: still.visible ? 116 : 22
                radius: 6
                color: "#18181b"
                Image {
                    id: still
                    x: 4
                    y: 4
                    width: 160
                    height: 90
                    cache: false
                    source: preview.request?.result || ""
                    visible: status === Image.Ready
                    fillMode: Image.PreserveAspectFit
                }
                Text {
                    id: hoverTime
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height - 11 - height / 2
                    text: root.formatTime(parent.at * player.duration)
                    color: "white"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs + 1
                }
            }
            HoverHandler { id: hoverPoint }
        }

        Row {
            id: transport
            x: 8 + bar.edge
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.phone ? 4 : 8
            spacing: 2
            IconButton {
                visible: !centerControls.visible && !touch.pressed
                iconName: player.paused || player.ended ? "play" : "pause"
                iconColor: "white"
                tip: (player.paused ? qsTr("Play") : qsTr("Pause")) + root.keyHint("player.pause")
                onClicked: player.ended ? player.seek(0) : root.togglePause()
            }
            IconButton {
                iconName: "skip-back"
                iconColor: "white"
                enabled: root.hasPrev
                tip: qsTr("Previous episode") + root.keyHint("player.prev")
                onClicked: root.previousRequested()
            }
            IconButton {
                iconName: "skip-forward"
                iconColor: "white"
                enabled: root.hasNext
                tip: qsTr("Next episode") + root.keyHint("player.next")
                onClicked: root.nextRequested()
            }
            IconButton {
                objectName: "lockPlayer"
                visible: root.canLock
                iconName: "lock-open"
                iconColor: "white"
                tip: qsTr("Lock controls")
                onClicked: root.lockRequested()
            }
            IconButton {
                visible: !root.phone
                iconName: player.muted || player.volume === 0 ? "volume-x" : "volume-2"
                iconColor: "white"
                tip: (player.muted ? qsTr("Unmute") : qsTr("Mute")) + root.keyHint("player.mute")
                onClicked: player.muted = !player.muted
            }
            Slider {
                id: volumeBar
                visible: !root.phone
                width: 90
                height: 34
                from: 0
                to: 100
                Binding on value { when: !volumeBar.pressed; value: player.muted ? 0 : Math.min(100, player.volume) }
                onMoved: {
                    player.muted = false
                    player.volume = value
                }
                onPressedChanged: if (!pressed) App.setSetting("playerVolume", Math.round(value))
                background: Rectangle {
                    x: volumeBar.leftPadding
                    y: volumeBar.topPadding + volumeBar.availableHeight / 2 - 2
                    width: volumeBar.availableWidth
                    height: 4
                    radius: 2
                    color: Qt.rgba(1, 1, 1, 0.2)
                    Rectangle { width: volumeBar.visualPosition * parent.width; height: 4; radius: 2; color: "white" }
                }
                handle: Rectangle {
                    x: volumeBar.leftPadding + volumeBar.visualPosition * (volumeBar.availableWidth - width)
                    y: volumeBar.topPadding + volumeBar.availableHeight / 2 - height / 2
                    width: 12
                    height: 12
                    radius: 6
                    color: "white"
                }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 8
                // On narrow phones an hour-long timestamp may meet Settings.
                width: root.phone ? Math.max(0, actions.x - transport.x - x - 4) : implicitWidth
                elide: Text.ElideRight
                text: root.formatTime(seekBar.pressed ? seekBar.value : player.position) + " / " + root.formatTime(player.duration)
                color: "#e4e4e7"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.features: { "tnum": 1 }
            }
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: 8 + bar.edge
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.phone ? 4 : 8
            spacing: 2
            // Quality, audio, subtitles, speed, fit and more: one panel.
            IconButton {
                iconName: "settings"
                iconColor: "white"
                tip: qsTr("Settings")
                onClicked: { root.settingsRequested(); root.interacted() }
            }
            // Phones: landscape is full screen (WatchPage turns the phone).
            IconButton {
                readonly property bool full: root.fullScreen
                iconName: full ? "minimize" : "maximize"
                iconColor: "white"
                tip: full ? qsTr("Exit full screen") : qsTr("Full screen")
                onClicked: { root.fullScreenRequested(); root.interacted() }
            }
        }
    }

    // The keys from Settings → Keyboard (player).
    ScButton {
        visible: root.pictureInPicture
        anchors.centerIn: parent
        text: qsTr("Return video to player")
        onClicked: root.togglePictureInPicture()
    }
    Shortcut { sequences: Keymap.sequences("player.pause"); enabled: !root.controlsLocked && root.visible && player.available; onActivated: root.togglePause() }
    // A TV: the D-pad is WatchPage's (seeking, or moving to the controls),
    // and the remote has its own volume.
    Shortcut { sequences: Keymap.sequences("player.forward"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.seekBy(10) }
    Shortcut { sequences: Keymap.sequences("player.backward"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.seekBy(-10) }
    Shortcut { sequences: Keymap.sequences("player.volumeUp"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.changeVolume(5) }
    Shortcut { sequences: Keymap.sequences("player.volumeDown"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.changeVolume(-5) }
    Shortcut { sequences: Keymap.sequences("player.mute"); enabled: !root.controlsLocked && root.visible && player.available; onActivated: player.muted = !player.muted }
}
