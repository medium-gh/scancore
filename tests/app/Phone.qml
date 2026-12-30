import QtQuick
import Scancore

// SCANCORE in an iPhone's simulator (tests/app/ios-simulator.sh): its pages one
// after another. "SHOT name" in the log asks for a picture of the screen,
// web pages included, which the app's own pictures leave out.
Item {
    id: run
    property int at: 0
    property var bookTask
    function openBook() {
        const url = Qt.resolvedUrl("../fixtures/smoke/smoke-novel.epub").toString()
        bookTask = Novels.book(url, { title: "Smoke Novel", source: "local", sourceUrl: url, media: "novel" })
        bookTask.finished.connect(book => Router.openNovelReader(book, book.chapters, 0))
        bookTask.failed.connect(error => console.warn("PHONE FAILED", error))
    }
    function passage(item) {
        if (item.objectName === "novelPassage" && item.length >= 4 && item.visible) return item
        for (const child of item.children) {
            const result = passage(child)
            if (result) return result
        }
        return null
    }
    function selectWord() {
        const field = passage(run.Window.window.contentItem.parent)
        if (!field) throw new Error("No text in the novel reader")
        field.select(0, Math.min(12, field.length))
    }
    readonly property var steps: [
        ["home", () => {}, 6000],
        ["novel", openBook, 4000],
        ["selection", selectWord, 2000],
        ["settings", () => { Router.back(); Router.openSettings("") }, 2500],
        ["extensions", () => Router.openExtensions(), 4000],
        ["site-check", () => Router.openSiteCheck("https://example.com/"), 9000],
        ["youtube-music", () => { Router.back(); Router.openYtmSignIn() }, 9000],
        ["back", () => Router.back(), 2000]
    ]
    Timer {
        id: wait
        onTriggered: {
            if (run.at > 0) console.warn("SHOT", run.steps[run.at - 1][0])
            // A moment for the picture.
            next.start()
        }
    }
    Timer {
        id: next
        interval: 2500
        onTriggered: {
            if (run.at === run.steps.length) {
                console.warn("PHONE", "extensions run here:", Extensions.runtimeInstalled)
                console.warn("PHONE done")
                Qt.exit(0)
                return
            }
            const step = run.steps[run.at++]
            try {
                step[1]()
            } catch (e) {
                console.warn("PHONE FAILED", step[0], e)
            }
            wait.interval = step[2]
            wait.start()
        }
    }
    Component.onCompleted: {
        App.setSetting("onboarded", true)
        next.start()
    }
}
