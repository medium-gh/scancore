pragma Singleton
import QtQuick
import Scancore

// What plays and what comes next. Songs are Music's song maps ({id, title,
// artists, audio, cover, anime, ...}); AudioPlayer plays them. The queue
// lives as long as the app, so a song keeps going while pages change, and
// waits, paused, at the next start (keep, bringBack).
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
            if (!AudioPlayer.playing) return
            AudioPlayer.pause()
            Router.toast(qsTranslate("WatchPage", "Paused by the sleep timer"), "info")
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
    readonly property bool busy: resolving || finding || AudioPlayer.loading

    // "1 h 12 min", "4 min"; nothing for less.
    function lengthText(seconds) {
        const m = Math.round(seconds / 60)
        return m < 1 ? "" : m < 60 ? qsTr("%1 min").arg(m) : qsTr("%1 h %2 min").arg(Math.floor(m / 60)).arg(m % 60)
    }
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
        return key === ":find" ? "" : key === "files" ? qsTr("Your files") : key === "anime" ? qsTr("Anime") : key === ":soundcloud" ? "SoundCloud" : key === ":ytm" ? "YouTube Music" : song.sourceName || key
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

    // Plays `list` from `start`; `of`: what it is the songs of (a playlist,
    // an album, an artist), for Music's page to offer it again.
    property var picked: null
    function playList(list, start, of = null) {
        const cloud = list?.[start || 0]?.source === ":soundcloud"
        songs = Array.from(list || []).filter(s => s && (s.audio || s.source || s.local) && (s.source === ":soundcloud") === cloud)
        if (songs.length === 0) return
        index = Math.max(0, Math.min(songs.length - 1, start || 0))
        picked = of || Object.assign({}, songs[index], { kind: "song" })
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
    // One song or a list of them.
    function addToQueue(song) {
        const more = song.length === undefined ? [song] : Array.from(song)
        if (!active) return playList(more, 0)
        const fit = more.filter(s => compatible(s)), n = songs.length
        if (!fit.length) return Router.toast(qsTr("Keep SoundCloud tracks in a separate queue."), "info")
        songs = songs.concat(fit)
        order = order.concat(fit.map((_, i) => n + i))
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
        finder = null
        ahead = null
        AudioPlayer.stop()
        AudioPlayer.showControls("", "", "")
        songs = []
        index = -1
        // The next one starts here again, not in another room.
        AudioPlayer.playOn("")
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
    // The same song from every other source: [{ key, name, task }], each
    // asked for its title and artists.
    function askOthers(song) {
        if (!song) return []
        const here = sourceKey(song)
        const q = [song.title, artistsOf(song)].filter(x => x).join(" ")
        const list = []
        for (const s of Music.sources())
            if (s.key !== here) list.push({ key: s.key, name: s.key === ":soundcloud" ? "SoundCloud" : s.name, task: Music.searchSource(s.key, q) })
        if (here !== "files" && (App.settings.musicFolders || []).length)
            list.push({ key: "files", name: qsTr("Your files"), task: Music.localSongs() })
        return list
    }
    function plain(t) { return String(t || "").toLowerCase().replace(/\(.*?\)|\[.*?\]/g, "").replace(/[^a-z0-9\u00c0-\uffff]+/g, " ").trim() }
    // {song, same} for a source's answer, or null.
    function matchIn(song, task) {
        if (!song || !task || !task.ok || !task.result) return null
        const title = plain(song.title)
        const artists = (song.artists || []).map(plain).filter(a => a)
        let near = null
        const r = task.result
        // A list of songs, or a search of a music app: its best, its shelves.
        const found = r.shelves || r.items ? [r.top].concat(r.songs || [], r.items || [], ...Array.from(r.shelves || []).map(s => Array.from(s.items || []))).filter(x => x && (!x.kind || x.kind === "song"))
                                           : Array.from(r)
        for (const c of found) {
            const t = plain(c.title)
            if (!t || !title || !(t === title || t.includes(title) || title.includes(t))) continue
            const theirs = (c.artists || []).map(plain).filter(a => a)
            const artistOk = !artists.length || !theirs.length || theirs.some(a => artists.some(b => a.includes(b) || b.includes(a)))
            if (!artistOk) continue
            if (t === title) return { song: c, same: true }
            if (!near) near = { song: c, same: false }
        }
        return near
    }
    // A song known by its name only (from a playlist's file, or a file on
    // another device): looked for on the user's sources, one after another.
    function nameOnly(song) { return !!song && (song.source === ":find" || (song.local === true && !song.audio)) }
    property var finder: null
    property var finderTask: null
    property int missed: 0
    readonly property bool finding: finder !== null
    function lookFor(song, then) {
        const q = [song.title, artistsOf(song)].filter(x => x).join(" ")
        const steps = []
        if ((App.settings.musicFolders || []).length) steps.push(() => Music.localSongs())
        if (App.settings.musicMode === "ytm") steps.push(() => Music.ytmSearch(q))
        for (const s of Music.sources()) if (s.key !== ":soundcloud") steps.push(() => Music.searchSource(s.key, q))
        const mine = {}
        finder = mine
        const step = () => {
            if (queue.finder !== mine) return
            if (!steps.length) { queue.finder = null; queue.finderTask = null; then(null); return }
            const task = steps.shift()()
            queue.finderTask = task
            task.finished.connect(() => {
                if (queue.finder !== mine) return
                const m = queue.matchIn(song, task)
                if (!m) { step(); return }
                queue.finder = null
                queue.finderTask = null
                const found = Object.assign({}, m.song)
                if (song.source === ":find") Playlists.foundAgain(song.id, found)
                queue.songs = queue.songs.map(s => s === song ? found : s)
                then(found)
            })
            task.failed.connect(step)
        }
        step()
    }
    // The song playing, found on another source: it takes its place and
    // goes on from the same moment.
    // A music source's radio after `song` (Music app mode): its songs go
    // after the rest, or in place of them with `replace`. Where there are
    // none nothing changes, and only who `asked` for a radio is told. The
    // last song of a queue asks on its own (Settings: musicRadio).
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
    function radioFrom(song, replace, asked) {
        if (!song || !song.source || song.local || song.source === ":soundcloud") return
        radioAfter = song.id
        const task = Music.appRadio(song)
        radioTask = task
        task.finished.connect(r => { if (queue.radioTask === task) queue.goOnWith(r, song, replace, asked) })
    }
    // (A list from C++ is no JavaScript array: Array.isArray says no.)
    function goOnWith(list, song, replace, asked) {
        if (!list || !list.length) {
            if (asked) Router.toast(qsTr("No radio for this song"))
            return
        }
        if (replace && current && current.id === song.id) {
            songs = [current].concat(list.filter(x => x.id !== song.id))
            index = 0
            order = songs.map((_, i) => i)
            return
        }
        const have = {}
        for (const x of songs) have[x.id] = true
        const more = list.filter(x => !have[x.id])
        if (!more.length) return
        const from = songs.length
        songs = songs.concat(more)
        order = order.concat(more.map((_, i) => from + i))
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
    // `again`: its link did not play, another is asked for.
    function go(i, startAt, again) {
        // Asked for ahead: no wait.
        const ready = ahead && songs[i] && ahead.song === songs[i] ? ahead : null
        ahead = null
        index = i
        const song = current
        if (!song) return
        streamTask = null
        finder = null
        waitsAt = 0
        broughtBack = false
        if (nameOnly(song)) {
            AudioPlayer.stop(true)
            lookFor(song, found => {
                if (found) { queue.missed = 0; queue.go(queue.index); return }
                AudioPlayer.stop()
                Router.toast(qsTr("%1 is not on your sources").arg(song.title), "info")
                if (++queue.missed < 5 && queue.position(queue.index) < queue.songs.length - 1) queue.next()
                else queue.missed = 0
            })
        } else if (song.audio) {
            AudioPlayer.load(KeptSongs.streamOf(song.id || "").url || song.audio, startAt || 0)
        } else if (ready) {
            AudioPlayer.load(ready.url, startAt || 0, ready.headers, ready.gain, ready.plain)
            Music.played(song)
        } else {
            AudioPlayer.stop(true)
            const task = Music.streamOf(song, again === true)
            streamTask = task
            task.finished.connect(r => {
                if (queue.streamTask !== task || queue.current !== song) return
                AudioPlayer.load(r.url, startAt || 0, r.headers || ({}), queue.gainOf(r), r.plain || "")
                if (!again) Music.played(song)
            })
            task.failed.connect(e => {
                if (queue.streamTask !== task) return
                AudioPlayer.stop()
                queue.waitsAt = startAt || 0
                // Offline the next one has no chance either.
                if (App.offline()) Router.toast(e, "error")
                else queue.leaveOut(e)
            })
        }
        arrived(song)
    }

    // ---------------------------------------------- the queue after a restart
    // Kept on this device as it changes: not SoundCloud's, which is for the
    // session only, and nothing in incognito.
    property bool keeping: false
    property bool listChanged: false
    property int keptFrom: 0
    readonly property int keptMost: 500
    function listNew() { if (keeping) { listChanged = true; keeper.restart() } }
    onSongsChanged: listNew()
    onOrderChanged: listNew()
    onRepeatChanged: listNew()
    onIndexChanged: if (keeping) keeper.restart()
    property Timer keeper: Timer { interval: 500; onTriggered: queue.keep() }
    function keep() {
        if (!keeping || App.settings.incognito) return
        const mine = active && current.source !== ":soundcloud"
        // (Of a very long one, what is around the song playing.)
        const at = position(index), many = songs.length > keptMost
        if (mine && many && (at < keptFrom || at >= keptFrom + keptMost - 50)) listChanged = true
        if (listChanged) {
            listChanged = false
            keptFrom = mine && many ? Math.max(0, Math.min(songs.length - keptMost, at - 100)) : 0
            Music.keepQueue(!mine ? {} : { songs: many ? order.slice(keptFrom, keptFrom + keptMost).map(i => songs[i]) : songs,
                                           order: many ? [] : order, repeat: repeat, shuffle: shuffle })
        }
        if (mine) keepPlace()
    }
    function keepPlace() {
        if (!keeping || !current || current.source === ":soundcloud" || App.settings.incognito) return
        const there = AudioPlayer.source !== "" || broughtBack ? AudioPlayer.position : waitsAt
        Music.keepQueuePlace(songs.length > keptMost ? position(index) - keptFrom : index, current.id || "", Math.floor(there))
    }
    property var keptTask: null
    // Until its first song plays.
    property bool broughtBack: false
    function askBack() {
        const task = Music.keptQueue()
        keptTask = task
        task.finished.connect(kept => { queue.bringBack(kept); queue.keeping = true })
        task.failed.connect(() => queue.keeping = true)
    }
    function bringBack(kept) {
        const list = Array.from((kept || {}).songs || []).filter(s => s && (s.audio || s.source || s.local))
        if (active || !list.length || App.settings.incognito) return
        const at = (list[kept.index] || {}).id === kept.id ? kept.index : list.findIndex(s => s.id === kept.id)
        const sequence = Array.from(kept.order || [])
        shuffle = kept.shuffle === true
        repeat = kept.repeat || "off"
        songs = list
        index = Math.max(0, at)
        order = sequence.length === list.length && list.every((_, i) => sequence.indexOf(i) >= 0) ? sequence : list.map((_, i) => i)
        broughtBack = true
        AudioPlayer.waitAt(at < 0 ? 0 : kept.at || 0, Number(current.duration) || 0)
    }

    // -------------------------------------------- a song that does not play
    // Its link is asked for once more (one goes stale while a song waits
    // paused) and it goes on from the same moment; then the next one plays,
    // three in a row at most.
    property string askedAgain: ""
    property int leftOut: 0
    // Where the song goes on when Play is pressed after all that.
    property real waitsAt: 0
    function wontPlay(text) {
        const song = current
        if (!song) return
        if (!song.audio && askedAgain !== song.id && !App.offline()) {
            askedAgain = song.id
            return go(index, AudioPlayer.position, true)
        }
        leaveOut(text)
    }
    function leaveOut(text) {
        Router.toast(text, "error")
        if (repeat !== "one" && songs.length > 1 && hasNext && ++leftOut < 3) next()
        else leftOut = 0
    }
    property Timer playsFine: Timer {
        interval: 10000
        running: AudioPlayer.playing
        onTriggered: {
            queue.askedAgain = ""
            queue.leftOut = 0
            if (queue.picked && !App.settings.incognito) Music.notePick(queue.picked)
            queue.picked = null
        }
    }
    function arrived(song) {
        AudioPlayer.showControls(song.title, artistsOf(song) || song.anime || song.album || "", song.cover || "", song.album || song.anime || "")
        if (repeat === "off" && position(index) === songs.length - 1 && radioAfter !== song.id && App.settings.musicRadio !== false)
            radioFrom(song, false)
    }

    // ------------------------------------------------------------ next song
    // Even volume (Settings: musicEvenVolume): a source that says how loud a
    // song is has it brought to the same level, up a little, down as needed.
    readonly property bool even: App.settings.musicEvenVolume !== false
    onEvenChanged: { AudioPlayer.setEven(even); AudioPlayer.setGain(even ? loudGain : 0) }
    // Songs fade into each other (Settings: musicFade), in seconds.
    readonly property real fade: Number(App.settings.musicFade || 0)
    onFadeChanged: AudioPlayer.fade = fade
    Component.onCompleted: { AudioPlayer.setEven(even); AudioPlayer.fade = fade; AudioPlayer.setSound(sound); askBack() }
    // How songs sound (SoundSheet): the speed, the pitch in half tones, ten
    // bands in dB, less voice, silence skipped.
    readonly property var sound: ({
        speed: Number(App.settings.musicSpeed || 1), pitch: Number(App.settings.musicPitch || 0),
        bands: App.settings.musicBands && App.settings.musicBands.length === 10 ? Array.from(App.settings.musicBands).map(Number) : equalisers[0].bands,
        lessVoice: App.settings.musicLessVoice === true, skipSilence: App.settings.musicSkipSilence === true })
    onSoundChanged: AudioPlayer.setSound(sound)
    readonly property bool soundChanged: sound.speed !== 1 || sound.pitch !== 0 || sound.lessVoice || sound.skipSilence || equaliser !== "flat"
    function resetSound() {
        App.setSetting("musicSpeed", 1)
        App.setSetting("musicPitch", 0)
        App.setSetting("musicBands", [])
        App.setSetting("musicLessVoice", false)
        App.setSetting("musicSkipSilence", false)
    }
    readonly property var equalisers: [
        { value: "flat", label: qsTr("Flat"), bands: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
        { value: "bass", label: qsTr("More bass"), bands: [7, 6, 5, 3, 1, 0, 0, 0, 0, 0] },
        { value: "treble", label: qsTr("More treble"), bands: [0, 0, 0, 0, 0, 1, 2, 4, 5, 6] },
        { value: "voice", label: qsTr("Voice"), bands: [-3, -2, -1, 1, 3, 4, 4, 3, 1, 0] },
        { value: "rock", label: qsTr("Rock"), bands: [5, 4, 3, 1, -1, -1, 1, 3, 4, 4] },
        { value: "pop", label: qsTr("Pop"), bands: [-1, 0, 2, 3, 4, 3, 1, 0, -1, -1] },
        { value: "electronic", label: qsTr("Electronic"), bands: [5, 4, 2, 0, -1, 1, 0, 2, 4, 5] },
        { value: "acoustic", label: qsTr("Acoustic"), bands: [4, 4, 3, 1, 2, 1, 2, 3, 3, 2] },
        { value: "classical", label: qsTr("Classical"), bands: [4, 3, 2, 2, -1, -1, 0, 2, 3, 4] }]
    readonly property string equaliser: {
        const now = sound.bands.join()
        const known = equalisers.find(e => e.bands.join() === now)
        return known ? known.value : "own"
    }
    property real loudGain: 0
    function gainOf(stream) {
        loudGain = stream && stream.loudness ? Math.max(-15, Math.min(4, -stream.loudness)) : 0
        return even ? loudGain : 0
    }
    // The song after this one, when there is one and it may be asked for
    // before its turn.
    readonly property var following: {
        if (!current || repeat === "one" || current.source === ":soundcloud") return null
        const at = position(index)
        const i = at < songs.length - 1 ? order[at + 1] : repeat === "all" ? order[0] : -1
        return i >= 0 && i !== index ? songs[i] || null : null
    }
    // {song, url, plain, headers, gain, handed}: where it plays, asked once this
    // one has played a little (its last minute for a source whose links may
    // not last), and handed to the player shortly before the end.
    property var ahead: null
    property var aheadTask: null
    property string aheadFailed: ""
    onFollowingChanged: {
        if (!ahead || ahead.song === following) return
        if (ahead.handed) AudioPlayer.lineUp("")
        ahead = null
    }
    property Timer aheadTimer: Timer {
        interval: 3000
        repeat: true
        running: AudioPlayer.playing && queue.following !== null && !(queue.ahead && queue.ahead.handed)
        onTriggered: queue.prepare()
    }
    function prepare() {
        const song = following
        if (!song || AudioPlayer.duration <= 0) return
        const left = AudioPlayer.duration - AudioPlayer.position
        if (nameOnly(song)) {
            if (left < 60 && !finding && aheadFailed !== song.id) lookFor(song, found => { if (!found) queue.aheadFailed = song.id })
            return
        }
        if (!ahead) {
            if (song.audio) ahead = { song: song, url: song.audio, plain: "", headers: ({}), gain: 0, handed: false }
            else if (aheadFailed !== song.id && !(aheadTask && aheadTask.loading) && (song.source === ":ytm" || left < 60)) {
                const task = Music.streamOf(song)
                aheadTask = task
                task.finished.connect(r => {
                    if (queue.aheadTask !== task || queue.following !== song || queue.ahead) return
                    const loud = r.loudness ? Math.max(-15, Math.min(4, -r.loudness)) : 0
                    queue.ahead = { song: song, url: r.url, plain: r.plain || "", headers: r.headers || ({}), gain: queue.even ? loud : 0, loud: loud, handed: false }
                    if (AudioPlayer.duration - AudioPlayer.position < 25) queue.prepare()
                })
                task.failed.connect(() => queue.aheadFailed = song.id)
            }
        }
        if (ahead && !ahead.handed && left < 25) {
            AudioPlayer.lineUp(ahead.url, ahead.headers, ahead.gain, ahead.plain)
            ahead = Object.assign({}, ahead, { handed: true })
        }
    }
    // It ended and the player went on to the one lined up.
    function wentOn() {
        const song = ahead ? ahead.song : following
        loudGain = ahead ? ahead.loud || 0 : 0
        const i = songs.indexOf(song)
        ahead = null
        streamTask = null
        if (i < 0) return next()
        index = i
        if (!song.audio) Music.played(song)
        arrived(song)
    }

    // Time listened, for Wrapped (Activity.listened): written every 15 s
    // while a song plays, the rest when it stops or changes.
    property real listenedFrom: 0
    property var listenedSong: null
    function countListening() {
        if (listenedFrom > 0 && listenedSong) {
            const seconds = Math.round((Date.now() - listenedFrom) / 1000)
            if (seconds > 0 && listenedSong.source !== ":soundcloud") Activity.listened(listenedSong, seconds, AudioPlayer.position)
            if (seconds > 0) hear(listenedSong, seconds)
        }
        const on = AudioPlayer.playing && current !== null
        listenedFrom = on ? Date.now() : 0
        listenedSong = on ? current : null
        keepPlace()
        if (on && Scrobbler.active && (hearing.song !== current || !hearing.told)) hear(current, 0)
    }
    // Last.fm and ListenBrainz: a song counts once half of it, or four
    // minutes, were heard; one from the start again counts again.
    property var hearing: ({ song: null })
    function hear(song, seconds) {
        if (!Scrobbler.active) return
        const mine = song === current
        if (hearing.song !== song || (hearing.sent && mine && AudioPlayer.position < Math.max(seconds, 5)))
            hearing = { song: song, from: Date.now() - seconds * 1000, seconds: 0, length: 0, told: false, sent: false }
        const h = hearing
        h.seconds += seconds
        if (mine && AudioPlayer.duration > 0) h.length = AudioPlayer.duration
        const length = h.length || Number(song.duration) || 0
        if (mine && !h.told) { h.told = true; Scrobbler.playing(song, length) }
        if (!h.sent && length >= 30 && h.seconds >= Math.min(240, length / 2)) { h.sent = true; Scrobbler.heard(song, length, h.from) }
    }
    onCurrentChanged: { countListening(); tellPresence() }

    // The song on Discord (Settings → Connections).
    function tellPresence() {
        if (Presence.available) Presence.listen(current || {}, AudioPlayer.playing, AudioPlayer.position, AudioPlayer.duration)
    }
    // (A jump to another place; Presence leaves out what changes nothing.)
    property Timer presenceBeat: Timer { interval: 5000; repeat: true; running: AudioPlayer.playing && Presence.connected; onTriggered: queue.tellPresence() }
    property Timer listening: Timer {
        interval: 15000
        repeat: true
        running: AudioPlayer.playing && queue.current !== null
        onRunningChanged: { queue.countListening(); queue.tellPresence() }
        onTriggered: queue.countListening()
    }

    property Connections player: Connections {
        target: AudioPlayer
        function onFinished() {
            if (queue.repeat === "one") { AudioPlayer.seek(0); AudioPlayer.play(); return }
            if (queue.hasNext) queue.next()
        }
        function onAdvanced() { queue.wentOn() }
        function onDurationChanged() { queue.tellPresence() }
        function onFailed() { queue.wontPlay(qsTr("%1 can't be played").arg(queue.current ? queue.current.title : "")) }
        function onWanted() { if (queue.current && !queue.resolving && !queue.finding) queue.go(queue.index, queue.broughtBack ? AudioPlayer.position : queue.waitsAt) }
        function onDeviceRefused(name) { queue.wontPlay(qsTr("%1 can't play this song").arg(name)) }
        function onDeviceLost(name) { Router.toast(qsTr("%1 stopped answering").arg(name), "error") }
        function onNextRequested() { queue.next() }
        function onPreviousRequested() { queue.previous() }
    }
}
