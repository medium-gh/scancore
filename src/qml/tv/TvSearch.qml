import QtQuick
import Scancore

// Search on the TV: a keypad on the left (or the TV's own keyboard, with
// its voice search, from the field), results on the right across shows,
// anime, comics and novels as the letters come.
TvStage {
    id: search
    anchors.fill: parent

    property var tv: null
    property string section: "search"
    property string query: ""
    // "all", "shows", "comics" or "novels".
    property string kind: "all"
    readonly property var kinds: [{ value: "all", label: qsTr("All") }, { value: "shows", label: qsTranslate("ShowsPage", "Shows") },
                                  { value: "comics", label: qsTr("Comics") }, { value: "novels", label: qsTr("Novels") }]
    readonly property var recent: App.settings.incognito ? [] : Array.from(App.settings.tvRecentSearches || []).slice(0, 2)
    readonly property bool ready: true
    readonly property bool wantsBar: zone !== "results" || grid.currentRow === 0

    function remember(text) {
        const t = text.trim()
        if (!t || App.settings.incognito) return
        const old = Array.from(App.settings.tvRecentSearches || [])
        App.setSetting("tvRecentSearches", [t].concat(old.filter(x => String(x).toLowerCase() !== t.toLowerCase())).slice(0, 8))
    }

    // ------------------------------------------------------------ results
    // What was found stays until the next letters' own results are in.
    property var tasks: ({})
    property var found: ({})
    property var landed: ({})
    readonly property bool mature: App.settings.showNsfwSources === true
    onMatureChanged: if (!mature && query) { tasks = ({}); found = ({}); landed = ({}); debounce.restart() }
    onQueryChanged: {
        if (query.trim().length < 2) { tasks = ({}); found = ({}); landed = ({}) }
        debounce.restart()
    }
    // All of them at once, or what has come after a moment.
    Timer { id: together; interval: 700; onTriggered: search.land() }
    function land() {
        together.stop()
        const f = {}
        for (const k in tasks) f[k] = landed[k] !== undefined ? landed[k] : found[k]
        found = f
    }
    Timer {
        id: debounce
        interval: 450
        onTriggered: search.run()
    }
    function run() {
        const q = query.trim()
        if (q.length < 2) return
        const t = {}
        if (Shows.available) t.tmdb = Shows.search("all", q, 1)
        t.anime = Anime.search({ q: q, page: 1 })
        if ((App.settings.catalogComic || "comick") !== "none") t.comics = Comics.catalog(q)
        if ((App.settings.catalogNovel || "anilist") !== "none") t.novels = Novels.catalog(q)
        tasks = t
        landed = ({})
        together.stop()
        grid.first()
        for (const k in t) {
            const task = t[k]
            const done = () => {
                if (search.tasks[k] !== task) return
                const f = Object.assign({}, search.landed)
                f[k] = task.ok ? task.result : null
                search.landed = f
                if (!search.searching) search.land()
                else if (!together.running) together.start()
            }
            if (task.done) done()
            else { task.finished.connect(done); task.failed.connect(done) }
        }
    }
    readonly property bool searching: Object.keys(tasks).some(k => landed[k] === undefined)
    function strip(html) { return String(html || "").replace(/<[^>]*>/g, "").trim() }
    readonly property var results: {
        const f = found
        const out = []
        const shows = [], anime = [], comics = [], novels = []
        for (const t of ((f.tmdb || {}).results || []).filter(t => t.cover))
            shows.push({ key: "t" + t.tmdbId, title: t.title, poster: t.cover, sub: t.kind === "movie" ? qsTr("Movie") : qsTr("Series"),
                         open: () => Router.openShow(t.kind, t, null) })
        for (const m of ((f.anime || {}).results || []))
            anime.push({ key: "a" + m.anilistId, title: m.title, poster: m.cover, sub: qsTr("Anime"), open: () => Router.openSeries(m, null) })
        for (const c of ((f.comics || {}).comics || []))
            comics.push({ key: "c" + (c.id || c.title), title: c.title, poster: c.cover, sub: qsTr("Comic"), open: () => readFrom.get().start(c) })
        for (const b of ((f.novels || {}).books || []))
            novels.push({ key: "n" + (b.id || b.title), title: b.title, poster: b.cover, sub: qsTr("Novel"), open: () => readFrom.get().start(b) })
        if (kind === "shows") return shows.concat(anime)
        if (kind === "comics") return comics
        if (kind === "novels") return novels
        // All: the best of each, in turns.
        const lists = [shows, anime, comics, novels]
        for (let i = 0; out.length < 60 && lists.some(l => l.length > i); ++i)
            for (const l of lists) if (l[i]) out.push(l[i])
        return out
    }

    // ------------------------------------------------------------ focus
    // "keys", "kinds" or "results".
    property string zone: "keys"
    property int kindAt: 0
    function focusIn() {
        if (zone === "results" && !results.length) zone = "kinds"
        if (zone === "kinds") kindStops.itemAt(kindAt).forceActiveFocus()
        else if (zone === "results") grid.forceActiveFocus()
        else pad.focusIn()
    }
    function toTop() { zone = "keys"; pad.zone = "keys" }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }
    function enterFromStart() { shownAgain() }

    Keys.onPressed: (event) => {
        const k = event.key
        if (pad.pressed(event)) { event.accepted = true; return }
        if (zone !== "kinds" || k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        if (k === Qt.Key_Up) { if (tv) tv.toBar(); return }
        if (k === Qt.Key_Left) { if (kindAt > 0) kindAt--; else zone = "keys" }
        else if (k === Qt.Key_Right) kindAt = Math.min(kinds.length - 1, kindAt + 1)
        else zone = "results"
        focusIn()
    }

    LazyPanel { id: readFrom; ReadFromDialog {} }

    TvKeypad {
        id: pad
        x: 120
        y: 208
        placeholder: qsTr("Search everything")
        recent: search.recent
        opacity: search.rise(0)
        transform: Translate { y: search.lift(0) }
        onQueryChanged: search.query = query
        onActiveFocusChanged: if (activeFocus) search.zone = "keys"
        onAccepted: (text) => search.remember(text)
        // To what was found, else to the kinds.
        onLeaving: (d) => {
            if (d === "up") { if (search.tv) search.tv.toBar(); return }
            search.zone = search.results.length ? "results" : "kinds"
            if (search.results.length) grid.first()
            search.focusIn()
        }
    }

    // ------------------------------------------------------------ results
    Item {
        x: 660
        y: 208
        width: parent.width - 660 - 96
        height: parent.height - 208
        opacity: search.rise(100)
        transform: Translate { y: search.lift(100) }

        Row {
            height: 80
            spacing: 12
            Repeater {
                id: kindStops
                model: search.kinds
                TvPill {
                    required property var modelData
                    required property int index
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.label
                    on: search.kind === modelData.value
                    onActiveFocusChanged: if (activeFocus) { search.zone = "kinds"; search.kindAt = index }
                    onActivated: { search.kind = modelData.value; grid.first() }
                }
            }
        }

        Item {
            y: 104
            width: parent.width
            height: parent.height - 104
            clip: true
            TvGrid {
                id: grid
                x: 14
                columns: Math.max(3, Math.floor((parent.width + 28) / (200 + 28)))
                cardWidth: 200
                columnGap: 28
                rowGap: 30
                items: search.results
                y: 14 - Math.max(0, currentRow) * rowPitch
                Behavior on y { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                onActiveFocusChanged: if (activeFocus) search.zone = "results"
                onLeaving: (d) => { search.zone = d === "up" ? "kinds" : "keys"; search.focusIn() }
                onOpened: (item) => { search.remember(search.query); item.open() }
            }
            Text {
                y: 16
                visible: search.query.trim().length >= 2 && !search.searching && search.results.length === 0
                text: qsTr("No matches")
                color: Tv.textFaint
                font.family: Tv.sans
                font.pixelSize: 28
            }
            Text {
                y: 16
                visible: search.query.trim().length < 2
                text: qsTr("Shows, anime, comics and novels")
                color: Tv.textFaint
                font.family: Tv.sans
                font.pixelSize: 26
            }
            Spinner {
                y: 20
                visible: search.searching && search.results.length === 0
                size: 40
            }
        }
    }
}
