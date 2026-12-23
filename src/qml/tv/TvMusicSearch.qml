import QtQuick
import Scancore

// Music's search on the TV: the keypad at the left, what was found at the
// right, from every source at once or one of them (YouTube Music: one
// kind of thing).
TvStage {
    id: search
    property var tv: null
    // The Music page's sources and songs.
    property var feed: null
    readonly property bool ytm: App.settings.musicMode === "ytm"
    property string query: ""
    property string kind: ""

    property var tasks: []
    property var ytmTask: null
    property var ytmLast: null
    property var kindsLast: []
    property var extra: []
    property string next: ""
    property var moreTask: null
    onQueryChanged: { if (query.trim().length < 2) clear(); wait.restart() }
    function clear() { tasks = []; ytmTask = null; ytmLast = null; extra = []; next = "" }
    Timer { id: wait; interval: 420; onTriggered: search.run() }
    function run() {
        const q = query.trim()
        if (q.length < 2) return
        extra = []
        next = ""
        if (ytm) {
            const t = Music.ytmSearch(q, kind)
            ytmTask = t
            t.finished.connect(r => {
                if (search.ytmTask !== t) return
                search.ytmLast = r
                search.next = r.next || ""
                if ((r.filters || []).length) search.kindsLast = r.filters
            })
            return
        }
        tasks = feed ? feed.live.filter(s => s.kind === "extension" || s.kind === "cloud").map(s => ({ key: s.key, task: Music.searchSource(s.key, q) })) : []
    }
    function more() {
        if (!ytm || !next || moreTask && moreTask.loading) return
        const t = Music.ytmSearch(query.trim(), kind, next)
        moreTask = t
        t.finished.connect(r => {
            if (search.moreTask !== t) return
            search.extra = search.extra.concat(r.items || r.songs || [])
            search.next = r.next || ""
        })
    }
    function matches(list) {
        const q = query.trim().toLowerCase()
        return list.filter(s => [s.title, (s.artists || []).join(" "), s.album || "", s.anime || ""].join(" ").toLowerCase().includes(q))
    }
    readonly property bool busy: ytm ? !!ytmTask && ytmTask.loading : tasks.some(t => t.task.loading)
    // [{ value, label, count, tint, songs }]
    readonly property var groups: {
        if (ytm || !feed || query.trim().length < 2) return []
        const out = []
        for (const s of feed.live) {
            const t = tasks.find(x => x.key === s.key)
            const songs = s.key === "files" ? matches(feed.mine) : s.key === "saved" ? matches(feed.saved) : t && t.task.ok ? Array.from(t.task.result) : []
            if (songs.length) out.push({ value: s.key, label: s.name, count: String(songs.length), tint: s.color, songs: songs })
        }
        return out
    }
    readonly property var kinds: ytm ? (query.trim().length < 2 ? [] : [{ value: "", label: qsTr("All") }].concat(kindsLast.map(f => ({ value: f.id, label: f.title }))))
        : groups.length > 1 ? [{ value: "", label: qsTr("All") }].concat(groups) : []
    readonly property var rows: {
        if (ytm) {
            if (!ytmLast) return []
            if (kind) return (ytmLast.items || []).concat(extra)
            const out = []
            for (const s of ytmLast.shelves || []) out.push(...s.items.slice(0, s.kind === "songs" ? 6 : 3))
            return out
        }
        if (kind) return (groups.find(g => g.value === kind) || { songs: [] }).songs
        // The best of each source, in turns.
        const out = []
        for (let i = 0; i < 12; ++i) for (const g of groups) if (g.songs[i]) out.push(g.songs[i])
        return out
    }
    readonly property var recent: { App.dependOn(Music.ytmRevision); return App.settings.incognito ? [] : (ytm ? Array.from(Music.ytmSearches()) : MusicQueue.recentQueries).slice(0, 2) }
    function remember() { if (ytm) Music.ytmAddSearch(query.trim()); else MusicQueue.rememberSearch(query.trim()) }

    // -------------------------------------------------------------- focus
    // "keys", "kinds" or "results".
    property string zone: "keys"
    function focusIn() {
        if (zone === "results" && !rows.length) zone = "keys"
        if (zone === "kinds" && !kinds.length) zone = "keys"
        if (zone === "kinds") kindBar.focusIn()
        else if (zone === "results") list.forceActiveFocus()
        else pad.focusIn()
    }
    function go(z) { zone = z; focusIn() }
    Component.onCompleted: enter(100)
    Keys.onPressed: (event) => {
        if (pad.pressed(event)) { event.accepted = true; return }
        if (zone === "kinds" && event.key === Qt.Key_Down) { event.accepted = true; go("results") }
    }

    TvKeypad {
        id: pad
        x: 120
        y: 120
        placeholder: qsTr("Songs, artists, albums")
        recent: search.recent
        opacity: search.rise(0)
        transform: Translate { y: search.lift(0) }
        onQueryChanged: search.query = query
        onActiveFocusChanged: if (activeFocus) search.zone = "keys"
        onAccepted: search.remember()
        onLeaving: (d) => { if (d === "right") { if (search.rows.length) { list.jump(0); search.go("results") } else search.go("kinds") } }
    }
    Item {
        x: 660
        y: 120
        width: 1164
        height: parent.height - y
        opacity: search.rise(100)
        transform: Translate { y: search.lift(100) }
        TvPillBar {
            id: kindBar
            y: 12
            width: parent.width
            pill: 56
            options: search.kinds
            selected: search.kind
            onActiveFocusChanged: if (activeFocus) search.zone = "kinds"
            onPicked: (v) => { search.kind = v; list.jump(0); if (search.ytm) { search.extra = []; search.run() } }
            onLeaving: (d) => { if (d === "left") search.go("keys") }
        }
        TvSongs {
            id: list
            y: search.kinds.length ? 96 : 0
            width: parent.width
            height: parent.height - y
            rows: search.rows
            sources: !search.ytm && !search.kind && search.groups.length > 1
            onActiveFocusChanged: if (activeFocus) search.zone = "results"
            onLeaving: (d) => { if (d === "left") search.go("keys"); else if (d === "up" && search.kinds.length) search.go("kinds") }
            onWanted: search.more()
            onMenu: (i) => { const r = search.rows[i]; if (list.isSong(r)) search.tv.songMenu(r); else Router.openMusicItem(r) }
            onPlayed: (i) => {
                const r = search.rows[i]
                search.remember()
                if (!list.isSong(r)) { Router.openMusicItem(r); return }
                if (search.ytm) { MusicQueue.playList([r], 0); MusicQueue.radioFrom(r, true) }
                else MusicQueue.playList(search.rows.filter(x => (x.source === ":soundcloud") === (r.source === ":soundcloud")), search.rows.filter(x => (x.source === ":soundcloud") === (r.source === ":soundcloud")).indexOf(r))
                Router.openNowPlaying()
            }
        }
        Spinner { x: 14; y: 110; size: 40; visible: search.busy && !search.rows.length }
        Text {
            x: 14
            y: 104
            visible: search.query.trim().length >= 2 && !search.busy && !wait.running && !search.rows.length
            text: qsTr("No matches")
            color: Tv.textFaint
            font.family: Tv.sans
            font.pixelSize: 28
        }
    }
}
