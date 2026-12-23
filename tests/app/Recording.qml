import QtQuick
import Scancore

// What a year is told from (Activity), one step a launch: tests/recording.py
// looks at the library file and the synced one in between.
Item {
    id: probe
    readonly property var args: App.startAction
    readonly property var series: ({ id: "comic:test:one", media: "comic", source: "test", sourceUrl: "https://fixture.invalid/1", title: "One" })
    function unit(n) { return { key: "c" + n, title: "Chapter " + n, number: String(n), url: "https://fixture.invalid/1/" + n } }
    property var task
    property int stage: 0
    function fail(reason) { console.warn("RECORD failure", reason); Qt.exit(1) }

    function act() {
        if (args.phase === "read") {
            Activity.setMedia("comic", series.id)
            Library.save(series, "planned")
            Library.recordProgress(series, unit(1), { page: 9 }, 1, true)
            Library.recordProgress(series, unit(1), { page: 1 }, 0.1, false)   // looked at again
            Library.recordProgress(series, unit(2), { page: 9 }, 1, true)
            Library.markUnits(series, [unit(3), unit(4)], true)                // by hand
            for (let i = 0; i < 3; i++) Activity.listened({ id: "s1", title: "Song", artists: ["A", "B"], cover: "https://fixture.invalid/s1" }, 15, 15 * (i + 1))
            for (let i = 0; i < 2; i++) Activity.listened({ id: "s1", title: "Song", artists: ["A", "B"] }, 15, i ? 25 : 5)     // again from the start
            Activity.listened({ id: "s2", title: "Skipped" }, 10, 10)
        } else if (args.phase === "incognito") {
            App.setSetting("incognito", true)
            Activity.setMedia("comic", "comic:test:secret")
            Library.recordProgress(Object.assign({}, series, { id: "comic:test:secret" }), unit(1), {}, 1, true)
            App.setSetting("incognito", false)
        } else if (args.phase === "move") {
            Library.setOnList([series.id], "dropped", true)
        } else if (args.phase === "forget") {
            Library.forget(series.id)
        }
    }

    Timer {
        running: true
        repeat: true
        interval: 200
        onTriggered: {
            if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) return probe.fail("unsafe profile")
            if (!probe.stage++) return probe.act()
            // The writes off the interface's thread first.
            if (probe.stage === 5) probe.task = Sync.kind === "folder" ? Sync.sync() : Sync.useFolder(probe.args.folder)
            if (probe.stage < 6 || probe.task?.loading || Sync.syncing) return
            if (Sync.error) return probe.fail(Sync.error)
            stop()
            const out = App.exportBackup(probe.args.result)
            out.finished.connect(() => { console.warn("RECORD passed"); Qt.quit() })
            out.failed.connect(e => probe.fail(e))
        }
    }
}
