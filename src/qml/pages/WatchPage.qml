import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Window
import Scancore

// Anime player. Episodes from anime extensions play in SCANCORE's own player
// (NativePlayer, libmpv): an extension's own anime from its source, an
// AniList anime from the source picked in "Watch from". Otherwise ReAnime's
// streams are the provider's own player page, shown in an embedded browser.
// Either way SCANCORE follows the position for resume, auto-next and
// skipping intros (AniSkip, or the video's own chapters).
//
// Desktop with Qt WebEngine (Linux): the video fills the page and the top
// bar and episode list float over it, fading out after a few seconds without
// mouse movement.
// System web views (phones, and Windows and macOS desktops) are native views
// drawn above everything Qt renders, so nothing can overlap them.
// Desktops dock the bar above the video and the episode list beside it; in
// full screen they hide until the pointer reaches the top edge.
// Phone portrait puts the controls and episodes below a 16:9 player;
// landscape is full screen, its controls over the video (over a system web
// view, which nothing can cover, a strip above it that shows on its own:
// taps there are the web player's). Hidden controls take no taps: the first
// tap only shows them. Settings and actions are one panel
// (PlayerPanel).
Rectangle {
    id: watch
    property var media: ({})
    property var episodes: []
    property int index: 0
    // The page that lists them, if it is there: what it learns of them later
    // (a source's show: their names, their pictures) and new ones come from it.
    property Item opener: null
    Connections {
        target: watch.opener
        ignoreUnknownSignals: true
        function onEpisodesChanged() { watch.takeEpisodes(watch.opener.episodes) }
    }
    function takeEpisodes(next) {
        if (!next || !next.length || !episode.key) return
        const was = episode
        let at = next.findIndex(e => e.key === was.key)
        if (at < 0) at = next.findIndex(e => Number(e.number) === Number(was.number) && (e.season ?? "") === (was.season ?? ""))
        if (at < 0) return
        episodes = next
        index = at
        // Its address was another one when the list was kept.
        if (fromOwn && episode.url !== was.url && !currentUrl && !offline) load(at)
        if (panel.opened) fillPanel()
    }

    readonly property var episode: episodes[index] || ({})
    // The ones before and after it, or -1. Fillers are passed over when they
    // are skipped, or the show's list leaves them out.
    readonly property bool noFiller: { App.dependOn(Library.revision); return !!series.id && Library.seriesSettings(series.id).noFiller === true }
    readonly property bool passFiller: noFiller || App.settings.skipFiller === true
    function beyond(step) {
        let i = index + step
        while (passFiller && episodes[i]?.filler) i += step
        return i >= 0 && i < episodes.length ? i : -1
    }
    function goNext() {
        if (!hasNext) return
        const passed = nextAt - index - 1
        load(nextAt)
        if (passed > 0) Router.toast(passed === 1 ? qsTr("1 filler skipped") : qsTr("%1 fillers skipped").arg(passed), "info")
    }
    readonly property int prevAt: beyond(-1)
    readonly property int nextAt: beyond(1)
    readonly property int nextFillerSkipCount: nextAt > index + 1 ? nextAt - index - 1 : 0
    readonly property bool hasPrev: prevAt >= 0
    readonly property bool hasNext: nextAt >= 0
    readonly property var playerItem: player.item
    // As AniList has it: opened from there, or found to be one of its titles
    // (a source's show, Anime.sourceAnime). Its number is the title's own.
    readonly property int knownId: media.anilistId || episode.anilistId || (media.match || {}).anilistId || 0
    readonly property real knownNumber: Number((!media.anilistId && episode.entryNumber) || episode.number) || 0
    onKnownIdChanged: {
        Party.watching = knownId
        Qt.callLater(askSkips)
    }
    // An extension's own anime (opened from its source) plays from there;
    // an AniList anime from the extension picked for it.
    readonly property bool fromSource: Router.extensionAnime(media.source)
    readonly property var ownPlace: ({ source: media.source, url: media.sourceUrl, sourceLabel: Anime.sourceLabel(media.source) })
    property var provider: fromSource ? dubPlace() || ownPlace : Anime.provider(media.anilistId || 0)
    // Where a source's show plays from in the language picked for it.
    function dubPlace() {
        const kept = media.id ? Library.seriesSettings(media.id).dubFrom : null
        return kept && Anime.sources().some(s => s.key === kept.source && s.enabled) ? kept : null
    }
    // A downloaded episode plays from its file, with SCANCORE's player.
    property bool offline: false
    readonly property bool nativeStream: !!provider.source || offline
    // A library from another device, or an extension removed since: any other
    // source can play it, by its name.
    readonly property bool fromOwn: fromSource && provider.source === media.source && !provider.dub
    readonly property bool ownMissing: { App.dependOn(Extensions.revision); return fromOwn && !offline && !Anime.sources().some(s => s.key === media.source && s.enabled) }
    readonly property bool canPick: !fromOwn || ownMissing
    readonly property bool hasSources: { App.dependOn(Extensions.revision); return Anime.sources().some(s => s.enabled) }
    // "Watch from" is asked once, the first time an episode plays here.
    property bool asked: false
    readonly property bool finding: watchFrom.quiet && !!watchFrom.task && watchFrom.task.loading
    readonly property var series: fromSource ? media : Anime.seriesFor(media)
    // Extensions: the episode's videos as its hosters answer, and the one
    // chosen to play (with its headers and tracks).
    property var videosTask: null
    property var videoState: null
    property var resolveTask: null
    property var hosterTasks: []
    property var pickedHosterTask: null
    property int playbackGeneration: 0
    property string currentId: ""
    property var currentVideo: ({})
    property var failedIds: ({})
    property string playError: ""
    // The servers of this episode that did not play: [{ name, reason }].
    property var failures: []
    // Without a network: goes on by itself once there is one.
    property bool heldOffline: false
    property var skipTask: null
    property string currentUrl: ""
    property real position: 0
    property real duration: 0
    property real resumeAt: 0
    // A computer: the episodes and what is said, beside the video. Full
    // screen has only the video until they are asked for there.
    property bool sideOpen: App.settings.playerSideList === true
    property bool sideInFull: false
    readonly property bool sideShown: !phone && !App.tv && !floating && (fullScreen ? sideInFull : sideOpen)
    function showSide(on) {
        if (fullScreen) return sideInFull = on
        sideOpen = on
        App.setSetting("playerSideList", on)
    }
    onFullScreenChanged: sideInFull = false
    property bool ended: false

    readonly property bool phone: App.mobile
    readonly property bool holdShellLayout: phone && !App.tv && App.platform === "android"
    readonly property bool landscape: width > height
    // A phone held upright: the video, and under it all that belongs to it.
    readonly property bool upright: phone && !immersed && !App.tv
    // …or only the video there too: one that is taller than wide, or with
    // the button that turns the screen.
    property bool tallFull: false
    readonly property real pictureShape: player.item?.player?.pictureAspect || 0
    readonly property bool tallPicture: pictureShape > 0 && pictureShape < 0.9
    readonly property bool fullScreen: Window.window !== null && Window.window.visibility === Window.FullScreen
    readonly property bool systemView: !nativeStream && Anime.playerEngine === "system"
    // Desktop layout for a native player view (SCANCORE_START
    // {"playerLayout": "docked"} tries it with Qt WebEngine).
    readonly property bool docked: !phone && (systemView || App.startAction.playerLayout === "docked")
    // The embedded browser cannot decode this video (see WebPlayer).
    property bool unsupported: false
    readonly property var progress: { App.dependOn(Library.revision); return Library.progressMap(series.id) }

    // Desktop chrome auto-hide. Docked chrome only hides in full screen, as
    // hiding it resizes the video.
    property bool idle: false
    readonly property bool canLock: phone && !App.tv && nativeStream && !casting && !!currentUrl
        && !unsupported && !playError && !ended
    property bool controlsLocked: false
    onCanLockChanged: if (!canLock) controlsLocked = false
    onControlsLockedChanged: {
        if (controlsLocked) {
            idleTimer.stop()
            unlockHint.restart()
        } else {
            unlockHint.stop()
            wake()
        }
    }
    // Android: in a small window over other apps, by the menu or by leaving
    // SCANCORE while it plays. Only the picture shows there.
    readonly property bool floating: App.pip
    readonly property bool playing: !!player.item && player.item.playing === true
    readonly property bool canFloat: App.platform === "android" && !App.tv && nativeStream && !casting && !playError && currentUrl.length > 0
                                     && StackView.status === StackView.Active && App.pipAllowed()
    readonly property bool floatsWhenLeft: canFloat && playing && App.settings.playerPip !== false
    onFloatsWhenLeftChanged: tellFloating(false)
    onPlayingChanged: {
        if (floating) tellFloating(false)
        // Paused: the controls come, and stay until they are sent away.
        else if (!playing && whole && (player.item?.player?.paused || player.item?.player?.ended)) wake()
        else if (playing && !idle) idleTimer.restart()
    }
    onFloatingChanged: {
        if (floating) { panel.close(); comments.close() }
        else if (holdShellLayout) Qt.callLater(syncAndroidWindow)
    }
    function tellFloating(now) {
        const at = stage.mapToItem(null, 0, 0)
        App.setPip(floatsWhenLeft || floating, playing, player.item?.player?.aspect ? player.item.player.aspect() : 0,
                   Qt.rect(at.x, at.y, stage.width, stage.height), now)
    }
    Connections {
        target: App
        function onPipPressed(seconds) {
            if (!player.item?.togglePause) return
            if (seconds) player.item.seekBy(seconds)
            else player.item.togglePause()
        }
        // The small window was closed: nothing plays on unseen.
        function onPipClosed() {
            if (player.item?.setPlaying) player.item.setPlaying(false)
            watch.saveProgress(true)
        }
    }
    readonly property bool chromeShown: !controlsLocked && !floating && (!player.item || unsupported || (nativeStream && !currentUrl)
        || (docked ? !fullScreen || !idle : !idle))
    // Shown long enough to be meant: a tap that brings the controls back
    // must not also press the one under the finger (the player closed when
    // a hidden back button was pressed).
    property bool chromeSettled: chromeShown
    onChromeShownChanged: {
        chromeSettled = false
        if (chromeShown) settleTimer.restart()
    }
    Timer { id: settleTimer; interval: 350; onTriggered: watch.chromeSettled = watch.chromeShown }
    // A phone's full screen, the controls over the video.
    readonly property bool immersed: phone && (landscape || tallFull)
    // SCANCORE's own player off a TV: one set of controls, the page's among
    // them (PlayerTop, PlayerPanel).
    readonly property bool whole: nativeStream && !App.tv
    // (For parts whose own property is called watch.)
    readonly property Item self: watch
    // A TV with SCANCORE's own player: the TV's controls (tv/TvPlayerChrome)
    // in place of these.
    readonly property bool tvChrome: App.tv && nativeStream && !casting && !tvNote
    // …and before there is a video: what is being found, or went wrong
    // (tv/TvPlayerNote).
    readonly property bool tvNote: App.tv && !casting && (noVideo || opening)
    property bool noteUp: false
    onTvNoteChanged: if (tvNote) noteUp = true
    // The first picture of an episode is still to come (or it failed, or
    // took too long and the controls are more use).
    property bool opened: false
    readonly property bool opening: nativeStream && !opened
    readonly property bool started: !!player.item && !!player.item.player && player.item.player.loaded === true
    onStartedChanged: if (started) opened = true
    Timer { interval: 15000; running: (watch.tvNote || watch.settingUp) && !watch.noVideo; onTriggered: watch.opened = true }
    // Elsewhere: the show's logo in the middle of the picture until then.
    readonly property bool settingUp: !App.tv && !casting && !playError && (gettingVideo || (nativeStream && currentUrl.length > 0 && !opened))
    // How far along it is, for the logo that fills up meanwhile.
    readonly property real loadingAt: finding ? 0.3 : !nativeStream || currentUrl.length > 0 ? 0.92 : resolveTask !== null && resolveTask.loading ? 0.75 : 0.55
    // …and as the logo shows it: always moving a little, never far ahead of
    // what is done, and full before it goes.
    readonly property bool underway: tvNote ? gettingVideo : settingUp
    property real lit: 0
    onUnderwayChanged: { creep.stop(); fillUp.stop(); if (underway) { lit = 0; creep.restart() } else fillUp.restart() }
    onLoadingAtChanged: if (underway) creep.restart()
    SequentialAnimation {
        id: creep
        NumberAnimation { target: watch; property: "lit"; to: Math.max(watch.lit, watch.loadingAt); duration: 2200; easing.type: Easing.OutCubic }
        NumberAnimation { target: watch; property: "lit"; to: Math.min(0.97, watch.loadingAt + 0.18); duration: 14000; easing.type: Easing.OutQuad }
    }
    NumberAnimation { id: fillUp; target: watch; property: "lit"; to: 1; duration: Motion.ms(200); easing.type: Easing.OutCubic }
    readonly property bool tvOwn: tvChrome || tvNote

    // No video yet: what to say about it, and what can be done.
    readonly property bool noVideo: !player.item || (nativeStream && !currentUrl)
    readonly property bool gettingVideo: finding || (App.tv && opening && currentUrl.length > 0) || (videosTask !== null && videosTask.loading) || (resolveTask !== null && resolveTask.loading)
    readonly property bool torBox: Anime.nativePlayerAvailable && Anime.hasTorBox()
    readonly property bool hasTransfers: streams.some(s => !!s.torrent)
    readonly property bool choosing: nativeStream && !currentId && streams.length > 0
        && (VideoPrefs.pickMyself || (hasTransfers && (!!playError || !streams.some(s => s.type === "video"))))
    readonly property string noteText: finding ? (App.tv ? qsTr("Looking on your show sources…") : qsTr("Looking for %1 on your show sources…").arg(media.title || ""))
        : choosing ? playError
        : ownMissing ? qsTr("Its source is not installed here.")
        : nativeStream ? (playError || (videosTask && !videosTask.loading
            ? (videosTask.ok ? (videosTask.result.message || "") : videosTask.error) : ""))
        : !hasSources ? qsTr("Add a show extension to watch.")
        : qsTr("Pick an extension to watch from.")
    // What it waits for, in words, once that takes longer than a moment.
    readonly property string waitsFor: {
        if (casting || finding || !nativeStream || playError || choosing) return ""
        if (pickedHosterTask && pickedHosterTask.loading) return qsTr("Asking the server for its videos…")
        if (resolveTask !== null && resolveTask.loading) return qsTr("Getting the video's address…")
        if (!currentUrl) {
            if (videosTask === null || !videosTask.loading) return ""
            const servers = videoState ? videoState.hosters.filter(h => h.state !== "idle") : []
            return servers.length < 2 ? qsTr("Asking %1 for the video…").arg(provider.sourceLabel || qsTr("the source"))
                : qsTr("%1 of %2 servers answered").arg(servers.filter(h => h.state !== "loading").length).arg(servers.length)
        }
        const mpv = player.item && player.item.player || null
        switch (mpv ? mpv.waiting : "") {
        case "connecting": return offline ? "" : qsTr("Connecting to the video's server…")
        case "again": return qsTr("The connection to the video's server was lost. Connecting again…")
        case "decoder": return qsTr("No picture came. Decoding it another way…")
        case "seeking":
        case "network": return offline ? "" : mpv.arriving > 0 ? qsTr("Loading, %1 a second").arg(App.formatBytes(mpv.arriving)) : qsTr("Nothing comes from the video's server right now")
        }
        return ""
    }
    readonly property bool waits: waitsFor.length > 0
    Timer { id: patience; interval: 2500; running: watch.waits }
    readonly property string waitLine: waits && !patience.running ? waitsFor : ""

    readonly property var noteActions: {
        const list = [], answered = videosTask !== null && !videosTask.loading && (!currentId || heldOffline)
        if (App.tv && choosing)
            list.push({ label: hasTransfers ? qsTr("Server") : qsTr("Choose a quality"), icon: "sliders-horizontal", choices: streams.map(s => ({ label: s.quality, run: () => pickServer(s) })) })
        else if (choosing)
            list.push({ label: hasTransfers ? qsTr("Server") : qsTr("Choose a quality"), icon: "sliders-horizontal", run: () => openPanel("from") })
        if (!ownMissing && answered && !pickedHosterTask && (!streams.length || !!playError))
            list.push({ label: qsTr("Try again"), icon: "refresh-cw", run: () => load(index) })
        if (canPick && hasSources && !finding && (!nativeStream || answered))
            list.push({ label: qsTr("Watch from…"), icon: "server", run: () => watchFrom.start(media, false) })
        if (ownMissing || (!nativeStream && !hasSources))
            list.push({ label: qsTr("Extensions"), icon: "puzzle", run: () => { if (App.tv) leave(); Router.openExtensions() } })
        return list
    }

    // The server chips: ReAnime's servers, or every video of the hosters
    // that answered (and a chip for each hoster that only loads on request).
    readonly property var streams: {
        if (!nativeStream) return []
        const out = []
        for (const h of (videoState ? videoState.hosters : [])) {
            if (h.state === "idle") out.push({ id: h.id, quality: h.name + "…", hoster: h.name, type: "hoster" })
            for (const v of (h.videos || []))
                if (!v.localServer)
                    out.push({ id: v.id, url: v.url, quality: (h.name && !String(v.title || "").startsWith(h.name) ? h.name + " · " : "") + (v.title || qsTr("Video")), hoster: h.name, type: "video", video: v })
            // Only the picker sees these. Autoplay and downloads rank videos.
            for (const t of (h.torrents || [])) {
                const id = t.hash + ":" + t.fileIdx
                const title = t.title || t.filename || t.hash
                const external = qsTranslate("Debrid", "Open in torrent app")
                if (torBox) {
                    const play = qsTranslate("Debrid", "Add to TorBox and play")
                    out.push({ id: "debrid:" + id, type: "debrid", torrent: t, hoster: play,
                               quality: play + " · " + title, video: { title: title, initialized: false } })
                }
                out.push({ id: "magnet:" + id, type: "magnet", torrent: t, hoster: external, quality: external + " · " + title })
            }
        }
        return out
    }
    // Where tracker anime can play from, as chips in the server area: the
    // built-in servers, the source in use and a few more (the ones ticked
    // for matching first), never every installed extension; More… has
    // the rest.
    readonly property var sourceChips: {
        if (!canPick || !hasSources) return []
        const all = Anime.sources().filter(s => s.enabled)
        const keys = []
        if (provider.source) keys.push(provider.source)
        for (const k of Array.from(App.settings.animeMatchSources || []))
            if (keys.length < 4 && keys.indexOf(k) < 0 && all.some(s => s.key === k)) keys.push(k)
        for (const s of all)
            if (keys.length < 4 && keys.indexOf(s.key) < 0) keys.push(s.key)
        const out = []
        for (const k of keys) out.push({ key: k, label: Anime.sourceLabel(k) })
        if (all.length > keys.length) out.push({ key: "more", label: qsTr("More…") })
        return out
    }
    function pickSource(key) {
        if (key === "more") return watchFrom.start(media, false)
        if (key === (provider.source || "")) return
        watchFrom.startWith(media, [key])
    }

    // Where it plays from, in two words: the source and the quality.
    readonly property var stream: streams.find(s => isCurrent(s)) || null
    readonly property string placeName: offline ? qsTr("Downloaded") : choosing ? (hasTransfers ? qsTr("Server") : qsTr("Choose a quality"))
        : provider.sourceLabel || (finding ? qsTr("Looking…") : qsTr("Watch from"))
    readonly property string placeDetail: {
        if (!nativeStream || choosing) return ""
        const tall = VideoPrefs.heightOf(stream && stream.video ? stream.video.title : "") || VideoPrefs.heightOf(currentVideo.title || currentVideo.quality || "")
        const server = stream && !offline ? serverName(stream) : ""
        return tall ? tall + "p" : server !== placeName ? server : ""
    }
    readonly property bool canChoosePlace: !offline && !casting && (sourceChips.length > 0 || streams.length > 1 || hasTransfers)
    // A server and its video, apart: "Server A", "1080p".
    function serverName(s) { return s.type === "hoster" || !s.hoster ? s.quality : s.hoster }
    function serverDetail(s) {
        if (s.torrent) return s.torrent.title || s.torrent.filename || s.torrent.hash
        if (failedIds[s.id]) return qsTr("Not working")
        if (s.type === "hoster" || !s.hoster || !s.video) return ""
        const said = String(s.video.title || "")
        return said.startsWith(s.hoster) ? said.slice(s.hoster.length).replace(/^[\s·:|–—-]+/, "") : said
    }

    // What the source marked, else the video's own chapters, else AniSkip's;
    // and the viewer's own marks.
    readonly property var ownSkips: nativeStream && player.item ? ReadingTools.chapterSkips(player.item.chapters, duration) : []
    readonly property var foundSkips: currentVideo.skips && currentVideo.skips.length ? currentVideo.skips
                               : ownSkips.length ? ownSkips : skipTask && skipTask.ok ? skipTask.result : []
    readonly property var rawSkips: ReadingTools.withMarks(foundSkips, marks, episode.key || "", duration)
    property var marks: null
    readonly property string markedSeries: series.id || ""
    onMarkedSeriesChanged: marks = markedSeries ? Library.seriesSettings(markedSeries).skipMarks || null : null
    // "op", "oped" (its end), "ed" or "" to forget them: here, now.
    function markSkip(what) {
        const here = marks && marks.unit === episode.key, op = (here && marks.op) || [], now = Math.round(position * 10) / 10
        const next = !what ? null : { unit: episode.key, op: here ? marks.op : undefined, ed: here ? marks.ed : undefined }
        // (Openings last a minute and a half, where only one end was marked.)
        if (what === "op") next.op = [now, op[1] > now + 1 && op[1] < now + 300 ? op[1] : Math.min(now + 90, duration)]
        if (what === "oped") next.op = [op[0] < now - 1 && op[0] > now - 300 ? op[0] : Math.max(0, now - 90), now]
        if (what === "ed") next.ed = Math.max(2, duration - now)
        marks = next
        if (!App.settings.incognito) Library.setSeriesSetting(markedSeries, "skipMarks", next)
    }
    function markSection() {
        if (!nativeStream || casting || following || film || !markedSeries || !(duration > 0)) return null
        const m = marks || {}
        return { key: "marks", icon: "bookmark", label: qsTr("Mark opening and ending"), value: marks ? qsTr("Marked") : "", keep: true, choices: [
            { label: qsTr("Opening starts here"), detail: m.op ? formatTime(m.op[0]) : "", pick: () => markSkip("op") },
            { label: qsTr("Opening ends here"), detail: m.op ? formatTime(m.op[1]) : "", pick: () => markSkip("oped") },
            { label: qsTr("Ending starts here"), detail: m.ed ? formatTime(duration - m.ed) : "", pick: () => markSkip("ed") }]
            .concat(marks ? [{ label: qsTr("Forget the marks"), pick: () => markSkip("") }] : []) }
    }
    readonly property var skips: ReadingTools.segments(rawSkips, duration)
    property var consumed: ({})
    property real beforeSkip: 0
    property real afterSkip: 0
    property int manualIntro: 0
    Timer { id: undoSkip; interval: 6000 }
    function resetSkips() {
        undoSkip.stop()
        consumed = ({})
    }
    onPlaybackGenerationChanged: resetSkips()
    onCastingChanged: undoSkip.stop()
    onFollowingChanged: undoSkip.stop()
    Timer { id: manualSeek; interval: 1500 }
    function skipTo(target) {
        if (!player.item || casting || target > duration || target <= position) return
        beforeSkip = position
        afterSkip = target
        undoSkip.restart()
        player.seek(target)
    }
    function pressSkip() {
        if (undoSkip.running) {
            undoSkip.stop()
            nextCountdown.stop()
            ended = false
            player.seek(beforeSkip)
        } else if (activeSkip) {
            consumed = Object.assign({}, consumed, { [activeSkip.id]: true })
            skipTo(activeSkip.end)
        }
    }
    readonly property var activeSkip: {
        for (const s of skips)
            if (position >= s.start && position < s.end - 1) return s
        return null
    }
    readonly property string skipLabel: undoSkip.running ? qsTr("Undo skip") : activeSkip ? (activeSkip.type.endsWith("ed") ? qsTr("Skip ending") : activeSkip.type === "recap" ? qsTr("Skip recap") : qsTr("Skip intro")) : ""
    // Settings → Anime: intros and recaps, and endings, can each be skipped
    // without asking; the Skip button is for the rest.
    function skipsItself(s) {
        if (!nativeStream || !s || !s.safe || s.end >= duration - 1 || consumed[s.id] || following || casting) return false
        if (s.type === "ed" || s.type === "mixed-ed") return App.settings.autoSkipEndings === true
        return App.settings.autoSkip === true
    }
    readonly property bool showSkip: !casting && !following && (undoSkip.running || (activeSkip !== null && !skipsItself(activeSkip)))
    readonly property string mediaKind: media.mediaKind || (media.extra || {}).mediaKind || ""
    readonly property bool film: mediaKind === "movie" || media.single === true || (media.extra || {}).single === true
    // A show or film from the TV catalogue: its ids and season (IntroDB).
    readonly property var showIds: media.externalIds || (media.extra || {}).externalIds || ({})
    readonly property int showSeason: Number(media.season || (media.extra || {}).season || 1)
    readonly property bool publishAnimeActivity: mediaKind !== "movie" && mediaKind !== "series"
    // The episode's own name, without numbering the line already shows
    // ("S0 E1 · Episode 1" from a source says nothing more than "Episode 1").
    readonly property string episodeName: String(episode.title || "").split(/\s+[·|\-–—:]\s+/)
        .filter(part => !/^(s(eason)?\s*\d+\s*)?(e|ep|episode)?\.?\s*\d+$/i.test(part.trim()) && !/^s(eason)?\s*\d+$/i.test(part.trim()))
        .join(" · ").trim()
    // "5", or "S2 E5" in a show with several seasons in its list.
    readonly property bool bySeason: episodes.some(e => (e.season ?? "") !== (episodes[0].season ?? ""))
    function numberOf(ep) {
        const n = String(Router.episodeNumber(ep))
        return bySeason && Number(ep.season) > 0 ? "S" + ep.season + " E" + n : n
    }
    readonly property string episodeTag: film ? "" : (numberOf(episode).startsWith("S") ? "" : qsTr("Episode ")) + numberOf(episode)
    readonly property string episodeLine: film ? "" : episodeTag
        + (episodeName ? " · " + episodeName : "")
        + (offline ? qsTr(" · Downloaded") : "") + (App.settings.incognito === true ? qsTr(" · Incognito") : "")

    color: "#000000"
    focus: true

    // Source lists only. Don't play, resolve lazy videos or record the next episode.
    property var aheadTask: null
    property string aheadKey: ""
    property double aheadAt: 0
    property double nextCheckAt: 0
    function episodeKey(i) {
        const ep = episodes[i]
        return JSON.stringify([series.id, provider.source, provider.url, ep.key, ep.url, ep.number])
    }
    function dropAhead() {
        if (aheadTask?.loading) aheadTask.cancel()
        aheadTask = null
        aheadKey = ""
        nextCheckAt = 0
    }
    // (Another source counts as the title does, not as this one's list.)
    function numberOn(ep) {
        return Number((fromSource && provider.source !== media.source && ep.entryNumber) || ep.number)
    }
    function requestVideos(i) {
        const ep = episodes[i]
        return Anime.videos(provider.source, fromOwn ? ep.url : "", fromOwn ? "" : provider.url, numberOn(ep), voice || VideoPrefs.audio)
    }

    // ------------------------------------------------------------ voices
    // The language picked for this title in the player's Audio menu: a video
    // of this episode here that has it, else any source that does.
    property string pickedVoice: ""
    readonly property string voice: { App.dependOn(Library.revision); return pickedVoice || (series.id && Library.seriesSettings(series.id).voice) || "" }
    readonly property string sourceLanguage: { App.dependOn(Extensions.revision); return (Anime.sources().find(s => s.key === provider.source) || {}).language || "" }
    function voiceFit(stream, code) {
        return Anime.audioFit([stream.hoster, stream.video.title, stream.video.filename].filter(Boolean).join(" "), code, sourceLanguage)
    }
    readonly property var voicesHere: {
        const playable = streams.filter(s => s.type === "video" && !failedIds[s.id])
        return Object.keys(VideoPrefs.voices).filter(code => playable.some(s => voiceFit(s, code) > 0))
    }
    readonly property bool canPickVoice: nativeStream && !offline && !casting && provider.source !== "aniyomi:local"
    readonly property string voiceNow: stream && stream.type === "video" ? voicesHere.find(code => voiceFit(stream, code) > 0) || "" : ""
    property var voiceTask: null
    function pickVoice(code) {
        const take = () => { pickedVoice = code; if (player.item?.wantVoice) player.item.wantVoice(code) }
        const here = VideoPrefs.rankVideos({ hosters: (videoState ? videoState.hosters : []).map(h => Object.assign({}, h, {
            videos: Array.from(h.videos || []).filter(v => voiceFit({ hoster: h.name, video: v }, code) > 0) })) }, failedIds, null, code, sourceLanguage)
        if (here) {
            take()
            return pickServer(here)
        }
        if (voiceTask?.loading) voiceTask.cancel()
        // The original again: where the show itself is from.
        if (code === "ja" && fromSource && !fromOwn) {
            voiceTask = null
            take()
            if (series.id) Library.setSeriesSetting(series.id, "dubFrom", null)
            provider = ownPlace
            load(index, true)
            refreshedStream = false
            return
        }
        const name = App.trackName({ lang: code })
        const task = Anime.dubFrom(Object.assign({}, media, { anilistId: knownId, titles: Array.from(media.titles || []).concat((media.match || {}).title || []), now: { source: provider.source, url: provider.url || "", title: provider.title || media.title || "" } }),
                                   code, fromSource && knownId ? knownNumber : Number(episode.number))
        voiceTask = task
        Router.toast(qsTr("Looking for this episode in %1…").arg(name))
        const generation = playbackGeneration
        task.finished.connect((found) => {
            if (watch.voiceTask !== task) return
            watch.voiceTask = null
            // (Another episode by now.)
            if (watch.playbackGeneration !== generation) return
            if (!found.source) return Router.toast(qsTr("None of your sources has this episode in %1.").arg(name), "info")
            take()
            watch.provider = found
            if (watch.media.anilistId) Anime.setProvider(watch.media.anilistId, found)
            else if (watch.series.id && !App.settings.incognito) Library.setSeriesSetting(watch.series.id, "dubFrom", found)
            watch.load(watch.index, true)
            watch.refreshedStream = false
        })
        task.failed.connect((error) => { if (watch.voiceTask === task) { watch.voiceTask = null; Router.toast(error, "error") } })
    }
    function prepareNext() {
        if (!hasNext || !provider.source || offline || casting || following || film || aheadTask ||
            App.settings.autoNext === false || App.settings.incognito || duration < 90 ||
            position < duration * 0.75 || duration - position > 150 || Date.now() < nextCheckAt) return
        nextCheckAt = Date.now() + 15000
        if (!Downloads.canPreload()) return
        const next = episodes[nextAt]
        if (!next.key || Downloads.localVideo(series.id || "", next.key).url) return
        aheadKey = episodeKey(nextAt)
        aheadAt = Date.now()
        aheadTask = requestVideos(nextAt)
    }

    property bool refreshedStream: false
    function load(i, recovering = false) {
        const recoveryPosition = recovering ? (progressReady && position > 5 ? position : resumeAt) : 0
        refreshedStream = recovering
        opened = false
        saveProgress(true)
        resetSamples()
        playbackGeneration++
        if (videosTask?.loading) videosTask.cancel()
        if (resolveTask?.loading) resolveTask.cancel()
        for (const task of hosterTasks) if (task?.loading) task.cancel()
        dropSubtitles()
        pickedHosterTask = null
        nextCountdown.stop()
        askContinue = askScore = false
        index = i
        position = 0
        loadCarry()
        duration = 0
        ended = false
        unsupported = false
        skipTask = null
        const p = Library.progressMap(series.id)[episodes[i].key]
        // A few seconds before where it was left, to find the way back in.
        resumeAt = recoveryPosition || (p && !p.completed && p.position ? Math.max(0, (p.position.seconds || 0) - 5) : 0)
        currentUrl = ""
        currentId = ""
        currentVideo = ({})
        failedIds = ({})
        if (!recovering) failures = []
        heldOffline = false
        playError = ""
        videoState = null
        resolveTask = null
        hosterTasks = []
        pickGrace.stop()
        videosTask = null
        const local = Downloads.localVideo(series.id || "", episodes[i].key || "")
        offline = !!local.url
        const prepared = !offline && !recovering && aheadTask && aheadKey === episodeKey(i)
                         && Date.now() - aheadAt < 180000 && !App.settings.incognito
                         && (aheadTask.loading || (aheadTask.ok && aheadTask.result.hosters?.length))
                         ? aheadTask : null
        if (prepared) aheadTask = null
        dropAhead()
        if (offline) {
            currentVideo = local
            currentId = "offline"
            currentUrl = local.url
        } else if (nativeStream) {
            videosTask = prepared || requestVideos(i)
            if (prepared?.ok) applyVideos(prepared.result, true)
            else if (prepared) {
                const generation = playbackGeneration
                prepared.failed.connect(() => {
                    if (generation === watch.playbackGeneration && watch.videosTask === prepared)
                        watch.videosTask = watch.requestVideos(i)
                })
            }
        } else if (!fromSource && hasSources && !asked) {
            asked = true
            // Picks by itself when one extension clearly has it, unless
            // Settings → Anime says to ask.
            watchFrom.start(media, App.settings.animeTrackerPlayer !== "ask", true)
        }
        if (publishAnimeActivity)
            tellPresence()
    }
    // The show and episode on Discord, and how far the video is.
    function tellPresence() {
        if (!publishAnimeActivity || !Presence.available) return
        Presence.show("anime", series.title || "", film ? "" : episodeTag + (episodeName ? " · " + episodeName : ""),
                      { cover: series.cover || media.cover || "", anilist: knownId })
        presenceTime()
    }
    function presenceTime() { if (publishAnimeActivity && Presence.available) Presence.at(playingNow, position, duration) }
    onEpisodeTagChanged: Qt.callLater(tellPresence)
    onEpisodeNameChanged: Qt.callLater(tellPresence)
    onDurationChanged: presenceTime()
    // (A jump to another place; Presence leaves out what changes nothing.)
    Timer { interval: 5000; repeat: true; running: watch.playingNow && Presence.connected; onTriggered: watch.presenceTime() }

    // The screen stays on while the episode plays: SCANCORE's player says
    // so, a web player while its ticks keep coming and it is not paused.
    property bool webPlaying: false
    // (SCANCORE's own player says so itself.)
    onWebPlayingChanged: if (webPlaying && !nativeStream && !AudioPlayer.device) AudioPlayer.pause()
    readonly property bool keepScreenOn: !casting && (Qt.application.state === Qt.ApplicationActive || floating)
        && (player.item && player.item.playing !== undefined ? player.item.playing : webPlaying)
    onKeepScreenOnChanged: App.keepAwake("watch", keepScreenOn)
    Timer { id: webTick; interval: 5000; onTriggered: watch.webPlaying = false }

    Component.onCompleted: {
        noteUp = tvNote
        // A TV watches in full screen: the top bar hides while the video
        // plays and comes back with the remote (Back leaves in one press).
        if (App.tv) {
            if (!fullScreen) Window.window.showFullScreen()
            Qt.callLater(remoteToVideo)
        }
        load(index)
        if (holdShellLayout) Qt.callLater(syncAndroidWindow)
        else if (immersed) Window.window.showFullScreen()
        wake()
        if (publishAnimeActivity)
            Activity.setMedia("anime", watch.series.id || "")
        Party.watching = knownId
    }
    // However the player is closed (Back, Esc, the arrow), leave full screen.
    Component.onDestruction: {
        if (canFloat) App.setPip(false, false, 0, Qt.rect(0, 0, 0, 0))
        // The last one watched goes too, now that it is not open.
        if (series.id) Downloads.tend(series.id)
        App.tidySoon()
        dropAhead()
        playbackGeneration++
        if (videosTask?.loading) videosTask.cancel()
        if (resolveTask?.loading) resolveTask.cancel()
        for (const task of hosterTasks) if (task?.loading) task.cancel()
        dropSubtitles()
        App.keepAwake("watch", false)
        Activity.setMedia("")
        Presence.clear()
        if (Party.watching === knownId) Party.watching = 0
        saveProgress(true)
        stopPlayerEvent()
        endScrobble()
        if (castDevice && !Cast.music) Cast.stop()
        if (phone && fullScreen) Window.window.showNormal()
        if (phone) App.setOrientation("")
        // The brightness a swipe set was the player's only.
        if (phone) App.setScreenBrightness(-1)
    }

    // Phones: landscape is full screen, by turning the phone or with the
    // full screen buttons (which turn it, even with auto-rotate off).
    onLandscapeChanged: {
        if (floatsWhenLeft) Qt.callLater(tellFloating, false)
        // Held upright again, a wide video leaves full screen, a tall one stays.
        if (landscape) tallFull = tallPicture
    }
    onImmersedChanged: {
        if (!phone || floating) return
        if (holdShellLayout) Qt.callLater(syncAndroidWindow)
        else if (immersed) Window.window.showFullScreen()
        else Window.window.showNormal()
    }

    // A resize can update width and height separately. Don't request another
    // window transition from inside the resize, or after Back popped us.
    function syncAndroidWindow() {
        const win = watch.Window.window
        if (!win || width <= 0 || height <= 0 || floating || StackView.view?.currentItem !== watch) return
        if (immersed === fullScreen) return
        console.info("Player layout", width, height, immersed ? "fullscreen" : "normal")
        if (immersed) win.showFullScreen()
        else win.showNormal()
    }

    function pickServer(stream) {
        if (!stream) return
        pickedHosterTask = null
        pickGrace.stop()
        if (stream.type === "hoster") return loadHoster(stream)
        if (stream.type === "magnet") {
            if (!Anime.openMagnet(stream.torrent.hash))
                Router.toast(qsTranslate("Debrid", "Could not open a torrent app."), "error")
            return
        }
        if (stream.type === "video" || stream.type === "debrid") {
            // A new server goes on from where this one was.
            if (progressReady && position > 5) resumeAt = position
            return playVideo(stream, true)
        }
        currentUrl = stream.url
        App.setSetting("animeServer", stream.quality)
    }

    // What plays first, from the hosters that answered: the audio asked
    // for (Settings → Anime) above all, then the server picked last time,
    // then the picture height asked for (else the tallest), as
    // VideoPrefs.score ranks names. It plays once every hoster answered, or
    // the server picked last time did, or (with no audio asked for) the
    // source marks a video as its preferred one; otherwise a few seconds
    // after the first video turns up.
    function rankVideos(state) {
        return VideoPrefs.rankVideos(state, failedIds, (h, v) => carryScore(h, v), voice, sourceLanguage)
    }
    // The release this title was watched from last: the next episode plays
    // from the same one when the source has it (an add-on's binge group, and
    // its file named for the next episode), else from the same server.
    // Kept two weeks, once a video has played for half a minute.
    property var carry: null
    property bool carrySaved: false
    function loadCarry() {
        const saved = series.id ? Library.seriesSettings(series.id).lastStream : null
        carry = saved && Date.now() - (saved.at || 0) < 14 * 86400000 ? saved : null
        carrySaved = false
    }
    function nextFilename(name, number) {
        return (name || "").replace(/([Ss]\d{1,2}[ ._-]?[Ee])(\d{1,3})/, (m, lead, n) => lead + String(number).padStart(n.length, "0"))
    }
    function carryScore(h, v) {
        if (!carry) return 0
        let s = 0
        if (carry.bingeGroup && v.bingeGroup === carry.bingeGroup) {
            s += 1000
            const want = String(carry.episode) === String(episode.number) ? carry.filename : nextFilename(carry.filename, episode.number)
            if (want && v.filename && v.filename.toLowerCase() === want.toLowerCase()) s += 1000
        }
        if (carry.hoster && (h.name || "") === carry.hoster) s += 400
        return s
    }
    function saveCarry() {
        if (carrySaved || !series.id || App.settings.incognito || !currentId) return
        const playing = streams.find(s => s.id === currentId)
        if (!playing || playing.type !== "video") return
        carrySaved = true
        Library.setSeriesSetting(series.id, "lastStream", { hoster: playing.hoster || "", bingeGroup: playing.video.bingeGroup || "",
                                                            filename: playing.video.filename || "", episode: episode.number ?? "", at: Date.now() })
    }

    // Use the ranked entry directly. The quality chips are a separate QML
    // binding and may still reflect the previous partial response.
    function applyVideos(result, done) {
        videoState = result
        if (currentId || pickedHosterTask || VideoPrefs.pickMyself) return
        const wanted = App.settings.animeHoster || ""
        const h = wanted ? result.hosters.findIndex(x => x.name === wanted) : -1
        if (h >= 0 && result.hosters[h].state === "loading" && !done) return
        const top = rankVideos(result)
        if (!top) {
            if (done) {
                const pending = result.hosters.find(h => h.state === "idle" && !failedIds[h.id])
                if (pending) loadHoster(pending)
            }
            return
        }
        const settled = done || (h >= 0 && top.hoster === wanted) || (top.video.preferred && !VideoPrefs.audio && !voice)
        if (settled) {
            pickGrace.stop()
            playVideo(top)
        } else if (!pickGrace.running)
            pickGrace.start()
    }
    Timer {
        id: pickGrace
        interval: Math.max(1, VideoPrefs.waitSeconds) * 1000
        onTriggered: if (!watch.currentId && !watch.pickedHosterTask) {
            const top = watch.rankVideos(watch.videoState)
            if (top) watch.playVideo(top)
        }
    }

    // The playing server's other videos (its resolutions, usually), for
    // the player's Quality menu.
    readonly property var alternatives: {
        const playing = streams.find(s => s.id === currentId)
        if (!playing || playing.type !== "video") return []
        return streams.filter(s => s.type === "video" && s.hoster === playing.hoster && !failedIds[s.id])
            .map(s => ({ id: s.id, label: s.video.title || s.quality, height: VideoPrefs.heightOf(s.video.title || ""), current: s.id === currentId }))
    }

    // The video plays while the subtitle add-ons are asked about it; what
    // they have joins it as they answer. An add-on's own video is known to
    // them by its address, a show or film from an extension by its ids.
    property var subtitleTask: null
    function dropSubtitles() {
        const task = subtitleTask
        subtitleTask = null
        if (task?.loading) task.cancel()
    }
    readonly property string episodeAddress: videoState?.episodeUrl || (fromOwn ? episode.url || "" : "")
    function askSubtitles() {
        dropSubtitles()
        const byAddress = String(provider.source || "").startsWith("aniyomi:server-")
        const tmdb = Number(showIds.tmdb || (media.match || {}).tmdbId) || 0
        if (!byAddress && (knownId || publishAnimeActivity || !(showIds.imdb || tmdb))) return
        const own = currentVideo.subtitles || [], there = own.map(t => t.url)
        const task = byAddress ? Anime.addonSubtitles(provider.source, episodeAddress, currentVideo)
            : Anime.showSubtitles({ imdb: showIds.imdb || "", tmdb: tmdb, season: film ? 0 : Number(episode.season) || showSeason,
                                    episode: Number(episode.episode) || Number(Router.episodeNumber(episode)) || 1 }, currentVideo)
        const take = (found) => {
            if (watch.subtitleTask !== task || !found.length) return
            watch.currentVideo = Object.assign({}, watch.currentVideo, { subtitles: own.concat(found.filter(t => !there.includes(t.url))) })
        }
        subtitleTask = task
        task.progressed.connect(take)
        task.finished.connect(take)
    }
    // And by hand, in the player's Subtitles menu.
    readonly property string subtitleKey: (series.id || "") + "|" + (episode.key || "")
    SubtitleFinder {
        id: subtitleFinder
        what: ({ title: (watch.media.match || {}).title || watch.series.title || watch.media.title || "",
                 titles: Array.from(watch.media.titles || []).concat(watch.media.title || [], watch.media.romaji || []),
                 film: watch.film, season: Number(watch.episode.season) || watch.showSeason, year: Number(watch.media.year) || 0,
                 episode: watch.knownId ? watch.knownNumber : Number(watch.episode.episode) || Number(Router.episodeNumber(watch.episode)) || 1,
                 anilistId: watch.knownId, externalIds: watch.showIds, tmdb: Number(watch.showIds.tmdb || (watch.media.match || {}).tmdbId) || 0,
                 now: watch.provider.source || "" })
        more: () => ({ video: watch.currentVideo, beside: watch.besideSubtitles() })
        onChanged: if (panel.opened) watch.fillPanel()
        onKept: (file) => VideoPrefs.ownSubtitles = Object.assign({}, VideoPrefs.ownSubtitles, { [watch.subtitleKey]: file })
    }
    // What this episode's other servers bring that this one does not.
    function besideSubtitles() {
        const there = (currentVideo.subtitles || []).map(t => t.url), out = []
        for (const s of streams)
            for (const t of s.video.subtitles || [])
                if (t.url && !there.includes(t.url)) {
                    there.push(t.url)
                    out.push({ url: t.url, lang: t.lang || "", from: s.hoster || provider.sourceLabel || "", headers: s.video.headers || {} })
                }
        return out
    }
    function playVideo(stream, manual = false) {
        if (!stream || (stream.torrent && (!manual || stream.type !== "debrid"))) return
        const debrid = stream.type === "debrid"
        dropSubtitles()
        const previous = resolveTask
        resolveTask = null
        if (previous?.loading) previous.cancel()
        if (stream.id !== currentId) resetSamples()
        currentId = stream.id
        playError = ""
        heldOffline = false
        // Jellyfin: where the server says the episode was left (in another
        // of its apps, say), unless it already plays here.
        if (position <= 5 && !refreshedStream && (stream.video.resume || 0) > 5) resumeAt = stream.video.resume
        if (!debrid) App.setSetting("animeHoster", stream.hoster || "")
        // Only the video that plays asks for its final address.
        if (stream.video.initialized === false || !stream.url) {
            currentUrl = ""
            const task = debrid ? Anime.torBoxVideo(stream.torrent) : Anime.resolveVideo(provider.source, stream.id)
            resolveTask = task
            task.finished.connect((v) => {
                if (watch.resolveTask !== task) return
                if (!v.url) { watch.videoFailed(qsTr("Empty video address"), 0, "source"); return }
                watch.currentVideo = v
                watch.askSubtitles()
                watch.currentUrl = v.url
            })
            task.failed.connect((error) => {
                if (task.status === 499 || watch.resolveTask !== task) return
                if (debrid) {
                    watch.currentId = ""
                    watch.playError = error
                } else watch.videoFailed(error, task.status)
            })
        } else {
            resolveTask = null
            currentVideo = stream.video
            askSubtitles()
            currentUrl = stream.url
        }
    }

    // A player can stall before reporting a duration or an error. Give the
    // next candidate a chance while the app is still actively watching.
    Timer {
        interval: 30000
        running: watch.nativeStream && !!watch.currentUrl && !watch.offline && !watch.casting
                 && !watch.clockMoving && !watch.ended && !player.item?.player?.paused
                 && Qt.application.state === Qt.ApplicationActive
        onTriggered: watch.videoFailed(watch.started ? qsTr("The stream did not start.") : qsTr("The video's server does not answer."), 0, "source")
    }

    // A hoster that only lists its videos when asked.
    function loadHoster(stream) {
        const generation = playbackGeneration
        const task = Anime.hosterVideos(provider.source, stream.id)
        pickedHosterTask = task
        hosterTasks = hosterTasks.concat([task])
        task.finished.connect((videos) => {
            if (watch.playbackGeneration !== generation || !watch.videoState) return
            const state = Object.assign({}, watch.videoState)
            state.hosters = state.hosters.map(h => h.id === stream.id ? Object.assign({}, h, { state: "ready", videos: videos }) : h)
            watch.videoState = state
            if (watch.pickedHosterTask !== task) return
            watch.pickedHosterTask = null
            const first = watch.rankVideos({ hosters: [{ state: "ready", name: stream.name || stream.hoster, videos: videos }] })
            if (first) {
                if (watch.position > 5) watch.resumeAt = watch.position
                watch.playVideo(first)
            } else {
                watch.applyVideos(state, !watch.videosTask || !watch.videosTask.loading)
            }
        })
        task.failed.connect((error) => {
            if (watch.playbackGeneration !== generation || watch.pickedHosterTask !== task) return
            watch.pickedHosterTask = null
            watch.failedIds = Object.assign({}, watch.failedIds, { [stream.id]: true })
            Router.toast(error, "error")
            if (watch.videoState)
                watch.applyVideos(watch.videoState, !watch.videosTask || !watch.videosTask.loading)
        })
    }

    // The video would not play: the next one does, if there is one. After
    // the extension host restarted, the episode's videos are asked again.
    // `fault`: whose it is (MpvPlayer.fault).
    function videoFailed(message, status, fault) {
        const played = progressReady && position > 5
        if (played) resumeAt = position
        resetSamples()
        // No other server would do better.
        if (!offline && App.offline()) {
            currentUrl = ""
            playError = qsTr("There is no internet connection. The video goes on once there is.")
            heldOffline = true
            return
        }
        // A handle can expire after a host restart, or a signed URL during
        // playback. Refresh at most once per episode before trying alternatives.
        if (!offline && provider.source && !refreshedStream &&
                (status === 410 || status === 403 || status === 401 || (played && currentUrl))) {
            Router.toast(qsTr("Refreshing the stream…"), "info")
            return load(index, true)
        }
        const failed = Object.assign({}, failedIds)
        failed[currentId] = true
        failedIds = failed
        const tried = streams.find(s => s.id === currentId)
        failures = failures.concat([{ name: tried ? tried.quality : "", reason: message }])
        // The next best by the same ranking, else any video left.
        const ranked = rankVideos(videoState)
        const next = ranked || streams.find(s => s.type === "hoster" && !failedIds[s.id])
        currentId = ""
        currentUrl = ""
        if (next) {
            Router.toast(qsTr("Trying another server: ") + message, "info")
            if (next.type === "hoster") loadHoster(next)
            else playVideo(next)
            return
        }
        const said = failures.filter(f => f.name)
        playError = said.length < 2 ? message
            : qsTr("None of its servers played it:") + "\n" + said.slice(-4).map(f => f.name + ": " + f.reason).join("\n")
        if (fault === "source" && !offline) Anime.playbackTold(provider.source || "", message)
    }
    Timer {
        interval: 2000
        repeat: true
        running: watch.heldOffline
        onTriggered: {
            if (App.offline()) return
            watch.heldOffline = false
            const stream = watch.streams.find(s => s.id === watch.currentId)
            if (stream && stream.torrent) {
                // Leave a fresh account request to the user.
                watch.currentId = ""
                watch.playError = qsTranslate("Debrid", "Try again later.")
            } else if (stream) watch.playVideo(stream)
            else watch.load(watch.index, true)
        }
    }
    // It plays: its source works.
    onProgressReadyChanged: if (progressReady && nativeStream && !offline && !casting) Anime.playbackTold(provider.source || "", "")

    // This episode for watching offline: the video playing now (the source
    // is asked again if its address has expired by then).
    readonly property var downloads: { App.dependOn(Downloads.revision); return series.id ? Downloads.states(series.id) : ({}) }
    readonly property var downloadJob: downloads[episode.key] || null
    readonly property bool canDownload: nativeStream && !stream?.torrent && !offline && !!provider.source && provider.source !== "aniyomi:local" && Anime.nativePlayerAvailable
    // An episode marked by hand, in the lists here.
    function mark(ep, on) { Library.markUnits(series, [ep], on) }
    function downloadEpisode() {
        Downloads.enqueue(series, [{ key: episode.key, title: episode.title, url: episode.url || "",
            download: Object.assign({ source: provider.source, video: currentVideo, played: episodeAddress, image: episode.image || "" },
                                    fromOwn ? { episodeUrl: episode.url } : { animeUrl: provider.url, number: numberOn(episode) },
                                    { audio: voice || VideoPrefs.audio }) }])
        Router.toast(qsTr("Downloading episode %1").arg(episode.number), "info")
    }

    // Other players (mpv, VLC, IINA; on Android the chooser of player apps).
    readonly property var outsidePlayers: Anime.externalPlayers()
    readonly property bool canOpenOutside: nativeStream && outsidePlayers.length > 0 && currentUrl.length > 0
                                           && !(offline && App.platform === "android")
    function openOutside(p) {
        const video = Object.assign({}, currentVideo, { url: currentUrl })
        if (Anime.openExternally(p.id, video, [series.title, episodeLine].filter(Boolean).join(" · "), position)) {
            saveProgress(true)
            if (player.item && player.item.player) player.item.player.paused = true
            // The stream reaches the other player through SCANCORE.
            if (Anime.relayedExternally(video))
                Router.toast(qsTr("Keep SCANCORE open while it plays there: the video comes through it."), "info")
        } else
            Router.toast(qsTr("Could not open it there."), "error")
    }
    function pickOutside(anchor) {
        if (outsidePlayers.length === 1) return openOutside(outsidePlayers[0])
        moreMenu.openAt(anchor, 0, anchor.height, outsidePlayers.map(p => ({ text: p.name, icon: "external-link", run: () => openOutside(p) })))
    }
    // Watch parties (Party): the host's player goes out on every tick and
    // its changes; someone playing along follows it (episode, position, and
    // with SCANCORE's player, play and pause).
    readonly property var partyAnime: ({ anilistId: knownId, title: (media.match || {}).title || series.title || media.title || "",
                                         cover: series.cover || media.cover || "", episode: knownNumber || 1 })
    readonly property bool playingNow: casting ? Cast.state === "playing" : nativeStream ? !!player.item && player.item.playing === true : webPlaying
    readonly property bool following: Party.active && !Party.hosting && !!Party.state.anime && knownId > 0 && Party.state.anime.anilistId === knownId
    function reportParty() {
        if (Party.hosting && knownId)
            Party.report(partyAnime, knownNumber, playingNow, position)
    }
    onPlayingNowChanged: { reportParty(); presenceTime() }
    function followParty() {
        if (!following) return
        const s = Party.state
        const i = episodes.findIndex(e => media.anilistId ? Number(e.number) === Number(s.episode)
            : (e.anilistId || knownId) === knownId && Number(e.entryNumber ?? e.number) === Number(s.episode))
        if (i >= 0 && i !== index) {
            load(i)
            return
        }
        // Once the video is there (followParty again when it says how long it is).
        if (!player.item || duration <= 0 || casting) return
        const target = Math.min(Party.hostPosition(), duration - 1)
        if (Math.abs(target - position) > 2.5) player.seek(target)
        if (nativeStream && player.item.setPlaying) player.item.setPlaying(s.playing === true)
    }
    Connections {
        target: Party
        function onStateReceived() { watch.followParty() }
        function onMessageReceived(name, text) { if (!partyPanel.opened) Router.toast(name + ": " + text, "info") }
        function onEnded() { Router.toast(Party.error || qsTr("The party is over."), "info") }
    }
    PartyPanel { id: partyPanel; anime: watch.partyAnime }

    // Phones: what does not fit on the bar.
    function moreItems() {
        const items = []
        if (!App.settings.incognito)
            for (const d of Live.devices)
                items.push({ text: qsTr("Continue on %1").arg(d.name), icon: (d.platform === "android" || d.platform === "ios") ? "smartphone" : "monitor", run: () => {
                    saveProgress(true)
                    if (Live.handoff(d.id, series.id || "")) Router.toast(qsTr("Sent to %1").arg(d.name), "success")
                    else Router.toast(qsTr("Nothing to send yet: read or watch a little first."), "info")
                } })
        if (canDownload)
            items.push({ text: downloadJob ? qsTr("Downloading…") : qsTr("Download this episode"), icon: "download",
                         enabled: !downloadJob && currentUrl.length > 0, run: downloadEpisode })
        if (nativeStream && (currentUrl.length > 0 || casting))
            items.push(casting ? { text: qsTr("Stop casting"), icon: "cast", run: stopCasting }
                               : { text: qsTr("Cast to a TV"), icon: "cast", run: () => castPicker.open() })
        if (canOpenOutside)
            for (const p of outsidePlayers)
                items.push({ text: p.id === "android" || outsidePlayers.length === 1 ? qsTr("Open in another app") : p.name,
                             icon: "external-link", run: () => openOutside(p) })
        if (canFloat)
            items.push({ text: qsTr("Picture in picture"), icon: "picture-in-picture", run: () => tellFloating(true) })
        else if (!App.mobile && nativeStream && player.item?.togglePictureInPicture)
            items.push({ text: player.item.pictureInPicture ? qsTr("Return video to player") : qsTr("Picture in picture"),
                         icon: "minimize", run: () => player.item.togglePictureInPicture() })
        if (talks)
            items.push({ text: Party.active ? qsTr("Watch party (%1)").arg(Party.code) : qsTr("Watch together"), icon: "users", run: () => partyPanel.open() })
        if (talks)
            items.push({ text: qsTr("Comments"), icon: "message-circle", run: () => openComments() })
        return items
    }
    ActionMenu { id: moreMenu }

    // Casting: the TV plays (through Cast) and this page follows it, saving
    // progress; another episode goes to the same TV.
    property string castDevice: ""
    readonly property bool casting: castDevice !== "" && Cast.active && !Cast.music
    function castTo(device) {
        // A song playing here would go on beside it.
        if (!AudioPlayer.device) AudioPlayer.pause()
        castDevice = device.id
        castCurrent()
    }
    function pressCast() { if (casting) stopCasting(); else castPicker.open() }
    function openParty() { partyPanel.open() }
    // There is something to say of what is known beyond its source.
    readonly property bool talks: knownId > 0
    // Under the video, beside it, or over it where there is no such room.
    readonly property bool wide: !phone && !App.tv && width >= 900
    function openComments() {
        if (upright && phoneList.item) return phoneList.item.openTab("talk", true)
        if (!wide) return comments.open()
        beside("talk")
    }
    function openEpisodes() {
        if (upright) return
        if (!wide) return openPanel("episodes")
        beside("episodes")
    }
    // The list beside the video on this tab, or away when it shows it.
    function beside(tab) {
        const there = sideShown, same = there && !!sideList.item && (sideList.item.shown === "talk") === (tab === "talk")
        showSide(!same)
        if (!same) Qt.callLater(() => { if (sideList.item) sideList.item.openTab(tab, there) })
    }
    function castCurrent() {
        if (!castDevice || !currentUrl) return
        Cast.play(castDevice, Object.assign({}, currentVideo, { url: currentUrl,
                  subtitleChoice: (player.item && player.item.player && player.item.player.subtitleChoice) || App.settings.subtitleChoice || "" }),
                  [series.title, episodeLine].filter(Boolean).join(" · "), series.cover || media.cover || "",
                  position > 5 ? position : resumeAt)
    }
    onCurrentUrlChanged: {
        resetSamples()
        undoSkip.stop()
        if (castDevice && currentUrl) { if (subtitleTask?.loading) castSoon.start(); else castCurrent() }
        if (panel.opened) fillPanel()
    }
    // (A TV gets the subtitles together with the video.)
    Timer {
        id: castSoon
        property int waited: 0
        interval: 250
        repeat: true
        onRunningChanged: waited = 0
        onTriggered: if (++waited >= 20 || !watch.subtitleTask?.loading) { stop(); watch.castCurrent() }
    }
    function stopCasting() {
        // This device goes on from where the TV was.
        if (Cast.position > 5) resumeAt = Cast.position
        castDevice = ""
        Cast.stop()
    }
    Connections {
        target: Cast
        function onPositionChanged() {
            if (!watch.casting) return
            watch.sample(Cast.position, Cast.duration, "Playing")
            watch.position = Cast.position
            if (Cast.duration > 0) watch.duration = Cast.duration
            watch.saveProgress(false)
        }
        function onStateChanged() {
            // Songs play there now: the episode is back here, waiting.
            if (watch.castDevice && Cast.music) { Router.holdPlayback = true; watch.castDevice = ""; return }
            if (watch.castDevice && Cast.state === "error" && Cast.error)
                Router.toast(Cast.error, "error")
            if (!watch.casting || Cast.state !== "ended") return
            watch.position = watch.duration
            watch.saveProgress(true)
            if (App.settings.autoNext !== false) watch.goNext()
        }
    }
    CastPicker {
        id: castPicker
        link: watch.knownId > 0 ? "scancore://anime/" + watch.knownId : ""
        onPicked: (device) => watch.castTo(device)
    }

    function isCurrent(stream) {
        return (stream.type === "video" || stream.torrent) ? currentId === stream.id : stream.type !== "hoster" && currentUrl === stream.url
    }

    WatchFromDialog {
        id: watchFrom
        onChosen: (picked) => {
            if (!picked.source) return
            if (watch.fromSource && watch.series.id) Library.setSeriesSetting(watch.series.id, "dubFrom", null)
            watch.provider = picked
            watch.load(watch.index)
        }
    }
    Connections {
        target: watch.videosTask
        function onProgressed(partial) { watch.applyVideos(partial, false) }
        function onFinished(result) { watch.applyVideos(result, true) }
    }

    // Add-ons the reader lets hear it: started, paused, stopped.
    property bool eventPlaying: false
    property string eventEpisode: ""
    property string eventSource: ""
    function sendPlayerEvent(playing) {
        const source = provider.source || ""
        const url = (videoState && videoState.episodeUrl) || episode.url || ""
        if (!source.startsWith("aniyomi:server-") || !url) return
        if (eventEpisode !== url) {
            stopPlayerEvent()
            eventEpisode = url
            eventSource = source
        }
        if (playing === eventPlaying) return
        eventPlaying = playing
        Anime.playerEvent(source, url, playing ? "start" : "pause", position, duration)
    }
    function stopPlayerEvent() {
        if (eventEpisode && eventPlaying) Anime.playerEvent(eventSource, eventEpisode, "stop", position, duration)
        eventEpisode = ""
        eventPlaying = false
    }

    // Simkl hears started, paused and stopped (Trackers.scrobble).
    property string scrobbled: ""
    property int scrobbledNumber: 0
    property bool scrobblePlaying: false
    property real scrobblePercent: 0
    property string scrobbleEnded: ""
    function scrobble(status) {
        if (App.settings.incognito || !series.id || !episode.key || duration <= 0) return
        if (status === "Ended" && scrobbleEnded === episode.key) return
        if (scrobbled !== episode.key) {
            endScrobble()
            scrobbled = episode.key
            scrobbledNumber = Number(episode.number) || 1
        }
        scrobblePercent = Math.min(100, position / duration * 100)
        if (status === "Ended") { endScrobble(); return }
        const playing = status !== "Paused"
        if (playing === scrobblePlaying) return
        scrobblePlaying = playing
        Trackers.scrobble(series.id, playing ? "start" : "pause", scrobblePercent, scrobbledNumber)
    }
    function endScrobble() {
        if (scrobbled && (scrobblePlaying || scrobblePercent >= 80))
            Trackers.scrobble(series.id, "stop", scrobblePercent >= 99 ? 100 : scrobblePercent, scrobbledNumber)
        scrobbleEnded = scrobbled
        scrobbled = ""
        scrobblePlaying = false
        scrobblePercent = 0
    }

    // A duration or an initial seek alone is not proof that a source plays.
    property real lastSample: -1
    property bool progressReady: false
    property bool clockMoving: false
    property bool explicitSeek: false
    function resetSamples() {
        lastSample = -1
        clockMoving = false
        progressReady = false
        explicitSeek = false
        lastSaved = 0
    }
    function sample(seconds, total, status) {
        if (!isFinite(seconds) || seconds < 0) return false
        const advanced = lastSample >= 0 && seconds > lastSample && seconds - lastSample <= 5
        lastSample = seconds
        if (advanced && status === "Playing") clockMoving = true
        if (total <= 0 || !isFinite(total)) return false
        const resuming = resumeAt > 5 && resumeAt < total - 30
        if (VideoPrefs.confirmedSample(advanced, status, resuming ? resumeAt : 0, seconds, explicitSeek))
            progressReady = true
        explicitSeek = false
        return progressReady
    }
    property real lastSaved: 0
    function saveProgress(force) {
        if (!progressReady || !series.id || !episode.key || duration <= 0) return
        if (!force && Date.now() - lastSaved < 5000) return
        lastSaved = Date.now()
        const percent = Math.min(1, position / duration)
        const what = { key: episode.key, title: episode.title, number: String(episode.number) }
        const at = { type: "video", seconds: position, duration: duration }
        if (force || watched()) Library.recordProgress(series, what, at, percent, watched())
        else Library.keepPlace(series, what, at, percent)
    }

    function askSkips() {
        if (skipTask || duration <= 0) return
        if (knownId && (media.anilistId || !showIds.imdb))
            skipTask = Anime.skipTimes(knownId, film ? 1 : knownNumber, Math.round(duration))
        else if (showIds.imdb)
            skipTask = Anime.showSkipTimes(showIds.imdb, film ? 0 : Number(episode.season) || showSeason, Number(Router.episodeNumber(episode)) || 1)
    }
    function onPlayerTime(seconds, total, status) {
        // Web players say how they are doing with every tick.
        webPlaying = status !== "Paused" && status !== "Ended"
        webTick.restart()
        if (casting || !currentUrl || !isFinite(seconds) || seconds < 0) return
        if (total > 0 && duration === 0) {
            if (following) Qt.callLater(followParty)
            duration = total
            askSkips()
            // SCANCORE's player starts there by itself; web players are told.
            if (resumeAt > 5 && resumeAt < total - 30 && (nativeStream || seconds < resumeAt - 5)) {
                if (!nativeStream) player.seek(resumeAt)
                Router.toast(qsTr("Resumed at ") + formatTime(resumeAt))
            }
        }
        if (total > 0) duration = total
        // Moving forward: the episode is playing, which counts as watching
        // time on the Activity page.
        if (publishAnimeActivity && seconds > position && seconds - position < 5) Activity.playing()
        const jumped = Math.abs(seconds - position) > 4
        if (undoSkip.running && jumped && Math.abs(seconds - afterSkip) > 3) undoSkip.stop()
        position = seconds
        if (!sample(seconds, duration, status)) {
            // An initial seek into an intro still expresses intent, even
            // though this single tick must not overwrite saved progress.
            if (jumped && skipsItself(activeSkip))
                consumed = Object.assign({}, consumed, { [activeSkip.id]: true })
            return
        }
        // Gone back from its end: it ends again later.
        if (ended && status === "Playing" && total > 0 && seconds < total - 5 && !nextCountdown.running && !askContinue) ended = askScore = false
        if (status === "Playing") prepareNext()
        if (seconds > 30 && !carrySaved) saveCarry()
        saveProgress(false)
        sendPlayerEvent(status !== "Paused" && status !== "Ended")
        scrobble(status)
        reportParty()
        if (skipsItself(activeSkip)) {
            // A manual seek or resume inside a marker is an explicit request to stay.
            const segment = activeSkip
            consumed = Object.assign({}, consumed, { [segment.id]: true })
            if (!jumped && !manualSeek.running && !undoSkip.running && seconds - segment.start <= 3 && status !== "Paused")
                skipTo(segment.end)
        }
        if ((status === "Ended" || (total > 0 && seconds >= total - 1)) && !ended) {
            ended = true
            saveProgress(true)
            stopPlayerEvent()
            if (sleepMinutes < 0) {
                setSleep(0)
                Router.toast(qsTr("Stopped by the sleep timer"), "info")
            } else if (App.settings.autoNext !== false && hasNext) {
                if (autoPlays >= 3) askContinue = true
                else nextCountdown.start()
                wake()
            } else if (scoreWanted()) {
                askScore = true
                wake()
            }
        }
    }

    function formatTime(s) {
        s = Math.floor(s)
        const m = Math.floor(s / 60)
        return m + ":" + String(s % 60).padStart(2, "0")
    }

    function toggleFullScreen() {
        if (!phone) {
            if (fullScreen) Window.window.showNormal()
            else Window.window.showFullScreen()
        } else if (immersed) {
            tallFull = false
            if (landscape) turnTo("portrait")
        } else if (tallPicture) {
            tallFull = true
        } else {
            turnTo("landscape")
        }
    }
    function turnTo(way) {
        if (holdShellLayout) console.info("Player rotation requested", way)
        const wide = way === "landscape"
        turned.stop()
        if (!App.setOrientation(way)) tallFull = tallFull || wide
        else if (wide) turned.restart()
    }
    // The other way up, full screen all along.
    function turnScreen() {
        if (landscape) tallFull = true
        turnTo(landscape ? "portrait" : "landscape")
    }
    // Some screens stay as they are held (large ones, from Android 16): full
    // screen that way, then.
    Timer { id: turned; interval: 900; onTriggered: if (!watch.immersed) watch.tallFull = true }

    // The sleep timer: pauses after so many minutes, or (-1) stops at the
    // end of the episode.
    property int sleepMinutes: 0
    property double sleepAt: 0
    function setSleep(minutes) {
        sleepMinutes = minutes
        sleepAt = minutes > 0 ? Date.now() + minutes * 60000 : 0
        if (minutes > 0) sleepTimer.restart()
        else sleepTimer.stop()
    }
    Timer {
        id: sleepTimer
        interval: Math.max(1, watch.sleepMinutes) * 60000
        onTriggered: {
            watch.setSleep(0)
            watch.cancelNext()
            if (!watch.playing) return
            player.item.setPlaying(false)
            Router.toast(qsTr("Paused by the sleep timer"), "info")
        }
    }

    // Episodes played on by themselves in a row; after three, the next
    // waits for "Still watching?".
    property int autoPlays: 0
    property bool askContinue: false
    readonly property bool nextOffered: nextCountdown.running || askContinue
    readonly property string nextLabel: askContinue ? qsTr("Play next") : qsTr("Next in ") + Math.ceil(nextCountdown.remaining) + "s"
    function cancelNext() { nextCountdown.stop(); askContinue = false }
    // The end of a film, or of a show with no more to come: a score for it,
    // asked once (Settings → Shows).
    property bool askScore: false
    readonly property bool complete: {
        // (Not every clip of one's own that nobody knows.)
        if (media.source === "aniyomi:local" && !knownId) return false
        if (film) return true
        if (Router.isOver(media) || Router.isOver(series)) return true
        const all = Number((media.match || {}).episodes) || 0
        return all > 0 && knownNumber >= all
    }
    function scoreWanted() {
        if (hasNext || !series.id || !complete || App.settings.playerAskScore === false || App.settings.incognito) return false
        const own = Library.seriesSettings(series.id)
        return !own.score && !own.scoreAsked
    }
    function giveScore(score) {
        askScore = false
        Router.scored(Object.assign({}, series, { media: "anime" }), score)
    }
    function dropScore() {
        askScore = false
        Library.setSeriesSetting(series.id, "scoreAsked", true)
    }
    // What is left of the countdown, 1 to 0 (the TV's Next episode fills).
    readonly property real nextSeconds: nextCountdown.length
    readonly property real nextLeft: nextCountdown.running ? Math.max(0, nextCountdown.remaining / nextCountdown.length) : 0
    function wake() {
        idle = false
        idleTimer.restart()
    }

    function exit() {
        saveProgress(true)
        if (fullScreen) Window.window.showNormal()
        Router.leave(watch)
    }

    // Android's Back: the panel closes (or the web player's own menu), then
    // full screen ends, then the player closes (Main asks before popping the
    // page). A TV skips the middle step: it is always on its side and cannot
    // turn to portrait, so Back only ever tried to and the player could not
    // be left.
    function handleBack() {
        if (controlsLocked) { unlockHint.restart(); return true }
        if (panel.back() || comments.visible && (comments.close(), true)) return true
        // The TV's controls: a scrub, a menu, the controls themselves.
        if (tvControls.item && tvControls.item.back()) return true
        if (tvNote && tvNoteFace.item && tvNoteFace.item.back()) return true
        // The site's own menu (quality, subtitles) in the web player.
        if (systemView && App.closeWebPlayerMenu()) return true
        if (immersed && !App.tv) {
            toggleFullScreen()
            return true
        }
        if (fullScreen && !App.tv) {
            Window.window.showNormal()
            return true
        }
        // A TV: Back on a control returns to the video first; leaving ends
        // the full screen it watched in.
        if (remoteOnControl && !tvNote) {
            remoteToVideo()
            return true
        }
        if (App.tv && fullScreen) Window.window.showNormal()
        saveProgress(true)
        return false
    }

    // A tap on the video (phones): the controls show, or hide again.
    function toggleChrome() {
        if (chromeShown && !idle) {
            idleTimer.stop()
            idle = true
        } else {
            wake()
        }
    }

    // The settings panel: the player's own settings, the server and the
    // episodes, then the page's actions.
    function openPanel(section, from) {
        fillPanel()
        panel.open(section, from)
        wake()
    }
    // What the panel lists; again while it is open when the episode or its
    // video changes (auto-next, a new server), so it never shows the last one.
    onIndexChanged: if (panel.opened) fillPanel()
    function introSection() {
        if (casting || following || skips.length || !(duration > 0) || !series.id || film) return null
        const seconds = manualIntro || Number(Library.seriesSettings(series.id).introJump) || 90
        return { key: "intro", icon: "skip-forward", label: qsTr("Intro jump"), value: seconds + " s",
            look: "chips", choices: [30, 60, 85, 90, 95, 120].map(n => ({ label: n + " s", selected: n === seconds, pick: () => {
                manualIntro = n
                if (!App.settings.incognito) Library.setSeriesSetting(series.id, "introJump", n)
            } })) }
    }
    function sleepSection() {
        if (!nativeStream || casting || !(duration > 0)) return null
        const left = Math.max(1, Math.ceil((sleepAt - Date.now()) / 60000))
        return { key: "sleep", icon: "moon", label: qsTr("Sleep timer"), look: "chips",
                 value: sleepMinutes < 0 ? qsTr("End of the episode") : sleepMinutes > 0 ? qsTr("%1 min left").arg(left) : qsTr("Off"),
                 choices: [0, -1, 15, 30, 45, 60, 90].filter(n => n !== -1 || !film).map(n => ({
                     label: n < 0 ? qsTr("End of the episode") : n ? qsTr("%1 minutes").arg(n) : qsTr("Off"), selected: n === sleepMinutes, pick: () => setSleep(n) })) }
    }
    // Where it plays from: [{label, choices}], its sources and servers.
    function placeGroups() {
        const from = []
        if (offline) return from
        if (sourceChips.length > 0)
            from.push({ key: "source", label: qsTr("Source"), choices: sourceChips.filter(c => c.key !== "more").map(c => {
                const on = c.key === (provider.source || "")
                return { label: c.label, detail: on ? qsTr("Playing") : "", selected: on, pick: () => pickSource(c.key) }
            }).concat([{ label: qsTr("All sources"), detail: String(Anime.sources().filter(s => s.enabled).length), pick: () => watchFrom.start(media, false) }]) })
        if (streams.length > 1 || hasTransfers)
            from.push({ key: "server", label: qsTr("Server"), choices: streams.map(s => ({ label: serverName(s), detail: serverDetail(s), selected: isCurrent(s), pick: () => pickServer(s) })) })
        return from
    }
    // The same for the TV's own controls, each a line of its list.
    function playSections() {
        return placeGroups().map(g => ({ key: g.key, icon: "server", label: g.label, value: (g.choices.find(c => c.selected) || {}).label || "", choices: g.choices }))
            .concat([introSection(), markSection(), sleepSection()]).filter(Boolean)
    }
    function fillPanel() {
        const sections = nativeStream && player.item && player.item.settingsSections ? player.item.settingsSections() : []
        const intro = introSection(), sleep = sleepSection(), marked = markSection()
        if (intro) sections.push(intro)
        if (marked) sections.push(marked)
        const from = placeGroups()
        if (from.length > 0)
            sections.push({ key: "from", icon: "server", label: qsTr("Playing from"), value: [placeName, placeDetail].filter(Boolean).join(" · "), groups: from, choices: [] })
        if (episodes.length > 1)
            sections.push({ key: "episodes", icon: "list", label: qsTr("Episodes"), value: qsTr("Episode ") + numberOf(episode),
                            choices: episodes.map((e, i) => ({ label: qsTr("Episode ") + numberOf(e), detail: [Router.episodeName(e), e.filler ? qsTr("Filler") : ""].filter(Boolean).join(" · "),
                                                               selected: i === index, pick: () => load(i) })) })
        if (sleep) sections.push(sleep)
        const actions = []
        if (nativeStream && player.item && Math.abs((player.item.speedNow || 1) - 1) > 0.01 && player.item.pickSpeed)
            actions.push({ icon: "gauge", label: qsTr("Reset playback rate to 1.0×"), run: () => player.item.pickSpeed(1) })
        if (sections.some(s => s.key === "intro")) {
            const jump = manualIntro || Number(Library.seriesSettings(series.id).introJump) || 90
            if (position + jump < duration)
                actions.push({ icon: "skip-forward", label: qsTr("Jump ahead %1 s").arg(jump), run: () => skipTo(position + jump) })
        }
        if (nativeStream && !casting && !App.tv && duration > 0 && player.item?.savePicture)
            actions.push({ icon: "camera", label: qsTr("Save this picture"), run: () => player.item.savePicture() })
        if (canLock && upright)
            actions.push({ icon: "lock", label: qsTr("Lock controls"), run: () => controlsLocked = true })
        // (What the controls show already is not said twice.)
        const shown = upright ? ["cast", "download", "users", "message-circle"] : !whole ? [] : phone ? ["cast", "message-circle"] : ["cast", "download", "users", "message-circle", "minimize"]
        if (whole && Router.windows && !(Window.window && Window.window.isPageWindow === true))
            actions.push({ icon: "columns-2", label: qsTr("Open in a new window"), run: () => {
                saveProgress(true)
                Router.openWindow("pages/WatchPage.qml", { media: media, episodes: episodes, index: index })
                Router.leave(watch)
            } })
        for (const item of moreItems().filter(i => !shown.includes(i.icon)))
            actions.push({ icon: item.icon, label: item.text, enabled: item.enabled, run: item.run })
        panel.sections = sections
        panel.actions = actions
    }

    function leave() {
        if (fullScreen && !App.tv) Window.window.showNormal()
        else exit()
    }

    // Watched: most of it, or into the credits (the last two minutes, or the
    // ending's skip time). Moving on to the next episode past 70% counts too.
    property bool movedOn: false
    function watched() {
        if (duration <= 0) return false
        const percent = position / duration
        const ending = skips.find(s => s.type === "ed" || s.type === "mixed-ed")
        return percent >= 0.85 || (duration > 600 && duration - position <= 120) || (ending && position >= ending.start - 2)
            || (movedOn && percent >= 0.7)
    }
    function nextEpisode() {
        if (!hasNext) return
        nextCountdown.stop()
        askContinue = false
        autoPlays = 0
        movedOn = true
        saveProgress(true)
        movedOn = false
        goNext()
    }

    // The embedded browser takes keyboard focus once the video is clicked and
    // keeps keys from reaching this page, so desktop keys are shortcuts. A
    // system web view keeps them from Qt altogether; its page passes them on.
    function pageKey(press) {
        autoPlays = 0
        if (press.key === "Escape") leave()
        else if (Keymap.matchesWeb("player.next", press)) nextEpisode()
        else if (Keymap.matchesWeb("player.prev", press) && hasPrev) load(prevAt)
    }
    function keyHint(action) {
        const keys = Keymap.labels(action)
        return keys.length ? " (" + keys[0] + ")" : ""
    }
    // A TV's remote. On the video (no control focused): Select or the
    // remote's play/pause button plays or pauses, left and right jump 10
    // seconds, up and down move to the controls (up: the top bar; down: the
    // player's bar, else the top). On a control the D-pad moves between
    // them and Back returns to the video; so does the controls hiding.
    readonly property bool remoteOnControl: App.tv && !!Window.activeFocusItem && !!Router.shell
        && Window.activeFocusItem !== watch && Router.shell.isStop(Window.activeFocusItem)
    readonly property bool remoteOnVideo: App.tv && watch.visible && !remoteOnControl && !panel.opened && !!player.item && !tvOwn
    function remoteToVideo() { const face = tvNote ? tvNoteFace.item : tvControls.item; if (face) face.takeFocus(); else watch.forceActiveFocus() }
    function remotePause() { if (player.item && player.item.togglePause) player.item.togglePause(); wake(); if (tvControls.item) tvControls.item.wake() }
    function remoteSeek(seconds) { if (player.item && player.item.seekBy) player.item.seekBy(seconds); wake(); if (tvControls.item) tvControls.item.wake() }
    // Up or down off the video. A system web view on Windows (WebView2) can
    // hold the keyboard (the window has no focused item then): the app
    // window takes it back first, and the control gets the focus a moment
    // later. (Android TV's web view never takes it: WebPlayer.java.)
    function remoteFocusControls(down) {
        if (!(down && watch.nativeStream && Router.shell.focusEdge(player, true))) Router.shell.focusEdge(watch, false)
    }
    function remoteControls(down) {
        wake()
        if (!Window.activeFocusItem) {
            App.reclaimFocus(Window.window)
            remoteRetry.down = down
            remoteRetry.restart()
            return
        }
        Qt.callLater(() => remoteFocusControls(down))
    }
    Timer {
        id: remoteRetry
        property bool down: false
        interval: 120
        onTriggered: watch.remoteFocusControls(down)
    }
    // On a control: the D-pad moves between the page's controls and Select
    // presses (the page opens over the shell, whose own keys are off).
    Keys.onPressed: (event) => {
        if (!watch.remoteOnControl) return
        const dirs = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }
        if (dirs[event.key] !== undefined) {
            Router.shell.moveFocus(dirs[event.key], watch)
            event.accepted = true
        } else if (event.key === Qt.Key_Select || event.key === Qt.Key_Enter || event.key === Qt.Key_Return) {
            event.accepted = event.isAutoRepeat || Router.shell.pressFocus()
        }
    }
    onRemoteOnControlChanged: if (remoteOnControl) wake()
    onIdleChanged: if (App.tv && idle && remoteOnControl && !tvOwn && !watchFrom.shown) remoteToVideo()
    Connections {
        target: watch.Window.window
        enabled: App.tv && watch.visible
        function onActiveFocusItemChanged() { if (watch.remoteOnControl) watch.wake() }
    }
    Shortcut { sequences: ["Return", "Enter", "Select"]; autoRepeat: false; enabled: watch.remoteOnVideo; onActivated: watch.remotePause() }
    Shortcut { sequences: ["Media Play", "Media Pause", "Toggle Media Play/Pause"]; autoRepeat: false; enabled: App.tv && watch.visible && !!player.item; onActivated: watch.remotePause() }
    Shortcut { sequences: ["Right"]; enabled: watch.remoteOnVideo; onActivated: watch.remoteSeek(10) }
    Shortcut { sequences: ["Left"]; enabled: watch.remoteOnVideo; onActivated: watch.remoteSeek(-10) }
    Shortcut { sequences: ["Media Fast Forward"]; enabled: App.tv && watch.visible && !!player.item; onActivated: watch.remoteSeek(30) }
    Shortcut { sequences: ["Media Rewind"]; enabled: App.tv && watch.visible && !!player.item; onActivated: watch.remoteSeek(-30) }
    Shortcut { sequences: ["Up"]; enabled: watch.remoteOnVideo; onActivated: watch.remoteControls(false) }
    Shortcut { sequences: ["Down"]; enabled: watch.remoteOnVideo; onActivated: watch.remoteControls(true) }

    // The keys come from Settings → Keyboard (see Keymap).
    Shortcut { sequence: "Esc"; enabled: !watch.phone && !watch.tvOwn; onActivated: watch.remoteOnControl ? watch.remoteToVideo() : watch.leave() }
    Shortcut { sequences: Keymap.sequences("player.fullscreen"); enabled: !watch.phone; onActivated: watch.toggleFullScreen() }
    Shortcut { sequences: Keymap.sequences("player.next"); enabled: !watch.phone && watch.hasNext; onActivated: watch.goNext() }
    Shortcut { sequences: Keymap.sequences("player.prev"); enabled: !watch.phone && watch.hasPrev; onActivated: watch.load(watch.prevAt) }

    // Any mouse movement, including over the video, brings the chrome back.
    PointerMotion {
        onMoved: watch.wake()
    }
    Timer {
        id: idleTimer
        interval: 2500
        onTriggered: {
            const at = player.item
            if (bar.item?.hovered || sideHover.hovered || topBar.item?.hovered || at?.hovered || panel.opened
                    || (watch.whole && (at?.player?.paused || at?.player?.ended) && at.player.loaded) || watch.nextOffered) restart()
            else watch.idle = true
        }
    }

    // ---------------------------------------------------------------- player
    // Full screen with the docked chrome hidden: a strip along the top edge
    // that the native view does not cover, so the pointer can bring it back.
    Item {
        id: edge
        visible: watch.docked && !watch.chromeShown
        width: parent.width
        height: 4
        HoverHandler { onHoveredChanged: if (hovered) watch.wake() }
    }

    Item {
        id: stage
        // Phone on its side: the player spans the whole screen, side cutouts
        // included, so its picture and controls sit in the screen's middle
        // rather than in what the cutout leaves.
        readonly property real cutoutLeft: watch.immersed && watch.StackView.view ? watch.StackView.view.cutoutLeft || 0 : 0
        readonly property real cutoutRight: watch.immersed && watch.StackView.view ? watch.StackView.view.cutoutRight || 0 : 0
        x: -cutoutLeft
        // The small window has nothing else in it.
        z: watch.floating ? 100 : 0
        y: watch.controlsLocked || watch.floating ? 0 : watch.upright ? bar.height : watch.phone ? (strip.visible ? strip.height : 0)
         : watch.docked ? (watch.chromeShown ? bar.height : edge.visible ? edge.height : 0) : 0
        width: watch.phone ? watch.width + cutoutLeft + cutoutRight : watch.width - side.width
        // A tall picture gets more of the height.
        property real tallness: watch.tallPicture ? 1 : 0
        Behavior on tallness { NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
        height: watch.upright && !watch.controlsLocked ? Math.round(Math.min(watch.width * 9 / 16, watch.height * 0.45) * (1 - tallness) + watch.height * 0.56 * tallness)
              : watch.height - y

        Loader {
            id: player
            anchors.fill: parent
            enabled: !watch.controlsLocked
            // A system web view draws above everything in the window, so it
            // steps aside while the comments panel is open.
            visible: !watch.choosing && !(watch.systemView && (comments.visible || panel.opened))
            // SCANCORE's player stays for the whole page (servers and
            // episodes change under it); a web player comes with its page.
            // One binding decides, so the two never mix while it changes.
            // Casting: the TV plays, so this one does not.
            source: watch.casting ? "" : watch.nativeStream ? "../components/NativePlayer.qml"
                  : watch.currentUrl.length === 0 || Anime.playerEngine === "" ? ""
                  : watch.systemView ? "../components/WebPlayerSystem.qml" : "../components/WebPlayer.qml"
            onLoaded: {
                if (!watch.nativeStream) {
                    item.url = Qt.binding(() => watch.currentUrl)
                    return
                }
                item.seriesId = Qt.binding(() => watch.series.id || "")
                item.video = Qt.binding(() => watch.currentVideo)
                item.sourceKey = Qt.binding(() => watch.provider.source || "")
                item.startAt = Qt.binding(() => watch.resumeAt > 5 ? watch.resumeAt : 0)
                item.url = Qt.binding(() => watch.currentUrl)
                item.chromeShown = Qt.binding(() => watch.chromeShown)
                if (Router.holdPlayback && item.player) { item.player.paused = true; Router.holdPlayback = false }
                item.ownControls = Qt.binding(() => !watch.tvOwn)
                item.quiet = Qt.binding(() => watch.tvOwn || (watch.settingUp && loadingLogo.ready))
                item.canLock = Qt.binding(() => watch.canLock)
                item.controlsLocked = Qt.binding(() => watch.controlsLocked)
                item.subtitleLift = Qt.binding(() => tvControls.item ? tvControls.item.coverHeight : 0)
                item.alternatives = Qt.binding(() => watch.alternatives)
                item.anime = Qt.binding(() => watch.publishAnimeActivity)
                item.voiceNow = Qt.binding(() => watch.voiceNow)
                item.voicesHere = Qt.binding(() => watch.canPickVoice ? watch.voicesHere : [])
                item.voicesElsewhere = Qt.binding(() => watch.canPickVoice ? Object.keys(VideoPrefs.voices) : [])
                item.hasPrev = Qt.binding(() => watch.hasPrev)
                item.hasNext = Qt.binding(() => watch.hasNext)
                item.panelOpen = Qt.binding(() => panel.opened)
                item.fullScreen = Qt.binding(() => watch.immersed || watch.fullScreen)
                item.turns = Qt.binding(() => watch.immersed && !App.tv)
                item.bare = Qt.binding(() => watch.floating)
                item.unitKey = Qt.binding(() => watch.subtitleKey)
                item.finder = Qt.binding(() => subtitleFinder)
                item.panelPage = Qt.binding(() => watch.tvOwn ? (tvControls.item ? tvControls.item.showing : "") : panel.page)
                item.serverLabel = Qt.binding(() => watch.offline ? "" : watch.stream ? watch.serverName(watch.stream) : watch.provider.sourceLabel || "")
                item.segments = Qt.binding(() => watch.skips)
                // What of the page lies over the picture's top.
                item.topLift = Qt.binding(() => !watch.chromeShown || watch.tvOwn || watch.controlsLocked || watch.upright ? 0
                    : topBar.height)
            }
            function seek(seconds) { if (item) item.seek(seconds) }
            Connections {
                target: player.item
                // NativePlayer has more to say than the web players.
                ignoreUnknownSignals: true
                function onTime(seconds, total, status) { watch.onPlayerTime(seconds, total, status) }
                // NativePlayer's controls in use (web players' taps are theirs).
                function onManuallySeeking() { watch.explicitSeek = true; undoSkip.stop(); manualSeek.restart() }
                function onInteracted() { watch.autoPlays = 0; watch.wake() }
                function onKey(press) { watch.pageKey(press) }
                function onUnsupported() { watch.unsupported = true }
                function onFailed(message, fault) { watch.videoFailed(message, 0, fault) }
                function onFullScreenRequested() { watch.toggleFullScreen() }
                function onTurnRequested() { watch.turnScreen() }
                function onAlternativePicked(id) { watch.pickServer(watch.streams.find(s => s.id === id)) }
                function onVoicePicked(voice) { watch.pickVoice(voice) }
                function onFactsTold() { if (panel.opened) watch.fillPanel() }
                function onStirred() { watch.autoPlays = 0; if (!watch.idle) watch.wake() }
                function onSettingsRequested() { watch.openPanel() }
                function onPanelRequested(section) { if (section === "episodes") watch.openEpisodes(); else watch.openPanel(section) }
                function onPreviousRequested() { if (watch.hasPrev) watch.load(watch.prevAt) }
                function onNextRequested() { watch.nextEpisode() }
                function onTapped() { watch.toggleChrome() }
                function onLockRequested() { if (watch.canLock) watch.controlsLocked = true }
            }
        }
        CastOverlay {
            parent: watch
            anchors.fill: parent
            z: 8
            visible: watch.casting || (watch.castDevice !== "" && Cast.state === "error")
            title: watch.film ? (watch.series.title || "") : watch.episodeLine
            hasNext: watch.hasNext
            onStopRequested: watch.stopCasting()
            onNextRequested: watch.goNext()
        }

        // This build's browser cannot play the video: say so, and offer the
        // system browser, which can. Drawn over the (Qt WebEngine) player.
        Rectangle {
            anchors.fill: parent
            visible: watch.unsupported && !!player.item
            color: "#000000"
            Column {
                anchors.centerIn: parent
                width: Math.min(460, parent.width - 48)
                spacing: 14
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "tv-minimal"
                    size: 34
                    color: "#a1a1aa"
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: qsTr("This copy of SCANCORE cannot play this video")
                    color: "white"
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textLg
                    font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    text: qsTr("Its built-in browser lacks the H.264 video codec. Watch this episode in your browser, or use ")
                        + qsTr("the SCANCORE Flatpak or your distribution's package, which include it.")
                    color: "#a1a1aa"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    lineHeight: 1.3
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 8
                    ScButton {
                        variant: "primary"
                        text: qsTr("Open in browser")
                        iconName: "external-link"
                        onClicked: App.openUrl(watch.currentUrl)
                    }
                    ScButton {
                        text: qsTr("Get SCANCORE")
                        onClicked: App.openUrl("https://scancore.onl/desktop")
                    }
                }
            }
        }

        Column {
            anchors.centerIn: parent
            spacing: 14
            visible: watch.noVideo && !watch.tvNote
            // (Under the logo, once there is one.)
            anchors.verticalCenterOffset: loadingLogo.ready && watch.settingUp ? loadingLogo.height / 2 + 34 : 0
            Spinner {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: watch.gettingVideo && !loadingLogo.ready
                size: 30
                color: "#a1a1aa"
            }
            Text {
                width: Math.min(440, stage.width - 32)
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: text.length > 0
                text: watch.noteText
                color: "#d4d4d8"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeight: 1.25
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Repeater {
                    model: watch.noteActions
                    ScButton {
                        required property var modelData
                        text: modelData.label
                        iconName: modelData.icon
                        onClicked: modelData.run()
                    }
                }
            }
        }

        Item {
            anchors.centerIn: parent
            opacity: watch.settingUp ? 1 : 0
            visible: opacity > 0
            // (Gone only once it is full.)
            Behavior on opacity {
                SequentialAnimation {
                    PauseAnimation { duration: watch.settingUp ? 0 : Motion.ms(200) }
                    NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic }
                }
            }
            Image {
                anchors.centerIn: parent
                width: stage.width
                height: stage.height
                source: parent.visible && !App.tv ? App.image(watch.media.banner || (watch.media.extra || {}).banner || watch.series.banner || "") : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: Math.min(1280, Math.ceil(stage.width * Screen.devicePixelRatio))
                opacity: status === Image.Ready ? 0.2 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.page } }
            }
            TitleLogo {
                id: loadingLogo
                anchors.centerIn: parent
                of: App.tv ? null : VideoPrefs.logoOf(watch.media.anilistId || watch.media.extra ? watch.media : watch.series)
                here: watch.settingUp && watch.visible
                alone: true
                mostWidth: stage.width * 0.62
                mostHeight: stage.height * 0.4
                area: Math.min(90000, stage.width * stage.height * 0.085)
                filling: watch.settingUp || watch.lit < 1
                fill: watch.lit
            }
        }

        // Under the logo, or the spinner.
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.verticalCenter
            anchors.topMargin: loadingLogo.ready && watch.settingUp ? loadingLogo.height / 2 + 26 : 46
            width: Math.min(440, stage.width - 32)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            visible: opacity > 0
            opacity: watch.waitLine.length > 0 && !watch.tvOwn && !watch.floating && watch.noteText.length === 0 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            // (What it said last, while it goes.)
            property string said: ""
            readonly property string now: watch.waitLine
            onNowChanged: if (now) said = now
            text: said
            color: "#d4d4d8"
            style: Text.Raised
            styleColor: "#80000000"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }

        // (Always over where the controls come, so it never moves. On phones
        // it would sit under a native web view.)
        PlayerPrompt {
            watch: self
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: watch.immersed ? 28 : 20
            anchors.bottomMargin: 98
            offered: !watch.controlsLocked && !watch.floating && (!watch.phone || watch.immersed) && !watch.systemView && !watch.tvOwn
                     && !panel.opened && (watch.showSkip || watch.nextOffered)
        }
        ScorePrompt {
            watch: self
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: watch.immersed ? 28 : 20
            anchors.bottomMargin: 98
            offered: watch.askScore && !watch.controlsLocked && !watch.floating && (!watch.phone || watch.immersed) && !watch.systemView && !watch.tvOwn && !panel.opened
        }

        Timer {
            id: nextCountdown
            // Settings → Anime: how long the countdown lasts.
            readonly property real length: Number(App.settings.nextCountdown) || 8
            property real remaining: length
            interval: 100
            repeat: true
            onRunningChanged: if (running) remaining = length
            onTriggered: {
                remaining -= 0.1
                if (remaining <= 0) {
                    stop()
                    if (watch.hasNext) { watch.autoPlays++; watch.goNext() }
                }
            }
        }
    }

    // ---------------------------------------------------------------- top bar
    // On a phone held upright a plain row over the video. On a computer it is
    // there until something plays; then the player has its own (PlayerTop).
    Loader {
        id: bar
        active: watch.upright || !watch.whole
        width: parent.width
        height: watch.phone ? 48 : 64
        visible: active && !watch.controlsLocked && !watch.floating && !watch.tvOwn && (watch.phone ? watch.upright : watch.docked ? watch.chromeShown : opacity > 0.01)
        opacity: watch.phone || watch.docked || watch.chromeShown ? 1 : 0
        // Fading or just back: looks, takes no clicks (see chromeSettled).
        enabled: watch.phone || watch.docked || watch.chromeSettled
        Behavior on opacity { enabled: !watch.phone && !watch.docked; NumberAnimation { duration: Motion.slow } }
        sourceComponent: watch.phone ? phoneBar : deskBar
        Component {
            id: phoneBar
            Rectangle {
                readonly property bool hovered: false
                color: "black"
                PlayerButton {
                    x: 10
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 44
                    iconSize: 24
                    iconName: "arrow-left"
                    tip: qsTr("Close player")
                    onClicked: watch.exit()
                }
                Text {
                    x: 52
                    width: (castButton.visible ? castButton.x - 4 : parent.width - 16) - x
                    anchors.verticalCenter: parent.verticalCenter
                    // (A film's own name stands under it.)
                    text: watch.film ? "" : watch.media.title || watch.series.title || ""
                    textFormat: Text.PlainText
                    color: PlayerLook.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                PlayerButton {
                    id: castButton
                    visible: watch.nativeStream && (watch.currentUrl.length > 0 || watch.casting)
                    anchors.right: parent.right
                    anchors.rightMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 44
                    iconSize: 20
                    iconName: "cast"
                    iconColor: watch.casting ? PlayerLook.accent : PlayerLook.text
                    active: watch.casting
                    tip: watch.casting ? qsTr("Stop casting") : qsTr("Cast to a TV")
                    onClicked: watch.pressCast()
                }
            }
        }
        Component {
            id: deskBar
            Rectangle {
                id: desk
                readonly property bool hovered: barHover.hovered
                color: watch.docked ? PlayerLook.page : "transparent"
                HoverHandler { id: barHover }
                PlayerShade { visible: !watch.docked; width: parent.width; height: parent.height * 1.6; upper: true; depth: 0.72 }
                PlayerButton {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 40
                    iconSize: 20
                    iconName: "arrow-left"
                    tip: qsTr("Close player (Esc)")
                    onClicked: watch.exit()
                }
                Column {
                    x: 64
                    width: deskTools.x - x - 16
                    anchors.verticalCenter: parent.verticalCenter
                    Text {
                        width: parent.width
                        text: watch.media.title || ""
                        textFormat: Text.PlainText
                        color: PlayerLook.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        visible: text.length > 0
                        text: watch.film ? "" : watch.episodeName ? watch.numberOf(watch.episode) + "  " + watch.episodeName : watch.episodeLine
                        textFormat: Text.PlainText
                        color: PlayerLook.soft
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        elide: Text.ElideRight
                    }
                }
                Row {
                    id: deskTools
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    PlayerPill {
                        watch: self
                        visible: more
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 300)
                    }
                    Rectangle {
                        id: resetRateChip
                        visible: watch.nativeStream && !!watch.playerItem && Math.abs((watch.playerItem.speedNow || 1) - 1) > 0.01
                        anchors.verticalCenter: parent.verticalCenter
                        height: 28
                        width: resetRateLabel.implicitWidth + 16
                        radius: 14
                        color: Theme.alpha(Theme.accent, 0.22)
                        border.width: 1
                        border.color: Theme.alpha(Theme.accent, 0.6)
                        Accessible.role: Accessible.Button
                        Accessible.name: qsTr("Reset playback rate to 1.0x")
                        Text {
                            id: resetRateLabel
                            anchors.centerIn: parent
                            text: Math.round(((watch.playerItem ? watch.playerItem.speedNow : 1) || 1) * 100) / 100 + "× → 1×"
                            color: "white"
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                            font.weight: Font.DemiBold
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (watch.playerItem && watch.playerItem.pickSpeed) watch.playerItem.pickSpeed(1)
                        }
                    }
                    PlayerButton { diameter: 40; iconSize: 18; iconName: "skip-back-filled"; visible: !watch.film; enabled: watch.hasPrev; tip: qsTr("Previous episode") + watch.keyHint("player.prev"); onClicked: watch.load(watch.prevAt) }
                    Item {
                        visible: !watch.film
                        width: 40
                        height: 40
                        PlayerButton {
                            anchors.fill: parent
                            diameter: 40
                            iconSize: 18
                            iconName: "skip-forward-filled"
                            enabled: watch.hasNext
                            tip: qsTr("Next episode") + (watch.nextFillerSkipCount > 0 ? qsTr(" (skips %1 filler)").arg(watch.nextFillerSkipCount) : "") + watch.keyHint("player.next")
                            onClicked: watch.goNext()
                        }
                        Rectangle {
                            visible: watch.nextFillerSkipCount > 0
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 2
                            anchors.rightMargin: 2
                            height: 15
                            width: Math.max(15, deskSkipText.implicitWidth + 6)
                            radius: 7.5
                            color: Theme.accent
                            Text {
                                id: deskSkipText
                                anchors.centerIn: parent
                                text: "+" + watch.nextFillerSkipCount
                                color: Theme.accentInk
                                font.family: Theme.fontSans
                                font.pixelSize: 9
                                font.weight: Font.Bold
                            }
                        }
                    }
                    PlayerButton { diameter: 40; iconSize: 18; iconName: "list"; visible: !watch.film; active: watch.sideShown; tip: qsTr("Episodes"); onClicked: watch.openEpisodes() }
                    PlayerButton {
                        id: deskMore
                        diameter: 40
                        iconSize: 18
                        iconName: "ellipsis"
                        tip: qsTr("More")
                        onClicked: moreMenu.openAt(deskMore, 0, height, watch.moreItems())
                    }
                    PlayerButton {
                        diameter: 40
                        iconSize: 18
                        iconName: watch.fullScreen ? "minimize" : "maximize"
                        tip: (watch.fullScreen ? qsTr("Exit full screen") : qsTr("Full screen")) + watch.keyHint("player.fullscreen")
                        onClicked: watch.toggleFullScreen()
                    }
                }
            }
        }
    }

    // -------------------------------------------------- beside the video
    // A computer: the episodes and what is said, the video as wide as they
    // leave it. (A native web view would be resized at every step: there it
    // does not slide.)
    Item {
        id: side
        visible: width > 0 || !!sideList.item
        y: watch.docked && bar.visible ? bar.height : 0
        height: parent.height - y
        anchors.right: parent.right
        width: watch.sideShown ? Math.min(380, watch.width * 0.42) : 0
        clip: true
        Behavior on width { enabled: !watch.docked && watch.started; NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
        HoverHandler { id: sideHover }
        Loader {
            id: sideList
            width: Math.min(380, watch.width * 0.42)
            height: parent.height
            // (Made once the video runs, so that it is all there when it is
            // asked for.)
            property bool made: false
            asynchronous: !watch.sideShown
            active: watch.sideShown || made || (watch.playing && watch.wide)
            onLoaded: made = true
            sourceComponent: WatchList { watch: self }
        }
    }

    // ----------------------------------------------------- under the video
    Item {
        id: phonePanel
        visible: watch.upright && !watch.controlsLocked && !watch.floating
        anchors.top: stage.bottom
        anchors.bottom: parent.bottom
        width: parent.width
        Loader {
            id: phoneList
            property bool made: false
            anchors.fill: parent
            active: watch.upright || made
            onLoaded: made = true
            sourceComponent: WatchList {
                watch: self
                headed: true
                ground: "black"
            }
        }
        // What the video offers, where the thumb is.
        PlayerPrompt {
            watch: self
            offered: phonePanel.visible && !panel.opened && (watch.showSkip || watch.nextOffered)
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 16
            anchors.bottomMargin: 20
        }
        ScorePrompt {
            watch: self
            offered: watch.askScore && phonePanel.visible && !panel.opened
            room: phonePanel.width - 32
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 20
        }
    }

    // Phone landscape: the close button, the title and the settings over
    // the video's top, with the rest of the controls (the player's bar).
    // A system web view cannot be covered: the same as a strip above it,
    // while the controls show.
    component LandscapeTop: Item {
        id: top
        property bool overVideo: true
        // Over the whole screen (the stage spans side cutouts): clear of its
        // rounded corners, as NativePlayer's bar is.
        readonly property real edge: overVideo && watch.immersed ? 20 : 0
        height: 56
        Rectangle {
            anchors.fill: parent
            visible: top.overVideo
            gradient: Gradient {
                GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.75) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Rectangle { anchors.fill: parent; visible: !top.overVideo; color: "#0b0b0c" }
        IconButton {
            id: closeButton
            x: 8 + top.edge
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconName: "arrow-left"
            iconColor: "white"
            tip: qsTr("Close player")
            onClicked: watch.exit()
        }
        Column {
            anchors.left: closeButton.right
            anchors.leftMargin: 6
            anchors.right: topActions.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: watch.media.title || ""
                color: "white"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: watch.episodeLine
                color: "#a1a1aa"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Row {
            id: topActions
            anchors.right: parent.right
            anchors.rightMargin: 8 + top.edge
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            // A web player has no bar of ours: skip and next sit here.
            ScButton {
                visible: !top.overVideo && watch.showSkip
                compact: true
                variant: "primary"
                iconName: "skip-forward"
                text: watch.skipLabel
                onClicked: watch.pressSkip()
            }
            ScButton {
                visible: !top.overVideo && watch.nextOffered
                compact: true
                variant: "primary"
                text: watch.nextLabel
                onClicked: watch.nextEpisode()
            }
            Item {
                visible: !top.overVideo
                width: 44
                height: 44
                IconButton {
                    anchors.fill: parent
                    diameter: 44
                    iconName: "skip-forward"
                    iconColor: "white"
                    enabled: watch.hasNext
                    tip: qsTr("Next episode") + (watch.nextFillerSkipCount > 0 ? qsTr(" (skips %1 filler)").arg(watch.nextFillerSkipCount) : "")
                    onClicked: watch.nextEpisode()
                }
                Rectangle {
                    visible: watch.nextFillerSkipCount > 0
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 2
                    anchors.rightMargin: 2
                    height: 16
                    width: Math.max(16, phoneSkipText.implicitWidth + 6)
                    radius: 8
                    color: Theme.accent
                    Text {
                        id: phoneSkipText
                        anchors.centerIn: parent
                        text: "+" + watch.nextFillerSkipCount
                        color: Theme.accentInk
                        font.family: Theme.fontSans
                        font.pixelSize: 9
                        font.weight: Font.Bold
                    }
                }
            }
            // Over our own player its bar has these.
            IconButton {
                visible: !top.overVideo
                diameter: 44
                iconName: "settings"
                iconColor: "white"
                tip: qsTr("Settings")
                onClicked: watch.openPanel()
            }
            IconButton {
                visible: !top.overVideo
                diameter: 44
                iconName: "rotate-cw-square"
                iconColor: "white"
                tip: qsTr("Rotate the screen")
                onClicked: watch.turnScreen()
            }
            IconButton {
                visible: !top.overVideo
                diameter: 44
                iconName: "minimize"
                iconColor: "white"
                tip: qsTr("Exit full screen")
                onClicked: watch.toggleFullScreen()
            }
        }
    }
    Loader {
        id: topBar
        parent: stage
        z: 4
        width: stage.width
        visible: !watch.controlsLocked && !watch.floating && !watch.tvOwn && !watch.upright && (watch.whole || (watch.immersed && !watch.systemView))
        enabled: watch.chromeSettled || (watch.whole && watch.settingUp)
        sourceComponent: watch.whole ? ownTop : watch.immersed && !watch.systemView ? webTop : null
        Component {
            id: ownTop
            PlayerTop {
                watch: self
                chrome: player.item && player.item.chrome !== undefined ? player.item.chrome : 1
                visible: chrome > 0.01
            }
        }
        Component {
            id: webTop
            LandscapeTop {
                opacity: watch.chromeShown ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            }
        }
    }
    // Over a web player taps belong to its own controls, so this strip only
    // shows on its own: as the player opens and while skip or the next
    // episode is on offer. Back leaves full screen for the rest.
    LandscapeTop {
        id: strip
        overVideo: false
        width: watch.width
        visible: watch.immersed && watch.systemView && (watch.chromeShown || watch.showSkip || watch.nextOffered)
        enabled: watch.chromeSettled || watch.showSkip || watch.nextOffered
    }

    // Cover the entire page, including the phone's side cutouts. The first
    // tap on a hidden padlock only reveals it, even at the button's position.
    Timer { id: unlockHint; interval: 2500 }
    MouseArea {
        objectName: "playerTouchShield"
        visible: watch.controlsLocked
        z: 5
        x: stage.x
        width: stage.width
        height: watch.height
        preventStealing: true
        onClicked: unlockHint.restart()
        onWheel: wheel => wheel.accepted = true
        IconButton {
            objectName: "unlockPlayer"
            visible: unlockHint.running || pressed
            // Where the button that locked it was.
            x: Math.max(stage.cutoutLeft, 0) + 17
            y: stage.y + stage.height - height - 6
            diameter: 48
            iconSize: 22
            iconName: "lock"
            iconColor: "white"
            tip: qsTr("Unlock controls")
            background: Rectangle { radius: PlayerLook.pill(height); color: PlayerLook.sign }
            onClicked: watch.controlsLocked = false
        }
    }

    Loader {
        id: tvControls
        anchors.fill: parent
        z: 6
        active: watch.tvChrome
        source: "../tv/TvPlayerChrome.qml"
        onLoaded: {
            item.watch = watch
            item.np = Qt.binding(() => player.item)
            Qt.callLater(() => { if (item) item.takeFocus() })
        }
    }
    // Its first picture is still being read (ImmersiveStack).
    readonly property bool unready: !!tvNoteFace.item && !tvNoteFace.item.ready
    Loader {
        id: tvNoteFace
        anchors.fill: parent
        z: 7
        // It goes as the first picture comes, its logo on to the corner.
        active: watch.noteUp
        Connections {
            target: tvNoteFace.item
            function onGone() { if (!watch.tvNote) watch.noteUp = false }
        }
        source: "../tv/TvPlayerNote.qml"
        onLoaded: {
            item.away = Qt.binding(() => !watch.tvNote)
            item.watch = watch
            item.message = Qt.binding(() => watch.noteText || watch.waitLine)
            item.busy = Qt.binding(() => watch.gettingVideo)
            item.lit = Qt.binding(() => watch.lit)
            item.actions = Qt.binding(() => watch.noteActions)
            Qt.callLater(() => { if (item) item.takeFocus() })
        }
    }
    onVisibleChanged: if (visible && tvOwn) Qt.callLater(remoteToVideo)

    PlayerPanel {
        id: panel
        parent: watch.phone ? watch : stage
        form: !watch.phone ? "card" : watch.landscape ? "side" : "sheet"
        clear: watch.upright ? stage.y + stage.height : 0
        episodeList: Component { WatchList { watch: self; bare: true; onChosen: panel.close() } }
        onStale: Qt.callLater(watch.fillPanel)
        onOpenedChanged: if (!opened) {
            watch.wake()
            if (App.tv && activeFocus && watch.visible) watch.remoteToVideo()
        }
    }

    CommentsPanel {
        id: comments
        media: "anime"
        anilistId: watch.knownId
        title: watch.media.title || watch.series.title || ""
        unit: String(watch.knownNumber || "")
        label: watch.episodeLine
    }
}
