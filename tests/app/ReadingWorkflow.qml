import QtQuick
import Scancore

// Only run with a fresh SCANCORE_TEST_PROFILE UUID. No live sources.
Item {
    id: probe
    property int step: 0
    property var task: null
    property int rounds: 0
    readonly property var book: ({ id: "novel:local:a", title: "Green", source: "local", media: "novel", sourceUrl: "file:///example.fb2" })
    readonly property var alt: ({ id: "novel:local:b", title: "Blue", source: "local", media: "novel", sourceUrl: "file:///example2.fb2" })
    readonly property var chapter: ({ key: "a", url: "file:///example.fb2#ch=0", title: "Chapter 1", number: "1" })
    property var errors: []
    function check(ok, label) { if (!ok) errors.push(label) }
    property bool isolated: false
    Component.onCompleted: {
        isolated = /SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)
        if (!isolated) { console.error("Requires a disposable UUID test profile"); Qt.exit(2); return }
        App.setSetting("onboarded", true)
    }
    Timer {
        interval: 150
        running: probe.isolated
        repeat: true
        onTriggered: {
            if (task?.loading) return
            if (task && !task.ok) { console.error("WORKFLOW", step, task.error); Qt.exit(2); return }
            switch (step++) {
            case 0:
                if (App.startAction.restored) {
                    check(Library.isSaved(book.id) && Library.note(book.id) === "Forest", "restored note")
                    check(Library.lastProgress(book.id).unitKey === "a", "restored position")
                    check(Library.pageMarks(book.id).length === 1 && Library.pageMarks(book.id)[0].note === "Tree", "restored mark")
                    check(!Object.keys(Downloads.states(book.id)).length, "excluded queue")
                    check(!App.settings.pinnedNovelQueries.length, "excluded settings")
                    console.warn("WORKFLOW restore", errors.length ? errors.join(", ") : "passed")
                    Qt.exit(errors.length ? 1 : 0)
                    return
                }
                App.setSetting("pinnedNovelQueries", [{query:"private test"}])
                for (const name of ["pages/ReadingIndex", "pages/NovelsPage", "pages/ComicsPage", "pages/WatchPage",
                                  "components/NativePlayer", "pages/AnimeDetails", "pages/LibraryPage", "pages/DownloadsPage",
                                  "components/SeriesPage", "pages/ComicReader", "pages/NovelReader", "settings/StorageSettings", "pages/LibraryCare", "components/MigrateDialog"]) {
                    const component = Qt.createComponent("qrc:/qt/qml/Scancore/qml/" + name + ".qml")
                    check(component.status === Component.Ready, name + component.errorString())
                    if (name === "pages/ReadingIndex" && component.status === Component.Ready) {
                        const page = component.createObject(probe, { width: 360, height: 760 })
                        check(!!page, "index page")
                    }
                }
                Downloads.paused = true
                Downloads.unmetered = true
                Downloads.setAheadLimit(book.id, 10)
                check(Downloads.paused && Downloads.unmetered && !Downloads.allowAhead(book.id), "hold")
                check(Downloads.aheadLimit(book.id) === 10, "budget")
                Library.save(book)
                Library.save(alt)
                Downloads.enqueue(book, [chapter, chapter])
                const queue = Downloads.states(book.id)
                check(Object.keys(queue).length === 1 && queue.a.status === "queued", "paused duplicate")
                check(!Library.linkedEditions(book.id).length, "new profile")
                Library.linkEdition(book.id, alt.id, true)
                check(Library.linkedEditions(alt.id).includes(book.id), "link")
                Library.linkEdition(alt.id, book.id, false)
                check(!Library.linkedEditions(book.id).length, "unlink")
                Library.setNote(book.id, "Forest")
                Library.addPageMark(book.id, { unitKey: "a", unitTitle: "Chapter 1", page: 4, note: "Tree", position: { block: 4 } })
                Library.addPageMark(book.id, { unitKey: "b?token=secret", page: 1, note: "omitted" })
                Library.recordProgress(book, chapter, { block: 4 }, 0.4, false)
                check(!Library.lastProgress(alt.id).unitKey, "separate progress")
                task = Library.readingIndex(true, "")
                break
            case 1:
                check(task.result.some(r => r.note === "Tree" && r.mark.position.block === 4), "anchor")
                check(task.result.some(r => r.note === "Forest"), "book note")
                App.configureRecovery("", true)
                task = App.saveRecovery()
                break
            case 2:
                if (++rounds < 4) { task = App.saveRecovery(); step--; return }
                check(App.recoveryFiles().length === 3, "rotation")
                task = App.importBackup(App.recoveryFiles()[0].file, true)
                break
            case 3:
                check(task.result.entries === 2 && task.result.progress === 1, "recovery")
                App.configureRecovery("", false)
                check(!App.recoveryEnabled(), "off")
                task = Upkeep.report()
                break
            case 4:
                check(task.result.gaps.length === 0, "gaps")
                task = App.importBackup(App.recoveryFiles()[1].file, false)
                break
            case 5:
                Library.setNote(book.id, "Changed after snapshot")
                console.warn("WORKFLOW", errors.length ? errors.join(", ") : "passed")
                Qt.exit(errors.length ? 1 : 0)
            }
        }
    }
}
