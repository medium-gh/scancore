import QtQuick
import Scancore

// YouTube Music's Home, Explore and Library as lists: what was played here
// first, then its own shelves. The Music page and the TV's draw it.
Item {
    id: feed
    property string tab: "home"
    // Another list from its top.
    signal fresh()

    // ---------------------------------------------------------------- home
    property string mood: ""
    property var homeTask: null
    property var home: null
    property var homeMore: null
    property var moods: []
    function loadHome(m) {
        mood = m
        const t = Music.ytmHome(m)
        homeTask = t
        homeMore = null
        t.finished.connect(r => {
            if (feed.homeTask !== t) return
            if ((r.tabs || []).length) feed.moods = r.tabs.filter(x => x.title !== "Podcasts")
            feed.home = r
            feed.fresh()
        })
    }
    function moreHome() {
        if (tab !== "home" || ownHome || !home || !home.next || (homeMore && homeMore.loading) || (homeTask && homeTask.loading)) return
        const t = Music.ytmHome(mood, home.next)
        homeMore = t
        t.finished.connect(r => {
            if (feed.homeMore !== t) return
            feed.home = Object.assign({}, feed.home, { shelves: feed.home.shelves.concat(r.shelves || []), next: r.next || "" })
        })
    }

    readonly property var history: { App.dependOn(Music.ytmRevision); return Music.ytmHistory() }
    readonly property var savedItems: { App.dependOn(Music.ytmRevision); return Music.ytmSaved() }
    // Newer lists show right after coming here, before anything was touched;
    // later ones wait for the next visit.
    property bool held: false
    property real came: 0
    function late() { return held || Date.now() - came > 1200 }
    onVisibleChanged: if (visible) visit()
    function visit() {
        came = Date.now()
        if (quickNext) { quick = quickNext; quickNext = null }
        loadMine()
        loadQuick()
    }
    // Quick picks: a radio after the last song played.
    property var quick: []
    property var quickNext: null
    property var quickTask: null
    property string quickSeed: ""
    function loadQuick() {
        const seed = history.length ? history[0] : null
        if (!seed || !seed.raw || seed.id === quickSeed) return
        quickSeed = seed.id
        const t = Music.ytmRadio({ videoId: seed.raw.videoId })
        quickTask = t
        t.finished.connect(r => {
            if (feed.quickTask !== t) return
            const songs = r.songs.filter(s => s.id !== seed.id).slice(0, 20)
            if (feed.quick.length && feed.late()) feed.quickNext = songs
            else feed.quick = songs
        })
        t.failed.connect(() => { if (feed.quickTask === t) feed.quickSeed = "" })
    }
    // Speed dial: the songs played most, then albums and artists saved.
    readonly property var speedDial: {
        const songs = history.slice().sort((a, b) => (b.plays - a.plays) || (b.playedAt - a.playedAt))
        return songs.slice(0, 9).concat(savedItems).slice(0, 9)
    }
    // Songs played often that haven't been for two weeks.
    readonly property var forgotten: history.filter(s => s.plays >= 3 && Date.now() - s.playedAt > 14 * 864e5).slice(0, 20)
    readonly property bool personal: mood === ""
    // Signed out, YouTube Music only goes by where the connection is: what
    // was played here makes the Home instead, once there is enough of it.
    readonly property bool signedIn: !!Music.ytmAccount.name
    property var mineTask: null
    property var mine: ({})
    // Nothing to make one from yet: artists can be picked for it.
    readonly property bool canPick: !signedIn
    readonly property bool blank: canPick && !history.length && !savedItems.length
    // `anew`: other artists were picked.
    function loadMine(anew) {
        const kept = signedIn || anew ? ({}) : Music.ytmMineKept()
        if ((kept.at || 0) !== (mine.at || 0)) mine = kept
        if (signedIn || !(history.length || savedItems.some(i => i.kind === "artist"))) return
        if (!anew && (!kept.stale || (mineTask && mineTask.loading))) return
        const t = Music.ytmMine(), first = !(mine.shelves || []).length
        mineTask = t
        // (While nothing is shown yet, each shelf as it comes in.)
        if (first) t.progressed.connect(r => { if (feed.mineTask === t) feed.mine = r })
        t.finished.connect(r => { if (feed.mineTask === t && (first || !feed.late())) feed.mine = r })
    }
    Connections {
        target: Router
        function onArtistsPicked() { feed.loadMine(true) }
    }
    readonly property bool ownHome: personal && !signedIn && (mine.shelves || []).length >= 2
    readonly property var homeShelves: ownHome ? mine.shelves : home ? home.shelves : []

    // ---------------------------------------------------------------- explore
    property var exploreTask: null
    readonly property var explore: exploreTask && exploreTask.ok ? exploreTask.result : null
    readonly property var doors: explore && explore.shelves.length && explore.shelves[0].items.every(i => i.kind === "page") ? explore.shelves[0].items.filter(i => !/podcast/i.test(i.raw.browseId)) : []
    readonly property var exploreShelves: explore ? explore.shelves.slice(doors.length ? 1 : 0) : []

    // ---------------------------------------------------------------- library
    property string shelf: "songs"
    readonly property var likedSongs: { App.dependOn(Music.libraryRevision); return Music.library().filter(s => s.source === ":ytm") }
    readonly property var libraryItems: savedItems.filter(i => shelf === "albums" ? i.kind === "album" || i.kind === "single"
        : shelf === "artists" ? i.kind === "artist" : shelf === "playlists" ? i.kind === "playlist" || i.kind === "mix" : false)
    // The user's own playlists, as items of a shelf.
    readonly property var playlists: {
        App.dependOn(Playlists.revision)
        return Playlists.all().map(p => Object.assign(p, { kind: "playlist", source: ":own", subtitle: p.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(p.count) }))
    }
    readonly property var librarySongs: shelf === "songs" ? likedSongs : shelf === "history" ? history
        : shelf === "kept" ? keptSongs : []
    readonly property var keptSongs: { App.dependOn(KeptSongs.revision); return KeptSongs.songs() }

    onTabChanged: {
        if (tab === "explore" && !exploreTask) exploreTask = Music.ytmExplore()
        fresh()
    }
    Component.onCompleted: { Music.ytmPull(); visit(); loadHome(""); if (tab === "explore") exploreTask = Music.ytmExplore() }
    // Somebody else: other lists.
    function again() {
        moods = []
        mineTask = null
        loadMine()
        loadHome("")
        exploreTask = tab === "explore" ? Music.ytmExplore() : null
    }
    Connections {
        target: Music
        function onYtmAccountChanged() { feed.again() }
    }

    function playSong(song) {
        MusicQueue.playList([song], 0)
        MusicQueue.radioFrom(song, true)
    }
    function openTile(it) {
        if (it.kind === "song" || !it.kind) playSong(it)
        else Router.openMusicItem(it)
    }
}
