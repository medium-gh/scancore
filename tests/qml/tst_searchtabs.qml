import QtQuick
import QtTest
import Scancore

Item {
    width: 400
    height: 700
    Component {
        id: fixture
        SearchTabs {
            width: 400
            height: 700
            detailPage: "data:text/plain," + encodeURIComponent("import QtQuick\nItem { property string url; property var summary; objectName: summary.source }")
        }
    }
    Component {
        id: result
        CoverCard {
            width: 140
            item: ({ title: "Title", source: "a", sourceUrl: "https://a.example/1" })
        }
    }
    Component {
        id: choice
        Select {
            width: 180
            model: [{value: "a", label: "A"}, {value: "b", label: "B"}]
            value: "a"
            onPicked: v => value = v
        }
    }
    TestCase {
        name: "SearchTabs"
        when: windowShown
        function test_middleClickAndSwitch() {
            const tabs = createTemporaryObject(fixture, parent)
            const card = createTemporaryObject(result, parent)
            card.openTab = (item, select) => tabs.open(item, select)
            compare(tabs.barHeight, 0)
            mouseClick(card, 20, 20, Qt.MiddleButton)
            compare(tabs.count, 1)
            verify(tabs.barHeight > 0)
            compare(tabs.current, 0)
            verify(!findChild(tabs, "a"))
            tabs.open(card.item, true)
            compare(tabs.count, 1)
            tryVerify(() => !!findChild(tabs, "a"))
            const first = findChild(tabs, "a")
            tabs.open({title: "Title", source: "b", url: "https://b.example/1"}, true)
            compare(tabs.current, 2)
            tryVerify(() => !!findChild(tabs, "b"))
            verify(tabs.back())
            verify(!tabs.back())
            tabs.current = 1
            compare(findChild(tabs, "a"), first)
            tabs.closeAt(0)
            compare(tabs.current, 1)
            verify(findChild(tabs, "b").visible)
            tabs.closeAt(0)
            compare(tabs.current, 0)
            compare(tabs.barHeight, 0)
        }
        function test_outsideDismissal() {
            const old = Theme.compact
            try {
                Theme.compact = true
                const control = createTemporaryObject(choice, parent)
                control.popup.open()
                tryCompare(control.popup, "opened", true)
                mouseClick(parent, 300, 80)
                tryCompare(control.popup, "visible", false)
                compare(control.value, "a")
                control.popup.open()
                tryCompare(control.popup, "opened", true)
                mouseClick(control.popup.background, 30, 12)
                tryCompare(control.popup, "visible", false)
                compare(control.value, "a")
                control.popup.open()
                tryCompare(control.popup, "opened", true)
                const list = control.popup.contentItem
                tryVerify(() => !!list.itemAtIndex(1))
                mouseClick(list.itemAtIndex(1), 40, 20)
                tryCompare(control.popup, "visible", false)
                compare(control.value, "b")
            } finally {
                Theme.compact = old
            }
        }
    }
}
