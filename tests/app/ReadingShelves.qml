import QtQuick
import Scancore

// Disposable local chapters exercise the same stored list used by source refresh.
Item {
    id: probe
    width: 390
    height: 800
    property int step: 0
    property int waits: 0
    property var early: null
    property var task
    property var comic
    property var units
    property var reader
    property var failures: []
    function check(ok, label) { if (!ok) failures.push(label) }
    function passage(item) {
        if (item.objectName === "novelPassage") return item
        for (const child of item.children) {
            const found = passage(child)
            if (found) return found
        }
        return null
    }
    QtObject {
        id: fixture
        property bool ok: true
        property bool loading: false
        property bool done: true
        property string error: ""
        property var result: ({blocks:[{kind:"paragraph", text:"A bright green leaf.", html:"A <i>bright</i> green leaf."}]})
        signal finished()
    }
    QtObject {
        id: longChapter
        property bool ok: true
        property bool loading: false
        property bool done: true
        property string error: ""
        property var result: ({blocks: Array.from({length: 80}, (_, i) => ({kind:"paragraph", text:"Paragraph " + i + ". A bright green leaf fell on the water and went on down the river past the mill."}))})
        signal finished()
    }
    Timer {
        interval: 200
        repeat: true
        running: true
        onTriggered: {
            if (task?.loading) return
            if (task && !task.ok) { console.warn("SMOKE reading failure", task.error); Qt.exit(1); return }
            switch (step++) {
            case 0:
                if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) { Qt.exit(2); return }
                App.setSetting("incognito", false)
                task = Comics.series(App.startAction.testComic, {title:"Test comic"})
                break
            case 1:
                comic = task.result.series
                units = task.result.chapters
                if (App.startAction.refreshedComic) {
                    step = 8
                    task = Library.continueItems("comic", 4)
                    break
                }
                check(units.length === 3, "comic list")
                // A dead primary and a repeated, unavailable backup must not
                // prevent the next usable provider opening under the original key.
                const missing = App.startAction.testComic + "/Missing"
                task = Comics.panels(missing, comic.id, units[0].key, "Chapter 1",
                    [{url:missing, source:"local"}, {url:units[0].url, source:"wrong"},
                     {url:units[1].url, source:"local", title:"Chapter 2"}])
                step = 9
                break
            case 9:
                check(task.result.panels.length === 1 && !!task.result.fallback, "backup provider")
                check(Library.storedUnits(comic.id)[0].key === units[0].key, "canonical chapter key")
                step = 2
                Library.save(comic)
                Library.recordProgress(comic, units[0], {page:2}, 0.4, false)
                task = Library.continueItems("comic", 4)
                break
            case 2:
                check(task.result[0]?.percent === 0.4, "in progress")
                Library.recordProgress(comic, units[0], {page:5}, 1, true)
                Library.markUnits(comic, [units[1]], true)
                task = Library.continueItems("comic", 4)
                break
            case 3:
                check(task.result[0]?.resumeUnit === units[2].key && !task.result[0].completed, "skip read chapter")
                Library.recordProgress(comic, units[2], {page:5}, 1, true)
                task = Library.continueItems("", 4)
                break
            case 4:
                check(!task.result.some(it => it.id === comic.id), "caught up")
                task = Library.history("comic", 4)
                break
            case 5:
                check(task.result[0]?.unitKey === units[2].key, "history intact")
                // What is known of a title is there before its source answers.
                Library.save(Object.assign({}, comic, {description:"What the source said", author:"Someone"}))
                task = Comics.series(App.startAction.testComic, {title:"Test comic"})
                task.progressed.connect(sofar => early = sofar)
                step = 12
                break
            case 12:
                check(early?.series.description === "What the source said" && early.series.author === "Someone", "known words at once")
                check(task.result.series.description === "What the source said" && task.result.chapters.length === 3, "and the answer after")
                // Marked together they share a time: the library is at the last.
                Library.markUnits(comic, units, true)
                task = Library.entries("comic", true)
                step = 6
                break
            case 6: {
                check(task.result[0]?.availableUnits === 3 && task.result[0].downloaded === 0, "library counts")
                check(task.result[0]?.unitKey === units[2].key, "at the last of those marked together: " + task.result[0]?.unitKey)
                const source = Qt.createComponent("qrc:/qt/qml/Scancore/qml/pages/NovelReader.qml")
                reader = source.createObject(probe, {width:390, height:800, series:{id:"novel:local:selection", media:"novel", title:"Book"},
                    chapters:[{key:"one",title:"Chapter 1",url:"file:///example.fb2#ch=0"}]})
                reader.task = fixture
                break
            }
            case 7: {
                const text = passage(reader)
                // Under a finger, taps and swipes on the words are the page's.
                reader.byTouch = true
                check(!text.enabled, "touches go to the page")
                const list = text.parent.parent.parent.parent
                check(list.passageAt(text.mapToItem(list, 20, 8)) === text && !list.passageAt(Qt.point(1, 1)), "the words under a finger")
                text.selectAt(Qt.point(20, 8))
                check(reader.selection === text, "holding a word")
                reader.byTouch = false
                check(text.enabled, "a mouse selects")
                text.select(2, 8)
                check(reader.selection === text && text.selectedText === "bright", "selection across markup")
                reader.saveHighlight(false)
                check(text.highlights.length === 1 && !reader.selection, "highlight")
                check(Library.seriesSettings(reader.series.id).highlights[0].quote === "bright", "saved highlight")
                text.select(3, 6)
                check(text.overlaps, "highlight selected")
                reader.saveHighlight(true)
                check(!text.highlights.length, "highlight removed")
                // What trackers hear of.
                const id = reader.series.id
                check(Trackers.tracks(id, "mal"), "tracked at first")
                Trackers.unlink(id, "mal")
                check(!Trackers.tracks(id, "mal") && Trackers.tracks(id, "anilist"), "unlinked stays off")
                App.setSetting("trackerUpdates", "linked")
                check(!Trackers.tracks(id, "anilist"), "only linked")
                Trackers.link(id, "mal", 5, "Book")
                check(Trackers.tracks(id, "mal"), "linked by hand")
                App.setSetting("trackerUpdates", "none")
                check(!Trackers.tracks(id, "mal"), "nothing tracked")
                App.setSetting("trackerUpdates", "all")
                // Opening a chapter again leaves its saved place alone until
                // the page is back there.
                Library.recordProgress(reader.series, reader.unit, {block:40}, 0.5, false)
                reader.load(0)
                reader.task = longChapter
                reader.savePosition(true)
                check(Library.lastProgress(id).position.block === 40, "place kept while opening")
                reader.arrived()
                check(Math.abs(reader.firstVisibleBlock() - 40) <= 1, "back at the place")
                reader.savePosition(true)
                // The end of a scroll is kept too, a moment later.
                reader.goToBlock(20)
                reader.savePosition(false)
                check(Math.abs(Library.lastProgress(id).position.block - 40) <= 1, "saved at most every so often")
                step = 11
                interval = 500
                break
            }
            case 11: {
                const rested = Math.abs(Library.lastProgress(reader.series.id).position.block - 20) <= 1
                if (!rested && ++waits < 12) { step = 11; break }
                check(rested, "where a scroll came to rest")
                console.warn("SMOKE reading shelves", failures.length ? failures.join(", ") : "passed")
                stop()
                Qt.exit(failures.length ? 1 : 0)
                break
            }
            case 8: {
                check(units.length === 4 && task.result[0]?.resumeUnit === units[3].key, "resume new chapter")
                check(Library.lastProgress(comic.id).unitKey === units[2].key, "refresh preserved history")
                console.warn("SMOKE new chapter", failures.length ? failures.join(", ") : "passed")
                stop()
                Qt.exit(failures.length ? 1 : 0)
                break
            }
            }
        }
    }
}
