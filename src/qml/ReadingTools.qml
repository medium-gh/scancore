pragma Singleton
import QtQuick
import Scancore

QtObject {
    // Warn only within a single increasing run. Specials and uncertain numbers
    // must never imply that the reader completed another edition.
    function chapterIdentity(unit) {
        const number = String(unit.number ?? "").trim()
        if (!/^\d+(?:\.\d+)?$/.test(number) || !Number.isFinite(Number(number))) return ""
        return JSON.stringify([unit.volume ?? "", unit.language || unit.lang || "", Number(number)])
    }

    // Compare the complete source list, before download, group, search or
    // page filters. Keep the marker with the higher chapter in either order.
    function sourceGaps(list, parts) {
        const gaps = {}
        let last = 0, scope = ""
        for (let i = 0; i < list.length; ++i) {
            const u = list[i]
            if (u.removed || parts[i] !== "chapter" || !chapterIdentity(u)) continue
            const n = Number(u.number)
            if (!Number.isSafeInteger(n) || n < 1 || n > 100000) continue
            const group = JSON.stringify([u.volume ?? "", u.language || u.lang || ""])
            if (scope !== group) { last = 0; scope = group }
            if (n < last) return {} // ambiguous order or unmarked volume reset
            if (last && n > last + 1 && n - last <= 20)
                gaps[i] = { from: last + 1, to: n - 1, count: n - last - 1 }
            last = n
        }
        return gaps
    }

    function firstGap(list, selected, hidden) {
        let last = 0, gap = null, volume = null
        for (const u of list) {
            if ((selected && selected !== u.scanlator) || (hidden || []).includes(u.scanlator)) continue
            if (u.volume != null && u.volume !== "") {
                if (volume !== null && volume !== String(u.volume)) return null
                volume = String(u.volume)
            }
            if (!/^\d+(?:\.\d+)?$/.test(String(u.number))) continue
            const n = Number(u.number)
            if (!Number.isSafeInteger(n) || n < 1 || n > 100000) continue
            if (last > n) return null
            if (!gap && last && n > last + 1 && n - last <= 20)
                gap = { from: last, to: n }
            last = n
        }
        return gap
    }

    function coverage(entry, candidates) {
        const marks = Library.bookmarks(entry.id)
        const latest = Library.lastProgress(entry.id)
        const count = new Map()
        for (const u of candidates) {
            const key = String(u.number ?? "")
            if (key.length) count.set(key, (count.get(key) || 0) + 1)
        }
        const unresolved = new Set(Object.keys(marks))
        for (const u of Library.storedUnits(entry.id)) {
            if (count.get(String(u.number)) === 1) unresolved.delete(u.key)
        }
        const missing = unresolved.size
        const details = []
        if (missing) details.push(qsTr("%1 bookmarks without a unique match").arg(missing))
        if (latest.unitNumber && count.get(String(latest.unitNumber)) !== 1)
            details.push(qsTr("Last chapter has no unique match"))
        return details.length ? "\n" + details.join(" · ") : ""
    }

    function segments(raw, duration) {
        const valid = []
        for (const s of raw || []) {
            if (!s || typeof s.type !== "string" || !Number.isFinite(s.start) || !Number.isFinite(s.end)
                    || s.start < 0 || s.end <= s.start + 1 || s.end > duration) continue
            valid.push({ start: s.start, end: s.end, type: s.type, id: [s.type, s.start, s.end].join("/") })
        }
        for (const s of valid) {
            s.safe = ["op", "ed", "recap"].includes(s.type) && s.end - s.start <= 240
                    && !valid.some(t => t !== s && (t.type === s.type || (t.start < s.end && s.start < t.end)))
        }
        return valid
    }

    function batch(list, states, progress) {
        const missing = [], unread = [], failed = []
        for (const unit of list) {
            const state = states[unit.key]
            if (!state) missing.push(unit)
            if (state?.status === "failed") failed.push(state.id)
            if (!state && !progress[unit.key]?.completed) unread.push(unit)
        }
        return { missing, unread, failed }
    }

    function retryItems(batch) {
        return !batch.failed.length ? [] : [{
            text: qsTr("Retry %1 failed").arg(batch.failed.length), icon: "refresh-cw",
            run: () => { for (const id of batch.failed) Downloads.retry(id) }
        }]
    }

    function ahead(series, units, index) {
        if (App.settings.incognito || !series.id || !Downloads.allowAhead(series.id)
                || series.source === "wtr-lab" || String(series.sourceUrl).startsWith("file:")) return
        const states = Downloads.states(series.id)
        const room = Downloads.aheadLimit(series.id) - Object.keys(states).length
        if (room < 1) return
        const next = batch(units.slice(index + 1, index + 3), states, Library.progressMap(series.id))
        const picks = next.unread.filter(u => u.key && u.url).slice(0, room)
        if (picks.length) Downloads.enqueue(series, picks.map(u => Object.assign({}, u, { ahead: true })))
    }
}
