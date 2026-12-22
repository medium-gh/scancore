pragma Singleton
import QtQuick
import Scancore

// What plays and what comes next. Songs are Music's song maps ({id, title,
// artists, audio, cover, anime, ...}); AudioPlayer plays them. The queue
// lives as long as the app, so a song keeps going while pages change.
QtObject {
    id: queue
    property var songs: []
    // Local to the session. No account writes or saved stream URLs.
    property var cloudLists: [{name: qsTr("Favorites"), tracks: []}]
    function addCloudList(name) {
        const title = name.trim().slice(0, 50)
        if (!title || cloudLists.some(l => l.name.toLowerCase() === title.toLowerCase())) return false
        cloudLists = cloudLists.concat([{name: title, tracks: []}])
        return true
    }
    function toggleCloudTrack(i, song) {
        if (!cloudLists[i] || song.source !== ":soundcloud") return
        const old = cloudLists[i].tracks
        const tracks = old.some(t => t.id === song.id) ? old.filter(t => t.id !== song.id) : old.concat([song])
        cloudLists = cloudLists.map((l, index) => i === index ? {name: l.name, tracks: tracks} : l)
    }
    function clearCloudSession() {
        if (current?.source === ":soundcloud") clear()
        recentQueries = []
        sleepAfter(0)
        cloudLists = [{name: qsTr("Favorites"), tracks: []}]
    }
    property var recentQueries: []
    function rememberSearch(q) {
        if (App.settings.incognito || !q) return
        recentQueries = [q].concat(recentQueries.filter(s => s !== q)).slice(0, 8)
    }
    property int sleepMinutes: 0
    function sleepAfter(minutes) {
        sleepMinutes = minutes
        if (minutes) sleepTimer.restart()
        else sleepTimer.stop()
    }
    property Timer sleepTimer: Timer {
        interval: Math.max(1, queue.sleepMinutes) * 60000
        onTriggered: {
            queue.sleepMinutes = 0
            if (queue.current?.source === ":soundcloud") AudioPlayer.pause()
        }
    }
    property int index: -1
    // "off", "all" (the queue again) or "one" (this song again).
    property string repeat: "off"
    property bool shuffle: false
    // Indexes in play order while shuffling.
    property var order: []
    readonly property var current: index >= 0 && index < songs.length ? songs[index] : null
    readonly property bool active: current !== null
    readonly property bool hasNext: songs.length > 0 && (repeat !== "off" || position(index) < songs.length - 1)
    readonly property bool hasPrevious: songs.length > 0 && position(index) > 0
    // A music extension's song: where it plays is asked for first.
    property var streamTask: null
    readonly property bool resolving: !!streamTask && streamTask.loading
    // Something is on its way: the address, or the first sound.
    readonly property bool busy: resolving || AudioPlayer.loading

    function artistsOf(song) { return song ? (song.artists || []).join(", ") : "" }
    // Where a song is from: "files", "anime", ":soundcloud" or an
    // extension's key; its name and a colour that stays the same.
    function sourceKey(song) {
        if (!song) return ""
        if (song.local) return "files"
        if (song.source) return song.source
        return String(song.id || "").startsWith("animethemes:") ? "anime" : "files"
    }
    function sourceName(song) {
        const key = sourceKey(song)
        return key === "files" ? qsTr("Your files") : key === "anime" ? qsTr("Anime") : key === ":soundcloud" ? "SoundCloud" : key === ":ytm" ? "YouTube Music" : song.sourceName || key
    }
    function sourceColor(key) {
        const pick = (name) => Theme.dark ? Theme.accents[name].dark : Theme.accents[name].light
        if (key === "files") return Theme.success
        if (key === "saved") return pick("rose")
        if (key === "anime") return pick("violet")
        if (key === ":soundcloud") return "#ff5500"
        if (key === ":ytm") return "#ff2d55"
        const names = ["sky", "amber", "indigo", "emerald", "ember", "violet"]
        let h = 0
        for (let i = 0; i < key.length; i++) h = (h * 31 + key.charCodeAt(i)) >>> 0
        return pick(names[h % names.length])
    }

    // Plays `list` from `start`.
    function playList(list, start) {
        const cloud = list?.[start || 0]?.source === ":soundcloud"
        songs = Array.from(list || []).filter(s => s && (s.audio || s.source) && (s.source === ":soundcloud") === cloud)
        if (songs.length === 0) return
        if (!cloud) sleepAfter(0)
        index = Math.max(0, Math.min(songs.length - 1, start || 0))
        shuffleOrder()
        go(index)
    }
    function playSong(song) { playList([song], 0) }
    // After the one playing.
    function compatible(song) {
        return !active || (current.source === ":soundcloud") === (song.source === ":soundcloud")
    }
    function playNext(song) {
        if (!compatible(song)) return Router.toast(qsTr("Keep SoundCloud tracks in a separate queue."), "info")
        if (!active) return playSong(song)
        if (shuffle) {
            const sequence = order.slice()
            sequence.splice(position(index) + 1, 0, songs.length)
            songs = songs.concat([song])
            order = sequence
            return
        }
        const list = songs.slice()
        list.splice(index + 1, 0, song)
        songs = list
        shuffleOrder()
    }
    function addToQueue(song) {
        if (!compatible(song)) return Router.toast(qsTr("Keep SoundCloud tracks in a separate queue."), "info")
        if (!active) return playSong(song)
        songs = songs.concat([song])
        order = order.concat([songs.length - 1])
    }
    function removeAt(i) {
        if (i === index || i < 0 || i >= songs.length) return
        const list = songs.slice()
        list.splice(i, 1)
        if (i < index) index -= 1
        songs = list
        order = order.filter(n => n !== i).map(n => n > i ? n - 1 : n)
    }
    function moveUpcoming(i, delta) {
        const pos = position(i), to = pos + delta
        if (pos <= position(index) || to <= position(index) || to >= order.length) return
        const updated = order.slice()
        updated.splice(to, 0, updated.splice(pos, 1)[0])
        if (shuffle) order = updated
        else songs = updated.map(n => songs[n])
    }
    function clearUpcoming() {
        if (!current) return
        const old = current
        songs = [old]
        index = 0
        order = [0]
    }
    function next() {
        if (songs.length === 0) return
        const at = position(index)
        if (at < songs.length - 1) go(order[at + 1])
        else if (repeat !== "off") go(order[0])
    }
    function previous() {
        // A few seconds in: the start of this one, as players do.
        if (AudioPlayer.position > 3 || !hasPrevious) {
            AudioPlayer.seek(0)
            return
        }
        go(order[position(index) - 1])
    }
    function clear() {
        sleepAfter(0)
        streamTask = null
        AudioPlayer.stop()
        AudioPlayer.showControls("", "", "")
        songs = []
        index = -1
    }

    // ------------------------------------------------------------ inside
    function position(i) { const p = order.indexOf(i); return p < 0 ? i : p }
    function shuffleOrder() {
        const all = songs.map((_, i) => i)
        if (!shuffle) { order = all; return }
        // The one playing first, the rest in a new order.
        const rest = all.filter(i => i !== index)
        for (let i = rest.length - 1; i > 0; --i) {
            const j = Math.floor(Math.random() * (i + 1))
            const t = rest[i]; rest[i] = rest[j]; rest[j] = t
        }
        order = index >= 0 ? [index].concat(rest) : rest
    }
    onShuffleChanged: shuffleOrder()
    // The player opens its list of sources ("Play from another source").
    property bool askFrom: false
    // The song playing, found on another source: it takes its place and
    // goes on from the same moment.
    // A music source's radio after `song` (Music app mode): its songs go
    // after the rest, or in place of them with `replace`. A source without
    // a radio adds nothing. The last song of a queue asks on its own
    // (Settings: musicRadio).
    property var radioTask: null
    property string radioAfter: ""
    // Sources known to have an app mode (their songs offer a radio).
    property var appSources: ({ ":ytm": true })
    function markApp(key) {
        if (appSources[key]) return
        const all = Object.assign({}, appSources)
        all[key] = true
        appSources = all
    }
    function radioFrom(song, replace) {
        if (!song || !song.source || song.local || song.source === ":soundcloud") return
        radioAfter = song.id
        const task = Music.appRadio(song)
        radioTask = task
        task.finished.connect(r => {
            if (queue.radioTask !== task) return
            if (!Array.isArray(r) || !r.length) {
                if (replace) Router.toast(qsTr("No radio for this song"))
                return
            }
            if (replace && queue.current && queue.current.id === song.id) {
                queue.songs = [queue.current].concat(r.filter(x => x.id !== song.id))
                queue.index = 0
                queue.order = queue.songs.map((_, i) => i)
                return
            }
            const have = {}
            for (const x of queue.songs) have[x.id] = true
            const more = r.filter(x => !have[x.id])
            if (!more.length) return
            const from = queue.songs.length
            queue.songs = queue.songs.concat(more)
            queue.order = queue.order.concat(more.map((_, i) => from + i))
        })
    }
    // YouTube Music: a radio from an album, artist or playlist
    // ({playlistId, params, videoId}) played from its first song.
    property var stationTask: null
    function playRadio(from) {
        const task = Music.ytmRadio(from)
        stationTask = task
        task.finished.connect(r => {
            if (queue.stationTask !== task) return
            if (!r.songs || !r.songs.length) { Router.toast(qsTr("No radio for this"), "info"); return }
            queue.playList(r.songs, 0)
        })
        task.failed.connect(e => { if (queue.stationTask === task) Router.toast(e, "error") })
    }
    function swapCurrent(song) {
        if (!active || !song) return
        const at = AudioPlayer.position
        const list = songs.slice()
        list[index] = song
        songs = list
        go(index, at)
    }
    function go(i, startAt) {
        index = i
        const song = current
        if (!song) return
        streamTask = null
        if (song.audio) {
            AudioPlayer.load(song.audio, startAt || 0)
        } else {
            AudioPlayer.stop()
            const task = Music.streamOf(song)
            streamTask = task
            task.finished.connect(r => { if (queue.streamTask === task && queue.current === song) AudioPlayer.load(r.url, startAt || 0, r.headers) })
            task.failed.connect(e => { if (queue.streamTask === task) Router.toast(e, "error") })
        }
        AudioPlayer.showControls(song.title, artistsOf(song) || song.anime || song.album || "", song.cover || "", song.album || song.anime || "")
        if (repeat === "off" && position(i) === songs.length - 1 && radioAfter !== song.id && App.settings.musicRadio !== false)
            radioFrom(song, false)
    }

    // Time listened, for Wrapped (Activity.listened): written every 15 s
    // while a song plays, the rest when it stops or changes.
    property real listenedFrom: 0
    property var listenedSong: null
    function countListening() {
        if (listenedFrom > 0 && listenedSong) {
            const seconds = Math.round((Date.now() - listenedFrom) / 1000)
            if (seconds > 0 && listenedSong.source !== ":soundcloud") Activity.listened(listenedSong, seconds, AudioPlayer.position)
        }
        const on = AudioPlayer.playing && current !== null
        listenedFrom = on ? Date.now() : 0
        listenedSong = on ? current : null
    }
    onCurrentChanged: countListening()
    property Timer listening: Timer {
        interval: 15000
        repeat: true
        running: AudioPlayer.playing && queue.current !== null
        onRunningChanged: queue.countListening()
        onTriggered: queue.countListening()
    }

    property Connections player: Connections {
        target: AudioPlayer
        function onFinished() {
            if (queue.repeat === "one") { AudioPlayer.seek(0); AudioPlayer.play(); return }
            if (queue.hasNext) queue.next()
        }
        function onNextRequested() { queue.next() }
        function onPreviousRequested() { queue.previous() }
    }
}
