pragma Singleton
import QtQuick
import Scancore

// How the user arranged each page (Home, Comics, Novels, Anime): the order
// of its sections, which are hidden, and each section's look. Kept as JSON
// in the setting "layout.<page>" (lists in settings come back as Qt lists,
// and a string survives sync as it is):
//   { "order": ["continue", "trending", …],
//     "hidden": { "popular": true },
//     "look": { "continue": { "style": "grid", "size": "large", "count": 12,
//                             "subtitles": false, "progress": false } },
//     "removed": { "comics": true },
//     "extras": [{ "key": "src:<source>:latest", "source": "<source>",
//                  "listing": "latest", "label": "Comix · Latest" }] }
// A removed section is gone (and loads nothing) until added back; extras
// are shelves of a source's own listing that the user added.
// Sections a page adds later appear after the arranged ones.
QtObject {
    id: layouts

    // Bumped on every change, for bindings that read through functions.
    property int revision: 0

    readonly property var defaultLook: ({ style: "row", size: "medium", count: 0, subtitles: true, progress: true, apart: false, title: "", columns: 0, spacing: "default", coverShape: "portrait", background: "none" })
    // Where a section starts from something else: what you are in the middle
    // of as tiles or wide pictures, picks that tell of themselves, and lists
    // that are an order.
    readonly property var shows: ({ continue: { style: "stills" }, airing: { style: "day" }, trending: { style: "places" }, popular: { style: "places" }, top: { style: "places" } })
    readonly property var ownLooks: ({
        home: { continue: { style: "tiles" } },
        comics: { continue: { style: "tiles" }, foryou: { style: "deck" },
                  trending: { style: "chart" }, popular: { style: "chart" }, top: { style: "chart" }, newfollow: { style: "chart" } },
        novels: { continue: { style: "tiles" },
                  trending: { style: "chart" }, popular: { style: "chart" }, top: { style: "chart" }, newest: { style: "chart" } },
        anime: shows,
        shows: shows, "shows-tv": shows, "shows-movie": shows
    })
    // Kept off the page until it is asked for (Edit page): a search field
    // shows the searches made before by itself.
    readonly property var firstHidden: ({ comics: ["recent"], novels: ["recent"] })
    function firstLook(page, key) { return Object.assign({}, defaultLook, (ownLooks[page] || {})[key]) }

    function stored(page) {
        revision
        try {
            const value = App.settings["layout." + page]
            const parsed = typeof value === "string" && value.length ? JSON.parse(value) : null
            return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : {}
        } catch (e) {
            return {}
        }
    }

    function save(page, data) {
        App.setSetting("layout." + page, JSON.stringify(data))
        revision++
    }

    // The page's section keys in the user's order: `keys` is the order the
    // page declares them in.
    function order(page, keys) {
        const saved = stored(page).order || []
        const known = Array.from(keys)
        const out = saved.filter(k => known.indexOf(k) >= 0)
        // A section the user has not placed goes right after the one it
        // follows by default (or first).
        known.forEach((k, i) => {
            if (out.indexOf(k) >= 0) return
            const after = i > 0 ? out.indexOf(known[i - 1]) : -1
            out.splice(after + 1, 0, k)
        })
        return out
    }

    function startsHidden(page, key) { return (firstHidden[page] || []).indexOf(key) >= 0 }
    function isHidden(page, key) {
        const kept = (stored(page).hidden || {})[key]
        return kept === undefined ? startsHidden(page, key) : kept === true
    }

    function look(page, key) {
        const saved = (stored(page).look || {})[key] || {}
        return Object.assign(firstLook(page, key), saved)
    }

    function isArranged(page) {
        const s = stored(page)
        return !!(s.order || s.hidden || s.look || s.removed || s.extras)
    }

    function setHidden(page, key, hidden) {
        const s = stored(page)
        s.hidden = s.hidden || {}
        if (hidden === startsHidden(page, key)) delete s.hidden[key]
        else s.hidden[key] = hidden
        save(page, s)
    }

    function optionalHomeShelf(page, key) {
        return page === "home" && ["recentDownloads", "offlineReady", "wtr"].includes(key)
    }
    function isRemoved(page, key) {
        const removed = stored(page).removed || {}
        return removed[key] === undefined ? optionalHomeShelf(page, key) : removed[key] === true
    }

    function setRemoved(page, key, removed) {
        const s = stored(page)
        s.removed = s.removed || {}
        if (removed) s.removed[key] = true
        else if (optionalHomeShelf(page, key)) s.removed[key] = false
        else delete s.removed[key]
        if (s.hidden) delete s.hidden[key]
        save(page, s)
    }

    function extras(page) { return stored(page).extras || [] }

    function addExtra(page, extra) {
        const s = stored(page)
        s.extras = (s.extras || []).filter(e => e.key !== extra.key).concat([extra])
        save(page, s)
    }

    function removeExtra(page, key) {
        const s = stored(page)
        s.extras = (s.extras || []).filter(e => e.key !== key)
        if (s.order) s.order = s.order.filter(k => k !== key)
        if (s.look) delete s.look[key]
        save(page, s)
    }

    // Moves `key` to position `index` among `keys` (the page's sections).
    function moveTo(page, keys, key, index) {
        const s = stored(page)
        const list = order(page, keys)
        const from = list.indexOf(key)
        if (from < 0) return
        list.splice(from, 1)
        list.splice(Math.max(0, Math.min(index, list.length)), 0, key)
        s.order = list
        save(page, s)
    }

    function move(page, keys, key, delta) {
        moveTo(page, keys, key, order(page, keys).indexOf(key) + delta)
    }

    function setLook(page, key, property, value) {
        const s = stored(page)
        s.look = s.look || {}
        const current = Object.assign({}, s.look[key] || {})
        if (value === firstLook(page, key)[property]) delete current[property]
        else current[property] = value
        if (Object.keys(current).length) s.look[key] = current
        else delete s.look[key]
        save(page, s)
    }

    function reset(page) {
        App.setSetting("layout." + page, "")
        revision++
    }

    readonly property int maxPayloadBytes: 65536
    readonly property int maxSavedLayouts: 32

    function _isUnsafeKey(k) {
        return k === "__proto__" || k === "constructor" || k === "prototype"
    }

    function _stripCtrl(v) {
        return typeof v === "string" ? v.replace(/[\u0000-\u001f\u007f]/g, "") : ""
    }

    function _utf8Length(s) {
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

    // Strict allowlist sanitizer for imported or restored layout payloads.
    function sanitizeLayout(raw) {
        if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null
        const out = {}
        const str = (v, max) => _stripCtrl(v).slice(0, max)
        if (Array.isArray(raw.order)) {
            const seenOrder = Object.create(null)
            const order = []
            for (let i = 0; i < raw.order.length && order.length < 64; i++) {
                const k = raw.order[i]
                if (typeof k !== "string") continue
                const cleaned = _stripCtrl(k).trim()
                if (!cleaned || cleaned.length > 80 || _isUnsafeKey(cleaned) || seenOrder[cleaned]) continue
                seenOrder[cleaned] = true
                order.push(cleaned)
            }
            if (order.length) out.order = order
        }
        if (raw.hidden && typeof raw.hidden === "object" && !Array.isArray(raw.hidden)) {
            const h = {}
            Object.keys(raw.hidden).filter(k => !_isUnsafeKey(k)).slice(0, 64).forEach(k => {
                if (typeof raw.hidden[k] === "boolean") h[k] = raw.hidden[k]
            })
            if (Object.keys(h).length) out.hidden = h
        }
        if (raw.removed && typeof raw.removed === "object" && !Array.isArray(raw.removed)) {
            const r = {}
            Object.keys(raw.removed).filter(k => !_isUnsafeKey(k)).slice(0, 64).forEach(k => {
                if (typeof raw.removed[k] === "boolean") r[k] = raw.removed[k]
            })
            if (Object.keys(r).length) out.removed = r
        }
        if (raw.look && typeof raw.look === "object" && !Array.isArray(raw.look)) {
            const styles = ["row", "grid", "list", "chart", "tiles", "deck", "stills", "day", "places"]
            const sizes = ["small", "medium", "large"]
            const spacings = ["compact", "default", "spacious"]
            const shapes = ["portrait", "square", "wide"]
            const bgs = ["none", "tonal", "glass", "accent"]
            const looks = {}
            Object.keys(raw.look).filter(k => !_isUnsafeKey(k)).slice(0, 64).forEach(k => {
                const src = raw.look[k]
                if (!src || typeof src !== "object" || Array.isArray(src)) return
                const clean = {}
                if (styles.indexOf(src.style) >= 0) clean.style = src.style
                if (sizes.indexOf(src.size) >= 0) clean.size = src.size
                if (typeof src.count === "number" && isFinite(src.count)) clean.count = Math.max(0, Math.min(60, Math.round(src.count)))
                if (typeof src.subtitles === "boolean") clean.subtitles = src.subtitles
                if (typeof src.progress === "boolean") clean.progress = src.progress
                if (typeof src.apart === "boolean") clean.apart = src.apart
                if (typeof src.title === "string") clean.title = str(src.title, 60).trim()
                if (typeof src.columns === "number" && isFinite(src.columns)) clean.columns = Math.max(0, Math.min(6, Math.round(src.columns)))
                if (spacings.indexOf(src.spacing) >= 0) clean.spacing = src.spacing
                if (shapes.indexOf(src.coverShape) >= 0) clean.coverShape = src.coverShape
                if (bgs.indexOf(src.background) >= 0) clean.background = src.background
                if (typeof src.feed === "string") {
                    const feedVal = _stripCtrl(src.feed).trim()
                    if (/^[a-zA-Z0-9_:\-]{1,40}$/.test(feedVal) && !_isUnsafeKey(feedVal))
                        clean.feed = feedVal
                }
                if (Object.keys(clean).length) looks[k] = clean
            })
            if (Object.keys(looks).length) out.look = looks
        }
        if (Array.isArray(raw.extras)) {
            const seenExtra = Object.create(null)
            const ex = []
            for (let i = 0; i < raw.extras.length && ex.length < 24; i++) {
                const e = raw.extras[i]
                if (!e || typeof e !== "object" || Array.isArray(e)) continue
                const key = str(e.key, 120).trim()
                const source = str(e.source, 80).trim()
                const listing = str(e.listing, 40).trim()
                const label = str(e.label, 80).trim()
                if (!key || !source || !listing || !label || _isUnsafeKey(key) || seenExtra[key]) continue
                seenExtra[key] = true
                ex.push({ key: key, source: source, listing: listing, label: label })
            }
            if (ex.length) out.extras = ex
        }
        return out
    }

    function exportLayout(page) {
        return JSON.stringify({ version: 1, page: page, layout: stored(page) }, null, 2)
    }

    function importLayout(page, jsonText) {
        const text = String(jsonText || "").trim()
        if (text.length === 0)
            return { ok: false, error: qsTr("Invalid layout JSON.") }
        if (text.length > maxPayloadBytes || _utf8Length(text) > maxPayloadBytes)
            return { ok: false, error: qsTr("Layout JSON is too large.") }
        try {
            const parsed = JSON.parse(text)
            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed))
                return { ok: false, error: qsTr("Invalid layout JSON.") }
            let body = parsed
            if (Object.prototype.hasOwnProperty.call(parsed, "layout")) {
                if (!parsed.layout || typeof parsed.layout !== "object" || Array.isArray(parsed.layout))
                    return { ok: false, error: qsTr("Invalid layout JSON.") }
                body = parsed.layout
            }
            const clean = sanitizeLayout(body)
            if (!clean || Object.keys(clean).length === 0)
                return { ok: false, error: qsTr("Layout data could not be read.") }
            save(page, clean)
            return { ok: true, error: "" }
        } catch (e) {
            return { ok: false, error: qsTr("Invalid JSON format.") }
        }
    }

    function _savedKey(page) { return page === "home" ? "homeLayouts" : "savedLayouts." + page }

    function savedLayouts(page) {
        revision
        try {
            const raw = App.settings[_savedKey(page)]
            const parsed = typeof raw === "string" && raw.length ? JSON.parse(raw) : []
            return Array.isArray(parsed)
                ? parsed.filter(x => x && typeof x.name === "string" && x.layout && typeof x.layout === "object" && !Array.isArray(x.layout))
                : []
        } catch (e) {
            return []
        }
    }

    function _writeSavedLayouts(page, list) {
        App.setSetting(_savedKey(page), JSON.stringify(list))
        revision++
    }

    function saveNamedLayout(page, name) {
        const cleanName = _stripCtrl(String(name || "")).trim().slice(0, 40)
        if (!cleanName) return false
        const list = savedLayouts(page).slice()
        const entry = { name: cleanName, updatedAt: Date.now(), layout: stored(page) }
        const lower = cleanName.toLowerCase()
        const idx = list.findIndex(x => x.name.toLowerCase() === lower)
        if (idx >= 0) list[idx] = entry
        else {
            list.push(entry)
            if (list.length > maxSavedLayouts)
                list.splice(0, list.length - maxSavedLayouts)
        }
        _writeSavedLayouts(page, list)
        return true
    }

    function applyNamedLayout(page, name) {
        const lower = _stripCtrl(String(name || "")).trim().toLowerCase()
        if (!lower) return false
        const found = savedLayouts(page).find(x => x.name.toLowerCase() === lower)
        if (!found) return false
        const clean = sanitizeLayout(found.layout)
        if (!clean) return false
        if (Object.keys(clean).length === 0) reset(page)
        else save(page, clean)
        return true
    }

    function deleteNamedLayout(page, name) {
        const lower = _stripCtrl(String(name || "")).trim().toLowerCase()
        const next = savedLayouts(page).filter(x => x.name.toLowerCase() !== lower)
        _writeSavedLayouts(page, next)
    }

    function renameNamedLayout(page, oldName, newName) {
        const oldLower = _stripCtrl(String(oldName || "")).trim().toLowerCase()
        const cleanNew = _stripCtrl(String(newName || "")).trim().slice(0, 40)
        if (!oldLower || !cleanNew) return false
        const list = savedLayouts(page).slice()
        const idx = list.findIndex(x => x.name.toLowerCase() === oldLower)
        if (idx < 0) return false
        const newLower = cleanNew.toLowerCase()
        const conflict = list.findIndex((x, i) => i !== idx && x.name.toLowerCase() === newLower)
        if (conflict >= 0) return false
        list[idx] = Object.assign({}, list[idx], { name: cleanNew, updatedAt: Date.now() })
        _writeSavedLayouts(page, list)
        return true
    }

    function duplicateNamedLayout(page, name) {
        const lower = _stripCtrl(String(name || "")).trim().toLowerCase()
        if (!lower) return ""
        const list = savedLayouts(page).slice()
        const found = list.find(x => x.name.toLowerCase() === lower)
        if (!found) return ""
        const existing = Object.create(null)
        for (let i = 0; i < list.length; i++) existing[list[i].name.toLowerCase()] = true
        const base = _stripCtrl(found.name).trim()
        let suffix = " copy"
        let candidate = (base.slice(0, 40 - suffix.length).trim() + suffix).slice(0, 40)
        let n = 2
        while (existing[candidate.toLowerCase()] && n < 100) {
            suffix = " copy " + n
            candidate = (base.slice(0, 40 - suffix.length).trim() + suffix).slice(0, 40)
            n++
        }
        const cloned = sanitizeLayout(found.layout) || {}
        list.push({ name: candidate, updatedAt: Date.now(), layout: cloned })
        if (list.length > maxSavedLayouts)
            list.splice(0, list.length - maxSavedLayouts)
        _writeSavedLayouts(page, list)
        return candidate
    }
}
