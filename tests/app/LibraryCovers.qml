import QtQuick
import Scancore

// Start at 480px where Large still fits three columns. Pick sizes through
// the phone menu and check the actual library grid after changing sections.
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
            if (!page || !page.viewMenu) return
            const grid = test.findGrid(page)
            if (!grid) return
            const menu = page.viewMenu()
            switch (test.step++) {
            case 0:
                test.check(page.coverSize === "inherit" && grid.columns >= 3, "inherited large")
                menu[menu.length - 1].run()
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
                test.check(menu.length === 3 && !grid.visible, "list")
                App.setSetting("libraryView", "grid")
                test.Window.window.width = 1360
                break
            case 6:
                test.check(page.coverSize === "extraLarge" && grid.columns > 2, "wide")
                menu[page.viewOptions.length + 1].run()
                break
            case 7:
                test.check(page.coverSize === "inherit" && page.coverScale === Theme.coverScale, "reset")
                console.warn("LIBRARY COVERS", test.failures.length ? test.failures.join(", ") : "passed")
                Qt.exit(test.failures.length ? 1 : 0)
            }
        }
    }
}
