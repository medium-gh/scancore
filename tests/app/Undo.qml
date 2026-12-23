import QtQuick
import Scancore

// "Undo" puts back exactly what was: half-read places, lists, favourites,
// what was cleared; and leaves alone what was read since.
Item {
    id: probe
    property var errors: []
    function check(ok, label) { if (!ok) errors.push(label) }
    readonly property var book: ({ id: "novel:local:undo", title: "Green", source: "local", media: "novel", sourceUrl: "file:///undo.fb2" })
    readonly property var other: ({ id: "novel:local:undo2", title: "Blue", source: "local", media: "novel", sourceUrl: "file:///undo2.fb2" })
    readonly property var chapters: [1, 2, 3, 4].map(n => ({ key: "c" + n, url: "file:///undo.fb2#ch=" + n, title: "Chapter " + n, number: String(n) }))
    // Without the time each was changed at: only its order matters.
    function read() {
        const map = Library.progressMap(book.id), out = {}
        for (const k of Object.keys(map).sort()) out[k] = [Math.round(map[k].percent * 100), !!map[k].completed, JSON.stringify(map[k].position || {})]
        return JSON.stringify(out)
    }
    property int heard: 0
    Connections { target: Library; function onChanged() { ++probe.heard } }
    Component.onCompleted: {
        if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) { console.error("Requires a disposable UUID test profile"); Qt.exit(2); return }
        App.setSetting("onboarded", true)
        Library.save(book)
        Library.setOnList([book.id], "planned", true)
        Library.save(other)
        const weekly = Library.addCategory("Weekly", "novel"), shelf = Library.addCategory("Shelf", "novel")
        Library.setOnList([book.id], weekly, true)
        Library.setFavourite(book.id, true)
        Library.recordProgress(book, chapters[0], { block: 9 }, 1, true)
        Library.recordProgress(book, chapters[1], { block: 4 }, 0.4, false)
        const before = read()

        // Everything marked, and back.
        heard = 0
        let kept = Library.keep([book.id], true)
        Library.markUnits(book, chapters, true)
        check(heard === 0, "one change, told once")
        Library.settle(kept)
        check(heard === 1, "told")
        check(Object.values(Library.progressMap(book.id)).filter(p => p.completed).length === 4, "marked")
        Library.putBack(kept)
        check(read() === before, "marking undone: " + read() + " instead of " + before)
        Library.putBack(kept)
        check(read() === before, "twice does nothing")

        // Marked unread, and back.
        kept = Library.keep([book.id], true)
        Library.markUnits(book, chapters, false)
        Library.settle(kept)
        check(read() === "{}", "unread")
        Library.putBack(kept)
        check(read() === before, "unread undone")

        // Off the history, and back.
        kept = Library.keep([book.id], true)
        Library.forget(book.id)
        Library.settle(kept)
        check(read() === "{}", "forgotten")
        Library.putBack(kept)
        check(read() === before, "forgetting undone")

        // Two moved and removed, and back.
        const lists = () => [book, other].map(s => Library.isSaved(s.id) + "/" + Library.lists(s.id) + "/" + Library.isFavourite(s.id)).join(" ")
        const was = lists()
        kept = Library.keep([book.id, other.id], false)
        heard = 0
        Library.setOnList([book.id, other.id], "dropped", true)
        Library.setOnList([book.id, other.id], shelf, true)
        Library.settle(kept)
        check(heard === 1, "both moved, told once")
        check(String(Library.lists(book.id)) === ["dropped", weekly, shelf].join(), "moved, still on its own lists: " + Library.lists(book.id))
        check(String(Library.lists(other.id)) === ["dropped", shelf].join(), "moved: " + Library.lists(other.id))
        Library.putBack(kept)
        check(lists() === was, "moving undone: " + lists() + " instead of " + was)
        kept = Library.keep([book.id, other.id], false)
        Library.remove(book.id)
        Library.remove(other.id)
        Library.settle(kept)
        check(!Library.isSaved(book.id) && !Library.isSaved(other.id), "removed")
        Library.putBack(kept)
        check(lists() === was, "removing undone: " + lists() + " instead of " + was)
        check(read() === before, "its place was not touched")

        // Off its built-in list (Reading since it was read) it stands on its
        // own one; a list taken away takes its series off it, and leaves none
        // without a list.
        Library.setOnList([book.id], "reading", false)
        check(String(Library.lists(book.id)) === weekly, "on its own list only: " + Library.lists(book.id))
        Library.setOnList([book.id], shelf, true)
        Library.removeCategory(weekly)
        check(String(Library.lists(book.id)) === shelf, "the list taken away: " + Library.lists(book.id))
        Library.removeCategory(shelf)
        check(String(Library.lists(book.id)) === "reading", "back to reading: " + Library.lists(book.id))

        // A chapter read after the change stays read.
        kept = Library.keep([book.id], true)
        Library.markUnits(book, chapters, true)
        Library.settle(kept)
        later.kept = kept
        later.start()
    }
    Timer {
        id: later
        property int kept: 0
        interval: 2100
        onTriggered: {
            Library.recordProgress(probe.book, probe.chapters[3], { block: 7 }, 0.5, false)
            Library.putBack(kept)
            const now = Library.progressMap(probe.book.id)
            probe.check(!!now.c4 && Math.round(now.c4.percent * 100) >= 50, "read since stays")
            probe.check(!now.c3 && !!now.c2 && !now.c2.completed, "the rest is undone")
            console.warn("UNDO", probe.errors.length ? probe.errors.join("; ") : "passed")
            Qt.exit(probe.errors.length ? 1 : 0)
        }
    }
}
