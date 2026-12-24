import QtQuick
import QtTest
import Scancore

// A catalogue's title opens on the source that has it, and on a page of its
// own when none does.
Item {
    id: root
    width: 420
    height: 760
    readonly property var entry: ({ media: "comic", catalog: "comick", catalogId: "abc", title: "The Quiet Harbour", titles: ["Quiet Harbor"], ids: { anilist: 5 } })
    readonly property var match: ({ source: "alpha", sourceLabel: "Alpha", url: "/new-9", title: "The Quiet Harbour", preferred: true })
    ReadFromDialog { id: dialog }

    TestCase {
        name: "ReadFromDialog"
        when: windowShown
        function init() { Comics.reset(); Comics.extensions = true; Router.opened = []; Router.unsourced = []; Router.backs = 0 }
        function cleanup() { dialog.close(); tryCompare(dialog, "shown", false); Comics.extensions = false }

        function test_found() {
            dialog.start(root.entry)
            Comics.calls[0].task.succeed({ matches: [root.match] })
            compare(Router.opened.length, 1)
            compare(Router.opened[0].sourceUrl, "/new-9")
            compare(Router.opened[0].extra.anilist, 5)
            compare(Router.unsourced.length, 0)
        }
        function test_nowhere() {
            dialog.start(root.entry)
            compare(dialog.shown, true)
            Comics.calls[0].task.succeed({ matches: [] })
            compare(Router.opened.length, 0)
            compare(Router.unsourced.length, 1)
            compare(Router.unsourced[0].entry.title, "The Quiet Harbour")
            compare(Router.unsourced[0].entry.extra.anilist, 5)
            verify(Router.unsourced[0].note.length > 0)
        }
        function test_failed() {
            dialog.start(root.entry)
            Comics.calls[0].task.fail("No connection")
            compare(Router.unsourced.length, 1)
            compare(Router.unsourced[0].note, "No connection")
        }
        // Without extensions there is nothing to choose: no sheet flashes by.
        function test_noExtensions() {
            Comics.extensions = false
            dialog.start(root.entry)
            Comics.calls[0].task.succeed({ matches: [] })
            compare(Router.unsourced.length, 1)
            wait(200)
            compare(dialog.shown, false)
        }
        // Several sources: asked which, and the page is a button away.
        function test_choose() {
            dialog.start(root.entry)
            const other = Object.assign({}, root.match, { source: "beta", sourceLabel: "Beta" })
            Comics.calls[0].task.succeed({ matches: [root.match, other] })
            compare(Router.opened.length + Router.unsourced.length, 0)
            compare(dialog.shown, true)
            dialog.details("")
            compare(Router.unsourced.length, 1)
            compare(Router.unsourced[0].note, "")
        }
        // From the page itself: what is found takes its place, and nothing
        // found leaves the sheet with its choices.
        function test_fromPage() {
            dialog.start(root.entry, false, true)
            Comics.calls[0].task.succeed({ matches: [] })
            compare(Router.unsourced.length, 0)
            compare(dialog.shown, true)
            dialog.start(root.entry, false, true)
            Comics.calls[1].task.succeed({ matches: [root.match] })
            compare(Router.backs, 1)
            compare(Router.opened.length, 1)
        }
        // Closed while it looked: not opened later.
        function test_closed() {
            dialog.start(root.entry)
            dialog.close()
            tryCompare(dialog, "shown", false)
            Comics.calls[0].task.succeed({ matches: [root.match] })
            compare(Router.opened.length + Router.unsourced.length, 0)
        }
    }
}
