import QtQuick
import Scancore

// Artists to start Music with, for somebody who has played nothing yet
// (YouTube Music, signed out): the charts' first, those like a picked one
// right behind it, or the ones looked for. done() keeps them in the library,
// and Home is made from them. The page and the TV's draw it.
Item {
    id: picker
    visible: false
    property string query: ""
    readonly property bool searching: query.trim().length >= 2
    // Whole items by their id, and the ones picked, now and before.
    property var known: ({})
    property var picks: ({})
    property var before: ({})
    readonly property int count: Object.keys(picks).length
    readonly property ListModel rows: searching ? foundRows : listRows
    // Goes up with every change of the rows (the TV's grid takes a list).
    property int turn: 0
    readonly property var job: searching ? searchTask : chartsTask
    readonly property bool loading: rows.count === 0 && !!job && job.loading
    readonly property string error: rows.count === 0 && job && !job.loading && !job.ok ? job.error : ""
    readonly property bool nothing: rows.count === 0 && !!job && !job.loading && job.ok

    ListModel { id: listRows }
    ListModel { id: foundRows }
    property var chartsTask: null
    property var searchTask: null
    // Asked for already: whom each one is like.
    property var asked: ({})

    function artistsIn(answer) {
        const out = []
        for (const s of answer.shelves || []) for (const i of s.items) if (i.kind === "artist" && i.id) out.push(i)
        return out.concat((answer.items || []).filter(i => i.kind === "artist" && i.id))
    }
    // Those not in there yet, from `at` on; how many at most.
    function put(model, items, at, most) {
        const there = {}
        for (let i = 0; i < model.count; ++i) there[model.get(i).key] = true
        let n = 0
        for (const it of items) {
            if (n === most) break
            if (there[it.id]) continue
            there[it.id] = true
            known[it.id] = it
            model.insert(Math.min(at + n, model.count), { key: it.id, title: it.title || "", cover: it.cover || "" })
            n++
        }
        turn++
    }
    // The charts of where the reader is; the world's where there are none.
    function load(world) {
        const t = Music.ytmOpen({ raw: { browseId: "FEmusic_charts", country: world ? "ZZ" : App.settings.ytmCharts || Qt.locale().name.split("_")[1] || "ZZ" } })
        chartsTask = t
        t.finished.connect(r => {
            if (picker.chartsTask !== t) return
            const all = picker.artistsIn(r)
            if (all.length < 9 && !world) picker.load(true)
            picker.put(listRows, all, listRows.count, 100)
        })
        t.failed.connect(() => { if (picker.chartsTask === t && !world) picker.load(true) })
    }
    onQueryChanged: { if (!searching) { searchTask = null; foundRows.clear(); turn++ } wait.restart() }
    Timer { id: wait; interval: 420; onTriggered: if (picker.searching) picker.search() }
    function search() {
        // (Its own filter for artists.)
        const t = Music.ytmSearch(query.trim(), "EgWKAQIgAWoMEA4QChADEAQQCRAF")
        searchTask = t
        t.finished.connect(r => {
            if (picker.searchTask !== t) return
            foundRows.clear()
            picker.put(foundRows, picker.artistsIn(r), 0, 40)
        })
    }
    function retry() { if (searching) search(); else load(false) }
    function toggle(key) {
        const next = Object.assign({}, picks)
        if (next[key]) delete next[key]
        else {
            next[key] = known[key]
            // Looked for: it is the first of the list after that.
            if (searching) put(listRows, [known[key]], 0, 1)
            alike(key)
        }
        picks = next
        turn++
    }
    function alike(key) {
        if (asked[key]) return
        const t = Music.ytmOpen(known[key])
        asked[key] = t
        t.finished.connect(r => {
            for (let i = 0; i < listRows.count; ++i)
                if (listRows.get(i).key === key) { picker.put(listRows, picker.artistsIn(r), i + 1, 6); return }
        })
    }
    // What the library has, also when it was saved elsewhere meanwhile.
    function sync() {
        const kept = {}, next = Object.assign({}, picks)
        for (const i of Music.ytmSaved()) if (i.kind === "artist" && i.id) kept[i.id] = i
        for (const k in kept) if (!before[k]) next[k] = kept[k]
        for (const k in before) if (!kept[k]) delete next[k]
        before = kept
        picks = next
        put(listRows, Object.values(kept), 0, 100)
    }
    property bool saving: false
    Connections { target: Music; enabled: !picker.saving; function onYtmChanged() { picker.sync() } }
    function done() {
        const add = Object.keys(picks).filter(k => !before[k]), drop = Object.keys(before).filter(k => !picks[k])
        saving = true
        for (const k of add.reverse()) Music.ytmSetSaved(picks[k], true)
        for (const k of drop) Music.ytmSetSaved(before[k], false)
        if (add.length || drop.length) Router.artistsPicked()
    }
    Component.onCompleted: { sync(); load(false) }
}
