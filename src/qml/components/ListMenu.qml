import QtQuick
import Scancore

// Which lists one series, or several, are on: a built-in one at a time, and
// any number of the user's own, ticked while the menu stays open. One for the
// whole window (Router.listMenu). A change to several can be undone.
Item {
    id: root
    property var ids: []
    property string media: ""
    property var done: null
    // What undoing puts back (Library.keep), and what was done.
    property int kept: -1
    property string said: ""
    property var own: []           // the user's own lists shown

    // more: entries under the lists. done: called once it is closed and
    // something changed.
    function show(series, kind, anchor, x, y, more, then) {
        ids = Array.from(series || [])
        if (!anchor || ids.length === 0) return
        media = kind
        done = then || null
        kept = -1
        look()
        const entry = (l) => ({ text: l.label, key: l.value, box: l.custom, stays: () => root.leaves(l), run: () => root.turn(l) })
        const all = Router.libraryCategories(kind, false, Object.keys(menu.ticked))
        own = all.filter(l => l.custom).map(l => l.value)
        menu.openAt(anchor, x, y, all.filter(l => !l.custom).map(entry)
            .concat([null], all.filter(l => l.custom).map(entry), [{ text: qsTr("New list"), icon: "plus", run: () => naming.ask() }],
                    more && more.length ? [null].concat(more) : []))
    }
    function look() {
        const n = Library.listCounts(ids), out = {}
        for (const id in n) out[id] = n[id] === ids.length ? true : "some"
        menu.ticked = out
    }
    // Off the built-in list it is on, to be on its own ones only.
    function leaves(list) {
        return ids.length === 1 && !list.custom && menu.ticked[list.value] === true && own.some(id => !!menu.ticked[id])
    }
    function turn(list) {
        const on = menu.ticked[list.value] !== true
        if (!on && !list.custom && !leaves(list)) return
        if (ids.length > 1 && kept < 0) kept = Library.keep(ids, false)
        Library.setOnList(ids, list.value, on)
        said = list.custom ? qsTr("Lists changed") : qsTr("Moved to %1").arg(list.label)
        look()
        // (The menu had closed before this.)
        if (!menu.visible) tell()
    }
    function tell() {
        if (kept < 0) return
        const token = kept
        kept = -1
        Library.settle(token)
        Router.toast(said, "info", { label: qsTr("Undo"), life: 7000, run: () => Library.putBack(token) })
        if (done) done()
    }
    function dismiss() {
        if (!menu.visible) return false
        menu.close()
        return true
    }

    ActionMenu {
        id: menu
        modal: Theme.touch
        dim: false
        onClosed: root.tell()
    }
    ConfirmDialog {
        id: naming
        asksText: true
        heading: qsTr("New list")
        placeholder: qsTr("Name, like Isekai or Weekly")
        confirmText: qsTr("Add")
        onConfirmed: {
            const name = value.trim(), id = Library.addCategory(name, root.media)
            const put = () => Library.setOnList(root.ids, id, true)
            if (root.ids.length > 1) Router.undoable(root.ids, false, qsTr("Added to %1").arg(name), put)
            else { put(); Router.toast(qsTr("Added to %1").arg(name), "success") }
            if (root.done) root.done()
        }
        function ask() { value = ""; open() }
    }
}
