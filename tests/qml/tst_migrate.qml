import QtQuick
import QtTest
import Scancore

// "Move to another source" can ask the title's own source again: a site that
// gave it another address is a match like any other, with the progress.
Item {
    id: root
    width: 420
    height: 760
    readonly property var entry: ({ id: "comic:alpha:/old-7", media: "comic", title: "The Quiet Harbour", source: "alpha", sourceLabel: "Alpha",
                                    sourceUrl: "/old-7", extra: { catalog: "comick", catalogId: "abc", anilist: 5, titles: ["Quiet Harbor"] } })
    MigrateDialog { id: dialog; property var last: null; onMigrated: (result) => last = result }

    TestCase {
        name: "MigrateDialog"
        when: windowShown
        function init() { Comics.reset(); Library.moves = []; dialog.last = null; dialog.start([root.entry]) }
        function cleanup() { dialog.close(); tryCompare(dialog, "visible", false) }
        // Asks its own source and gives what that was asked.
        function again() {
            Comics.calls[0].task.succeed({ matches: [] })
            dialog.askAgain()
            compare(dialog.again, "looking")
            compare(Comics.calls.length, 2)
            return Comics.calls[1]
        }
        function test_newAddress() {
            const call = again()
            compare(call.scope, "alpha")
            verify(call.item.titles.indexOf("The Quiet Harbour") >= 0 && call.item.titles.indexOf("Quiet Harbor") >= 0)
            // What was found by its catalogue's id is kept for a day.
            compare(call.item.catalogId + call.item.hid, "")
            call.task.succeed({ matches: [{ source: "alpha", sourceLabel: "Alpha", url: "/new-9", title: "The Quiet Harbour" }] })
            compare(dialog.again, "")
            compare(dialog.preview.url, "/new-9")
            const book = { series: { id: "comic:alpha:/new-9" }, chapters: [{ number: "1", title: "Chapter 1" }, { number: "2", title: "Chapter 2" }] }
            Comics.calls[2].task.succeed(book)
            dialog.moveSingle()
            Comics.calls[3].task.succeed(book)
            compare(Library.moves.length, 1)
            compare(Library.moves[0].from, "comic:alpha:/old-7")
            compare(Library.moves[0].to, "comic:alpha:/new-9")
            compare(Library.moves[0].options.progress, true)
            compare(Library.moves[0].options.keepOld, false)
            Library.moves[0].task.succeed({ read: 2 })
            compare(dialog.last.series.id, "comic:alpha:/new-9")
        }
        function test_sameAddress() {
            again().task.succeed({ matches: [{ source: "alpha", sourceLabel: "Alpha", url: "/old-7", title: "The Quiet Harbour" }] })
            compare(dialog.again, "same")
            compare(dialog.preview, null)
        }
        function test_notThere() {
            again().task.succeed({ matches: [] })
            compare(dialog.again, "none")
        }
        // An answer for the title before this one changes nothing.
        function test_late() {
            const call = again()
            dialog.start([Object.assign({}, root.entry, { id: "comic:alpha:/other" })])
            call.task.succeed({ matches: [{ source: "alpha", url: "/new-9", title: "The Quiet Harbour" }] })
            compare(dialog.preview, null)
            compare(dialog.again, "")
        }
    }
}
