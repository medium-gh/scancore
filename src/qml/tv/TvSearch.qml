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
    readonly property var letters: "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890".split("")
    readonly property var recent: App.settings.incognito ? [] : Array.from(App.settings.tvRecentSearches || []).slice(0, 2)
    readonly property bool ready: true
    readonly property bool wantsBar: zone !== "results" || grid.currentRow === 0

    function remember(text) {
        const t = text.trim()
        if (!t || App.settings.incognito) return
        const old = Array.from(App.settings.tvRecentSearches || [])
        App.setSetting("tvRecentSearches", [t].concat(old.filter(x => String(x).toLowerCase() !== t.toLowerCase())).slice(0, 8))
    }
    function type(ch) { query = (query + ch).slice(0, 40) }
    function erase() { query = query.slice(0, -1) }

    // ------------------------------------------------------------ results
    property var tasks: ({})
    property var found: ({})
    readonly property bool mature: App.settings.showNsfwSources === true
    function resetResults() { tasks = ({}); found = ({}); grid.current = 0; debounce.restart() }
    onMatureChanged: if (!mature && query) resetResults()
    onQueryChanged: resetResults()
    Timer {
        id: debounce
        interval: 450
        onTriggered: search.run()
    }
    function run() {
        const q = query.trim()
        if (q.length < 2) { tasks = ({}); return }
        const t = {}
        if (Shows.available) t.tmdb = Shows.search("all", q, 1)
        t.anime = Anime.search({ q: q, page: 1 })
        if ((App.settings.catalogComic || "comick") !== "none") t.comics = Comics.catalog(q)
        if ((App.settings.catalogNovel || "anilist") !== "none") t.novels = Novels.catalog(q)
        tasks = t
        for (const k in t) {
            const task = t[k]
            const done = () => {
                if (search.tasks[k] !== task) return
                const f = Object.assign({}, search.found)
                f[k] = task.ok ? task.result : null
                search.found = f
            }
            if (task.done) done()
            else { task.finished.connect(done); task.failed.connect(done) }
        }
    }
    readonly property bool searching: Object.keys(tasks).some(k => found[k] === undefined)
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
    // "field", "keys", "recent", "kinds" or "results".
    property string zone: "keys"
    property int keyAt: 0
    property int recentAt: 0
    property int kindAt: 0
    // The keypad: 6 letters a row, then Space and Delete.
    readonly property int keyCount: letters.length + 2
    function focusIn() {
        switch (zone) {
        case "field": fieldStop.forceActiveFocus(); break
        case "recent": (recentStops.itemAt(recentAt) || keyStops.itemAt(0)).forceActiveFocus(); break
        case "kinds": kindStops.itemAt(kindAt).forceActiveFocus(); break
        case "results": if (results.length) grid.forceActiveFocus(); else { zone = "kinds"; focusIn() } break
        default: keyAt = Math.max(0, Math.min(keyCount - 1, keyAt)); (keyAt < letters.length ? keyStops.itemAt(keyAt) : keyAt === letters.length ? spaceKey : deleteKey).forceActiveFocus()
        }
    }
    function toTop() { zone = "keys" }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }
    function enterFromStart() { shownAgain() }
    function keyMove(key) {
        const cols = 6
        if (keyAt >= letters.length) {
            // Space (under the first three) and Delete (under the rest).
            if (key === Qt.Key_Left) { if (keyAt === letters.length + 1) keyAt = letters.length; return true }
            if (key === Qt.Key_Right) { if (keyAt === letters.length) keyAt = letters.length + 1; else { zone = results.length ? "results" : "kinds"; if (results.length) grid.current = 0 } return true }
            if (key === Qt.Key_Up) { keyAt = letters.length - cols + (keyAt === letters.length ? 0 : 4); return true }
            if (key === Qt.Key_Down) { if (recent.length) { zone = "recent"; recentAt = 0 } return true }
            return false
        }
        const col = keyAt % cols, row = Math.floor(keyAt / cols)
        if (key === Qt.Key_Left) { if (col > 0) keyAt--; return true }
        // Off the keys: to what was found, else to the kinds.
        if (key === Qt.Key_Right) { if (col < cols - 1) keyAt++; else { zone = results.length ? "results" : "kinds"; if (results.length) grid.current = 0 } return true }
        if (key === Qt.Key_Up) { if (row > 0) keyAt -= cols; else zone = "field"; return true }
        if (key === Qt.Key_Down) {
            if (row < letters.length / cols - 1) keyAt += cols
            else keyAt = col < 3 ? letters.length : letters.length + 1
            return true
        }
        return false
    }

    Keys.onPressed: (event) => {
        const k = event.key
        // Letters typed on a keyboard (or a remote with one).
        if (event.text && /^[a-z0-9 ]$/i.test(event.text) && zone !== "field") { type(event.text.toUpperCase()); event.accepted = true; return }
        if (k === Qt.Key_Backspace) { erase(); event.accepted = true; return }
        if (k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        switch (zone) {
        case "field":
            if (k === Qt.Key_Up) { if (tv) tv.toBar(); return }
            if (k === Qt.Key_Down) zone = "keys"
            if (k === Qt.Key_Right) zone = "kinds"
            break
        case "keys":
            keyMove(k)
            break
        case "recent":
            if (k === Qt.Key_Up) { if (recentAt > 0) recentAt--; else { zone = "keys"; keyAt = letters.length } }
            else if (k === Qt.Key_Down) recentAt = Math.min(recent.length - 1, recentAt + 1)
            else if (k === Qt.Key_Right) zone = results.length ? "results" : "kinds"
            break
        case "kinds":
            if (k === Qt.Key_Left) { if (kindAt > 0) kindAt--; else zone = "keys" }
            else if (k === Qt.Key_Right) kindAt = Math.min(kinds.length - 1, kindAt + 1)
            else if (k === Qt.Key_Down) zone = "results"
            else if (k === Qt.Key_Up) { if (tv) tv.toBar(); return }
            break
        }
        focusIn()
    }

    LazyPanel { id: readFrom; ReadFromDialog {} }

    // ------------------------------------------------------------ keypad
    Column {
        x: 120
        y: 208
        width: 436
        opacity: search.rise(0)
        transform: Translate { y: search.lift(0) }

        TvControl {
            id: fieldStop
            width: parent.width
            height: 80
            onActiveFocusChanged: if (activeFocus) search.zone = "field"
            // The TV's own keyboard (and its voice search).
            onActivated: { field.text = search.query; field.forceActiveFocus(); Router.shell.showTvKeyboard() }
            Rectangle {
                anchors.fill: parent
                radius: 40
                color: Tv.surface
                border.width: 1.5
                border.color: fieldStop.focused || field.activeFocus ? Tv.text : Tv.borderStrong
                Behavior on border.color { ColorAnimation { duration: Tv.quick } }
            }
            Icon { x: 28; anchors.verticalCenter: parent.verticalCenter; name: "search"; size: 28; color: Tv.textMuted }
            Text {
                x: 72
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 100
                visible: !field.activeFocus
                text: search.query || qsTr("Search everything")
                color: search.query ? Tv.text : Tv.textFaint
                font.family: Tv.sans
                font.pixelSize: search.query ? 30 : 28
                font.weight: search.query ? Font.Medium : Font.Normal
                elide: Text.ElideLeft
                // The caret, after what is typed.
                Rectangle {
                    visible: search.query.length > 0 && search.zone === "keys"
                    x: Math.min(parent.width, parent.contentWidth) + 4
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2
                    height: 34
                    color: Tv.text
                    SequentialAnimation on opacity {
                        running: parent.visible
                        loops: Animation.Infinite
                        NumberAnimation { to: 0; duration: 530; easing.type: Easing.InOutQuad }
                        NumberAnimation { to: 1; duration: 530; easing.type: Easing.InOutQuad }
                    }
                }
            }
            TextInput {
                id: field
                x: 72
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 100
                visible: activeFocus
                color: Tv.text
                font.family: Tv.sans
                font.pixelSize: 30
                inputMethodHints: Qt.ImhNoPredictiveText
                onTextChanged: if (activeFocus) search.query = text
                onAccepted: { search.remember(text); search.zone = "kinds"; search.focusIn() }
                Keys.onEscapePressed: { search.zone = "field"; search.focusIn() }
                Keys.onBackPressed: { search.zone = "field"; search.focusIn() }
            }
        }
        Item { width: 1; height: 24 }
        Grid {
            columns: 6
            spacing: 8
            Repeater {
                id: keyStops
                model: search.letters
                TvControl {
                    id: key
                    required property string modelData
                    required property int index
                    width: 66
                    height: 66
                    onActiveFocusChanged: if (activeFocus) { search.zone = "keys"; search.keyAt = index }
                    onActivated: search.type(modelData)
                    Rectangle {
                        anchors.fill: parent
                        radius: 18
                        color: key.focused ? Tv.focus : Tv.surface2
                        scale: key.pressedNow ? 0.92 : 1
                        Behavior on color { ColorAnimation { duration: Tv.ms(110) } }
                        Behavior on scale { NumberAnimation { duration: Tv.ms(110) } }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: key.modelData
                        color: key.focused ? Tv.focusInk : Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 26
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
                }
            }
        }
        Item { width: 1; height: 8 }
        Row {
            spacing: 8
            TvControl {
                id: spaceKey
                width: 66 * 3 + 16
                height: 66
                onActiveFocusChanged: if (activeFocus) { search.zone = "keys"; search.keyAt = search.letters.length }
                onActivated: search.type(" ")
                Rectangle { anchors.fill: parent; radius: 18; color: spaceKey.focused ? Tv.focus : Tv.surface2; scale: spaceKey.pressedNow ? 0.95 : 1 }
                Text {
                    anchors.centerIn: parent
                    text: qsTr("Space")
                    color: spaceKey.focused ? Tv.focusInk : Tv.text
                    font.family: Tv.sans
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
            TvControl {
                id: deleteKey
                width: 66 * 3 + 16
                height: 66
                onActiveFocusChanged: if (activeFocus) { search.zone = "keys"; search.keyAt = search.letters.length + 1 }
                onActivated: search.erase()
                Rectangle { anchors.fill: parent; radius: 18; color: deleteKey.focused ? Tv.focus : Tv.surface2; scale: deleteKey.pressedNow ? 0.95 : 1 }
                Icon { anchors.centerIn: parent; name: "delete"; size: 30; color: deleteKey.focused ? Tv.focusInk : Tv.text }
            }
        }
        Item { width: 1; height: 34 }
        Text {
            visible: search.recent.length > 0
            leftPadding: 4
            bottomPadding: 10
            text: qsTr("Recent").toUpperCase()
            color: Tv.textFaint
            font.family: Tv.sans
            font.pixelSize: 17
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 17 * 0.12
        }
        Repeater {
            id: recentStops
            model: search.recent
            TvControl {
                id: recentStop
                required property string modelData
                required property int index
                width: 436
                height: 54
                onActiveFocusChanged: if (activeFocus) { search.zone = "recent"; search.recentAt = index }
                onActivated: search.query = modelData
                Rectangle { anchors.fill: parent; radius: 27; color: recentStop.focused ? Tv.focus : "transparent" }
                Row {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "history"; size: 22; color: recentStop.focused ? Tv.focusInk : Tv.textMuted }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: recentStop.modelData
                        color: recentStop.focused ? Tv.focusInk : Tv.textMuted
                        font.family: Tv.sans
                        font.pixelSize: 23
                    }
                }
            }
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
                TvControl {
                    id: kindStop
                    required property var modelData
                    required property int index
                    readonly property bool on: search.kind === modelData.value
                    anchors.verticalCenter: parent.verticalCenter
                    width: kindLabel.implicitWidth + 52
                    height: 56
                    onActiveFocusChanged: if (activeFocus) { search.zone = "kinds"; search.kindAt = index }
                    onActivated: { search.kind = modelData.value; grid.current = 0 }
                    Rectangle {
                        anchors.fill: parent
                        radius: 28
                        color: kindStop.on ? Tv.text : "transparent"
                        border.width: 1.5
                        border.color: kindStop.on ? Tv.text : Tv.border
                        TvRing { on: kindStop.focused; radius: 28 }
                    }
                    Text {
                        id: kindLabel
                        anchors.centerIn: parent
                        text: kindStop.modelData.label
                        color: kindStop.on ? Tv.bg : Tv.text
                        font.family: Tv.sans
                        font.pixelSize: 22
                        font.weight: Font.DemiBold
                        font.variableAxes: ({ "wght": 600 })
                    }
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
