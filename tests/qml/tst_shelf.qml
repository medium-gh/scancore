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
    Component {
        id: poster
        CoverCard {
            width: 140
            item: ({media: "anime", id: "anime:test", title: "Test", episodes: 12})
        }
    }
    TestCase {
        name: "CatalogueShelf"
        when: windowShown
        function test_animeProgressAndReuse() {
            const card = createTemporaryObject(poster, parent)
            compare(card.watchLabel, "")
            Router.animeStatus = {"anime:test": {episode: "6", percent: 0.4, completed: false}}
            compare(card.watchLabel, "Ep 6/12")
            fuzzyCompare(card.shownProgress, 5.4 / 12, 0.001)
            Router.animeStatus = {"anime:test": {episode: "12", percent: 1, completed: true}}
            compare(card.watchLabel, "Watched")
            card.showStatus = false
            compare(card.watchLabel, "")
            card.showStatus = true
            card.item = {media: "comic", title: "Another"}
            compare(card.watchLabel, "")
            compare(card.shownProgress, -1)
            Router.animeStatus = ({})
        }
        function test_menuDoesNotFollowRecycledCard() {
            const card = createTemporaryObject(poster, parent)
            Router.menus = 0
            mousePress(card, 20, 20)
            verify(card.menuCandidate)
            card.item = {media: "comic", title: "Another"}
            card.pressAndHold()
            compare(Router.menus, 0)
            mouseRelease(card, 20, 20)
            mousePress(card, 30, 30)
            card.pressAndHold()
            compare(Router.menus, 1)
            mouseRelease(card, 30, 30)
        }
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
