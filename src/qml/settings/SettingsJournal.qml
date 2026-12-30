import QtQuick
import Scancore

// What changed in Settings while it was open, each change undoable: the
// phone's Undo toast and the desktop's Recently changed list. Changes made
// together (a theme setting several values) are one entry.
Item {
    id: journal
    // SettingsIndex's rows.
    property var entries: []
    // Only while Settings is the page showing.
    property bool active: true
    // Each change: {id, title, change, before: {key: value}}, newest first.
    property var log: []
    signal recorded(var entry)

    // The settings that are not a row's control (the theme's own pickers).
    readonly property var extras: ({
        theme: { title: qsTranslate("ThemeSettings", "Theme"), cat: "theme" },
        accent: { title: qsTranslate("ThemeSettings", "Accent"), cat: "theme" },
        customAccent: { title: qsTranslate("ThemeSettings", "Accent"), cat: "theme" },
        customTheme: { title: qsTranslate("ThemeSettings", "Custom"), cat: "theme" },
        incognito: { title: qsTranslate("PrivacySettings", "Incognito"), cat: "privacy" },
        reducedMotion: { title: qsTranslate("AccessibilitySettings", "Reduce motion"), cat: "accessibility" },
        motionSpeed: { title: qsTranslate("AccessibilitySettings", "Animation speed"), cat: "accessibility" },
        motionIntensity: { title: qsTranslate("AccessibilitySettings", "Motion intensity"), cat: "accessibility" },
        transitionStyle: { title: qsTranslate("ThemeSettings", "Page transitions"), cat: "theme" },
        readerMode: { title: qsTranslate("ReadingSettings", "Reading mode"), cat: "reading" },
        textScale: { title: qsTranslate("AccessibilitySettings", "Text size"), cat: "accessibility" }
    })
    // key → the row that sets it.
    readonly property var byKey: {
        const out = {}
        for (const e of entries) {
            for (const k of (e.keys || [])) if (!out[k]) out[k] = e
        }
        return out
    }
    function titleFor(key) {
        const e = byKey[key]
        if (e) return qsTranslate(e.ctx, e.title)
        return extras[key] ? extras[key].title : ""
    }
    // A value as the row shows it.
    function label(key, value) {
        if (value === undefined || value === null || value === "") return qsTr("Off")
        const e = byKey[key]
        if (e && e.seg) {
            const o = e.seg.options.find(o => o.value === value)
            if (o) return qsTranslate(o.ctx, o.label)
        }
        if (key === "theme") return ({ system: qsTr("System"), light: qsTr("Light"), dark: qsTr("Dark"), black: qsTr("Black"), custom: qsTr("Custom") })[value] || String(value)
        if (key === "accent") { const a = String(value).replace(/^retro-/, ""); return a.charAt(0).toUpperCase() + a.slice(1) }
        if (key === "textScale") return Math.round(Number(value) * 100) + "%"
        if (key === "motionSpeed") return ({ relaxed: qsTr("Relaxed"), "default": qsTr("Default"), snappy: qsTr("Snappy") })[value] || String(value)
        if (key === "motionIntensity") return ({ full: qsTr("Full"), subtle: qsTr("Subtle"), off: qsTr("Off") })[value] || String(value)
        if (key === "transitionStyle") return ({ slide: qsTr("Slide"), fade: qsTr("Fade"), minimal: qsTr("Minimal"), scale: qsTr("Scale"), none: qsTr("None") })[value] || String(value)
        if (typeof value === "boolean") return value ? qsTr("On") : qsTr("Off")
        // Keys and passwords are never shown.
        if (/key|token|password|secret/i.test(key)) return qsTr("Changed")
        if (typeof value === "number") return String(value)
        if (typeof value === "string" && value.length <= 18) return value.charAt(0).toUpperCase() + value.slice(1)
        return qsTr("Changed")
    }

    property var known: ({})
    property var pending: ({})
    property bool restoring: false
    property int nextId: 1
    function snapshot() {
        const out = {}
        const s = App.allSettings()
        for (const k in s) out[k] = JSON.stringify(s[k])
        return out
    }
    Component.onCompleted: known = snapshot()
    onActiveChanged: {
        if (active) {
            known = snapshot()
            pending = ({})
        }
    }

    Connections {
        target: App
        function onSettingsChanged() {
            if (!journal.active) return
            const now = journal.snapshot()
            const before = journal.known
            const p = Object.assign({}, journal.pending)
            for (const k in now) {
                if (now[k] !== before[k] && !(k in p)) {
                    let prev = undefined
                    if (before[k] !== undefined) {
                        try { prev = JSON.parse(before[k]) } catch (e) { prev = undefined }
                    }
                    p[k] = prev
                }
            }
            journal.known = now
            journal.pending = p
            Qt.callLater(journal.flush)
        }
    }

    function flush() {
        const p = pending
        pending = ({})
        if (restoring) { restoring = false; return }
        if (!active) return
        const keys = Object.keys(p).filter(k => titleFor(k) !== "")
        if (keys.length === 0) return
        const first = keys[0]
        const now = App.settings[first]
        const entry = {
            id: nextId++,
            title: titleFor(first),
            change: label(first, p[first]) + " → " + label(first, now),
            now: label(first, now),
            before: keys.reduce((m, k) => { m[k] = p[k]; return m }, {})
        }
        log = [entry].concat(log).slice(0, 12)
        recorded(entry)
    }

    function undo(entry) {
        restoring = true
        for (const k in entry.before) {
            const v = entry.before[k]
            let restoreVal = v
            if (restoreVal === undefined) {
                const meta = byKey[k]
                if (meta && meta.toggle && meta.toggle.def !== undefined) restoreVal = meta.toggle.def
                else if (meta && meta.seg && meta.seg.def !== undefined) restoreVal = meta.seg.def
                else continue
            }
            App.setSetting(k, restoreVal)
            if (k === "incognito" && restoreVal === true) Presence.clear()
        }
        log = log.filter(e => e.id !== entry.id)
        // Nothing changed (already as it was): nothing to swallow.
        Qt.callLater(() => { restoring = false })
    }

    function undoAll() {
        if (log.length === 0) return
        // Apply oldest-first so each setting returns to its earliest value from this session.
        const oldestFirst = log.slice().reverse()
        const target = {}
        for (const entry of oldestFirst) {
            for (const k in entry.before) {
                if (!(k in target)) target[k] = entry.before[k]
            }
        }
        restoring = true
        for (const k in target) {
            let restoreVal = target[k]
            if (restoreVal === undefined) {
                const meta = byKey[k]
                if (meta && meta.toggle && meta.toggle.def !== undefined) restoreVal = meta.toggle.def
                else if (meta && meta.seg && meta.seg.def !== undefined) restoreVal = meta.seg.def
                else continue
            }
            App.setSetting(k, restoreVal)
            if (k === "incognito" && restoreVal === true) Presence.clear()
        }
        log = []
        Qt.callLater(() => { restoring = false })
    }
}
