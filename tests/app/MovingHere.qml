import QtQuick
import Scancore

// Everything a backup of another app lists is in the library at once, with its
// chapters and what was read, though none of its sources is here. Restored
// again, nothing is there twice.
Item {
    id: probe
    readonly property int expected: App.startAction.titles
    property int round: 0
    property real started: 0
    function fail(...what) { console.warn("Error: MovingHere failed,", what.join(" ")); Qt.exit(1) }
    function restore() {
        started = Date.now()
        const task = Importer.importMihon("file:///" + String(App.startAction.backup).replace(/^\//, ""))
        task.finished.connect(result => {
            console.warn("SMOKE restored", result.imported, "titles,", result.progress, "chapters read,", result.unmatched, "without a source, in",
                         Date.now() - probe.started, "ms")
            if (result.imported !== probe.expected) return fail("restored", result.imported, "of", probe.expected)
            const all = Library.entries("comic")
            all.finished.connect(rows => probe.look(Array.from(rows)))
            all.failed.connect(error => probe.fail(error))
        })
        task.failed.connect(error => fail(error))
    }
    function look(rows) {
        if (rows.length !== expected) return fail(rows.length, "in the library")
        // Without a source they wait for one, once each.
        if (Array.from(Importer.unmatched).length !== expected) return fail(Array.from(Importer.unmatched).length, "are waiting")
        const plain = rows.find(r => r.title === "Plain Series")
        if (plain) {
            const units = Array.from(Library.storedUnits(plain.id)), read = Library.progressMap(plain.id)
            if (units.map(u => u.number).join() !== "1,2,3") return fail("chapters", units.map(u => u.number).join())
            if (!read[units[0].key] || !read[units[0].key].completed) return fail("chapter 1 is not read")
            if (read[units[1].key] && read[units[1].key].completed) return fail("chapter 2 is read")
            const name = Comics.sourceLabel(plain.source)
            if (name !== "MangaDex") return fail("its source is called", name)
            // Its page is told that the source is what is missing.
            const page = Comics.series(plain.sourceUrl, plain)
            page.finished.connect(() => probe.fail("it opened without a source"))
            page.failed.connect(error => { if (page.status !== 424) return probe.fail("status", page.status, error); probe.again() })
            return
        }
        again()
    }
    function again() {
        if (++round < 2) return restore()
        console.warn("SMOKE MovingHere fine")
        Qt.exit(0)
    }
    Component.onCompleted: restore()
}
