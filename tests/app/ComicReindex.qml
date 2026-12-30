import QtQuick
import Scancore

Item {
    id: test
    property int step: 0
    property var task
    property var selected
    property string folder
    property bool scanned: false
    ComicReindexDialog { id: review }
    Connections {
        target: Downloads
        function onMihonLinked(result) { test.scanned = true }
    }
    function check(ok, reason) {
        if (!ok) { console.error("REINDEX", reason); Qt.exit(2); throw Error(reason) }
    }
    Component.onCompleted: {
        check(/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder), "requires test profile")
        App.setSetting("comicDownloadFolder", App.startAction.root)
        if (App.startAction.phase === "read") step = 4
        timer.start()
    }
    Timer {
        id: timer
        interval: 120
        repeat: true
        onTriggered: {
            if (task?.loading) return
            if (task && step !== 2) check(task.ok, task.error)
            switch (step++) {
            case 0:
                review.start("new")
                break
            case 1: {
                if (review.busy) { --step; break }
                folder = review.folder
                check(review.rows.length === 7, review.message + " " + JSON.stringify(review.rows))
                selected = review.selected
                check(selected.map(r => r.key).sort().join(",") === "0,1,4", "number, decimal and special")
                check(review.rows.filter(r => r.conflict).length === 3, "duplicate releases and files")
                review.picking = review.rows.findIndex(r => r.name === "Chapter 003.cbz")
                review.choose("2")
                selected = review.selected
                check(selected.length === 4, "manual match")
                task = Downloads.reindexComics("new", folder, selected.concat([{path: "missing", key: "6"}]), true)
                break
            }
            case 2:
                check(!task.ok && !Object.keys(Downloads.states("new")).length, "changed files must cancel the batch")
                task = Downloads.reindexComics("new", folder, selected, true)
                break
            case 3:
                check(task.result.linked === 4, "linked")
                Qt.exit(0)
                break
            case 4:
                Downloads.relinkMihon()
                break
            case 5:
                if (!scanned) { --step; break }
                check(Object.keys(Downloads.states("new")).length === 4, "links survived Mihon scan")
                task = Comics.panels("/new/0", "new", "0")
                break
            case 6:
                check(task.result.offline && task.result.panels.length === 1, "CBZ read offline")
                task = Comics.panels("/new/1", "new", "1")
                break
            case 7:
                check(task.result.offline && task.result.panels[0].url.endsWith("/2.png"), "natural image order")
                Downloads.unlinkSeries("new")
                check(!Object.keys(Downloads.states("new")).length, "unlink")
                Qt.exit(0)
                break
            }
        }
    }
}
