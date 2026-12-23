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
        reducedMotion: { title: qsTranslate("InterfaceSettings", "Reduce motion"), cat: "interface" },
        readerMode: { title: qsTranslate("ReadingSettings", "Reading mode"), cat: "reading" },
        textScale: { title: qsTranslate("InterfaceSettings", "Text size"), cat: "interface" }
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

    Connections {
        target: App
        function onSettingsChanged() {
            const now = journal.snapshot()
            const before = journal.known
            const p = Object.assign({}, journal.pending)
            for (const k in now)
                if (now[k] !== before[k] && !(k in p)) p[k] = before[k] === undefined ? undefined : JSON.parse(before[k])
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
            App.setSetting(k, v === undefined ? "" : v)
            if (k === "incognito" && v === true) Presence.clear()
        }
        log = log.filter(e => e.id !== entry.id)
        // Nothing changed (already as it was): nothing to swallow.
        Qt.callLater(() => { restoring = false })
    }
}
