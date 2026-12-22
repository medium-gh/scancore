import QtQuick
import Scancore

// Exercise the real Home shelves on the test profile, including a retry
// followed by layout changes. Waiting one tick lets queued work settle.
Item {
    id: test
    property var home: Router.shell.stackFor("home")?.currentItem
    property var previousTask
    property var extra
    readonly property string extraKey: "src:test-layout:latest"
    property int step: 0
    property int waited: 0
    property var failures: []
    property var originalLayout
    property var originalMode

    function check(condition, message) {
        if (!condition) failures.push(message)
    }
    function sections(item) {
        let found = []
        for (const child of item.children) {
            if (child.isPageSection) found.push(child)
            else found = found.concat(sections(child))
        }
        return found
    }
    Component.onCompleted: {
        // Home is intentionally deferred during first-run setup.
        App.setSetting("onboarded", true)
        originalLayout = PageLayout.stored("home")
        originalMode = App.settings.uiMode || "standard"
        App.setSetting("uiMode", "standard")
        PageLayout.save("home", {hidden: {comics: true, [extraKey]: true}, extras: [{
            key: extraKey, source: "test-layout", listing: "latest", label: "Test", media: "comic"
        }]})
        clock.start()
    }
    Timer {
        id: clock
        interval: 150
        repeat: true
        onTriggered: {
            // Asked again each time: what the shell opens it from is not
            // always announced in time on a slow machine.
            if (!test.home) {
                test.home = Router.shell?.stackFor("home")?.currentItem ?? null
                if (++test.waited === 150) {
                    console.warn("HOME SHELVES no Home page: shell", Router.shell, "stack", Router.shell?.stackFor("home"),
                                 "section", Router.section, "onboarded", App.settings.onboarded)
                    Qt.exit(1)
                }
                return
            }
            switch (test.step++) {
            case 0:
                test.extra = test.sections(test.home).find(s => s.key === test.extraKey)
                test.check(!test.home.latestTask && test.extra && !test.extra.task, "hidden shelves started")
                PageLayout.setHidden("home", "comics", false)
                PageLayout.setHidden("home", test.extraKey, false)
                break
            case 1:
                test.check(test.home.latestTask && test.extra?.task, "restored shelves did not load")
                test.home.latestTask?.cancel()
                test.extra?.task?.cancel()
                test.sections(test.home).find(s => s.key === "comics").body.retry()
                test.extra.body.retry()
                test.previousTask = test.home.latestTask
                PageLayout.move("home", ["comics", "anime"], "comics", 1)
                break
            case 2:
                test.check(test.home.latestTask === test.previousTask, "reorder restarted comics")
                PageLayout.setRemoved("home", "comics", true)
                PageLayout.setHidden("home", test.extraKey, true)
                break
            case 3:
                test.check(!test.home.latestTask && !test.extra.task, "retry broke visibility tracking")
                PageLayout.setRemoved("home", "comics", false)
                PageLayout.removeExtra("home", test.extraKey)
                break
            case 4:
                test.check(test.home.latestTask && !test.sections(test.home).some(s => s.key === test.extraKey),
                           "restore or removal failed")
                PageLayout.setLook("home", "novels", "feed", "library")
                PageLayout.setHidden("home", "anime", true)
                break
            case 5: {
                test.check(!test.home.novelsTask && !test.home.animeTask, "personal or hidden shelf requested a catalogue")
                test.home.library = [{media: "novel", title: "My book"}, {media: "comic", title: "My comic"}]
                const books = test.sections(test.home).find(s => s.key === "novels")
                test.check(books.body.items.length === 1 && books.body.items[0].title === "My book", "library filter")
                PageLayout.setLook("home", "novels", "feed", "auto")
                PageLayout.setHidden("home", "anime", false)
                break
            }
            case 6:
                test.check(!!test.home.novelsTask && !!test.home.animeTask, "catalogues did not restart")
                clock.stop()
                PageLayout.save("home", test.originalLayout)
                App.setSetting("uiMode", test.originalMode)
                console.warn("HOME SHELVES", test.failures.length ? test.failures.join(", ") : "passed")
                Qt.exit(test.failures.length ? 1 : 0)
                break
            }
        }
    }
}
