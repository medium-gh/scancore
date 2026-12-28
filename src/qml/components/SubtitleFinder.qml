import QtQuick
import Scancore

// Subtitles looked for by hand (the player's Subtitles menu, "Find
// subtitles"): the reader's add-ons and other extensions' videos of the same
// film or episode, or of another title typed there. WatchPage says what
// plays; PlayerPanel and the TV's menu show section().
QtObject {
    id: finder
    // Anime.findSubtitles' `what`.
    property var what: ({})
    // What of it is only looked up when asked: {video, beside}.
    property var more: null
    // What is looked for, once it was asked.
    property string query: ""
    property var task: null
    property var found: []
    readonly property bool busy: !!task && task.loading
    property var keeping: null
    signal changed()
    signal kept(string file)

    // "Dark S1 E3", "Frieren E12", "Dune 2021": what plays, as it is typed.
    readonly property string own: what.film ? (what.title || "") + (what.year ? " " + what.year : "")
        : (what.title || "") + (what.anilistId ? " E" : " S" + (what.season || 1) + " E") + (what.episode || 1)
    // (Another episode: one still on its way is not for it.)
    onOwnChanged: { drop(); keeping = null; found = []; query = "" }

    function drop() {
        const before = task
        task = null
        if (before?.loading) before.cancel()
    }
    // (Nothing found, or no network then: asked again.)
    function begin() { if (!query || (!busy && !found.length)) ask(query || own) }
    function ask(text) {
        text = String(text || "").trim() || own
        drop()
        query = text
        found = []
        const now = Anime.findSubtitles(Object.assign({}, what, more ? more() : {}, { query: text, own: own }))
        task = now
        const take = (list) => {
            if (finder.task !== now) return
            finder.found = list
            finder.changed()
        }
        now.progressed.connect(take)
        now.finished.connect(take)
        now.failed.connect(() => { if (finder.task === now) finder.changed() })
        changed()
    }
    function take(track, name) {
        const now = Anime.keepSubtitle(track, name)
        keeping = now
        now.finished.connect((file) => { if (finder.keeping === now) finder.kept(file) })
        now.failed.connect((error) => { if (finder.keeping === now) Router.toast(error, "error") })
    }

    // Those found by language: the reader's own first, with more of each,
    // then the others together.
    readonly property var groups: {
        const by = {}
        for (const t of found) {
            const key = t.code || "?"
            if (!by[key]) by[key] = { label: t.code ? App.trackName({ lang: t.code }) : qsTr("Other"), place: t.code ? t.place : 100, of: [] }
            by[key].of.push(t)
        }
        // "English (forced)" says more than its language.
        const says = (t, g) => { const name = String(t.name || t.lang || "").trim(); return name.length > 3 && name.toLowerCase() !== g.label.toLowerCase() ? name : "" }
        // Which it is and where from; those that fit what plays come first.
        const more = (t) => [t.fits ? qsTr("Fits this video") : "", t.forced ? qsTr("Forced") : "", t.hi ? "CC" : "", t.machine ? qsTr("Machine") : "", t.from || ""].filter(Boolean).join(" · ")
        const rows = (g) => g.of.map((t, i) => [t, i]).sort((a, b) => (b[0].rank || 0) - (a[0].rank || 0) || a[1] - b[1]).map(p => p[0]).slice(0, g.place < 99 ? 20 : 5).map((t, i, some) => {
            const plain = some.filter(x => !says(x, g)), name = says(t, g) || (plain.length > 1 ? g.label + " " + (plain.indexOf(t) + 1) : g.label)
            return { id: t.url, label: name, detail: more(t), selected: false, pick: () => finder.take(t, name + (t.from ? " · " + t.from : "")) }
        })
        const all = Object.values(by).sort((a, b) => a.place - b.place || a.label.localeCompare(b.label))
        const others = all.filter(g => g.place >= 99)
        return all.filter(g => g.place < 99).map(g => ({ label: g.label, choices: rows(g) }))
            .concat(others.length ? [{ label: qsTr("Other languages"), choices: others.reduce((list, g) => list.concat(rows(g)), []) }] : [])
    }
    function section() {
        return { key: "findSubtitles", under: "subtitles", icon: "search", label: qsTr("Find subtitles"), value: "", groups: groups,
                 choices: groups.reduce((all, g) => all.concat(g.choices), []),
                 search: { text: query || own, ask: (text) => finder.ask(text) }, busy: busy,
                 empty: busy ? qsTr("Searching…") : qsTr("Nothing found. A subtitle add-on finds more."), begin: () => finder.begin() }
    }
}
