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
        function init() { Comics.reset(); Library.moves = []; Router.toasts = []; dialog.last = null; dialog.start([root.entry]) }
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
        // One that could not be moved stays open, to try again.
        function test_oneFails() {
            const book = { series: { id: "comic:beta:/b" }, chapters: [{ number: "1", title: "Chapter 1" }] }
            Comics.calls[0].task.succeed({ matches: [{ source: "beta", sourceLabel: "Beta", url: "/b", title: "The Quiet Harbour" }] })
            dialog.choose(dialog.rows[0].matches[0])
            Comics.calls[1].task.succeed(book)
            dialog.moveSingle()
            Comics.calls[2].task.fail("No connection")
            verify(dialog.visible)
            compare(dialog.moving, false)
            compare(Router.toasts.map(t => t.kind), ["error"])
            compare(Library.moves.length, 0)
            dialog.moveSingle()
            Comics.calls[3].task.succeed(book)
            Library.moves[0].task.succeed({ read: 1 })
            compare(dialog.last.series.id, "comic:beta:/b")
            tryCompare(dialog, "visible", false)
        }
    }

    // Several at once: what did not work is tried again together, and what
    // was moved is left alone.
    TestCase {
        name: "MigrateMany"
        when: windowShown
        readonly property var many: ["a", "b", "c", "d", "e"].map(k => ({ id: "comic:alpha:/" + k, media: "comic", title: "Title " + k, source: "alpha",
            sourceLabel: "Alpha", sourceUrl: "/" + k, extra: { catalog: "comick", catalogId: "cat-" + k } }))
        function init() { Comics.reset(); Library.moves = []; Router.toasts = []; dialog.last = null; dialog.start(many) }
        function cleanup() { dialog.close(); tryCompare(dialog, "visible", false) }
        function states() { return dialog.rows.map(r => r.state).join(" ") }
        function match(k, source) { return { matches: [{ source: source || "beta", sourceLabel: "Beta", url: "/new-" + k, title: "Title " + k }] } }
        function book(k) { return { series: { id: "comic:beta:/new-" + k }, chapters: [{ number: "1", title: "Chapter 1" }] } }
        // The searches still open for a title, and its page on the new source.
        function open(k, scope) { return Comics.calls.filter(c => c.item && c.item.title === "Title " + k && (scope === undefined || (c.scope || "") === scope) && c.task.loading) }
        function page(k) { return Comics.calls.filter(c => c.url === "/new-" + k && c.task.loading)[0] }
        function button(text) {
            const walk = (i) => { if (!i || i.visible === false) return null; if (i.text === text && i.clicked !== undefined) return i
                for (const c of (i.children || [])) { const f = walk(c); if (f) return f } return null }
            return walk(dialog.contentItem)
        }
        // a and b move, c's page does not load, d's move fails, e is nowhere.
        function half() {
            for (const k of ["a", "b", "c", "d"]) open(k)[0].task.succeed(match(k))
            open("e")[0].task.succeed({ matches: [] })
            compare(states(), "found found found found none")
            dialog.moveAll()
            for (const k of ["a", "b", "c", "d"]) {
                if (k === "c") { page(k).task.fail("No connection"); continue }
                page(k).task.succeed(book(k))
                if (k === "d") Library.moves[2].task.fail("Busy")
                else Library.moves[k === "a" ? 0 : 1].task.succeed({ read: 1 })
            }
            compare(states(), "moved moved failed failed none")
        }
        function test_threeAtATime() {
            compare(Comics.calls.length, 3)
            open("a")[0].task.succeed(match("a"))
            compare(Comics.calls.length, 4)
        }
        function test_tryAgain() {
            half()
            compare(dialog.moving, false)
            compare(dialog.missed, 3)
            compare(dialog.last.moved, 2)
            compare(Router.toasts.map(t => t.message + " " + t.kind), ["Moved 2 series success"])
            compare(dialog.rows[2].error, "No connection")
            compare(dialog.rows[3].error, "Busy")
            const again = button("Try 3 again")
            verify(again)
            Comics.reset()
            again.clicked()
            // c and d go straight to the match they had; e is looked for on
            // the others and on its own source, not by its catalogue's id.
            compare(states(), "moved moved moving found finding")
            compare(open("e").length, 2)
            compare(open("e", "alpha")[0].item.catalogId, "")
            page("c").task.succeed(book("c"))
            Library.moves[3].task.succeed({ read: 1 })
            open("e", "")[0].task.succeed({ matches: [] })
            open("e", "alpha")[0].task.succeed({ matches: [{ source: "alpha", sourceLabel: "Alpha", url: "/e", title: "Title e" },
                                                           { source: "alpha", sourceLabel: "Alpha", url: "/new-e", title: "Title e" }] })
            // Found while d is on its way: it waits to be looked at.
            compare(states(), "moved moved moved moving found")
            compare(dialog.rows[4].matches.length, 1)
            page("d").task.succeed(book("d"))
            Library.moves[4].task.succeed({ read: 1 })
            compare(states(), "moved moved moved moved found")
            compare(dialog.moving, false)
            // Nothing was moved twice, and progress went with each.
            compare(Library.moves.map(m => m.from), ["a", "b", "d", "c", "d"].map(k => "comic:alpha:/" + k))
            verify(Library.moves.every(m => m.options.progress === true && m.options.keepOld === false))
            const rest = button("Move 1")
            verify(rest)
            rest.clicked()
            page("e").task.succeed({ series: { id: "comic:alpha:/new-e" }, chapters: [{ number: "1" }] })
            Library.moves[5].task.succeed({ read: 1 })
            compare(states(), "moved moved moved moved moved")
            compare(dialog.missed + dialog.movable, 0)
            verify(button("Close"))
        }
        // Another match picked for one that failed goes with the rest.
        function test_otherMatch() {
            half()
            dialog.setRow(2, { pick: 0, state: "found", error: "" })
            compare(dialog.movable, 1)
            verify(button("Move 1") && button("Try 2 again"))
            dialog.moveAll()
            page("c").task.succeed(book("c"))
            Library.moves[3].task.succeed({ read: 1 })
            compare(states(), "moved moved moved failed none")
        }
        // All failed: nothing says it worked.
        function test_noneMoved() {
            for (const k of ["a", "b", "c", "d", "e"]) open(k)[0].task.succeed(match(k))
            dialog.moveAll()
            for (const k of ["a", "b", "c", "d", "e"]) page(k).task.fail("No connection")
            compare(states(), "failed failed failed failed failed")
            compare(Router.toasts.length, 0)
            compare(dialog.last, null)
            verify(button("Try 5 again") && button("Cancel"))
        }
        // No answer is not the same as not there.
        function test_offline() {
            for (const k of ["a", "b", "c", "d", "e"]) open(k)[0].task.fail("No connection")
            compare(states(), "none none none none none")
            compare(dialog.rows[0].error, "No connection")
            dialog.tryAgain()
            compare(states(), "finding finding finding finding finding")
            // Three titles at a time, each on the others and its own source.
            compare(Comics.calls.filter(c => c.task.loading).length, 6)
        }
        // Answers for the list before this one change nothing in it.
        function test_lateBatch() {
            const late = open("a")[0].task
            dialog.start(many.slice(3))
            late.succeed(match("a"))
            compare(states(), "finding finding")
            open("e")[0].task.succeed(match("e"))
            compare(states(), "finding found")
        }
    }

    // Series whose extension is not here get it back instead of moving.
    InstallSource { id: install; sourceKey: "mihon:77"; property int came: 0; onInstalled: ++came }
    TestCase {
        name: "InstallSource"
        when: windowShown
        function offer(more) { Extensions.offers = { "mihon:77": Object.assign({ kind: "mihon", pkg: "test.one", name: "One", ready: true, installed: false }, more) }; ++Extensions.revision; install.sourceKey = ""; install.sourceKey = "mihon:77" }
        function test_offered() {
            offer({ installed: true }); compare(install.visible, false)
            offer({ ready: false }); compare(install.visible, false)
            Extensions.offers = ({}); install.sourceKey = ""; install.sourceKey = "mihon:77"; compare(install.visible, false)
            offer({}); compare(install.visible, true)
            install.clicked()
            compare(Extensions.installs.length, 1)
            compare(Extensions.installs[0].pkg, "test.one")
            Extensions.extensionsChanged()
            compare(install.came, 0)
            Extensions.installs[0].task.succeed({ name: "One", trusted: true })
            Extensions.extensionsChanged()
            compare(install.came, 1)
        }
    }
}
