import QtQuick
import Scancore

// What a long press or right click on a series' cover offers (Home, the
// library, history, browsing): open it, carry on, and take it out of the
// library or the history. One for the whole window (Router.seriesMenu).
Item {
    id: root
    property var series: ({})

    function show(item, anchor, px, py) {
        if (!item || !anchor) return
        if (item.audiobook) { menu.openAt(anchor, px, py, bookRows(item)); return }
        if (item.members) {
            menu.openAt(anchor, px, py, [
                { text: qsTr("Details"), icon: "info", run: () => Router.openSet(item) },
                { text: qsTr("Lists"), icon: "list-checks", run: () => Router.listMenu(item.members.map(m => m.id), item.media, anchor, px, py) },
                { text: qsTr("Separate"), icon: "layers", run: () => Library.separate(item.members.map(m => m.id)) }])
            return
        }
        // A stored series: what the library knows of it, so a browse
        // result that was read shows its history too.
        const row = item.id ? Library.seriesRow(item.id) : ({})
        const stored = !!(row && row.id)
        series = stored ? Object.assign({}, item, row) : item
        const read = stored && !!Library.lastProgress(row.id).unitKey
        const saved = stored && Library.isSaved(row.id)
        const category = saved ? Library.category(row.id) : ""
        const anime = series.media === "anime"
        const openTab = anchor.canTab ? anchor.openTab : null
        menu.openAt(anchor, px, py, [
            { text: qsTr("Details"), icon: "info", run: () => Router.openSeries(root.series, null) },
            openTab ? { text: qsTr("Open in new tab"), icon: "plus", run: () => openTab(item, true) } : undefined,
            read ? { text: anime ? qsTr("Continue watching") : qsTr("Continue reading"), icon: "play", run: () => Router.resume(root.series) } : undefined,
            stored && !saved ? { text: qsTr("Add to library"), icon: "plus", run: () => root.save() } : undefined,
            saved ? { text: category ? qsTr("Lists · %1").arg(category) : qsTr("Lists"), icon: "list-checks", run: () => Router.listMenu([row.id], row.media, anchor, px, py) } : undefined,
            Router.recommends && series.title ? Router.recommendEntry(series) : undefined,
            saved ? Router.muteEntry(row.id) : undefined,
            item.setId ? { text: qsTr("Put first"), icon: "arrow-up", run: () => Library.firstInSet(row.id) } : undefined,
            item.setId ? { text: qsTr("Separate"), icon: "layers", run: () => Library.separate([row.id]) } : undefined,
            saved || read ? null : undefined,
            saved ? { text: qsTr("Remove from library"), icon: "library", run: () => root.unsave() } : undefined,
            read ? { text: qsTr("Remove from history"), icon: "history", danger: true, run: () => Router.forget(root.series) } : undefined,
            item.forYou ? { text: qsTr("Not interested"), icon: "eye-off", run: () => Comics.notInterested(item) } : undefined
        ].filter(i => i !== undefined))
    }

    // One of the listener's own audiobooks (Audiobooks.books).
    function bookRows(book) {
        return [
            book.state === "finished" ? undefined : { text: qsTr("Mark finished"), icon: "check", run: () => Audiobooks.mark(book.id, "finished") },
            book.state ? { text: qsTr("Mark not started"), icon: "rotate-ccw", run: () => Audiobooks.mark(book.id, "") } : undefined,
            book.canSplit ? { text: qsTr("Split into books"), icon: "layers", run: () => Audiobooks.split(book.id) } : undefined,
            book.canJoin ? { text: qsTr("Join into one book"), icon: "book-open", run: () => Audiobooks.join(book.id) } : undefined
        ].filter(i => i !== undefined)
    }

    function save() {
        Library.save(series)
        Router.toast(qsTr("%1 is in your library").arg(series.title || ""), "success")
    }
    function unsave() { Router.unsave(series) }

    function dismiss() {
        if (!menu.visible) return false
        menu.close()
        return true
    }
    ActionMenu {
        id: menu
        modal: Theme.touch
        dim: false
    }
}
