import QtQuick
import QtTest
import Scancore

Item {
    width: 400
    height: 700
    Component {
        id: fixture
        Flickable {
            width: 400
            height: 700
            contentHeight: 3200
            property alias shelf: shelf
            Shelf {
                id: shelf
                y: 2400
                width: 400
                items: Array.from({length: 30}, (_, i) => ({ title: "Comic " + i }))
            }
        }
    }
    TestCase {
        name: "CatalogueShelf"
        when: windowShown
        function test_populateNearViewport() {
            const view = createTemporaryObject(fixture, parent)
            const list = findList(view.shelf)
            verify(!!list)
            wait(20)
            compare(list.count, Theme.touch ? 0 : 30)
            view.contentY = 2000
            tryCompare(list, "count", 30)
            list.contentX = 350
            view.contentY = 0
            wait(20)
            compare(list.count, 30)
            compare(list.contentX, 350)
        }
        function test_browserCheckRetriesOnlyMatchingShelf() {
            const view = createTemporaryObject(fixture, parent)
            view.contentY = 2400
            const shelf = view.shelf
            const target = "https://www.royalroad.com/"
            shelf.error = "Browser check required."
            shelf.verifyUrl = target
            let retries = 0
            shelf.retry.connect(() => retries++)
            App.siteChecked("https://example.com/")
            compare(retries, 0)
            App.siteChecked(target)
            compare(retries, 1)
        }
        function findList(item) {
            if (item instanceof ListView) return item
            for (const child of item.children) {
                const list = findList(child)
                if (list) return list
            }
            return null
        }
    }
}
