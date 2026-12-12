import QtQuick
import Scancore

// Opt-in live check. Reads public metadata on a disposable test profile.
Item {
    id: probe
    property var task
    property string book
    function fail(reason) {
        console.warn("WTR TEST failed", reason)
        Qt.exit(1)
    }
    function run(request, next) {
        task = request
        request.failed.connect((error) => fail(error))
        request.finished.connect(next)
    }
    function details(result) {
        const units = result.chapters
        if (!units.length || !result.series.title || result.series.source !== "wtr-lab"
            || units[0].url !== book + "/chapter-1" || Number(units[units.length - 1].number) !== units.length)
            return fail("chapter sequence")
        const selected = units[Math.min(1, units.length - 1)]
        const component = Qt.createComponent(Qt.resolvedUrl("../../src/qml/pages/WebNovel.qml"))
        if (component.status !== Component.Ready) return fail(component.errorString())
        const reader = component.createObject(probe, {address: "", series: result.series, chapters: units})
        if (!reader) return fail("reader")
        reader.visited(selected.url.replace("https://", "https://www.") + "/?test=1#fragment")
        if (reader.current !== selected.url || reader.titleUrl !== book) return fail("navigation")
        reader.visited("https://example.org/novel/1/test")
        if (reader.current) return fail("external URL")
        if (Library.lastProgress(result.series.id).unitKey !== selected.key) return fail("resume")
        run(Novels.search(selected.url + "?test=1#fragment", "all"), response => {
            if (response.books.length !== 1 || response.books[0].sourceUrl !== book)
                return fail("pasted chapter link")
            console.warn("WTR TEST passed", units.length, "chapters, cover", !!result.series.cover)
            Qt.exit(0)
        })
    }
    Timer { interval: 58000; running: true; onTriggered: probe.fail("timeout") }
    Component.onCompleted: {
        App.setSetting("onboarded", true)
        if (!Novels.sources().some(s => s.key === "wtr-lab" && s.enabled && s.canBrowse))
            return fail("source not registered")
        run(Novels.browse("wtr-lab", "popular", 1, "", [], true), response => {
            if (!response.items.length) return fail("empty catalogue")
            if (!response.hasNextPage) return fail("no next page")
            book = response.items[0].sourceUrl
            run(Novels.browse("wtr-lab", "popular", 2, "", [], true), second => {
                if (!second.items.length || second.items[0].sourceUrl === book) return fail("pagination")
                run(Novels.book(book, {}), details)
            })
        })
    }
}
