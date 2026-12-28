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

    // A series as "Read from" looks for it on other sources (Router.readFrom).
    function elsewhere(series, media) {
        const extra = series.extra || {}
        const titles = (extra.titles || []).slice()
        if (extra.catalogTitle) titles.unshift(extra.catalogTitle)
        titles.unshift(series.title)
        const ids = {}
        if (extra.anilist) ids.anilist = extra.anilist
        if (extra.mal) ids.mal = extra.mal
        return { media: series.media || media, title: series.title, titles: titles, cover: series.cover || "",
                 catalog: extra.catalog || "", catalogId: extra.catalogId || "", hid: extra.hid || "", ids: ids }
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

    // The openings, endings and recaps among a video file's own chapters
    // ([{title, start}]), by how such chapters are named.
    function chapterSkips(chapters, duration) {
        const kinds = [["op", /^(nc)?op\s*\d*$|^(the )?opening\b|^intro(duction)?$|^(main )?title sequence$|^theme( song)?$/i],
                       ["ed", /^(nc)?ed\s*\d*$|^(the )?ending\b|^outro$|^(end(ing)? |closing )?credits$|^closing\b/i],
                       ["recap", /^recap\b|^previously\b|^last (time|episode)\b/i]]
        const list = Array.from(chapters || []), out = []
        list.forEach((c, i) => {
            const kind = kinds.find(k => k[1].test(String(c.title || "").trim()))
            const end = i + 1 < list.length ? list[i + 1].start : duration
            // (Longer, it is the part it names, not the song.)
            if (kind && end - c.start >= 15 && end - c.start <= 240) out.push({ type: kind[0], start: c.start, end: end })
        })
        return out
    }

    // The viewer's own marks ({unit, op: [start, end], ed: seconds before the
    // end}) with those found: before them in the episode they were made in,
    // in the show's others only where nothing was found.
    function withMarks(found, marks, unit, duration) {
        const all = Array.from(found || []), here = marks && marks.unit === unit
        if (!marks || !(duration > 0)) return all
        const own = (kind, start, end) => {
            const same = (s) => s && String(s.type).endsWith(kind)
            if (!(end > start + 1) || (!here && all.some(same))) return
            for (let i = all.length - 1; i >= 0; i--) if (same(all[i])) all.splice(i, 1)
            all.push({ type: kind, start: start, end: end, own: !here })
        }
        if (marks.op) own("op", marks.op[0], marks.op[1])
        if (marks.ed > 0 && marks.ed < duration) own("ed", duration - marks.ed, duration)
        return all
    }
    function segments(raw, duration) {
        const valid = []
        for (const s of raw || []) {
            if (!s || typeof s.type !== "string" || !Number.isFinite(s.start) || !Number.isFinite(s.end)
                    || s.start < 0 || s.end <= s.start + 1 || s.end > duration) continue
            valid.push({ start: s.start, end: s.end, type: s.type, own: s.own === true, id: [s.type, s.start, s.end].join("/") })
        }
        for (const s of valid) {
            // (Marked in another episode: here it may be elsewhere.)
            s.safe = !s.own && ["op", "ed", "recap"].includes(s.type) && s.end - s.start <= 240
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

    // How a comic is drawn, from what its site or a catalogue calls it:
    // "strip", "paged", "rtl" (pages, right to left) or "" (not said).
    function comicKind(series) {
        const said = String(series.type || (series.extra || {}).type || "").trim().toLowerCase()
        const words = [said].concat(Array.from(series.genres || []).map(g => String(g).trim().toLowerCase()))
        if (words.some(w => /^(manhwa|manhua|webtoons?|long[ -]strip|vertical([ -]scroll)?)$/.test(w))) return "strip"
        if (said === "manga") return "rtl"
        return words.some(w => /^(manga|doujinshi|one[ -]?shot|4-koma|yonkoma)$/.test(w)) ? "rtl" : ""
    }
    // …or from the shape of a chapter's first pages (height over width) and
    // how many it has: a webtoon's are tall, or many slices.
    function shapeKind(ratios, count) {
        const known = ratios.filter(r => r > 0)
        if (!known.length) return ""
        const tall = known.filter(r => r > 2.2).length
        return tall * 2 >= known.length || known.some(r => r > 3.5) || count > 90 ? "strip" : "paged"
    }

    // Of the next `count` not read yet after `index`, those not here (nor on
    // their way).
    function nextUnits(units, index, count, states, progress) {
        const picks = []
        for (let i = index + 1; i < units.length && count > 0; ++i) {
            const u = units[i]
            if (!u.key || !u.url || u.removed || progress[u.key]?.completed) continue
            --count
            if (!states[u.key]) picks.push(u)
        }
        return picks
    }

    function ahead(series, units, index) {
        if (App.settings.incognito || !series.id || !Downloads.allowAhead(series.id)
                || series.source === "wtr-lab" || String(series.sourceUrl).startsWith("file:")) return
        const picks = nextUnits(units, index, Downloads.aheadLimit(series.id), Downloads.states(series.id), Library.progressMap(series.id))
        if (picks.length) Downloads.enqueue(series, picks.map(u => Object.assign({}, u, { ahead: true })))
    }
}
