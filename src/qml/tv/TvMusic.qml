import QtQuick
import Scancore

// Music on the TV: a pill for every source (or YouTube Music's Home,
// Explore and Library), the song playing, then shelves of covers. What it
// shows is the Music page's own (MusicFeed, YtmFeed).
TvStage {
    id: music
    anchors.fill: parent

    property var tv: null
    property string section: "music"
    readonly property bool ready: true
    readonly property bool wantsBar: offset === 0

    MusicFeed { id: feed; held: music.at > 2 }
    readonly property YtmFeed yt: ytmPart.item as YtmFeed
    property string ytTab: "home"
    Loader {
        id: ytmPart
        active: feed.ytm
        sourceComponent: YtmFeed { tab: music.ytTab; held: music.at > 2 }
    }

    // -------------------------------------------------------------- cards
    readonly property string playingId: MusicQueue.current ? MusicQueue.current.id : ""
    function songCard(s, key, from) {
        return { key: key, title: s.title, sub: [from || "", (s.artists || []).join(", ") || s.anime || s.album || ""].filter(Boolean).join(" · "), poster: s.cover || "", song: s, playing: s.id === playingId }
    }
    function cardOf(it, key) {
        if (it.kind === "song" || !it.kind) return songCard(it, key)
        return { key: key, title: it.title, sub: it.subtitle || ({ album: qsTr("Album"), artist: qsTr("Artist"), playlist: qsTr("Playlist"), radio: qsTr("Radio") })[it.kind] || "",
                 poster: it.cover || "", round: !!it.round || it.kind === "artist", item: it }
    }
    // A shelf as a source gives it ({ title, subtitle, kind, items, more }).
    function shelfRow(s, key) {
        if (s.kind === "categories")
            return { key: key, type: "rail", shape: "tile", title: s.title || qsTr("Moods and genres"), items: s.items.map((it, i) => ({ key: key + i, title: it.title, tint: it.color || MusicQueue.sourceColor(it.title), item: it })) }
        const cards = s.items.map((it, i) => cardOf(it, key + i))
        if (s.more && s.more.kind && s.more.kind !== "search") cards.push({ key: key + "more", title: qsTr("More"), poster: "", item: s.more })
        return { key: key, type: "rail", shape: "square", title: s.title, note: s.subtitle || "", items: cards }
    }
    function albumItem(a) { return { kind: "songs", title: a.title, subtitle: a.artist, cover: a.cover, songs: a.songs } }
    function artistItem(a) { return { kind: "songs", title: a.name, subtitle: "", cover: a.cover, songs: a.songs, round: true } }
    function openCard(card, row) {
        if (card.song) {
            const songs = row.items.filter(c => c.song).map(c => c.song)
            if (row.radio) yt.playSong(card.song)
            else play(songs, songs.indexOf(card.song))
        } else if (card.run) card.run()
        else Router.openMusicItem(card.item)
    }
    // A song picked opens as it plays; the one playing already goes on.
    function play(songs, at) {
        const s = songs[at]
        if (!s) return
        if (s.id !== playingId) MusicQueue.playList(songs, at)
        Router.openNowPlaying()
    }

    // --------------------------------------------------------------- rows
    // The screen from top to bottom: { key, type, … }; `gone` ones take no
    // room, so the rest keep their places.
    readonly property var rows: {
        const out = [{ key: "sources", type: "pills" }]
        const views = feed.ytm ? (!yt ? [] : ytTab === "home" ? (yt.blank ? [pickView] : []).concat(yt.moods.map(m => ({ value: m.id, label: m.title })))
                                 : ytTab === "library" ? [{ value: "songs", label: qsTr("Songs"), icon: "heart" }, { value: "albums", label: qsTr("Albums"), icon: "square-library" },
                                       { value: "artists", label: qsTr("Artists"), icon: "user-round" }, { value: "playlists", label: qsTr("Playlists"), icon: "list" }, { value: "kept", label: qsTr("Downloaded"), icon: "download" }, { value: "history", label: qsTr("History"), icon: "history" }] : [])
            : feed.cloud ? [] : feed.views.map((v, i) => ({ value: i, label: v })).slice(0, feed.from === "files" ? 3 : 100)
        out.push({ key: "views", type: "views", options: views, gone: views.length === 0 })
        out.push({ key: "now", type: "now", gone: !MusicQueue.active })
        const more = feed.ytm ? ytmRows() : feed.cloud ? cloudRows() : sourceRows()
        const shown = more.filter(r => !r.gone)
        if (!shown.length) out.push(feed.ytm && yt && yt.homeTask && yt.homeTask.loading ? { key: "wait", type: "rail", shape: "square", title: "", items: [], loading: true } : emptyRow())
        return out.concat(more)
    }
    readonly property var pickView: ({ value: "pick", label: qsTranslate("ArtistPicker", "Pick artists"), icon: "plus" })
    function pickArtists() { Router.push("tv/TvArtists.qml", {}) }
    function listRow(songs, sources) { return { key: "songs", type: "songs", songs: songs, sources: !!sources } }
    function sourceRows() {
        const own = feed.ownShelves.map((s, i) => shelfRow(s, "own" + i + "-"))
        if (feed.app) return own.concat(feed.app.shelves.map((s, i) => shelfRow(s, "app" + feed.view + "-" + i + "-")))
        if (feed.from === "all") {
            const several = feed.live.length > 1
            const busy = feed.extensionsOn.some(s => feed.popular[s.key] && feed.popular[s.key].loading) || !!(feed.localTask && feed.localTask.loading)
            return [{ key: "quick", type: "rail", shape: "square", title: qsTr("Quick picks"), loading: busy, gone: !feed.quick.length && !busy,
                      items: feed.quick.map((s, i) => songCard(s, "q" + s.id, several ? MusicQueue.sourceName(s) : "")) }]
                .concat(own)
                .concat(feed.extensionsOn.map(s => {
                    const songs = feed.songsOf(s.key)
                    return { key: "p" + s.key, type: "rail", shape: "square", title: qsTr("Popular on %1").arg(s.name), items: songs.map(x => songCard(x, s.key + x.id)), gone: !songs.length }
                }))
                .concat([{ key: "playlists", type: "rail", shape: "square", title: qsTr("Playlists"), gone: !feed.playlists.length, items: feed.playlists.map(p => cardOf(p, "pl" + p.id)) }])
                .concat([{ key: "albums", type: "rail", shape: "square", title: qsTr("Your albums"), gone: !feed.filesOn || !feed.albums.length,
                           items: feed.filesOn ? feed.albums.map(a => cardOf(albumItem(a), "al" + a.title + a.artist)) : [] }])
        }
        const waiting = (feed.from === "files" && feed.localTask && feed.localTask.loading) || feed.appLoading || (feed.popular[feed.from] && feed.popular[feed.from].loading)
        if (waiting && !feed.quick.length) return own.concat([{ key: "wait", type: "rail", shape: "square", title: "", items: [], loading: true }])
        if (feed.viewName === "albums") return feed.albums.length ? [{ key: "grid", type: "grid", items: feed.albums.map(a => cardOf(albumItem(a), "al" + a.title + a.artist)) }] : []
        if (feed.viewName === "playlists") return feed.playlists.length ? [{ key: "grid", type: "grid", items: feed.playlists.map(p => cardOf(p, "pl" + p.id)) }] : []
        if (feed.viewName === "artists") {
            const all = feed.artistsIn(feed.from === "files" ? feed.mine : feed.saved)
            return all.length ? [{ key: "grid", type: "grid", items: all.map(a => cardOf(artistItem(a), "ar" + a.name)) }] : []
        }
        return feed.listed.length ? own.concat([listRow(feed.listed, feed.from === "saved")]) : own
    }
    function ytmRows() {
        if (!yt) return []
        if (ytTab === "library") {
            if (yt.librarySongs.length) return [listRow(yt.librarySongs)]
            const kept = (yt.shelf === "playlists" ? yt.playlists : []).concat(yt.libraryItems)
            const cards = kept.map((it, i) => cardOf(it, "lib" + it.title + i))
            if (yt.shelf === "artists" && yt.canPick) cards.unshift({ key: "pick", title: pickView.label, sub: "", poster: "", icon: "plus", round: true, run: pickArtists })
            return cards.length ? [{ key: "grid", type: "grid", items: cards }] : []
        }
        if (ytTab === "explore") {
            const busy = yt.exploreTask && yt.exploreTask.loading
            return [{ key: "doors", type: "rail", shape: "tile", title: "", gone: !yt.doors.length, items: yt.doors.map((d, i) => ({ key: "door" + i, title: d.title, tint: ["#ff7a45", "#3d8bff", "#b04dff"][i % 3], item: d })) },
                    { key: "wait", type: "rail", shape: "square", title: "", items: [], loading: true, gone: !busy }]
                .concat(yt.exploreShelves.map((s, i) => shelfRow(s, "ex" + i + "-")))
        }
        const mine = yt.personal
        const wait = (n) => ({ key: "wait" + n, type: "rail", shape: "square", title: "", items: [], loading: true, gone: !!yt.home || !(yt.homeTask && yt.homeTask.loading) })
        return [wait(1), wait(2), { key: "dial", type: "rail", shape: "square", radio: true, title: qsTr("Speed dial"), gone: !mine || yt.speedDial.length < 3, items: mine ? yt.speedDial.map((it, i) => cardOf(it, "dial" + (it.id || i))) : [] },
                { key: "picks", type: "rail", shape: "square", title: qsTr("Quick picks"), gone: !mine || !yt.quick.length, items: mine ? yt.quick.map(s => songCard(s, "pick" + s.id)) : [] },
                { key: "forgotten", type: "rail", shape: "square", title: qsTr("Forgotten favourites"), gone: !mine || yt.forgotten.length < 4, items: mine ? yt.forgotten.map(s => songCard(s, "old" + s.id)) : [] }]
            .concat(yt.homeShelves.map((s, i) => shelfRow(s, "home" + yt.mood + i + "-")))
    }
    // SoundCloud: what the account has, then genres and moods.
    readonly property var cloudGenres: ["Hip hop", "Electronic", "Indie", "Jazz", "R&B", "Rock", "Drum & bass", "Ambient", "Afrobeats", "House", "J-pop", "Classical"]
    readonly property var cloudMoods: ["Deep focus", "Late night", "Workout", "Chill beats", "Acoustic", "Road trip", "Piano", "Lo-fi"]
    readonly property bool cloudUser: { App.dependOn(cloudSeen); return !!Music.soundCloudUser() }
    readonly property bool cloudOpen: { App.dependOn(cloudSeen); return cloudUser || Music.sources().some(p => p.key === ":soundcloud" && p.guest) }
    property int cloudSeen: 0
    onVisibleChanged: if (visible) cloudSeen++
    function cloudItem(what, title, more) { return Object.assign({ kind: "cloud", source: ":soundcloud", what: what, title: title }, more || {}) }
    function cloudRows() {
        if (!cloudOpen) return []
        const tile = (t) => ({ key: "c" + t, title: t, tint: MusicQueue.sourceColor(t), item: cloudItem("search", t, { query: t }) })
        const own = [["likes", qsTr("Liked tracks"), "#ff5500"], ["recent", qsTr("Recently played"), "#38bdf8"], ["feed", qsTr("From artists you follow"), "#4ade80"],
                     ["mine", qsTr("My public playlists"), "#a78bfa"], ["savedSets", qsTr("Liked playlists"), "#fb7185"], ["following", qsTr("Following"), "#fbbf24"]]
        return [{ key: "own", type: "rail", shape: "tile", title: Music.soundCloudUser(), gone: !cloudUser, items: own.map(o => ({ key: o[0], title: o[1], tint: o[2], item: cloudItem(o[0], o[1]) })) },
                { key: "genres", type: "rail", shape: "tile", title: qsTr("Genres"), items: cloudGenres.map(tile) },
                { key: "moods", type: "rail", shape: "tile", title: qsTr("Moods"), items: cloudMoods.map(tile) }]
    }
    function emptyRow() {
        const row = (icon, title, buttons) => ({ key: "empty", type: "empty", icon: icon, title: title, buttons: buttons || [] })
        const sources = { text: qsTr("Sources"), icon: "sliders-horizontal", run: () => Router.openSettings("music") }
        if (feed.ytm) {
            if (ytTab === "library") return yt && yt.shelf === "kept" ? row("download", qsTr("No downloads yet")) : row(yt && yt.shelf === "history" ? "history" : "heart", yt && yt.shelf === "history" ? qsTr("Nothing played yet") : qsTr("Nothing saved yet"))
            return row("wifi-off", qsTr("YouTube Music didn't answer"), [{ text: qsTr("Try again"), icon: "refresh-cw", run: () => { if (ytTab === "explore") yt.exploreTask = Music.ytmExplore(); else yt.loadHome(yt.mood) } }])
        }
        if (feed.cloud) return row("cloud", qsTr("Sign in to SoundCloud"), [{ text: qsTr("Sign in"), icon: "user", run: () => Router.push("pages/SoundCloudHub.qml", {}) }])
        if (feed.failing) return row("circle-alert", qsTr("%1 didn't answer").arg(feed.failing.name), [{ text: qsTr("Try again"), icon: "refresh-cw", run: () => feed.ask(feed.failing.key) }, sources])
        if (feed.from === "saved") return row("heart", qsTr("Nothing saved yet"))
        if (feed.from === "all") return row("music", qsTr("No music yet"), [{ text: "YouTube Music", icon: "play", run: () => App.setSetting("musicMode", "ytm") }, sources])
        return row("music", qsTr("Nothing here"), [sources])
    }

    // -------------------------------------------------------------- place
    readonly property int screen: 1080
    function heightOf(r) {
        if (!r || r.gone) return 0
        switch (r.type) {
        case "pills": return 64
        case "views": return 56
        case "now": return 248
        case "empty": return 520
        case "songs": case "grid": return screen - 120
        }
        return 63 + (r.shape === "tile" ? 112 : 248 + 80)
    }
    readonly property var tops: {
        const out = []
        let y = 190
        for (let i = 0; i < rows.length; ++i) {
            out.push(y)
            const h = heightOf(rows[i])
            if (!h) continue
            y += h + (i === 0 ? (heightOf(rows[1]) ? 20 : 46) : i === 1 ? 46 : i === 2 ? 60 : 49)
        }
        return out
    }
    property int at: 0
    property string atKey: "sources"
    onAtChanged: { atKey = rows[at]?.key || ""; if (yt && ytTab === "home" && at > rows.length - 4) yt.moreHome() }
    onRowsChanged: {
        const i = rows.findIndex(r => r.key === atKey && !r.gone)
        if (i >= 0) { if (i !== at) at = i; return }
        // Gone from under the remote: the row above.
        let n = Math.min(at, rows.length - 1)
        while (n > 0 && rows[n].gone) n--
        at = n
        atKey = rows[n].key
        if (music.activeFocus) Qt.callLater(focusIn)
    }
    readonly property real offset: {
        const top = tops[at] || 0, h = heightOf(rows[at])
        if (rows[at] && (rows[at].type === "songs" || rows[at].type === "grid")) return top - 120
        return at < 3 || top + h <= screen - 24 ? 0 : top - 150
    }

    // -------------------------------------------------------------- focus
    function focusIn() {
        const slot = parts.itemAt(at)
        const it = slot ? slot.item : null
        if (!it) { music.forceActiveFocus(); return }
        if (typeof it.focusIn === "function") it.focusIn()
        else it.forceActiveFocus()
    }
    function step(d) {
        let n = at + d
        while (n >= 0 && n < rows.length && (rows[n].gone || rows[n].type === "empty" && !rows[n].buttons.length)) n += d
        if (n < 0) { if (tv) tv.toBar(); return }
        if (n >= rows.length) return
        at = n
        focusIn()
    }
    function toTop() { at = 0; atKey = "sources" }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }
    function enterFromStart() { shownAgain() }
    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Up) step(-1)
        else if (event.key === Qt.Key_Down) step(1)
        else if (event.key !== Qt.Key_Left && event.key !== Qt.Key_Right) return
        event.accepted = true
    }

    Item {
        id: sheet
        width: parent.width
        height: parent.height
        y: -music.offset
        Behavior on y { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        opacity: music.rise(60)
        transform: Translate { y: music.lift(60) }

        Repeater {
            id: parts
            model: music.rows.length
            Loader {
                id: slot
                required property int index
                readonly property var row: music.rows[index] || ({})
                readonly property real tall: music.heightOf(row)
                y: music.tops[index] || 0
                width: sheet.width
                height: tall
                // The ones on the screen, one more under it and two over it.
                active: tall > 0 && y < music.offset + 1500 && y + tall > music.offset - 800
                asynchronous: y > music.offset + 1080
                // Those above the one in view go as it takes the top.
                opacity: index < music.at && music.offset > 0 && y + tall - music.offset < 150 ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: Tv.move } }
                sourceComponent: ({ pills: pillsPart, views: viewsPart, now: nowPart, empty: emptyPart, songs: songsPart, grid: gridPart })[row.type] || railPart
                onLoaded: {
                    item.row = Qt.binding(() => slot.row)
                    if (index === music.at && music.activeFocus) Qt.callLater(music.focusIn)
                }
            }
        }
    }

    // --------------------------------------------------------------- parts
    Component {
        id: pillsPart
        FocusScope {
            id: bar
            property var row
            // "bar" or one of the two at the right.
            function focusIn() { sources.focusIn() }
            TvPillBar {
                id: sources
                x: 120
                width: parent.width - 120 - 96 - 164
                options: feed.ytm ? [{ value: "home", label: qsTr("Home"), icon: "house" }, { value: "explore", label: qsTr("Explore"), icon: "compass" }, { value: "library", label: qsTr("Library"), icon: "library" }]
                    : [{ value: "all", label: qsTr("All") }].concat(feed.live.map(s => ({ value: s.key, label: s.name, tint: feed.failing && feed.failing.key === s.key ? "#fbbf24" : s.color })))
                selected: feed.ytm ? music.ytTab : feed.from
                onPicked: (v) => { if (feed.ytm) music.ytTab = v; else feed.pick(v) }
                onLeaving: (d) => { if (d === "right") find.forceActiveFocus() }
            }
            TvButton {
                id: find
                x: parent.width - 96 - 140
                size: 64
                icon: "search"
                Accessible.name: qsTr("Search")
                keys: (event) => {
                    if (event.key === Qt.Key_Left) { sources.focusIn(true); return true }
                    if (event.key === Qt.Key_Right) { setUp.forceActiveFocus(); return true }
                    return false
                }
                onActivated: Router.push("tv/TvMusicSearch.qml", { feed: feed })
            }
            TvButton {
                id: setUp
                x: parent.width - 96 - 64
                size: 64
                icon: "sliders-horizontal"
                Accessible.name: qsTr("Music sources")
                keys: (event) => {
                    if (event.key === Qt.Key_Left) { find.forceActiveFocus(); return true }
                    return event.key === Qt.Key_Right
                }
                onActivated: Router.openSettings("music")
            }
        }
    }
    Component {
        id: viewsPart
        TvPillBar {
            property var row
            x: 120
            width: 1704
            pill: 56
            options: row ? row.options || [] : []
            selected: feed.ytm ? (music.yt ? (music.ytTab === "library" ? music.yt.shelf : music.yt.mood) : "") : feed.view
            onPicked: (v) => {
                if (!feed.ytm) feed.pickView(v)
                else if (v === "pick") music.pickArtists()
                else if (music.ytTab === "library") music.yt.shelf = v
                else music.yt.loadHome(music.yt.mood === v ? "" : v)
            }
        }
    }
    Component {
        id: nowPart
        FocusScope {
            id: now
            property var row
            readonly property var song: MusicQueue.current
            property int button: 0
            function focusIn() { stops[button].forceActiveFocus() }
            readonly property var stops: [openIt, pause, next]
            Keys.onPressed: (event) => {
                const d = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
                if (!d) return
                event.accepted = true
                button = Math.max(0, Math.min(2, button + d))
                focusIn()
            }
            Cover {
                x: 120
                width: 248
                height: 248
                radius: 20
                source: now.song ? now.song.cover || "" : ""
                title: now.song ? now.song.title : ""
                pixelScale: Tv.unit
                tint: Tv.surface2
            }
            Column {
                x: 412
                width: parent.width - x - 120
                anchors.verticalCenter: parent.verticalCenter
                Text {
                    width: parent.width
                    text: now.song ? now.song.title : ""
                    color: Tv.text
                    elide: Text.ElideRight
                    font.family: Tv.display
                    font.pixelSize: 64
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    font.letterSpacing: -1.2
                }
                Item { width: 1; height: 6 }
                Text {
                    width: parent.width
                    text: now.song ? MusicQueue.artistsOf(now.song) || now.song.anime || now.song.album || "" : ""
                    color: Tv.textMuted
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 26
                }
                Item { width: 1; height: 26 }
                Row {
                    spacing: 14
                    TvButton { id: openIt; text: qsTr("Open"); icon: "maximize"; kind: "primary"; onActiveFocusChanged: if (activeFocus) now.button = 0; onActivated: Router.openNowPlaying() }
                    TvButton { id: pause; icon: AudioPlayer.paused ? "play" : "pause"; Accessible.name: AudioPlayer.paused ? qsTr("Play") : qsTr("Pause"); onActiveFocusChanged: if (activeFocus) now.button = 1; onActivated: AudioPlayer.toggle() }
                    TvButton { id: next; icon: "skip-forward"; enabled: MusicQueue.hasNext; Accessible.name: qsTr("Next"); onActiveFocusChanged: if (activeFocus) now.button = 2; onActivated: MusicQueue.next() }
                }
            }
        }
    }
    Component {
        id: railPart
        FocusScope {
            property var row
            function focusIn() { rail.forceActiveFocus() }
            TvRail {
                id: rail
                x: 120
                width: parent.width - 120
                focus: true
                title: parent.row ? parent.row.title || "" : ""
                note: parent.row ? parent.row.note || "" : ""
                shape: parent.row ? parent.row.shape || "square" : "square"
                items: parent.row ? parent.row.items || [] : []
                loading: !!(parent.row && parent.row.loading)
                menus: !!currentItem && !!currentItem.song
                onOpened: (card) => music.openCard(card, parent.row)
                onMenu: (card) => { if (card.song && music.tv) music.tv.songMenu(card.song) }
            }
        }
    }
    Component {
        id: songsPart
        FocusScope {
            id: block
            property var row
            readonly property var songs: row ? row.songs || [] : []
            property bool inSongs: false
            property int button: 0
            function focusIn() { if (inSongs && songs.length) songList.forceActiveFocus(); else [playAll, mix][button].forceActiveFocus() }
            Row {
                x: 120
                spacing: 14
                Keys.onPressed: (event) => {
                    if (event.key === Qt.Key_Left) { block.button = 0; block.focusIn() }
                    else if (event.key === Qt.Key_Right) { block.button = 1; block.focusIn() }
                    else if (event.key === Qt.Key_Down) { block.inSongs = true; block.focusIn() }
                    else return
                    event.accepted = true
                }
                TvButton { id: playAll; size: 64; text: qsTr("Play all"); icon: "play"; onActivated: MusicQueue.playList(block.songs, 0) }
                TvButton { id: mix; size: 64; text: qsTr("Shuffle"); icon: "shuffle"; onActivated: feed.shuffle(block.songs) }
                Text {
                    leftPadding: 14
                    anchors.verticalCenter: parent.verticalCenter
                    text: block.songs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(block.songs.length)
                    color: Tv.textMuted
                    font.family: Tv.sans
                    font.pixelSize: 24
                }
            }
            TvSongs {
                id: songList
                x: 106
                y: 92
                width: parent.width - 212
                height: parent.height - y
                rows: block.songs
                sources: !!(block.row && block.row.sources)
                onPlayed: (i) => music.play(block.songs, i)
                onMenu: (i) => { if (music.tv) music.tv.songMenu(block.songs[i]) }
                onLeaving: (d) => { if (d === "up") { block.inSongs = false; block.focusIn() } }
            }
        }
    }
    Component {
        id: gridPart
        FocusScope {
            property var row
            function focusIn() { grid.forceActiveFocus() }
            Item {
                anchors.fill: parent
                clip: true
                TvGrid {
                    id: grid
                    x: 120
                    y: 14 - Math.max(0, currentRow) * rowPitch
                    focus: true
                    shape: "square"
                    columns: 6
                    items: parent.parent.row ? parent.parent.row.items || [] : []
                    Behavior on y { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                    onLeaving: (d) => { if (d === "up") music.step(-1) }
                    onOpened: (card) => Router.openMusicItem(card.item)
                }
            }
        }
    }
    Component {
        id: emptyPart
        FocusScope {
            id: none
            property var row
            property int button: 0
            function focusIn() { const b = choices.itemAt(button); if (b) b.forceActiveFocus() }
            Column {
                anchors.centerIn: parent
                spacing: 0
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 120
                    height: 120
                    radius: 60
                    color: Tv.surface2
                    Icon { anchors.centerIn: parent; name: none.row ? none.row.icon || "music" : "music"; size: 48; color: Tv.textMuted }
                }
                Item { width: 1; height: 28 }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: none.row ? none.row.title || "" : ""
                    color: Tv.text
                    font.family: Tv.display
                    font.pixelSize: 44
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
                Item { width: 1; height: 34; visible: choices.count > 0 }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 14
                    Keys.onPressed: (event) => {
                        const d = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
                        if (!d) return
                        event.accepted = true
                        none.button = Math.max(0, Math.min(choices.count - 1, none.button + d))
                        none.focusIn()
                    }
                    Repeater {
                        id: choices
                        model: none.row ? none.row.buttons || [] : []
                        TvButton {
                            required property var modelData
                            text: modelData.text
                            icon: modelData.icon
                            onActivated: modelData.run()
                        }
                    }
                }
            }
        }
    }
}
