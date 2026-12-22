import QtQuick
import Scancore

// Start at 480px where Large still fits three columns. Pick sizes as the
// filters' sheet does and check the actual library grid after changing sections.
Item {
    id: test
    property int step: 0
    property var failures: []
    function check(ok, message) {
        if (!ok) failures.push(message)
    }
    function findGrid(item) {
        if (item instanceof CoverGrid) return item
        for (const child of item.children) {
            const grid = findGrid(child)
            if (grid) return grid
        }
        return null
    }
    Component.onCompleted: {
        App.setSetting("onboarded", true)
        App.setSetting("libraryMedia", "novel")
        App.setSetting("coverSize", "large")
        Router.go("library")
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: {
            const page = Router.shell.stackFor("library")?.currentItem
            if (!page || !page.coverOptions) return
            const grid = test.findGrid(page)
            if (!grid) return
            const pick = value => {
                test.check(page.coverOptions.some(o => o.value === value), "no choice " + value)
                App.setSetting(page.coverKey, value)
            }
            switch (test.step++) {
            case 0:
                test.check(page.coverSize === "inherit" && grid.columns >= 3, "inherited large")
                pick("extraLarge")
                break
            case 1:
                test.check(grid.columns === 2 && Theme.coverScale === 1.22, "extra large")
                App.setSetting("libraryView", "compact")
                break
            case 2:
                test.check(grid.columns === 2, "compact")
                App.setSetting("libraryMedia", "comic")
                break
            case 3:
                test.check(page.coverSize === "inherit" && grid.columns > 2, "comics")
                App.setSetting("libraryMedia", "anime")
                break
            case 4:
                test.check(page.coverSize === "inherit", "shows")
                App.setSetting("libraryMedia", "novel")
                App.setSetting("libraryView", "list")
                break
            case 5:
                test.check(!grid.visible, "list")
                App.setSetting("libraryView", "grid")
                test.Window.window.width = 1360
                break
            case 6:
                test.check(page.coverSize === "extraLarge" && grid.columns > 2, "wide")
                pick("inherit")
                break
            case 7:
                test.check(page.coverSize === "inherit" && page.coverScale === Theme.coverScale, "reset")
                console.warn("LIBRARY COVERS", test.failures.length ? test.failures.join(", ") : "passed")
                Qt.exit(test.failures.length ? 1 : 0)
            }
        }
    }
}
