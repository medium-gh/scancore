pragma Singleton
import QtQuick
import Scancore

// The library's series as its pages show them: how far each is, and several
// put together (the seasons of a show, Library.combine) as one.
QtObject {
    // How far a series is read or watched: the number it is at, and of how
    // many (0: not known).
    function reached(it) {
        if (it.members) {
            const all = it.members.map(reached)
            return { at: all.reduce((n, r) => n + r.at, 0), of: all.some(r => r.of <= 0) ? 0 : all.reduce((n, r) => n + r.of, 0) }
        }
        const at = Math.floor(Number(it.unitNumber) || 0), last = Math.floor(Number(it.lastUnit) || 0)
        // (An unread one just opened is not one more read.)
        return { at: !it.unitKey ? 0 : it.completed || Number(it.percent) > 0.5 ? at : Math.max(0, at - 1), of: Math.max(last, Number(it.episodes) || 0) }
    }
    function share(it) {
        if (it.members) {
            // Each by its length; one of unknown length counts as one.
            let done = 0, whole = 0, begun = false
            for (const m of it.members) {
                const part = share(m), size = Math.max(1, reached(m).of)
                whole += size
                if (part >= 0) { begun = true; done += part * size }
            }
            return begun ? done / whole : -1
        }
        if (!it.unitKey) return -1
        const r = reached(it)
        if (VideoPrefs.isFilm(it) || r.of <= 0) return it.completed ? 1 : Number(it.percent) || 0
        return Math.max(0.02, Math.min(1, (it.completed ? r.at : Math.max(0, Math.floor(Number(it.unitNumber) || 0) - 1 + (Number(it.percent) || 0))) / r.of))
    }
    function subtitle(it) {
        const saved = it.downloaded > 0 ? "↓ " + it.downloaded : ""
        const word = it.category === "paused" ? qsTr("On hold") : it.category === "dropped" ? qsTr("Dropped") : ""
        let line = ""
        if (it.members) {
            const r = reached(it), begun = it.members.some(m => m.unitKey)
            line = it.members.every(m => m.category === "completed") ? qsTr("Finished") : !begun ? word || qsTr("Not started")
                : r.of > 0 && r.at >= r.of ? qsTr("Up to date") : r.of > 0 ? qsTr("%1 of %2").arg(r.at).arg(r.of) : subtitle(current(it.members))
        }
        else if (!it.unitKey) line = it.category === "completed" ? qsTr("Finished") : word || qsTr("Not started")
        else if (VideoPrefs.isFilm(it)) line = it.completed ? qsTr("Watched") : VideoPrefs.unitLine(it)
        else {
            const r = reached(it)
            line = r.of > 0 && r.at >= r.of ? (it.category === "completed" ? qsTr("Finished") : qsTr("Up to date"))
                : r.of > 0 && it.unitNumber ? qsTr("%1 of %2").arg(r.at).arg(r.of) : Router.unitShort(it)
        }
        return [line, saved].filter(Boolean).join(" · ")
    }

    // Read or watched to its end.
    function done(it) {
        if (it.category === "completed") return true
        if (!it.unitKey) return false
        const r = reached(it)
        return VideoPrefs.isFilm(it) ? !!it.completed : r.of > 0 && r.at >= r.of
    }
    // The one of a set to go on with: the last one opened, or the one after
    // it once that is done with.
    function current(members) {
        const begun = members.filter(m => m.unitKey).sort((a, b) => (b.progressAt || 0) - (a.progressAt || 0))
        if (!begun.length) return members[0]
        const at = members.indexOf(begun[0])
        return !done(begun[0]) ? begun[0] : members.slice(at + 1).find(m => !done(m)) || members.find(m => !done(m)) || begun[0]
    }

    // What may go together with one, the likeliest first: names that begin
    // the same way, then the rest by name.
    function alike(it, list) {
        const words = (t) => String(t || "").toLowerCase().replace(/[^\p{L}\p{N}]+/gu, " ").trim().split(" ")
        const own = words(it.title)
        const near = (e) => { const w = words(e.title); let n = 0; while (n < own.length && n < w.length && own[n] === w[n]) ++n; return n }
        return list.filter(e => e.id !== it.id && e.media === it.media).map(e => ({ e: e, near: near(e) }))
            .sort((a, b) => b.near - a.near || String(a.e.title || "").localeCompare(String(b.e.title || ""))).map(x => x.e)
    }

    // A list of the library's with each set in it as one, where its first
    // one is in the list.
    function gather(list) {
        const sets = {}
        for (const e of list) if (e.setId) (sets[e.setId] = sets[e.setId] || []).push(e)
        if (!Object.keys(sets).some(id => sets[id].length > 1)) return list
        const out = []
        for (const e of list) {
            const all = e.setId ? sets[e.setId] : null
            if (!all || all.length < 2) out.push(e)
            else if (all[0] === e) out.push(tile(e.setId, all.slice()))
        }
        return out
    }
    function tile(id, members) {
        members.sort((a, b) => (a.setAt || 0) - (b.setAt || 0))
        const front = members[0], sum = (key) => members.reduce((n, m) => n + (Number(m[key]) || 0), 0)
        return { id: "set:" + id, setId: id, members: members, media: front.media, title: front.setName || front.title, cover: front.cover || "",
                 referer: Router.refererOf(front), category: members.every(m => m.category === front.category) ? front.category : "",
                 newUnits: sum("newUnits"), unread: sum("unread"), downloaded: sum("downloaded"), availableUnits: sum("availableUnits"),
                 ownScore: members.reduce((n, m) => Math.max(n, Number(m.ownScore) || 0), 0) }
    }
}
