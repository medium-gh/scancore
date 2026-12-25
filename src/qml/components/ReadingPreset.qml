import QtQuick
import Scancore

// What a reader is set to, kept under a name (readerPresets: [{id, name,
// media, prefs}]). A title has one by its own pick (the series' setting
// "readerPreset", "none" for none), else the one for its kind of comic
// (readerPresetFor: {strip: id, paged: id}). What is changed in the reader
// while one is on goes into it.
QtObject {
    id: preset
    property var series: ({})
    property string media: "comic"
    // "strip" (webtoons), "paged" (manga), or "": not known, or a novel.
    property string kind: ""

    readonly property var all: Array.from(App.settings.readerPresets || []).filter(p => p.media === media)
    function known(id) { return !!id && all.some(p => p.id === id) }
    readonly property string ofKind: { const id = kind ? (App.settings.readerPresetFor || {})[kind] || "" : ""; return known(id) ? id : "" }
    property string own: series.id ? Library.seriesSettings(series.id).readerPreset || "" : ""
    readonly property string id: own === "none" ? "" : known(own) ? own : ofKind
    readonly property var current: all.find(p => p.id === id) || null
    readonly property var prefs: current ? current.prefs || ({}) : null

    function change(id, by) {
        App.setSetting("readerPresets", Array.from(App.settings.readerPresets || []).map(p => p.id === id ? Object.assign({}, p, by) : p))
    }
    function set(some) { change(id, { prefs: Object.assign({}, prefs, some) }) }
    // For this title; what its kind has already needs no pick of its own.
    function pick(next) {
        own = next === ofKind ? "" : next || "none"
        if (series.id) Library.setSeriesSetting(series.id, "readerPreset", own || null)
    }
    function pickForKind(on) {
        const was = id, next = Object.assign({}, App.settings.readerPresetFor || {})
        if (on) next[kind] = was
        else delete next[kind]
        App.setSetting("readerPresetFor", next)
        pick(was)
    }
    function add(name, prefs) {
        const id = String(Date.now())
        App.setSetting("readerPresets", Array.from(App.settings.readerPresets || []).concat([{ id: id, name: name, media: media, prefs: prefs }]))
        pick(id)
    }
    function remove(id) {
        const kinds = Object.assign({}, App.settings.readerPresetFor || {})
        for (const k in kinds) if (kinds[k] === id) delete kinds[k]
        App.setSetting("readerPresetFor", kinds)
        App.setSetting("readerPresets", Array.from(App.settings.readerPresets || []).filter(p => p.id !== id))
        if (own === id) { own = ""; if (series.id) Library.setSeriesSetting(series.id, "readerPreset", null) }
    }
}
