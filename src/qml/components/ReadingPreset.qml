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

    readonly property int maxJsonBytes: 65536
    readonly property int maxPresets: 32
    readonly property var allowedComicKeys: ({
        readerMode: ["auto", "strip", "paged"],
        readerDirection: ["ltr", "rtl"],
        readerSpread: ["single", "double"],
        readerGap: [0, 40],
        readerCrop: "bool",
        readerFirstAlone: "bool",
        readerLandscape: "bool",
        readerGuided: "bool",
        readerBrightness: [0.2, 1],
        readerWarmth: [0, 1],
        readerGrey: "bool",
        readerContrast: [0, 2],
        readerInvert: "bool",
        readerSharpen: [0, 1],
        readerTapInvert: ["none", "horizontal", "vertical", "both"],
        readerStripTaps: "bool",
        readerVolumeKeys: "bool",
        readerSplitWide: "bool",
        readerTapZones: ["sides", "lshape", "kindle", "edge", "off"],
        readerProgressEdge: ["left", "right", "bottom"],
        readerProgressBar: "boolOrControls",
        readerProgressWidth: [1, 16],
        readerProgressOpacity: [0.1, 1.0],
        readerWidth: [360, 2400],
        readerWidthPercent: [0, 100],
        readerContinuous: "bool"
    })
    readonly property var allowedNovelKeys: ({
        novelTheme: ["app", "paper", "sepia", "dark", "black", "custom"],
        novelFont: "font",
        novelSize: [13, 34],
        novelLineHeight: [1.2, 2.2],
        novelWidth: [480, 1100],
        novelJustify: "bool",
        novelWeight: [300, 700],
        novelParagraphSpacing: [0, 2.5],
        novelMargin: [8, 120],
        novelIndent: "bool",
        novelTapPages: "bool",
        novelLandscape: "bool",
        novelAutoScrollSpeed: [10, 200],
        novelDim: [0, 0.8],
        novelContinuous: "bool"
    })
    function isBlockedKey(k) { return k === "__proto__" || k === "constructor" || k === "prototype" }
    function cleanText(raw, maxLen) {
        return String(raw === undefined || raw === null ? "" : raw)
            .replace(/[\u0000-\u001f\u007f]/g, "")
            .trim()
            .slice(0, maxLen || 60)
    }
    function utf8Length(s) {
        let bytes = 0
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i)
            if (c < 0x80) bytes += 1
            else if (c < 0x800) bytes += 2
            else if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) {
                const next = s.charCodeAt(i + 1)
                if (next >= 0xdc00 && next <= 0xdfff) {
                    bytes += 4
                    i++
                } else {
                    bytes += 3
                }
            } else {
                bytes += 3
            }
        }
        return bytes
    }
    function sanitizePrefs(raw, targetMedia) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {}
        const spec = targetMedia === "novel" ? allowedNovelKeys : allowedComicKeys
        const out = {}
        const keys = Object.keys(raw)
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i]
            if (isBlockedKey(k) || !Object.prototype.hasOwnProperty.call(spec, k)) continue
            const rule = spec[k]
            const v = raw[k]
            if (rule === "font") {
                if (typeof v === "string" && cleanText(v, 128)) out[k] = cleanText(v, 128)
            } else if (rule === "bool") {
                if (typeof v === "boolean") out[k] = v
            } else if (rule === "boolOrControls") {
                if (typeof v === "boolean" || v === "controls") out[k] = v
            } else if (Array.isArray(rule) && typeof rule[0] === "string") {
                if (typeof v !== "string") continue
                const s = cleanText(v, 32)
                if (rule.indexOf(s) >= 0) out[k] = s
            } else if (Array.isArray(rule) && typeof rule[0] === "number") {
                if (typeof v !== "number" || !isFinite(v)) continue
                out[k] = Math.max(rule[0], Math.min(rule[1], v))
            }
        }
        return out
    }
    function change(id, by) {
        App.setSetting("readerPresets", Array.from(App.settings.readerPresets || []).map(p => p.id === id ? Object.assign({}, p, by) : p))
    }
    function set(some) { change(id, { prefs: Object.assign({}, prefs, some) }) }
    function update(targetId, newPrefs) {
        if (!targetId || !newPrefs) return false
        if (!all.some(p => p.id === targetId)) return false
        const clean = sanitizePrefs(newPrefs, media)
        if (Object.keys(clean).length === 0) return false
        change(targetId, { prefs: clean })
        return true
    }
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
        const cleanName = cleanText(name, 60)
        if (!cleanName) return ""
        const list = Array.from(App.settings.readerPresets || [])
        if (list.length >= maxPresets) {
            Router.toast(qsTr("Preset limit reached (32)."), "info")
            return ""
        }
        const now = String(Date.now())
        const newId = now + (list.some(p => p.id === now) ? "-" + list.length : "")
        const cleanPrefs = sanitizePrefs(prefs, media)
        App.setSetting("readerPresets", list.concat([{ id: newId, name: cleanName, media: media, prefs: cleanPrefs }]))
        pick(newId)
        return newId
    }
    function duplicate(targetId) {
        const orig = all.find(p => p.id === targetId)
        if (!orig) return ""
        return add(qsTr("%1 copy").arg(orig.name), Object.assign({}, orig.prefs || {}))
    }
    function exportJson(targetId) {
        const orig = all.find(p => p.id === targetId)
        if (!orig) return ""
        return JSON.stringify({
            version: 1,
            name: cleanText(orig.name, 60),
            media: orig.media,
            prefs: sanitizePrefs(orig.prefs || {}, orig.media)
        }, null, 2)
    }
    function importJson(text) {
        if (typeof text !== "string" || !text.trim()) return { ok: false, error: qsTr("Paste preset JSON first.") }
        if (utf8Length(text) > maxJsonBytes) return { ok: false, error: qsTr("Preset JSON exceeds the 64 KB limit.") }
        let parsed
        try { parsed = JSON.parse(text) } catch (e) { return { ok: false, error: qsTr("Invalid JSON.") } }
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
            return { ok: false, error: qsTr("Expected a JSON object.") }
        const targetMedia = parsed.media === "comic" || parsed.media === "novel" ? parsed.media : media
        if (targetMedia !== media)
            return { ok: false, error: qsTr("This preset is for a different reader.") }
        const name = cleanText(parsed.name, 60) || qsTr("Imported preset")
        const cleanPrefs = sanitizePrefs(parsed.prefs, media)
        if (Object.keys(cleanPrefs).length === 0)
            return { ok: false, error: qsTr("No recognized preset settings found.") }
        const newId = add(name, cleanPrefs)
        if (!newId) return { ok: false, error: qsTr("Preset limit reached (32).") }
        return { ok: true, id: newId, name: name }
    }
    function remove(id) {
        const kinds = Object.assign({}, App.settings.readerPresetFor || {})
        for (const k in kinds) if (kinds[k] === id) delete kinds[k]
        App.setSetting("readerPresetFor", kinds)
        App.setSetting("readerPresets", Array.from(App.settings.readerPresets || []).filter(p => p.id !== id))
        if (own === id) { own = ""; if (series.id) Library.setSeriesSetting(series.id, "readerPreset", null) }
    }
}
