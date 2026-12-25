import QtQuick
import Scancore

// Reader presets in the real readers (a title's own pick, one for a kind of
// comic, "Only for this series" over both), and each library list's own
// order. SCANCORE_START {"probe": this file, "fixtures": tests/fixtures}.
Item {
    id: run
    readonly property string fixtures: App.startAction.fixtures || ""
    property var errors: []
    property var held: []
    function check(ok, label) { if (!ok) errors.push(label) }
    function same(got, want, label) { if (JSON.stringify(got) !== JSON.stringify(want)) errors.push(label + ": " + JSON.stringify(got) + ", not " + JSON.stringify(want)) }
    function later(ms, fn) {
        const t = Qt.createQmlObject("import QtQuick; Timer {}", run)
        t.interval = ms
        t.triggered.connect(() => { t.destroy(); fn() })
        t.start()
    }
    function until(what, test, done, waited) {
        waited = waited || 0
        if (test()) return done()
        if (waited > 15000) { errors.push("never: " + what); return end() }
        later(50, () => until(what, test, done, waited + 50))
    }
    function end() {
        console.warn("PRESETS", errors.length ? errors.join("; ") : "passed")
        Qt.exit(errors.length ? 1 : 0)
    }
    function current() {
        for (const child of run.Window.window.contentItem.parent.children)
            if (child.edgeToEdge !== undefined && child.depth !== undefined) return child.currentItem
        return null
    }
    function file(name) { return "file://" + (fixtures.startsWith("/") ? "" : "/") + fixtures + "/smoke/" + name }

    function lists() {
        same(Router.sortOf("librarySort", "comic", "reading"), "updates", "the general order")
        Router.setSortOf("librarySort", "comic", "reading", "title")
        same([Router.sortOf("librarySort", "comic", "reading"), Router.sortOf("librarySort", "comic", "all"), Router.sortOf("librarySort", "anime", "reading")],
             ["title", "updates", "updates"], "a list's own order")
        Router.setSortOf("librarySort", "comic", "all", "added")
        same([Router.sortOf("librarySort", "comic", "reading"), Router.sortOf("librarySort", "comic", "completed"), Router.sortOf("librarySort", "novel", "all")],
             ["title", "added", "updates"], "All's order for its lists")
        Router.setSortOf("librarySort", "comic", "reading", "added")
        same(App.settings.librarySorts, { comic: "added" }, "following again")
        Router.setSortOf("librarySort", "comic", "all", "updates")
        same(App.settings.librarySorts, {}, "all of them following")
    }

    property var comic: null
    function open(id, more, then) {
        const series = Object.assign({}, comic, { id: "comic:test:" + id, title: id, source: "local", media: "comic" }, more)
        Router.openComicReader(series, comic.chapters, 0)
        until(id + " open", () => { const r = current(); return r && r.panels && r.panels.length > 0 && r.series.id === series.id && !r.judging }, () => then(current()))
    }
    function close(then) {
        const reader = current()
        Router.back()
        until("closed", () => current() !== reader, () => later(500, then))
    }
    readonly property var manga: ({ type: "Manga" })
    readonly property var webtoon: ({ type: "Manhwa" })
    property string night: ""

    function first() {
        open("One", manga, r => {
            same([r.mode, r.direction, r.preset.kind, r.preset.id], ["paged", "rtl", "paged", ""], "a manga")
            r.setOpt("readerWarmth", 0.4)
            same(App.settings.readerWarmth, 0.4, "without a preset")
            r.newPreset("Night")
            night = r.preset.id
            same([r.preset.all.length, r.preset.current.name, r.warmth], [1, "Night", 0.4], "a new one")
            r.setOpt("readerBrightness", 0.5)
            same([r.brightness, App.settings.readerBrightness], [0.5, 1], "a change goes into it")
            App.setSetting("readerWarmth", 0)
            same(r.warmth, 0.4, "it keeps its own")
            r.preset.pickForKind(true)
            same([App.settings.readerPresetFor.paged === night, r.preset.own, r.preset.id === night], [true, "", true], "for every manga")
            r.setSeriesOnly(true)
            same([r.presetOn, r.brightness, r.warmth, r.mode], [false, 0.5, 0.4, "paged"], "only this series, as it looked")
            r.setOpt("readerBrightness", 0.8)
            same([r.brightness, r.preset.prefs.readerBrightness], [0.8, 0.5], "not into the preset")
            r.setSeriesOnly(false)
            same([r.presetOn, r.brightness], [true, 0.5], "the preset again")
            close(second)
        })
    }
    function second() {
        open("Two", manga, r => {
            same([r.preset.id === night, r.brightness, r.mode, r.direction], [true, 0.5, "paged", "rtl"], "another manga has it")
            r.setMode("strip")
            same([r.mode, r.preset.kind, r.presetOn, r.brightness], ["strip", "strip", false, 1], "turned into a strip")
            r.setMode("paged")
            same([r.mode, r.direction, r.presetOn, r.preset.prefs.readerMode], ["paged", "rtl", true, "paged"], "and back")
            r.preset.pick("")
            same([r.presetOn, r.brightness, Library.seriesSettings(r.series.id).readerPreset], [false, 1, "none"], "none for this one")
            close(third)
        })
    }
    function third() {
        open("Three", webtoon, r => {
            same([r.mode, r.presetOn], ["strip", false], "a webtoon")
            r.usePreset(night)
            same([r.mode, r.direction, r.brightness], ["paged", "rtl", 0.5], "picked for a webtoon")
            r.setDirection("ltr")
            same([r.direction, r.preset.prefs.readerDirection], ["ltr", r.preset.own ? "ltr" : "rtl"], "its direction")
            r.usePreset("")
            same([r.mode, r.brightness], ["strip", 1], "none again")
            r.usePreset(night)
            r.preset.remove(night)
            same([r.preset.all.length, r.presetOn, App.settings.readerPresetFor, r.brightness], [0, false, {}, 1], "removed")
            close(fixed)
        })
    }
    // With pages chosen for everything: a preset for webtoons still counts.
    function fixed() {
        App.setSetting("readerMode", "paged")
        App.setSetting("readerPresets", [{ id: "s", name: "Strip", media: "comic", prefs: { readerMode: "strip", readerWidthPercent: 67 } }, { id: "n", name: "Book", media: "novel", prefs: { novelSize: 25 } }])
        App.setSetting("readerPresetFor", { strip: "s", paged: "gone" })
        open("Four", webtoon, r => {
            same([r.mode, r.widthPercent, r.preset.all.length], ["strip", 67, 1], "webtoons only")
            close(() => open("Five", manga, m => {
                same([m.mode, m.presetOn], ["paged", false], "one that is gone")
                App.setSetting("readerMode", "auto")
                close(novel)
            }))
        })
    }
    function novel() {
        const url = file("smoke-novel.epub")
        const task = Novels.book(url, { title: "Book", source: "local", sourceUrl: url, media: "novel" })
        held.push(task)
        until("the book", () => !task.loading, () => {
            const book = Object.assign({}, task.result, { id: "novel:test:a" })
            Router.openNovelReader(book, book.chapters, 0)
            until("the book open", () => { const r = current(); return r && r.blocks && r.blocks.length > 0 }, () => {
                const r = current(), size = r.fontSize
                same([r.preset.id, r.preset.all.length], ["", 1], "a novel")
                r.preset.pick("n")
                same(r.fontSize, 25, "a novel's preset")
                same(["black", "dark", "paper", "sepia"].map(name => { r.setOpt("novelTheme", name); return r.systemBarsDark }), [true, true, false, false], "the phone's clock on a black page")
                r.preset.set({ novelTheme: undefined })
                r.setOpt("novelSize", 27)
                same([r.fontSize, App.settings.novelSize || 19], [27, size], "kept apart")
                r.newPreset("Second")
                r.setOpt("novelTheme", "sepia")
                same([r.preset.all.length, r.fontSize, r.preset.all[0].prefs.novelSize, r.preset.all[0].prefs.novelTheme || ""], [2, 27, 27, ""], "a second one")
                r.preset.pick("")
                same([r.fontSize, r.preset.own], [size, ""], "back to the general look")
                close(end)
            })
        })
    }

    Component.onCompleted: {
        if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder) && App.platform === "windows") { console.error("Requires a disposable test profile"); Qt.exit(2); return }
        App.setSetting("onboarded", true)
        later(1500, () => {
            lists()
            const url = file("smoke-comic.cbz"), task = Comics.series(url, { title: "Comic", source: "local", sourceUrl: url, media: "comic" })
            held.push(task)
            until("the comic", () => !task.loading, () => { comic = task.result; first() })
        })
    }
}
