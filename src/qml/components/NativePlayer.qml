import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import QtCore
import Scancore

// Plays a video from an anime extension with SCANCORE's own player (libmpv,
// MpvPlayer), with controls along the bottom: play, episodes, seek, time,
// volume, the settings panel (WatchPage's PlayerPanel, from
// settingsSections()) and full screen. It shows the same face to WatchPage
// as the web players (url, seek(), time(), interacted(), key()).
// PlayerGestures: what fingers and the mouse do on the picture.
Item {
    id: root
    property string url
    readonly property bool pictureInPicture: pip.visible
    property real pipResumePosition: 0
    property bool pipWasPaused: false
    property real returnPosition: -1
    property bool returnPaused: false
    property bool returnPending: false
    // A window of its own that stays on top: computers.
    readonly property bool floats: !App.mobile
    function togglePictureInPicture() {
        if (pip.visible) {
            returnPosition = pipMpv.position
            returnPaused = pipMpv.paused
            returnPending = true
            pip.hide()
        }
        else if (floats && player.available) {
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
                         sharpen: VideoPrefs.sharpen, fit: root.fit,
                         evenVolume: App.settings.playerEvenVolume === true, voices: App.settings.playerVoices === true, boost: VideoPrefs.boost, smooth: App.settings.playerSmooth === true,
                         shaders: VideoPrefs.shaders, turn: root.turned })
                translateSubtitles: App.settings.subtitleTranslate === true
                ownSubtitle: root.ownSubtitle
                secondSubtitle: App.settings.subtitleSecond || ""
                subtitlePosition: 100
                onLoadedChanged: if (loaded) { paused = root.pipWasPaused; root.applyTitlePrefs() }
                onPositionChanged: if (pip.visible) root.time(position, duration, ended ? "Ended" : paused ? "Paused" : "Playing")
                onFinished: if (pip.visible) root.time(duration, duration, "Ended")
                onErrorChanged: if (error) root.failed(error, fault)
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
            IconButton { iconName: pipMpv.paused || pipMpv.ended ? "play" : "pause"; iconColor: "white"; tip: qsTr("Play or pause"); onClicked: root.togglePause() }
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
        if (!release) return
        // (Those of the last dozen releases.)
        const all = Object.entries(trackPrefs.subtitleDelays || {}).filter(([k]) => k !== release).slice(-11)
        rememberForTitle("subtitleDelays", Object.fromEntries(all.concat([[release, subtitleOffset]])))
    }
    // Who cut this video: subtitles are off by as much in all of theirs, and
    // not in another's. Its group by its file's name, else the server.
    readonly property string release: {
        const file = String(video.filename || "").replace(/\.[a-z0-9]{2,4}$/i, "")
        const group = file.match(/^\[([^\]]{2,30})\]/) || file.match(/-([A-Za-z0-9]{2,20})(?:\[[^\]]*\])?$/)
        return group ? group[1].toLowerCase() : serverLabel ? sourceKey + " " + serverLabel.replace(/\s*\d+\s*$/, "").toLowerCase() : ""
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
    // How far this title's picture is turned, in degrees.
    readonly property int turned: Number(trackPrefs.turn) || 0
    // How it fills the screen: as last chosen for this title, else as in
    // Settings → Shows.
    readonly property string fit: trackPrefs.fit || App.settings.playerFit || "fit"
    function keepFit(kind) { rememberForTitle("fit", kind) }
    // This title's own speed and subtitle timing, kept for its next episode.
    function rememberForTitle(key, value) {
        if ((trackPrefs[key] ?? 0) === value) return
        trackPrefs = Object.assign({}, trackPrefs, { [key]: value })
        if (seriesId && !App.settings.incognito)
            Library.setSeriesSetting(seriesId, key, value)
    }
    function applyTitlePrefs() {
        player.speed = Number(trackPrefs.speed || App.settings.playerSpeed || 1)
        const delay = Number((trackPrefs.subtitleDelays || {})[release] ?? trackPrefs.subtitleDelay ?? 0)
        if (delay) { subtitleOffset = delay; player.adjustSubtitleDelay(delay) }
    }
    // The viewer's own subtitle file, kept while the app runs for the
    // episode it was chosen for: other servers and coming back keep it.
    property string unitKey: ""
    readonly property string ownSubtitle: VideoPrefs.ownSubtitles[unitKey] || ""
    Loader {
        id: subtitleDialog
        active: false
        sourceComponent: FileDialog {
            fileMode: FileDialog.OpenFile
            // Android knows subtitles by no type of their own.
            nameFilters: App.platform === "android" ? [] : [qsTr("Subtitles (*.srt *.ass *.ssa *.vtt *.sub)"), qsTr("All files (*)")]
            onAccepted: {
                const file = root.player.subtitleFile(selectedFile)
                if (!file || !/\.(srt|ass|ssa|vtt|sub|txt)$/i.test(file)) { Router.toast(qsTr("That is not a subtitle file."), "error"); return }
                VideoPrefs.ownSubtitles = Object.assign({}, VideoPrefs.ownSubtitles, { [root.unitKey]: file })
            }
        }
        onLoaded: item.open()
    }
    function chooseSubtitles() {
        if (subtitleDialog.item) subtitleDialog.item.open()
        else subtitleDialog.active = true
    }
    // The viewer's own mpv shaders, for every video.
    Loader {
        id: shaderDialog
        active: false
        sourceComponent: FileDialog {
            fileMode: FileDialog.OpenFiles
            nameFilters: VideoPrefs.shaderFiles
            onAccepted: VideoPrefs.shadeWith(selectedFiles)
        }
        onLoaded: item.open()
    }
    function chooseShaders() {
        if (shaderDialog.item) shaderDialog.item.open()
        else shaderDialog.active = true
    }
    // Looks for more of them (SubtitleFinder), with a page of its own there.
    property var finder: null
    onUrlChanged: { subtitleOffset = 0; audioOffset = 0; lastSubtitle = 0; hands.resetZoom() }
    onPlayerChanged: { subtitleOffset = 0; audioOffset = 0 }
    // The second subtitles go for every title: whoever learns a language
    // wants them each time.
    function selectSecond(track) {
        player.setTrack("second", track ? track.id : 0)
        App.setSetting("subtitleSecond", track ? track.lang || track.title || "" : "")
    }
    // Voices to play in: those other videos of this episode here have, and
    // all that can be looked for on the sources (VideoPrefs.voices' codes).
    property var voicesHere: []
    property var voicesElsewhere: []
    // What the video's own name says it is in, and whether it is an anime
    // (whose first language is the original).
    property string voiceNow: ""
    property bool anime: false
    signal voicePicked(string voice)
    // The next video of this title plays that track.
    function wantVoice(voice) {
        trackPrefs = Object.assign({}, trackPrefs, { audioLanguage: VideoPrefs.voices[voice] || "", voice: voice })
        if (!seriesId || App.settings.incognito) return
        Library.setSeriesSetting(seriesId, "audioLanguage", trackPrefs.audioLanguage)
        Library.setSeriesSetting(seriesId, "voice", voice)
    }
    function audioName(track, all) {
        const voice = VideoPrefs.voiceOf(track.lang) || (all.length === 1 && !track.title ? voiceNow : "")
        const said = voice && !track.lang && !track.title ? App.trackName({ lang: voice }) : App.trackName(track)
        const first = all.map(t => VideoPrefs.voiceOf(t.lang))
        const original = !anime ? "" : first.includes("ja") || voiceNow === "ja" ? "ja" : first.find(v => v === "zh" || v === "ko") || ""
        return voice && voice === original && !track.title ? qsTr("%1 (original)").arg(said) : said
    }
    function selectLanguage(type, track) {
        if (type === "sub" && subtitleOffset) setOffset(0)
        // Another voice than the one picked before is no longer looked for.
        if (type === "audio" && trackPrefs.voice && VideoPrefs.voiceOf(track ? track.lang : "") !== trackPrefs.voice) rememberForTitle("voice", "")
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
    onControlsLockedChanged: if (controlsLocked) hands.resetGesture()
    property real subtitleLift: 0
    // What the page shows over the top of the video now, in pixels: the
    // second subtitles start under it.
    property real topLift: 0
    // The same server's other videos ([{id, label, height, current}]),
    // offered beside the stream's own variants under Quality.
    property var alternatives: []
    readonly property bool phone: App.mobile
    // Someone else says that it is loading.
    property bool quiet: false
    readonly property var player: pip.visible ? pipMpv : mpv
    // Playing now (WatchPage keeps the screen on meanwhile).
    readonly property bool playing: player.loaded && !player.paused && !player.ended
    // The settings panel is open (WatchPage): the controls stay.
    property bool panelOpen: false
    property bool hasPrev: false
    // Full screen now (WatchPage: phones in landscape, desktops' window).
    property bool fullScreen: false
    // The screen can be turned while it stays full (phones).
    property bool turns: false
    // Full screen on a phone held upright: less room for the buttons.
    readonly property bool narrow: wide && width < height
    property bool hasNext: false
    // Only the picture (Android's small window over other apps).
    property bool bare: false
    readonly property bool controlsShown: !controlsLocked && !bare && (chromeShown || (player.buffering && !player.loaded) || seekBar.pressed || panelOpen)
    // Openings, endings and recaps (WatchPage's skips) and the file's own
    // chapters ([{title, start}]), marked on the seek bar.
    property var segments: []
    readonly property var chapters: player.chapters
    function lastWhere(list, test) {
        for (let i = list.length - 1; i >= 0; i--) if (test(list[i])) return i
        return -1
    }
    function chapterIndex(seconds) { return lastWhere(chapters, c => c.start <= seconds + 0.01) }
    function chapterAt(seconds) {
        const at = chapters.length > 1 ? chapterIndex(seconds) : -1
        return at >= 0 ? chapters[at].title : ""
    }

    signal time(real seconds, real total, string status)
    signal interacted()
    // A gesture or a key that shows what it does itself: the controls stay
    // as they are.
    signal stirred()
    signal manuallySeeking()
    signal key(var press)
    signal unsupported()
    // (`fault`: MpvPlayer's.)
    signal failed(string message, string fault)
    signal fullScreenRequested()
    signal turnRequested()
    signal alternativePicked(string id)
    signal settingsRequested()
    // The settings panel, at one of its sections.
    signal panelRequested(string section)
    signal previousRequested()
    signal nextRequested()
    // A tap on the picture (phones): WatchPage shows or hides its chrome.
    signal tapped()

    function seek(seconds) { player.seek(seconds) }
    function togglePause() { player.togglePause(); interacted() }
    // A watch party's host playing or paused.
    function setPlaying(on) { if (player.loaded && !player.ended && on === player.paused) player.togglePause() }
    readonly property int seekStep: {
        const n = Number(App.settings.playerSeekStep)
        return [5, 10, 15, 30].indexOf(n) >= 0 ? n : 10
    }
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
        if (v > 0) player.muted = false
        volumeSave.restart()
        hands.say(qsTr("Volume %1%").arg(v))
        stirred()
    }
    Timer { id: volumeSave; interval: 500; onTriggered: App.setSetting("playerVolume", Math.round(root.player.volume)) }
    readonly property var speeds: [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4]
    function speedName(v) { return Math.abs(v - 1) < 0.01 ? qsTr("Normal") : v + "×" }
    // The speed asked for, until the player says it has it.
    property real askedSpeed: 0
    readonly property real speedNow: askedSpeed || player.speed
    Connections { target: root.player; function onSpeedChanged() { root.askedSpeed = 0 } }
    function pickSpeed(v) {
        askedSpeed = v
        player.speed = v
        App.setSetting("playerSpeed", v)
        rememberForTitle("speed", v)
    }
    // In steps of 0.05 (the switch under the speeds), or from one to the next.
    readonly property bool fineSpeed: App.settings.playerFineSpeed === true
    function speedAfter(by) {
        if (fineSpeed) return Math.max(0.25, Math.min(4, Math.round(speedNow * 20 + by) / 20))
        const at = by > 0 ? speeds.findIndex(v => v > speedNow + 0.01) : lastWhere(speeds, v => v < speedNow - 0.01)
        return at < 0 ? speedNow : speeds[at]
    }
    function changeSpeed(by) {
        const next = speedAfter(by)
        if (Math.abs(next - speedNow) < 0.01) return
        pickSpeed(next)
        hands.say(next + "×")
        stirred()
    }
    // What the settings offer: with fine steps also one down, one up, and
    // the speed it has now.
    function speedChoices() {
        const now = Math.round(speedNow * 100) / 100, all = speeds.slice()
        if (fineSpeed && !all.some(v => Math.abs(v - now) < 0.01)) all.push(now)
        const steps = fineSpeed ? [-1, 1].map(by => ({ label: (by < 0 ? "−" : "+") + "0.05", pick: () => root.pickSpeed(root.speedAfter(by)) })) : []
        return steps.concat(all.sort((a, b) => a - b).map(v => ({ label: v + "×", selected: Math.abs(now - v) < 0.01, closes: true,
                                                                 pick: () => root.pickSpeed(v) })))
    }
    // Subtitles off, and the same ones on again.
    property int lastSubtitle: 0
    function toggleSubtitles() {
        const subs = player.tracks.filter(t => t.type === "sub"), now = subs.find(t => t.selected)
        if (!subs.length) return
        if (now) lastSubtitle = now.id
        const next = now ? null : subs.find(t => t.id === lastSubtitle) || subs[0]
        player.setTrack("sub", next ? next.id : 0)
        hands.say(next ? App.trackName(next) : qsTr("Subtitles off"))
        stirred()
    }
    property int audioOffset: 0
    function setAudioOffset(ms) {
        audioOffset = Math.max(-5000, Math.min(5000, ms))
        player.setAudioDelay(audioOffset)
    }
    // The picture on screen, as a file of the viewer's.
    function savePicture() {
        if (!player.loaded) return
        player.grabToImage((shot) => {
            pictureSave.shot = shot
            pictureSave.active = true
            pictureSave.item.ask()
        })
    }
    Loader {
        id: pictureSave
        property var shot: null
        active: false
        sourceComponent: FileDialog {
            fileMode: FileDialog.SaveFile
            nameFilters: [qsTr("Picture (*.%1)").arg("png")]
            defaultSuffix: "png"
            currentFolder: App.mobile ? "" : StandardPaths.writableLocation(StandardPaths.PicturesLocation)
            function ask() {
                const name = "SCANCORE " + root.formatTime(root.player.position).replace(/:/g, ".") + ".png"
                const folder = String(currentFolder || "")
                selectedFile = folder ? folder + "/" + encodeURIComponent(name) : name
                open()
            }
            onAccepted: {
                const ok = App.savePicture(pictureSave.shot.image, selectedFile)
                Router.toast(ok ? qsTr("Picture saved") : qsTr("The picture could not be saved"), ok ? "success" : "error")
                pictureSave.shot = null
            }
        }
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
                choices.push({ label: o.label, selected: o.current, pick: () => { root.heightByHand = true; root.alternativePicked(o.id) } })
            const now = choices.find(c => c.selected)
            out.push({ key: "quality", icon: "sliders-horizontal", label: qsTr("Quality"), value: now ? now.label : "", choices: choices })
            const adapts = App.settings.playerAdapt !== false
            out.push({ key: "adapt", under: "quality", look: "switch", icon: "gauge", label: qsTr("Lower when it stalls"), value: adapts ? qsTr("On") : qsTr("Off"),
                       choices: [false, true].map(on => ({ label: on ? qsTr("On") : qsTr("Off"), selected: on === adapts, pick: () => App.setSetting("playerAdapt", on) })) })
        }
        const audio = player.tracks.filter(t => t.type === "audio")
        if (audio.length > 0) {
            const name = (t) => root.audioName(t, audio)
            const now = audio.find(t => t.selected)
            const have = audio.map(t => VideoPrefs.voiceOf(t.lang)).concat(audio.length === 1 ? [root.voiceNow] : [])
            const other = (v) => ({ label: App.trackName({ lang: v }), selected: false, pick: () => root.voicePicked(v) })
            const here = root.voicesHere.filter(v => !have.includes(v))
            out.push({ key: "audio", icon: "languages", label: qsTr("Audio"), value: now ? name(now) : "",
                       choices: [{ label: qsTr("Off"), selected: !now, pick: () => root.selectLanguage("audio", null) }]
                           .concat(audio.map(t => ({ label: name(t), selected: t.selected, pick: () => root.selectLanguage("audio", t) })), here.map(other)) })
            const more = root.voicesElsewhere.filter(v => !have.includes(v) && !here.includes(v))
            if (more.length)
                out.push({ key: "voices", under: "audio", icon: "search", label: qsTr("Another language"), value: "", choices: more.map(other) })
            const even = App.settings.playerEvenVolume === true
            out.push({ key: "evenVolume", under: "audio", look: "switch", icon: "volume-2", label: qsTr("Even volume"), value: even ? qsTr("On") : qsTr("Off"),
                       choices: [false, true].map(on => ({ label: on ? qsTr("On") : qsTr("Off"), detail: on ? qsTr("Quiet voices louder") : "", selected: on === even,
                                                          pick: () => App.setSetting("playerEvenVolume", on) })) })
            const voices = App.settings.playerVoices === true
            out.push({ key: "clearVoices", under: "audio", look: "switch", icon: "message-circle", label: qsTr("Clearer voices"), value: voices ? qsTr("On") : qsTr("Off"),
                       choices: [false, true].map(on => ({ label: on ? qsTr("On") : qsTr("Off"), selected: on === voices, pick: () => App.setSetting("playerVoices", on) })) })
            out.push({ key: "boost", under: "audio", look: "chips", icon: "volume-2", label: qsTr("Volume boost"), value: VideoPrefs.boostName(VideoPrefs.boost), keep: true,
                       choices: VideoPrefs.boosts.map(b => ({ label: b.label, selected: b.value === VideoPrefs.boost, pick: () => App.setSetting("playerBoost", b.value) })) })
            out.push({ key: "audioTiming", under: "audio", look: "chips", icon: "clock", label: qsTr("Audio timing"), value: root.audioOffset + " ms", keep: true,
                       choices: root.steps(root.audioOffset, [-250, -50, 0, 50, 250], root.setAudioOffset) })
        }
        const subs = player.tracks.filter(t => t.type === "sub")
        const fromFile = App.tv ? [] : [{ label: qsTr("Open a file…"), pick: () => root.chooseSubtitles() }]
        if (!subs.length && (fromFile.length || finder))
            out.push({ key: "subtitles", icon: "captions", label: qsTr("Subtitles"), value: qsTr("None"), choices: fromFile })
        if (subs.length > 0) {
            const name = (t) => App.trackName(t)
            const now = subs.find(t => t.selected)
            out.push({ key: "subtitles", icon: "captions", label: qsTr("Subtitles"), value: now ? name(now) : qsTr("Off"),
                       choices: [{ label: qsTr("Off"), selected: !now, pick: () => root.selectLanguage("sub", null) }]
                           .concat(subs.map(t => ({ label: name(t), selected: t.selected,
                                                    pick: () => root.selectLanguage("sub", t) }))).concat(fromFile) })
            const second = subs.find(t => t.second)
            if (now && subs.length > 1)
                out.push({ key: "secondSubtitles", under: "subtitles", icon: "languages", label: qsTr("Second subtitles"), value: second ? name(second) : qsTr("Off"),
                           choices: [{ label: qsTr("Off"), selected: !second, pick: () => root.selectSecond(null) }]
                               .concat(subs.filter(t => !t.selected).map(t => ({ label: name(t), selected: t.second === true, pick: () => root.selectSecond(t) }))) })
            if (now && Translator.textReady) {
                const on = App.settings.subtitleTranslate === true, into = Translator.targets.find(t => t.value === Translator.target)
                out.push({ key: "translateSubtitles", under: "subtitles", look: "switch", icon: "languages", label: into ? qsTr("Translate into %1").arg(into.label) : qsTr("Translate"),
                           value: on ? qsTr("On") : qsTr("Off"),
                           choices: [false, true].map(v => ({ label: v ? qsTr("On") : qsTr("Off"), detail: v ? player.translateProblem : "", selected: v === on,
                                                              pick: () => App.setSetting("subtitleTranslate", v) })) })
            }
            if (now) {
                out.push({ key: "subtitleTiming", under: "subtitles", look: "chips", icon: "clock", label: qsTr("Subtitle timing"), value: subtitleOffset + " ms", keep: true,
                           choices: root.steps(root.subtitleOffset, [-500, -100, 0, 100, 500], (ms) => { if (!ms) root.player.setSubtitleSpeed(1); root.setOffset(ms) })
                               .concat(now.external ? [{ label: root.syncTask && root.syncTask.loading ? qsTr("Listening…") : qsTr("Match the speech"),
                                                         closes: true, pick: () => root.syncToSpeech() }] : []) })
                const size = Number(App.settings.subtitleScale) || 1
                out.push({ key: "subtitleSize", under: "subtitles", look: "chips", icon: "type", label: qsTr("Subtitle size"), value: Math.round(size * 100) + "%", keep: true,
                           choices: [0.8, 1, 1.25, 1.5, 2].map(v => ({ label: Math.round(v * 100) + "%", selected: Math.abs(size - v) < 0.01,
                                                                      pick: () => App.setSetting("subtitleScale", v) })) })
                const raise = root.subtitleRaise
                out.push({ key: "subtitleHeight", under: "subtitles", look: "chips", icon: "move-vertical", label: qsTr("Subtitle height"), value: raise ? "+" + raise + "%" : qsTr("Normal"), keep: true,
                           choices: [0, 5, 10, 15, 20].map(v => ({ label: v ? "+" + v + "%" : qsTr("Normal"), selected: raise === v,
                                                                  pick: () => App.setSetting("subtitleRaise", v) })) })
            }
        }
        if (finder) out.push(finder.section())
        out.push({ key: "speed", look: "chips", icon: "gauge", label: qsTr("Speed"), value: speedName(speedNow), keep: true, choices: speedChoices() })
        out.push({ key: "fineSpeed", under: "speed", look: "switch", icon: "sliders-horizontal", label: qsTr("Steps of 0.05"), value: fineSpeed ? qsTr("On") : qsTr("Off"),
                   choices: [false, true].map(on => ({ label: on ? qsTr("On") : qsTr("Off"), selected: on === fineSpeed,
                                                      pick: () => App.setSetting("playerFineSpeed", on) })) })
        const fits = [{ value: "fit", label: qsTr("Fit"), detail: qsTr("The whole picture") },
                      { value: "crop", label: qsTr("Crop to fill"), detail: qsTr("No black bars") },
                      { value: "stretch", label: qsTr("Stretch"), detail: qsTr("Fills the screen, out of shape") },
                      { value: "original", label: qsTr("Original size"), detail: qsTr("Its own pixels") }]
        out.push({ key: "fit", icon: "crop", label: qsTr("Fit"), value: (fits.find(f => f.value === root.fit) || fits[0]).label,
                   choices: fits.map(f => ({ label: f.label, detail: f.detail, selected: f.value === root.fit && hands.zoom === 1,
                                               pick: () => { hands.resetZoom(); root.keepFit(f.value) } })) })
        out.push({ key: "turn", look: "chips", icon: "rotate-cw-square", label: qsTr("Rotate"), value: root.turned ? root.turned + "°" : qsTr("Off"),
                   choices: [0, 90, 180, 270].map(v => ({ label: v ? v + "°" : qsTr("Off"), selected: root.turned === v,
                                                          pick: () => { hands.resetZoom(); root.rememberForTitle("turn", v) } })) })
        // Anime4K, to compare while watching (also in Settings → Anime).
        const sharpens = [{ value: "off", label: qsTr("Off") },
                          { value: "fast", label: qsTr("Fast"), detail: root.phone ? "" : qsTr("Most graphics cards") }]
            .concat(root.phone ? [] : [{ value: "hq", label: qsTr("Best"), detail: qsTr("Needs a strong graphics card") }])
            .concat(VideoPrefs.shaders.length ? [{ value: "own", label: qsTr("Your shaders"), detail: VideoPrefs.shaders.map(f => f.split(/[\\/]/).pop()).join(", ") }] : [])
        const sharpen = VideoPrefs.sharpen
        out.push({ key: "sharpen", icon: "sparkles", label: qsTr("Sharpen (Anime4K)"), value: (sharpens.find(s => s.value === sharpen) || sharpens[0]).label,
                   choices: sharpens.map(s => ({ label: s.label, detail: s.detail || "", selected: s.value === sharpen, pick: () => App.setSetting("animeSharpen", s.value) }))
                       .concat(VideoPrefs.canShade ? [{ label: qsTr("Open shader files…"), pick: () => root.chooseShaders() }] : []) })
        if (!App.tv) {
            const smooth = App.settings.playerSmooth === true
            out.push({ key: "smooth", under: "sharpen", look: "switch", icon: "moon", label: qsTr("Smoother dark scenes"), value: smooth ? qsTr("On") : qsTr("Off"),
                       choices: [false, true].map(on => ({ label: on ? qsTr("On") : qsTr("Off"), selected: on === smooth, pick: () => App.setSetting("playerSmooth", on) })) })
        }
        if (App.tv && App.screenHasRates()) {
            const match = App.settings.tvMatchRefresh === true
            out.push({ key: "match", look: "switch", icon: "tv-minimal", label: qsTr("Match the TV to the video"), value: match ? qsTr("On") : qsTr("Off"),
                       choices: [false, true].map(on => ({ label: on ? qsTr("On") : qsTr("Off"), selected: on === match, pick: () => App.setSetting("tvMatchRefresh", on) })) })
        }
        if (chapters.length > 1) {
            const at = chapterIndex(player.position)
            out.push({ key: "chapters", icon: "bookmark", label: qsTr("Chapters"), value: at >= 0 ? chapters[at].title : "",
                       choices: chapters.map((c, i) => ({ label: c.title, detail: root.formatTime(c.start), selected: i === at,
                                                          pick: () => { root.manuallySeeking(); player.seek(c.start) } })) })
        }
        if (player.loaded)
            out.push({ key: "details", icon: "info", label: qsTr("Playback details"), value: "", keep: true, choices: facts(), begin: () => { root.player.askFacts(); factsTick.restart() } })
        return out
    }
    // What plays and how well, as rows of the panel.
    function facts() {
        const f = player.facts, rows = []
        const row = (label, parts) => { const text = parts.filter(Boolean).join(" · "); if (text) rows.push({ label: label, detail: text, fact: true, pick: () => {} }) }
        const rate = (v) => !v ? "" : v >= 1e6 ? (v / 1e6).toFixed(1) + " Mb/s" : Math.round(v / 1e3) + " kb/s"
        row(qsTr("Picture"), [f.width ? f.width + " × " + f.height : "", f.fps ? Math.round(f.fps * 1000) / 1000 + " fps" : "", f.hdr || ""])
        row(qsTr("Video"), [String(f.codec || "").toUpperCase(), rate(f.bitrate)])
        row(qsTr("Decoded by"), [player.hwdec ? qsTr("Graphics chip") : qsTr("Processor"), player.hwdec])
        row(qsTr("Sound"), [String(f.audio || "").toUpperCase(), !f.channels ? "" : f.channels === 1 ? qsTr("Mono") : f.channels === 2 ? qsTr("Stereo") : f.channels === 6 ? "5.1" : f.channels === 8 ? "7.1" : String(f.channels),
                            f.rate ? f.rate / 1000 + " kHz" : "", rate(f.audioBitrate)])
        if (f.width) row(qsTr("Pictures left out"), [String(f.dropped + f.late)])
        row(qsTr("Loaded ahead"), [Math.round(player.buffered) + " s", player.arriving > 0 ? (player.arriving / 1048576).toFixed(1) + " MB/s" : ""])
        row(qsTr("Server"), [serverLabel])
        return rows
    }
    // Where it comes from, in words (WatchPage).
    property string serverLabel: ""
    // The panel shows them (once a second) until it goes elsewhere.
    property string panelPage: ""
    Timer {
        id: factsTick
        interval: App.tv ? 2000 : 1000
        repeat: true
        running: root.panelPage === "details"
        onTriggered: { root.player.askFacts(); root.factsTold() }
    }
    signal factsTold()
    Connections { target: root.player; function onFactsChanged() { if (root.panelPage === "details") root.factsTold() } }

    // Its height was picked in the menu: it stays there.
    property bool heightByHand: false
    onUnitKeyChanged: heightByHand = false
    // Stood still too often: a lower one of the same server, where the
    // stream has none of its own.
    function goLower(height) {
        if (height > 0) return Router.toast(qsTr("Slow connection: %1").arg(height + "p"))
        const now = alternatives.find(a => a.current)
        if (heightByHand || !now || !now.height) return
        const next = alternatives.filter(a => a.height > 0 && a.height < now.height).sort((a, b) => b.height - a.height)[0]
        if (!next) return
        Router.toast(qsTr("Slow connection: %1").arg(next.height + "p"))
        alternativePicked(next.id)
    }
    // A timing's choices: so much earlier or later than now, or none.
    function steps(now, by, set) {
        return by.map(delta => ({ label: !delta ? qsTr("Reset") : (delta < 0 ? "−" : "+") + Math.abs(delta), selected: false,
                                  pick: () => set(delta ? now + delta : 0) }))
    }
    // How far above their usual place, in % of the height.
    readonly property int subtitleRaise: Math.max(0, Math.min(40, Number(App.settings.subtitleRaise) || 0))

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
                 sharpen: VideoPrefs.sharpen, fit: root.fit, turn: root.turned,
                 evenVolume: App.settings.playerEvenVolume === true, voices: App.settings.playerVoices === true, boost: VideoPrefs.boost, smooth: !App.tv && App.settings.playerSmooth === true,
                 shaders: VideoPrefs.shaders, passthrough: App.tv && App.settings.tvPassthrough === true,
                 matchScreen: App.tv && App.settings.tvMatchRefresh === true })
        audio: root.video.audio || []
        startAt: root.returnPending ? root.returnPosition : root.startAt
        adapts: App.settings.playerAdapt !== false
        onSlowed: (height) => root.goLower(height)
        // Settings → Anime: the variant and audio language to start with.
        preferredHeight: VideoPrefs.height
        audioLanguages: root.trackPrefs.audioLanguage || VideoPrefs.audioLanguages
        subtitleChoice: root.trackPrefs.subtitleLanguage || App.settings.subtitleChoice || ""
        ownSubtitle: root.ownSubtitle
        translateSubtitles: App.settings.subtitleTranslate === true
        secondSubtitle: App.settings.subtitleSecond || ""
        secondPosition: root.topLift > 0 ? Math.round((root.topLift + 6) / Math.max(1, root.height) * 100) : 0
        // Above the controls while they show.
        subtitlePosition: {
            const covered = !root.ownControls ? root.subtitleLift : root.coverHeight ? root.coverHeight + 4 : 0
            return Math.min(100 - root.subtitleRaise, covered > 0 ? Math.round(100 - covered / Math.max(1, root.height) * 100) : 100)
        }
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
        onErrorChanged: if (error) root.failed(error, fault)
    }

    // ------------------------------------------------------------ controls
    // All of them come and go as one: the dark behind them, the middle, the
    // foot, and the page's top (WatchPage's PlayerTop).
    property real chrome: controlsShown ? 1 : 0
    Behavior on chrome { NumberAnimation { duration: root.controlsShown ? Motion.normal : Motion.slow; easing.type: Easing.OutCubic } }
    // (Nothing to play yet, or its source has none: no dead buttons.)
    readonly property bool usable: player.available && ownControls && !controlsLocked && !bare && (url.length > 0 || player.loaded)
    // A pointer rests on them.
    readonly property bool hovered: footHover.hovered
    // A phone held upright, one on its side, or a computer.
    readonly property bool small: phone && !fullScreen
    readonly property bool wide: phone && fullScreen
    readonly property int coverHeight: usable && controlsShown ? foot.height : 0

    Rectangle {
        anchors.fill: parent
        visible: root.phone && root.usable && opacity > 0.01
        color: "black"
        opacity: root.chrome * 0.42
    }
    PlayerShade {
        anchors.bottom: parent.bottom
        width: parent.width
        height: Math.min(parent.height, foot.height * (root.small ? 1.6 : 2.1))
        visible: root.usable && root.chrome > 0.01
        opacity: root.chrome
        depth: root.phone ? 0.7 : 0.84
    }

    // Taps, swipes, pinches and the mouse on the picture.
    PlayerGestures {
        id: hands
        np: root
        anchors.fill: parent
        anchors.bottomMargin: root.coverHeight
        enabled: !root.controlsLocked && root.ownControls && !root.bare
    }

    Spinner {
        anchors.centerIn: parent
        visible: player.buffering && !player.error && !root.quiet && !middle.shown
        size: 34
        color: PlayerLook.text
    }

    // Phones: all that moves the video, where the thumbs are.
    Row {
        id: middle
        anchors.horizontalCenter: parent.horizontalCenter
        // Clear of the foot on a short picture.
        y: Math.round(Math.max(0, Math.min((root.height - height) / 2, foot.y - height)))
        // (Upright there is less room between them.)
        spacing: root.narrow ? Math.max(6, Math.min(30, Math.floor((root.width - 332) / 4))) : root.wide ? 30 : 12
        readonly property bool fits: root.phone && foot.y >= height
        readonly property bool shown: fits && root.controlsShown && root.usable && !root.panelOpen && player.loaded && !player.error && !hands.busy
        visible: root.usable && opacity > 0.01
        enabled: shown
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        // (One left out keeps its room while the other stands, so play and
        // pause stays in the middle.)
        PlayerButton {
            visible: VideoPrefs.hasButton("prev") || VideoPrefs.hasButton("next")
            anchors.verticalCenter: parent.verticalCenter
            opacity: VideoPrefs.hasButton("prev") && (root.hasPrev || root.hasNext) ? (enabled ? 1 : 0.35) : 0
            enabled: root.hasPrev && VideoPrefs.hasButton("prev")
            diameter: root.wide ? 50 : 42
            iconSize: root.wide ? 26 : 22
            iconName: "skip-back-filled"
            tip: qsTr("Previous episode")
            onClicked: root.previousRequested()
        }
        TenSeconds {
            objectName: "playerBack10"
            visible: VideoPrefs.hasButton("back") || VideoPrefs.hasButton("ahead")
            opacity: enabled ? 1 : 0
            enabled: VideoPrefs.hasButton("back")
            anchors.verticalCenter: parent.verticalCenter
            diameter: root.wide ? 60 : 48
            iconSize: root.wide ? 36 : 29
        }
        PlayerPlay {
            objectName: "playerPause"
            anchors.verticalCenter: parent.verticalCenter
            diameter: root.wide ? 80 : 64
            iconSize: root.wide ? 48 : 38
            playing: !player.paused && !player.ended
            waiting: player.buffering
            onClicked: root.togglePause()
        }
        TenSeconds {
            objectName: "playerForward10"
            visible: VideoPrefs.hasButton("back") || VideoPrefs.hasButton("ahead")
            opacity: enabled ? 1 : 0
            enabled: VideoPrefs.hasButton("ahead")
            anchors.verticalCenter: parent.verticalCenter
            ahead: true
            diameter: root.wide ? 60 : 48
            iconSize: root.wide ? 36 : 29
        }
        PlayerButton {
            anchors.verticalCenter: parent.verticalCenter
            visible: VideoPrefs.hasButton("prev") || VideoPrefs.hasButton("next")
            opacity: VideoPrefs.hasButton("next") && (root.hasPrev || root.hasNext) ? (enabled ? 1 : 0.35) : 0
            enabled: root.hasNext && VideoPrefs.hasButton("next")
            diameter: root.wide ? 50 : 42
            iconSize: root.wide ? 26 : 22
            iconName: "skip-forward-filled"
            tip: qsTr("Next episode")
            onClicked: root.nextRequested()
        }
    }
    // Ten seconds back or ahead: the arrow turns the way it goes.
    component TenSeconds: PlayerButton {
        id: ten
        property bool ahead: false
        iconName: ahead ? "rotate-cw" : "rotate-ccw"
        tip: (ahead ? qsTr("Forward %1 seconds").arg(root.seekStep) : qsTr("Back %1 seconds").arg(root.seekStep)) + (root.phone ? "" : root.keyHint(ahead ? "player.forward" : "player.backward"))
        onClicked: { spin.restart(); root.seekBy(ahead ? root.seekStep : -root.seekStep) }
        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: ten.iconSize > 24 ? 1 : 0.5
            text: String(root.seekStep)
            color: PlayerLook.text
            font.family: Theme.fontSans
            font.pixelSize: Math.round(ten.iconSize * 0.34)
            font.weight: Font.Bold
        }
        SequentialAnimation {
            id: spin
            NumberAnimation { target: ten.contentItem; property: "rotation"; to: ten.ahead ? 50 : -50; duration: Motion.fast; easing.type: Easing.OutCubic }
            NumberAnimation { target: ten.contentItem; property: "rotation"; to: 0; duration: Motion.slow; easing.type: Easing.OutBack }
        }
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

    // ---------------------------------------------------------------- the foot
    // The time and the seek bar, and under them the buttons. On a phone held
    // upright the seek bar is the picture's own lower edge.
    Item {
        id: foot
        readonly property int pad: root.narrow ? 14 : root.wide ? 26 : root.small ? 8 : 18
        readonly property int button: root.wide ? 44 : 38
        readonly property int glyph: root.wide ? 22 : 20
        anchors.bottom: parent.bottom
        width: parent.width
        height: root.small ? 52 : root.wide ? Math.max(88, PlayerLook.footHeight + 4) : PlayerLook.footHeight
        visible: root.usable && root.chrome > 0.01
        enabled: root.controlsShown
        opacity: root.chrome
        transform: Translate { y: root.small ? 0 : (1 - root.chrome) * 10 }
        HoverHandler { id: footHover }

        // Optional skin backing (zero cost on classic).
        Loader {
            active: !root.small && PlayerLook.skin !== "classic"
            anchors.fill: parent
            anchors.leftMargin: PlayerLook.skin === "modern" ? Math.max(6, foot.pad - 8) : 0
            anchors.rightMargin: PlayerLook.skin === "modern" ? Math.max(6, foot.pad - 8) : 0
            anchors.bottomMargin: PlayerLook.skin === "modern" ? 6 : 0
            sourceComponent: Item {
                Rectangle {
                    visible: PlayerLook.skin === "modern"
                    anchors.fill: parent
                    radius: Math.min(18, PlayerLook.radius)
                    color: PlayerLook.chromeBg
                    border.width: 1
                    border.color: PlayerLook.chromeBorder
                }
                Rectangle {
                    visible: PlayerLook.skin === "minimal"
                    anchors.top: parent.top
                    width: parent.width
                    height: 1
                    color: PlayerLook.chromeBorder
                }
            }
        }

        // As wide as the longest time, so nothing moves as it counts.
        TextMetrics {
            id: longest
            font: clockAt.font
            text: root.formatTime(player.duration).replace(/\d/g, "0")
        }
        component Clock: Text {
            color: PlayerLook.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.Medium
            font.features: { "tnum": 1 }
        }
        readonly property real at: seekBar.pressed ? seekBar.value : player.ended ? player.duration : player.position
        readonly property string rest: App.settings.playerTimeLeft === true ? "−" + root.formatTime(player.duration - at) : root.formatTime(player.duration)
        // Tapped: what is left instead of the whole, and back.
        function turnClock() { App.setSetting("playerTimeLeft", App.settings.playerTimeLeft !== true); root.interacted() }
        Clock {
            id: clockAt
            visible: !root.small
            x: foot.pad
            width: Math.ceil(longest.advanceWidth) + 2
            anchors.verticalCenter: seekBar.verticalCenter
            text: root.formatTime(foot.at)
        }
        Clock {
            id: clockEnd
            visible: !root.small
            anchors.right: parent.right
            anchors.rightMargin: foot.pad
            anchors.verticalCenter: seekBar.verticalCenter
            width: Math.ceil(longest.advanceWidth) + (App.settings.playerTimeLeft === true ? 10 : 2)
            horizontalAlignment: Text.AlignRight
            color: PlayerLook.dim
            text: foot.rest
            TapHandler { onTapped: foot.turnClock() }
        }

        Slider {
            id: seekBar
            x: root.small ? 0 : clockAt.x + clockAt.width + 6
            width: root.small ? parent.width : clockEnd.x - 6 - x
            leftPadding: root.small ? 0 : 8
            rightPadding: leftPadding
            // A finger's height, with the line in its middle.
            height: root.phone ? 40 : 26
            y: root.small ? parent.height - height / 2 - 2 : root.wide ? 0 : 6
            from: 0
            to: Math.max(1, player.duration)
            hoverEnabled: true
            // Follows the video unless it is being dragged.
            Binding on value { when: !seekBar.pressed; value: player.ended ? player.duration : player.position }
            onPressedChanged: if (!pressed && !root.controlsLocked) { root.manuallySeeking(); player.seek(value) }
            readonly property bool big: pressed || (hovered && !root.phone)
            background: Rectangle {
                x: seekBar.leftPadding
                y: seekBar.topPadding + seekBar.availableHeight / 2 - height / 2
                width: seekBar.availableWidth
                height: seekBar.big ? PlayerLook.seekHoverHeight : PlayerLook.seekHeight
                radius: root.small ? 0 : (seekBar.big ? height / 2 : PlayerLook.seekRadius)
                color: Qt.rgba(1, 1, 1, 0.22)
                Behavior on height { NumberAnimation { duration: Motion.fast } }
                Rectangle {
                    width: Math.min(1, (player.position + player.buffered) / Math.max(1, player.duration)) * parent.width
                    height: parent.height
                    radius: parent.radius
                    color: Qt.rgba(1, 1, 1, 0.24)
                }
                // Openings, endings and recaps.
                Repeater {
                    model: player.duration > 0 ? root.segments : []
                    Rectangle {
                        required property var modelData
                        x: modelData.start / player.duration * parent.width
                        width: Math.max(2, (modelData.end - modelData.start) / player.duration * parent.width)
                        height: parent.height
                        color: Qt.rgba(1, 1, 1, 0.4)
                    }
                }
                Rectangle {
                    width: seekBar.visualPosition * parent.width
                    height: parent.height
                    radius: parent.radius
                    color: PlayerLook.accent
                }
                // Where one part ends and the next begins.
                Repeater {
                    model: player.duration > 0 ? root.partStarts : []
                    Rectangle {
                        required property real modelData
                        x: Math.round(modelData / player.duration * parent.width) - 1
                        width: 2
                        height: parent.height
                        color: "#0b0b0c"
                    }
                }
            }
            handle: Rectangle {
                x: seekBar.leftPadding + seekBar.visualPosition * (seekBar.availableWidth - width)
                y: seekBar.topPadding + seekBar.availableHeight / 2 - height / 2
                width: seekBar.pressed ? (root.phone ? PlayerLook.handleSize + 6 : PlayerLook.handleSize + 2)
                    : root.phone ? Math.max(11, PlayerLook.handleSize - 1)
                    : seekBar.hovered ? PlayerLook.handleSize : 0
                height: width
                radius: width / 2
                color: PlayerLook.accent
                Behavior on width { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
            }
            // Where it would go: the time, the chapter, and a picture where
            // the source has them.
            Rectangle {
                id: preview
                visible: (seekBar.pressed || (seekBar.hovered && !root.phone)) && player.duration > 0
                readonly property real at: seekBar.pressed ? seekBar.position :
                    Math.max(0, Math.min(1, hoverPoint.point.position.x / Math.max(1, seekBar.width)))
                SeekPicture {
                    id: pictures
                    sourceKey: root.sourceKey
                    videoId: root.video?.id || ""
                    on: preview.visible
                    at: preview.at * player.duration
                }
                x: Math.max(4, Math.min(seekBar.width - width - 4, at * seekBar.width - width / 2))
                y: seekBar.height / 2 - (root.phone ? 24 : 16) - height
                width: Math.max(still.visible ? 168 : 0, Math.min(220, Math.max(hoverTime.implicitWidth, hoverPart.implicitWidth) + 14))
                height: (still.visible ? 116 : 22) + (hoverPart.visible ? 16 : 0)
                radius: Math.min(10, PlayerLook.radius)
                color: PlayerLook.skin === "modern" ? PlayerLook.chromeBg : PlayerLook.ink
                border.width: PlayerLook.skin === "modern" ? 1 : 0
                border.color: PlayerLook.chromeBorder
                Image {
                    id: still
                    x: (parent.width - width) / 2
                    y: 4
                    width: 160
                    height: 90
                    cache: false
                    source: pictures.picture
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
                    font.features: { "tnum": 1 }
                }
                Text {
                    id: hoverPart
                    visible: text.length > 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: hoverTime.y - 16
                    width: Math.min(implicitWidth, 206)
                    elide: Text.ElideRight
                    text: root.chapterAt(parent.at * player.duration)
                    color: "#d4d4d8"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs + 1
                }
            }
            HoverHandler { id: hoverPoint }
        }

        // The buttons under the seek bar, each made where the user has it
        // (VideoPrefs.buttons) when there is something for it to do here.
        // (The order as one text: the same buttons stay while it is the same.)
        readonly property string leftKeys: VideoPrefs.buttons("left").join()
        readonly property string rightKeys: VideoPrefs.buttons("right").join()
        readonly property var parts: ({ back: backPart, ahead: aheadPart, prev: prevPart, next: nextPart, lock: lockPart, volume: volumePart,
            speed: speedPart, subtitles: subtitlesPart, episodes: episodesPart, settings: settingsPart, pip: pipPart, turn: turnPart, full: fullPart })
        function has(key) {
            if (key !== "settings" && !VideoPrefs.hasButton(key)) return false
            switch (key) {
            case "back": case "ahead": case "volume": return !root.phone
            case "prev": case "next": return !middle.fits && (root.hasPrev || root.hasNext)
            case "lock": return root.canLock && !root.small
            case "speed": return !root.small
            case "subtitles": return !App.tv
            case "episodes": return !root.small && (root.hasPrev || root.hasNext)
            case "pip": return root.floats
            case "turn": return root.turns
            }
            return true
        }
        component Part: Loader {
            required property string modelData
            visible: foot.has(modelData)
            sourceComponent: foot.parts[modelData]
        }
        Component { id: backPart; TenSeconds { diameter: foot.button; iconSize: 24 } }
        Component { id: aheadPart; TenSeconds { diameter: foot.button; iconSize: 24; ahead: true } }
        Component {
            id: prevPart
            PlayerButton {
                diameter: foot.button
                iconSize: 19
                iconName: "skip-back-filled"
                enabled: root.hasPrev
                tip: qsTr("Previous episode") + root.keyHint("player.prev")
                onClicked: root.previousRequested()
            }
        }
        Component {
            id: nextPart
            PlayerButton {
                diameter: foot.button
                iconSize: 19
                iconName: "skip-forward-filled"
                enabled: root.hasNext
                tip: qsTr("Next episode") + root.keyHint("player.next")
                onClicked: root.nextRequested()
            }
        }
        Component {
            id: lockPart
            PlayerButton {
                objectName: "lockPlayer"
                diameter: foot.button
                iconSize: foot.glyph
                iconName: "lock-open"
                tip: qsTr("Lock controls")
                onClicked: root.lockRequested()
            }
        }
        // The volume: its bar comes out beside it.
        Component {
            id: volumePart
            Row {
                HoverHandler { id: volumeHover }
                PlayerButton {
                    diameter: foot.button
                    iconSize: foot.glyph
                    iconName: player.muted || player.volume === 0 ? "volume-x" : "volume-2"
                    tip: (player.muted ? qsTr("Unmute") : qsTr("Mute")) + root.keyHint("player.mute")
                    onClicked: player.muted = !player.muted
                }
                Slider {
                    id: volumeBar
                    readonly property bool out: volumeHover.hovered || pressed || visualFocus
                    width: out ? 92 : 0
                    height: foot.button
                    opacity: out ? 1 : 0
                    clip: true
                    from: 0
                    to: 100
                    Behavior on width { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: Motion.fast } }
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
                        color: Qt.rgba(1, 1, 1, 0.22)
                        Rectangle { width: volumeBar.visualPosition * parent.width; height: 4; radius: 2; color: PlayerLook.text }
                    }
                    handle: Rectangle {
                        x: volumeBar.leftPadding + volumeBar.visualPosition * (volumeBar.availableWidth - width)
                        y: volumeBar.topPadding + volumeBar.availableHeight / 2 - height / 2
                        width: 12
                        height: 12
                        radius: 6
                        color: PlayerLook.text
                    }
                }
            }
        }
        // The settings reached for most, each its own button.
        Component {
            id: speedPart
            AbstractButton {
                id: speedButton
                width: Math.max(foot.button, speedText.implicitWidth + 14)
                height: foot.button
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: qsTr("Speed")
                background: Rectangle {
                    radius: height / 2
                    color: speedButton.pressed ? PlayerLook.held : speedButton.hovered && !root.phone ? PlayerLook.wash : "transparent"
                    border.width: speedButton.visualFocus ? 2 : 0
                    border.color: PlayerLook.text
                }
                contentItem: Item {
                    Text {
                        id: speedText
                        anchors.centerIn: parent
                        text: Math.round(player.speed * 100) / 100 + "×"
                        color: Math.abs(player.speed - 1) > 0.01 ? PlayerLook.accent : PlayerLook.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                        font.features: { "tnum": 1 }
                    }
                }
                onClicked: root.panelRequested("speed")
            }
        }
        Component {
            id: subtitlesPart
            PlayerButton {
                diameter: foot.button
                iconSize: foot.glyph
                iconName: "captions"
                tip: qsTr("Subtitles") + (root.phone ? "" : root.keyHint("player.subtitles"))
                onClicked: root.panelRequested("subtitles")
            }
        }
        Component {
            id: episodesPart
            PlayerButton {
                diameter: foot.button
                iconSize: foot.glyph
                iconName: "list"
                tip: qsTr("Episodes")
                onClicked: root.panelRequested("episodes")
            }
        }
        // Quality, audio, subtitles, speed, fit and more: one panel.
        Component {
            id: settingsPart
            PlayerButton {
                diameter: foot.button
                iconSize: foot.glyph
                iconName: "settings"
                tip: qsTr("Settings")
                onClicked: { root.settingsRequested(); root.interacted() }
            }
        }
        Component {
            id: pipPart
            PlayerButton {
                diameter: foot.button
                iconSize: foot.glyph
                iconName: "picture-in-picture"
                tip: qsTr("Picture in picture")
                onClicked: root.togglePictureInPicture()
            }
        }
        Component {
            id: turnPart
            PlayerButton {
                objectName: "turnPlayer"
                diameter: foot.button
                iconSize: foot.glyph
                iconName: "rotate-cw-square"
                tip: qsTr("Rotate the screen")
                onClicked: { root.turnRequested(); root.interacted() }
            }
        }
        // Phones: landscape is full screen (WatchPage turns the phone).
        Component {
            id: fullPart
            PlayerButton {
                diameter: foot.button
                iconSize: foot.glyph
                iconName: root.fullScreen ? "minimize" : "maximize"
                tip: (root.fullScreen ? qsTr("Exit full screen") : qsTr("Full screen")) + (root.phone ? "" : root.keyHint("player.fullscreen"))
                onClicked: { root.fullScreenRequested(); root.interacted() }
            }
        }

        Row {
            id: transport
            x: foot.pad - (root.small ? 0 : 9)
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.small ? 9 : root.wide ? 6 : 10
            height: foot.button
            spacing: 2
            PlayerPlay {
                visible: !middle.fits
                diameter: foot.button
                iconSize: 24
                playing: !player.paused && !player.ended
                waiting: root.phone && player.buffering
                tip: (player.paused || player.ended ? qsTr("Play") : qsTr("Pause")) + root.keyHint("player.pause")
                onClicked: root.togglePause()
            }
            Repeater { model: foot.leftKeys.split(","); Part {} }
            Clock {
                visible: root.small
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 6
                width: Math.min(implicitWidth, Math.max(0, actions.x - transport.x - x - 4))
                elide: Text.ElideRight
                text: root.formatTime(foot.at) + " / " + foot.rest
                TapHandler { onTapped: foot.turnClock() }
            }
            // The part it is in; opens them all.
            AbstractButton {
                id: partButton
                visible: !root.small && partText.text.length > 0 && actions.x - transport.x - x > 100
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(partText.implicitWidth + 38, Math.max(0, actions.x - transport.x - x - 12))
                height: 34
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.name: qsTr("Chapters")
                background: Rectangle { radius: PlayerLook.pill(height); color: partButton.pressed ? PlayerLook.held : partButton.hovered && !root.phone ? PlayerLook.wash : "transparent" }
                contentItem: Item {
                    Text {
                        id: partText
                        x: 12
                        width: Math.min(implicitWidth, parent.width - 36)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideRight
                        text: root.chapterAt(foot.at)
                        color: PlayerLook.dim
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.weight: Font.Medium
                    }
                    Icon {
                        anchors.left: partText.right
                        anchors.leftMargin: 3
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron-right"
                        size: 14
                        color: PlayerLook.dim
                    }
                }
                onClicked: root.panelRequested("chapters")
            }
        }

        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: foot.pad - (root.small ? 4 : 9)
            anchors.bottom: transport.bottom
            spacing: root.wide && !root.narrow ? 4 : 2
            Repeater { model: foot.rightKeys.split(","); Part {} }
        }
    }
    // Held upright, the lower edge goes on showing how far it is.
    Rectangle {
        visible: root.small && root.usable && root.ownControls && player.duration > 0 && opacity > 0.01
        opacity: 1 - root.chrome
        anchors.bottom: parent.bottom
        width: parent.width
        height: 2
        color: Qt.rgba(1, 1, 1, 0.2)
        Rectangle { width: parent.width * player.position / Math.max(1, player.duration); height: parent.height; color: PlayerLook.accent }
    }

    // Where the seek bar is parted: its chapters, else the marked ranges.
    readonly property var partStarts: chapters.length > 1 ? chapters.map(c => c.start).filter(at => at > 1)
        : segments.reduce((all, s) => all.concat([s.start, s.end]), []).filter(at => at > 1 && at < player.duration - 1)

    PlayerChip {
        visible: root.pictureInPicture
        anchors.centerIn: parent
        text: qsTr("Return video to player")
        onClicked: root.togglePictureInPicture()
    }
    // The keys from Settings → Keyboard (player).
    Shortcut { sequences: Keymap.sequences("player.pause"); enabled: !root.controlsLocked && root.visible && player.available; onActivated: root.togglePause() }
    // A TV: the D-pad is WatchPage's (seeking, or moving to the controls),
    // and the remote has its own volume.
    Shortcut { sequences: Keymap.sequences("player.forward"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.seekBy(root.seekStep) }
    Shortcut { sequences: Keymap.sequences("player.backward"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.seekBy(-root.seekStep) }
    Shortcut { sequences: Keymap.sequences("player.volumeUp"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.changeVolume(5) }
    Shortcut { sequences: Keymap.sequences("player.volumeDown"); enabled: !root.controlsLocked && root.visible && player.available && !App.tv; onActivated: root.changeVolume(-5) }
    Shortcut { sequences: Keymap.sequences("player.mute"); enabled: !root.controlsLocked && root.visible && player.available; onActivated: { const off = !player.muted; player.muted = off; hands.say(off ? qsTr("Muted") : qsTr("Sound on")) } }
    readonly property bool keysOn: !controlsLocked && visible && player.available && !App.tv
    Shortcut { sequences: Keymap.sequences("player.slower"); enabled: root.keysOn; onActivated: root.changeSpeed(-1) }
    Shortcut { sequences: Keymap.sequences("player.faster"); enabled: root.keysOn; onActivated: root.changeSpeed(1) }
    Shortcut { sequences: Keymap.sequences("player.subtitles"); enabled: root.keysOn; onActivated: root.toggleSubtitles() }
    Shortcut { sequences: Keymap.sequences("player.frameBack"); enabled: root.keysOn; onActivated: root.player.frameStep(false) }
    Shortcut { sequences: Keymap.sequences("player.frameForward"); enabled: root.keysOn; onActivated: root.player.frameStep(true) }
    Shortcut { sequences: Keymap.sequences("player.picture"); enabled: root.keysOn; onActivated: root.savePicture() }
    // 0 to 9: that many tenths in.
    Instantiator {
        model: App.tv ? 0 : 10
        Shortcut {
            required property int index
            sequences: [String(index)]
            enabled: root.keysOn && root.player.duration > 0
            onActivated: { root.manuallySeeking(); root.player.seek(root.player.duration * index / 10); root.interacted() }
        }
    }
}
