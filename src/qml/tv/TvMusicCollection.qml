import QtQuick
import Scancore

// An album, artist, playlist or mood on the TV: its cover, name and Play at
// the left, its songs at the right, with the shelves that go with it (an
// artist's albums) under their names over them.
TvStage {
    id: page

    property var tv: null
    // A shelf's item ({ kind, title, cover, source, raw }); one's own album
    // brings its songs, SoundCloud's say `what` they are.
    property var item: ({})
    property string tab: ""
    readonly property bool local: item.kind === "songs"
    readonly property bool cloud: item.kind === "cloud"
    property var task: load()
    function load() {
        if (local) return null
        if (!cloud) return Music.appOpen(item, tab)
        if (item.what === "likes") return Music.soundCloudLikes()
        if (item.what === "search") return Music.searchSource(":soundcloud", item.query)
        return Music.searchSource(":soundcloud/" + item.what, item.id || "")
    }
    readonly property bool loading: !!task && task.loading
    readonly property bool failed: !!task && task.done && !task.ok
    readonly property var info: task && task.ok && !cloud && !task.result.unsupported ? task.result : null
    readonly property string kind: info && info.kind ? info.kind : item.kind || ""
    readonly property bool ytm: item.source === ":ytm"
    readonly property bool round: kind === "artist" || item.what === "artist" || item.round === true
    readonly property bool album: kind === "album" || kind === "single" || local && !round
    // SoundCloud's own lists hold people and playlists, not songs.
    readonly property bool people: cloud && ["mine", "savedSets", "following"].indexOf(item.what) >= 0

    // The songs, a long playlist's as they are reached.
    property var moreSongs: []
    property string next: ""
    property var moreTask: null
    onInfoChanged: { moreSongs = []; next = info && info.next ? info.next : "" }
    readonly property var songs: local ? item.songs : cloud ? (people || !task || !task.ok ? [] : Array.from(task.result)) : info ? info.songs.concat(moreSongs) : []
    function loadMore() {
        if (!ytm || !next || (moreTask && moreTask.loading)) return
        const t = Music.ytmOpen(item, next)
        moreTask = t
        t.finished.connect(r => {
            if (page.moreTask !== t) return
            page.moreSongs = page.moreSongs.concat((r.songs || []).filter(s => s.kind === "song"))
            page.next = r.next || ""
        })
    }

    // What the right side can show: [{ value, label, items }].
    readonly property var parts: {
        const out = []
        if (songs.length) out.push({ value: "songs", label: info && info.songsTitle ? info.songsTitle : qsTr("Songs") })
        if (people && task && task.ok)
            out.push({ value: "people", label: item.title, items: Array.from(task.result).map((r, i) => ({ key: "r" + (r.id || i), title: r.title, sub: r.artist || "", poster: r.cover || "", round: item.what === "following",
                item: { kind: "cloud", source: ":soundcloud", what: item.what === "following" ? "artist" : "set", id: r.id, title: r.title, cover: r.cover || "" } })) })
        for (const [i, s] of (info ? info.shelves : []).entries())
            if (s.items.length) out.push({ value: "s" + i, label: s.title || qsTr("More"), songs: s.kind === "songs" ? s.items : null, items: s.items.map((it, n) => cardOf(it, "s" + i + "-" + n)) })
        return out
    }
    property string part: ""
    readonly property var shownPart: parts.find(p => p.value === part) || parts[0] || null
    readonly property var list: !shownPart ? [] : shownPart.value === "songs" ? songs : shownPart.songs || []
    readonly property var cards: shownPart && !list.length ? shownPart.items || [] : []
    function cardOf(it, key) {
        const song = it.kind === "song" || !it.kind
        return { key: key, title: it.title, sub: song ? (it.artists || []).join(", ") : it.subtitle || "", poster: it.cover || "", round: !!it.round || it.kind === "artist", song: song ? it : null, item: it }
    }

    // The charts of another country; what is there stays until they are.
    property var placeTask: null
    function chartsOf(place) {
        const t = Music.appOpen(Object.assign({}, item, { raw: Object.assign({}, item.raw, { country: place }) }), "")
        placeTask = t
        t.finished.connect(() => { if (page.placeTask === t) { page.task = t; App.setSetting("ytmCharts", place) } })
        t.failed.connect(e => { if (page.placeTask === t) Router.toast(e, "error") })
    }

    readonly property var save: ytm && info ? info.save : null
    readonly property bool saved: { App.dependOn(Music.ytmRevision); return !!save && Music.ytmIsSaved(save.id) }
    function toggleSaved() {
        const now = !saved
        Music.ytmSetSaved(save, now)
        Router.toast(now ? (round ? qsTr("Following") : qsTr("Saved to your library")) : (round ? qsTr("Unfollowed") : qsTr("Removed from library")), "success")
    }
    readonly property bool hasRadio: !!info && (ytm ? !!info.radio && !!info.radio.playlistId : info.radio === true)
    function startRadio() {
        if (ytm) { MusicQueue.playRadio(info.radio); return }
        MusicQueue.playList(songs, 0, item)
        MusicQueue.radioFrom(songs[0], true)
    }
    function shuffleAll() {
        if (ytm && round && info.shuffle) { MusicQueue.playRadio(info.shuffle); return }
        MusicQueue.shuffle = true
        MusicQueue.playList(songs, Math.floor(Math.random() * songs.length), item)
    }
    function play(from, at) {
        if (!from[at]) return
        if (!MusicQueue.current || MusicQueue.current.id !== from[at].id) MusicQueue.playList(from, at)
        Router.openNowPlaying()
    }

    // -------------------------------------------------------------- focus
    // "buttons", "tabs", "parts" or "list".
    property string zone: "buttons"
    property int button: 0
    readonly property var stops: [placeButton, playButton, shuffleButton, radioButton, saveButton, keepButton].filter(b => b.visible)
    function focusIn() {
        if (zone === "buttons" && !stops.length) zone = "list"
        if (zone === "list" && !list.length && !cards.length) zone = failed ? "again" : stops.length ? "buttons" : "wait"
        if (zone === "parts" && !partBar.visible) zone = "list"
        switch (zone) {
        case "about": about.forceActiveFocus(); break
        case "buttons": button = Math.max(0, Math.min(stops.length - 1, button)); stops[button].forceActiveFocus(); break
        case "tabs": tabBar.focusIn(); break
        case "parts": partBar.focusIn(); break
        case "again": again.forceActiveFocus(); break
        case "wait": page.forceActiveFocus(); break
        default: (list.length ? songList : grid).forceActiveFocus()
        }
    }
    function go(z) { zone = z; focusIn() }
    // The songs landed: Play has the remote.
    onPartsChanged: if (tv && tv.page === page && (zone === "wait" || !focused.busy)) Qt.callLater(() => { if (page.zone === "wait") page.zone = "buttons"; page.focusIn() })
    QtObject { id: focused; readonly property bool busy: songList.activeFocus || grid.activeFocus || partBar.activeFocus || tabBar.activeFocus || page.stops.some(b => b.activeFocus) }
    Component.onCompleted: enter(100)
    Keys.onPressed: (event) => {
        const k = event.key
        if (k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        if (zone === "buttons") {
            if (k === Qt.Key_Left) { if (button > 0) { button--; focusIn() } }
            else if (k === Qt.Key_Right) { if (button < stops.length - 1) { button++; focusIn() } else go("list") }
            else if (k === Qt.Key_Up && about.stop) go("about")
        } else if (zone === "about") {
            if (k === Qt.Key_Down) go("buttons")
            else if (k === Qt.Key_Right) go("list")
        } else if (zone === "tabs") { if (k === Qt.Key_Down) go(partBar.visible ? "parts" : "list") }
        else if (zone === "parts") {
            if (k === Qt.Key_Down) go("list")
            else if (k === Qt.Key_Up && tabBar.visible) go("tabs")
        }
    }
    function leaveList(d) {
        if (d === "left") go("buttons")
        else if (d === "up") { if (partBar.visible) go("parts"); else if (tabBar.visible) go("tabs"); else if (stops.length) go("buttons") }
    }

    // --------------------------------------------------------------- left
    Column {
        x: 120
        y: 120
        width: 460
        opacity: page.rise(0)
        transform: Translate { y: page.lift(0) }
        Cover {
            visible: source.toString().length > 0
            width: 460
            height: 460
            radius: page.round ? 230 : 20
            source: (page.info && page.info.cover) || page.item.cover || ""
            title: page.item.title || ""
            pixelScale: Tv.unit
            tint: Tv.surface2
        }
        Item { width: 1; height: 30 }
        Text {
            width: parent.width
            text: (page.info && page.info.title) || page.item.title || ""
            color: Tv.text
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: Tv.display
            font.pixelSize: text.length > 34 ? 40 : 52
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -0.8
        }
        Text {
            visible: text.length > 0
            topPadding: 8
            width: parent.width
            text: [(page.info && page.info.subtitle) || page.item.subtitle || (page.info && page.info.subscribers) || "", page.info ? page.info.second || "" : ""].filter(Boolean).join(" · ")
            color: Tv.textMuted
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            font.family: Tv.sans
            font.pixelSize: 24
        }
        Item { width: 1; height: 20; visible: about.visible }
        TvAbout {
            id: about
            width: parent.width
            tv: page.tv
            title: page.item.title || ""
            text: page.info ? page.info.description || page.info.about || "" : ""
        }
        Item { width: 1; height: 28 }
        Row {
            spacing: 12
            TvButton {
                id: placeButton
                readonly property var places: page.info && page.info.places ? page.info.places : []
                visible: places.length > 0
                text: visible ? (places.find(p => p.value === page.info.place) || places[0]).label : ""
                icon: "globe"
                onActivated: page.tv.ask({ kicker: page.info.title, title: qsTr("Country"), selected: page.info.place, options: places, onPick: (v) => page.chartsOf(v) })
            }
            TvButton { id: playButton; visible: page.songs.length > 0; text: qsTr("Play"); icon: "play"; kind: "primary"; onActivated: MusicQueue.playList(page.songs, 0, page.item) }
            TvButton { id: shuffleButton; visible: page.songs.length > 1 || page.round && page.ytm && !!page.info && !!page.info.shuffle; icon: "shuffle"; Accessible.name: qsTr("Shuffle"); onActivated: page.shuffleAll() }
            TvButton { id: radioButton; visible: page.hasRadio; icon: "radio"; Accessible.name: qsTr("Radio"); onActivated: page.startRadio() }
            TvButton { id: saveButton; visible: !!page.save; on: page.saved; icon: page.round ? (page.saved ? "user-check" : "user-plus") : page.saved ? "bookmark-check" : "bookmark-plus"
                       Accessible.name: page.saved ? qsTr("Remove from library") : qsTr("Save to library"); onActivated: page.toggleSaved() }
            TvButton {
                id: keepButton
                readonly property string kept: { App.dependOn(KeptSongs.revision); return KeptSongs.stateOfAll(page.songs) }
                visible: page.songs.length > 0 && !page.round && !page.people && page.songs.some(s => KeptSongs.can(s))
                on: kept === "kept"
                icon: kept === "kept" ? "check" : kept ? "loader-circle" : "download"
                Accessible.name: kept === "kept" ? qsTr("Remove downloads") : kept ? qsTr("Stop downloading") : qsTr("Download")
                onActivated: kept ? KeptSongs.drop(page.songs.filter(s => kept === "kept" || KeptSongs.stateOf(s.id) !== "kept").map(s => s.id)) : KeptSongs.keep(page.songs)
            }
        }
    }

    // -------------------------------------------------------------- right
    Item {
        x: 660
        y: 96
        width: 1164
        height: parent.height - y
        opacity: page.rise(90)
        transform: Translate { y: page.lift(90) }
        TvPillBar {
            id: tabBar
            visible: !!page.info && page.info.tabs.length > 1
            width: parent.width
            pill: 56
            options: page.info ? page.info.tabs.map(t => ({ value: t.id, label: t.title })) : []
            selected: page.info ? page.info.tab : ""
            onPicked: (v) => { page.tab = v; page.task = page.load() }
            onLeaving: (d) => { if (d === "left" && page.stops.length) page.go("buttons") }
        }
        TvPillBar {
            id: partBar
            y: tabBar.visible ? 76 : 0
            visible: page.parts.length > 1
            width: parent.width
            pill: 56
            options: page.parts
            selected: page.shownPart ? page.shownPart.value : ""
            onPicked: (v) => { page.part = v; songList.jump(0); grid.first() }
            onLeaving: (d) => { if (d === "left" && page.stops.length) page.go("buttons") }
        }
        readonly property int listTop: (tabBar.visible ? 76 : 0) + (partBar.visible ? 80 : 0)
        TvSongs {
            id: songList
            visible: page.list.length > 0
            y: parent.listTop
            width: parent.width
            height: parent.height - y
            rows: page.list
            numbers: page.album
            onActiveFocusChanged: if (activeFocus) page.zone = "list"
            onPlayed: (i) => page.play(page.list, i)
            onMenu: (i) => page.tv.songMenu(page.list[i])
            onLeaving: (d) => page.leaveList(d)
            onWanted: page.loadMore()
        }
        Item {
            visible: page.cards.length > 0
            y: parent.listTop
            width: parent.width + 40
            height: parent.height - y
            clip: true
            TvGrid {
                id: grid
                x: 14
                y: 14 - Math.max(0, currentRow) * rowPitch
                shape: "square"
                columns: 4
                cardWidth: 256
                columnGap: 32
                items: page.cards
                Behavior on y { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                onActiveFocusChanged: if (activeFocus) page.zone = "list"
                onLeaving: (d) => page.leaveList(d)
                onOpened: (card) => { if (card.song) page.play([card.song], 0); else Router.openMusicItem(card.item) }
            }
        }
        // (Only once it has taken a moment: most answer sooner.)
        Spinner {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 360
            size: 44
            visible: page.loading && wait.done
            Timer { id: wait; property bool done: false; interval: 400; running: page.loading; onTriggered: done = true }
        }
        Column {
            visible: !page.loading && !page.parts.length
            anchors.horizontalCenter: parent.horizontalCenter
            y: 330
            spacing: 26
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.failed ? qsTr("That didn't load") : qsTr("Nothing here")
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 40
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            TvButton {
                id: again
                visible: page.failed
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Try again")
                icon: "refresh-cw"
                onActivated: { page.task = page.load(); page.zone = "wait"; page.focusIn() }
            }
        }
    }
    onFailedChanged: if (failed && tv && tv.page === page) Qt.callLater(() => page.go("again"))
}
