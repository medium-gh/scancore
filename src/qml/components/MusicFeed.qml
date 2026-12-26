import QtQuick
import Scancore

// Music's songs and where they come from: every source (your files, saved
// songs, SoundCloud, installed music extensions), the one chosen, and what
// each has to show. The Music page and the TV's draw it.
Item {
    id: feed
    // Its sources only, nothing asked of them (Settings).
    property bool quiet: false

    // ---------------------------------------------------------------- sources
    readonly property var providers: { App.dependOn(Extensions.revision); return Music.sources() }
    function colorFor(key) { return MusicQueue.sourceColor(key) }
    // Every source: {key, name, icon, color, kind, caps}.
    readonly property var allSources: {
        const out = [
            { key: "files", name: qsTr("Your files"), icon: "folder-open", kind: "files", caps: [qsTr("Search"), qsTr("Lyrics")] },
            { key: "saved", name: qsTr("Saved"), icon: "heart", kind: "saved", caps: [qsTr("Search")] }
        ]
        for (const p of providers)
            out.push(p.key === ":soundcloud"
                ? { key: p.key, name: "SoundCloud", icon: "cloud", kind: "cloud", caps: [qsTr("Feeds")] }
                : { key: p.key, name: p.name, icon: "puzzle", kind: "extension", site: p.site || "", caps: [qsTr("Search"), qsTr("Popular")] })
        return out.map(s => Object.assign(s, { color: colorFor(s.key) }))
    }
    readonly property var order: Array.from(App.settings.musicSourceOrder || [])
    readonly property var off: Array.from(App.settings.musicSourcesOff || [])
    readonly property var ordered: {
        const rank = (k) => { const i = order.indexOf(k); return i < 0 ? 1000 + allSources.findIndex(s => s.key === k) : i }
        return allSources.slice().sort((a, b) => rank(a.key) - rank(b.key))
    }
    readonly property var live: ordered.filter(s => off.indexOf(s.key) < 0)
    function sourceOf(key) { return allSources.find(s => s.key === key) || null }
    function setOrder(keys) { App.setSetting("musicSourceOrder", keys) }
    function setOn(key, on) {
        const rest = off.filter(k => k !== key)
        App.setSetting("musicSourcesOff", on ? rest : rest.concat([key]))
    }

    // The pill chosen: "all" or a source's key. (Older choices: "extensions"
    // is All now.)
    readonly property string from: {
        const f = App.settings.musicFrom || "all"
        return live.some(s => s.key === f) ? f : "all"
    }
    readonly property var current: sourceOf(from)
    readonly property bool cloud: !ytm && from === ":soundcloud"
    // YouTube Music in place of the sources (Settings: musicMode).
    readonly property bool ytm: App.settings.musicMode === "ytm"
    onYtmChanged: { view = 0; if (!ytm) askAll(); loadOwn() }
    function pick(key) { App.setSetting("musicFrom", key); view = 0 }

    // Music app mode: a source with a home of its own (moods as tabs,
    // shelves of songs, albums, artists and playlists) shows that instead
    // of a list of popular songs. Its last home stays while another tab
    // loads. Settings: musicAppOff (sources shown as plain lists).
    property var appTasks: ({})
    property var appLast: ({})
    readonly property var appOff: Array.from(App.settings.musicAppOff || [])
    readonly property bool appOn: !ytm && sourceOf(from)?.kind === "extension" && appOff.indexOf(from) < 0
    readonly property var app: appOn ? appLast[from] || null : null
    readonly property var appTask: appTasks[from] || null
    readonly property bool appLoading: appOn && !!appTask && appTask.loading
    function loadApp(tab) {
        const key = from
        const task = Music.appHome(key, tab || "")
        task.finished.connect(r => {
            if (r.unsupported) return
            MusicQueue.markApp(key)
            const last = Object.assign({}, feed.appLast)
            last[key] = r
            feed.appLast = last
        })
        const tasks = Object.assign({}, appTasks)
        tasks[key] = task
        appTasks = tasks
    }
    function hasApp(key) { return !!appLast[key] }
    function setAppOn(key, on) {
        const rest = appOff.filter(k => k !== key)
        App.setSetting("musicAppOff", on ? rest : rest.concat([key]))
    }
    onFromChanged: { if (appOn && !quiet && !appTasks[from]) loadApp(""); loadOwn() }
    onAppOnChanged: if (appOn && !quiet && !appTasks[from]) loadApp("")

    // A source's own views (the strip under the pills): an app's tabs.
    property int view: 0
    readonly property var views: ytm ? [qsTr("Home"), qsTr("Explore"), qsTr("Library")]
        : app && app.tabs.length > 1 ? app.tabs.map(t => t.title)
        : from === "files" ? [qsTr("Songs"), qsTr("Albums"), qsTr("Artists"), qsTr("Folders")]
        : from === "saved" ? [qsTr("Songs"), qsTr("Playlists"), qsTr("Artists")] : []
    readonly property string viewName: ytm ? "ytm" : app ? "app"
        : from === "files" ? ["songs", "albums", "artists", "folders"][view] || "songs"
        : from === "saved" ? ["songs", "playlists", "artists"][view] || "songs" : "songs"
    function pickView(i) {
        view = i
        if (app && app.tabs[i]) loadApp(app.tabs[i].id)
    }

    // ---------------------------------------------------------------- songs
    readonly property var folders: Array.from(App.settings.musicFolders || [])
    readonly property bool filesOn: live.some(s => s.key === "files")
    property var localTask: null
    readonly property var mine: localTask && localTask.ok ? Array.from(localTask.result) : []
    function loadFiles() { if (!quiet) localTask = filesOn && folders.length ? Music.localSongs() : null }
    readonly property var saved: { App.dependOn(Music.libraryRevision); return Music.library() }
    // The user's own playlists, as items of a shelf.
    readonly property var playlists: {
        App.dependOn(Playlists.revision)
        return quiet ? [] : Playlists.all().map(p => Object.assign(p, { kind: "playlist", source: ":own", subtitle: p.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(p.count) }))
    }

    // What was listened to says what else there is ("Because you played"),
    // in All and at each extension. Kept: there at once, and a newer one
    // waits for the next visit unless it comes before anything was touched.
    // Your own songs to hear now: by those heard most and with a heart first,
    // none from the last days, two of an artist at most, others each day.
    property var taste: null
    function chance(text) {
        let h = 2166136261
        for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 16777619)
        h = Math.imul(h ^ (h >>> 15), 2246822507)
        return ((h ^ (h >>> 13)) >>> 0) / 4294967296
    }
    function picksOf(list, most) {
        if (!taste) return list.slice(0, most)
        const day = Math.floor(Date.now() / 864e5) + "|"
        const scored = list.map(s => {
            let near = 0
            for (const a of (s.artists || [])) near = Math.max(near, taste.artists[a.toLowerCase()] || 0)
            const days = taste.heard[s.id]
            return { s: s, n: near + chance(day + s.id) * 0.8 - (days === undefined ? 0 : days < 4 ? 2 : 0.3) }
        }).sort((a, b) => b.n - a.n)
        const out = [], by = {}, rest = []
        for (const x of scored) {
            const a = (x.s.artists || [])[0] || ""
            if (out.length >= most) break
            if (a && by[a] >= 2) { rest.push(x.s); continue }
            by[a] = (by[a] || 0) + 1
            out.push(x.s)
        }
        return out.concat(rest.slice(0, most - out.length))
    }
    property bool held: false
    property var own: []
    property real ownAt: 0
    property var ownTask: null
    property string ownOf: ""
    property real came: 0
    function loadOwn() {
        if (quiet) return
        if (!held || !taste) taste = Music.taste()
        // Not `current`: it is still the last one while `from` changes.
        const key = ytm || !(from === "all" ? extensionsOn.length : sourceOf(from)?.kind === "extension") ? "" : from
        const kept = key ? Music.mineKept(key) : ({})
        if (key !== ownOf || (kept.at || 0) !== ownAt) { own = kept.shelves || []; ownAt = kept.at || 0 }
        const asking = key === ownOf && ownTask && ownTask.loading
        ownOf = key
        came = Date.now()
        if (!key || !kept.stale || asking) return
        const t = Music.mine(key), first = !own.length
        ownTask = t
        const show = r => {
            if (feed.ownTask !== t || feed.ownOf !== key || feed.held || !(first || Date.now() - feed.came < 1200)) return
            feed.own = r.shelves || []
            feed.ownAt = r.at || 0
        }
        if (first) t.progressed.connect(show)
        t.finished.connect(show)
    }
    onVisibleChanged: if (visible) loadOwn()

    // Each extension that is on: its popular songs.
    property var popular: ({})
    readonly property var extensionsOn: live.filter(s => s.kind === "extension")
    function ask(key) {
        const p = Object.assign({}, popular)
        p[key] = Music.popularSource(key)
        popular = p
    }
    function askAll() {
        if (ytm || quiet) return
        const p = {}
        for (const s of extensionsOn) p[s.key] = popular[s.key] && !popular[s.key].loading && popular[s.key].ok ? popular[s.key] : Music.popularSource(s.key)
        popular = p
    }
    function songsOf(key) { const t = popular[key]; return t && t.ok ? Array.from(t.result) : [] }
    // The first source in view that did not answer.
    readonly property var failing: {
        for (const s of extensionsOn) {
            if (from !== "all" && from !== s.key) continue
            const t = popular[s.key]
            if (t && !t.loading && !t.ok) return s
        }
        return null
    }
    readonly property bool retrying: !!failing && !!popular[failing.key] && popular[failing.key].loading

    Component.onCompleted: { if (quiet) return; loadFiles(); askAll(); if (appOn) loadApp(""); loadOwn() }
    onFoldersChanged: loadFiles()
    onFilesOnChanged: loadFiles()
    onExtensionsOnChanged: { askAll(); if (from === "all") loadOwn() }

    function tag(song) {
        const key = MusicQueue.sourceKey(song)
        return { name: MusicQueue.sourceName(song), color: colorFor(key) }
    }
    // Quick picks: the source's songs, or a mix of every source's: what goes
    // with the songs played, or what is popular while nothing was.
    readonly property var quick: {
        if (from === "files") return mine
        if (from === "saved") return saved
        if (current && current.kind === "extension") return songsOf(from)
        const lists = []
        if (live.some(s => s.key === "saved")) lists.push(picksOf(saved, 12))
        if (filesOn) lists.push(picksOf(mine, 12))
        if (from === "all" && own.length) for (const s of own) lists.push(s.items.slice(0, 8))
        else for (const s of extensionsOn) lists.push(songsOf(s.key).slice(0, 8))
        const out = [], seen = {}
        for (let i = 0; out.length < 24 && lists.some(l => i < l.length); i++)
            for (const l of lists)
                if (i < l.length && !seen[l[i].id]) { seen[l[i].id] = true; out.push(l[i]) }
        return out
    }
    // (All has the first of each in Quick picks.)
    readonly property var ownShelves: from !== "all" ? (view === 0 ? own : [])
        : own.map(s => Object.assign({}, s, { items: s.items.slice(8) })).filter(s => s.items.length > 3)
    readonly property string quickTitle: from === "all" ? qsTr("Quick picks") : from === "files" ? qsTr("Your songs")
        : from === "saved" ? qsTr("Saved songs") : current ? qsTr("Popular on %1").arg(current.name) : ""
    readonly property var albums: {
        const out = [], by = {}
        for (const s of mine) {
            const k = s.album || ""
            if (!by[k]) { by[k] = { title: k || qsTr("Other songs"), cover: s.cover || "", artist: (s.artists || []).join(", "), songs: [] }; out.push(by[k]) }
            by[k].songs.push(s)
        }
        return out
    }
    function artistsIn(list) {
        const out = [], by = {}
        for (const s of list) for (const a of (s.artists || [])) {
            if (!by[a]) { by[a] = { name: a, cover: s.cover || "", songs: [] }; out.push(by[a]) }
            by[a].songs.push(s)
        }
        return out.sort((a, b) => b.songs.length - a.songs.length)
    }
    // The long list under the header, when a source's songs are the view.
    readonly property var listed: viewName !== "songs" ? [] : from === "files" ? mine : from === "saved" ? saved
        : current && current.kind === "extension" ? songsOf(from) : []
    function shuffle(list, of = null) {
        if (!list.length) return
        MusicQueue.shuffle = true
        MusicQueue.playList(list, Math.floor(Math.random() * list.length), of)
        Router.toast(qsTr("Shuffling %1 songs").arg(list.length))
    }
    function folderName(path) { return Router.folderName(path) }
}
