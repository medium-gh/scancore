import QtQuick
import Scancore

// Puts a page's PageSections (children of `column`, which leaves the space
// between them to it) in the user's order and runs its edit mode. The
// sections stay where the page declares them; they are only restacked, so
// nothing is rebuilt when the order changes.
QtObject {
    id: arranger
    // The page's key in PageLayout ("home", "comics", …).
    property string page
    property Item column
    property bool editing: false
    // Sections can be removed and added (Home).
    property bool removable: false

    // The default order of the page's section keys. Sections made later
    // (by a Repeater) whose keys are not listed come after these.
    property var defaults: []
    readonly property var declared: {
        const out = Array.from(defaults)
        for (const s of present) if (out.indexOf(s) < 0) out.push(s)
        return out
    }
    property var present: []

    // Lists that are one thing seen several ways ([[keys], …]): those next
    // to each other take turns in one place, their names the words of one
    // heading. Apart from each other while the page is arranged, and where
    // the reader wants one on a row of its own (its look: apart).
    property var groups: []
    // The word chosen in each group, by the group's first key.
    property var picked: Router.wordPlaces[page] || ({})
    // Counts up when they are restacked.
    property int stacked: 0
    // By key: the space above each section, whether it is the one shown of
    // its run, and the run ({keys, words} as text; "": it is alone).
    readonly property var plan: {
        App.dependOn(stacked)
        const out = {}
        const list = sections().filter(s => s.available)
        let above = null
        for (let i = 0; i < list.length; ++i) {
            const first = list[i], run = [first]
            const group = editing || first.apart ? null : groups.find(g => g.indexOf(first.key) >= 0)
            while (group && i + 1 < list.length && !list[i + 1].apart && group.indexOf(list[i + 1].key) >= 0) run.push(list[++i])
            const lead = !above ? 0 : editing ? 14 : above.snug || above.board && first.board ? 10 : Theme.sectionGap
            const at = (run.length > 1 && run.find(s => s.key === picked[group[0]]) || first).key
            const text = run.length > 1 ? JSON.stringify({ keys: run.map(s => s.key), words: run.map(s => s.word) }) : ""
            for (const s of run) out[s.key] = { lead: lead, run: text, chosen: s.key === at }
            above = first
        }
        return out
    }
    function choose(key, scroll, keyed) {
        const place = plan[key]
        if (!place || place.chosen || !place.run) return
        const keys = JSON.parse(place.run).keys, before = keys.find(k => plan[k].chosen)
        const next = Object.assign({}, picked)
        next[groups.find(g => g.indexOf(key) >= 0)[0]] = key
        picked = next
        Router.wordPlaces[page] = next
        sections().find(s => s.key === key)?.arrive(keys.indexOf(key) > keys.indexOf(before) ? 1 : -1, before, scroll || 0, keyed === true)
    }
    // One of a run is about to be seen: the others get ready a moment after.
    property var following: []
    function near(key) {
        const place = plan[key]
        if (!place || !place.run) return
        following = following.concat(JSON.parse(place.run).keys.filter(k => k !== key))
        follow.restart()
    }
    property Timer follow: Timer {
        interval: 900
        onTriggered: {
            const keys = arranger.following
            arranger.following = []
            for (const s of arranger.sections()) if (keys.indexOf(s.key) >= 0) s.wanted()
        }
    }

    // The key of the section being dragged, and where it would land.
    property string dragging: ""
    property int dropIndex: -1
    property real dragHeight: 0

    function sections() {
        return column ? Array.from(column.children).filter(c => c.isPageSection === true) : []
    }

    function apply() {
        const list = sections()
        if (list.length === 0) return
        const keys = list.map(s => s.key)
        if (keys.some(k => present.indexOf(k) < 0) || present.length !== keys.length)
            present = keys
        const order = PageLayout.order(page, declared).filter(k => keys.indexOf(k) >= 0)
        if (order.join("|") === keys.join("|")) return
        let previous = null
        for (const key of order) {
            const section = list.find(s => s.key === key)
            if (!section) continue
            if (previous) {
                App.stackAfter(section, previous)
            } else {
                const first = sections()[0]
                if (first !== section) App.stackBefore(section, first)
            }
            previous = section
        }
        stacked++
    }

    // One place up or down among the sections on the page now (shelves a
    // catalogue does not have are skipped).
    function move(key, delta) {
        const order = PageLayout.order(page, declared)
        const here = sections().map(s => s.key)
        const shown = order.filter(k => here.indexOf(k) >= 0)
        const to = shown.indexOf(key) + delta
        if (to < 0 || to >= shown.length) return
        PageLayout.moveTo(page, declared, key, order.indexOf(shown[to]))
    }
    function setHidden(key, hidden) { PageLayout.setHidden(page, key, hidden) }
    function reset() { PageLayout.reset(page) }

    // Where a section dragged to `centerY` (in the column) lands.
    function indexAt(key, centerY) {
        const others = sections().filter(s => s.key !== key && s.visible).sort((a, b) => a.y - b.y)
        let index = 0
        for (const s of others)
            if (centerY > s.y + s.height / 2) index = PageLayout.order(page, declared).indexOf(s.key) + 1
        const from = PageLayout.order(page, declared).indexOf(key)
        return index > from ? index - 1 : index
    }
    function drop(key) {
        if (dropIndex >= 0) PageLayout.moveTo(page, declared, key, dropIndex)
        dragging = ""
        dropIndex = -1
    }

    property Connections layoutWatch: Connections {
        target: PageLayout
        function onRevisionChanged() { arranger.apply() }
    }
    // Sections a Repeater adds (catalogue shelves) take their place too.
    property Connections childrenWatch: Connections {
        target: arranger.column
        function onChildrenChanged() { Qt.callLater(arranger.apply) }
    }
    Component.onCompleted: { apply(); Qt.callLater(apply) }
}
