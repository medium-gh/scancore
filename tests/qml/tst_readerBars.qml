import QtQuick
import QtQuick.Controls.Basic
import QtTest
import Scancore

// The comic reader's bars lie along the edge a thumb scrolls at: a swipe or a
// tap there is the page's, and only a finger that rested first moves them
// (#72: pages jumped, even to the chapter before).
Item {
    id: root
    width: 400
    height: 800

    ListView {
        id: list
        anchors.fill: parent
        enabled: !slide.held && !bar.held
        model: 60
        boundsBehavior: Flickable.StopAtBounds
        property int taps: 0
        delegate: Item { width: 400; height: 300 }
        TapHandler { onSingleTapped: list.taps++ }
    }
    HoldSlide {
        id: slide
        x: 372
        width: 28
        height: 800
        property var said: []
        onGrabbed: (x, y) => said.push("grabbed")
        onSlid: (x, y) => said.push(Math.round(y))
        onDropped: (kept) => said.push(kept ? "kept" : "lost")
    }
    ReaderProgress {
        id: bar
        anchors.fill: parent
        edge: "left"
        count: 20
        current: 10
        ready: false
        property var picks: []
        onPicked: (i) => picks.push(i)
    }

    TestCase {
        name: "ReaderBars"
        when: windowShown

        function init() {
            list.contentY = 6000
            list.taps = 0
            slide.said = []
            bar.picks = []
            bar.ready = false
            wait(500)   // (Not the second tap of a double one.)
        }
        function swipe(x) {
            const touch = touchEvent(root)
            touch.press(1, root, x, 600).commit()
            for (let y = 580; y >= 300; y -= 20) {
                wait(12)
                touch.move(1, root, x, y).commit()
            }
            touch.release(1, root, x, 300).commit()
        }

        function test_aSwipeScrolls_data() { return [{ tag: "scroll bar", x: 390 }, { tag: "page bar", x: 4 }] }
        function test_aSwipeScrolls(data) {
            swipe(data.x)
            verify(list.contentY > 6150, list.contentY)
            compare(slide.said, [])
            compare(bar.picks, [])
            compare(bar.preview, -1)
            list.cancelFlick()
        }
        function test_aTapIsThePages_data() { return test_aSwipeScrolls_data() }
        function test_aTapIsThePages(data) {
            const touch = touchEvent(root)
            touch.press(1, root, data.x, 400).commit()
            wait(60)
            touch.release(1, root, data.x, 400).commit()
            tryCompare(list, "taps", 1)
            compare(slide.said, [])
            compare(bar.picks, [])
        }
        function test_aHeldFingerMovesIt() {
            const touch = touchEvent(root), ticks = App.ticks
            touch.press(1, root, 390, 400).commit()
            verify(!slide.held)
            tryVerify(() => slide.held)
            compare(App.ticks, ticks + 1)
            // (Movements wait for the next frame.)
            touch.move(1, root, 390, 440).commit()
            tryVerify(() => slide.said.includes(440))
            touch.move(1, root, 390, 500).commit()
            tryVerify(() => slide.said.includes(500))
            touch.release(1, root, 390, 500).commit()
            tryVerify(() => !slide.held)
            compare(slide.said[0], "grabbed")
            compare(slide.said[slide.said.length - 1], "kept")
            compare(list.contentY, 6000)
            compare(list.taps, 0)
            // The list has fingers again.
            swipe(200)
            verify(list.contentY > 6150)
            list.cancelFlick()
        }
        function test_aHeldFingerPicksAPage() {
            const touch = touchEvent(root)
            touch.press(1, root, 4, 100).commit()
            tryVerify(() => bar.held)
            compare(bar.preview, 2)
            touch.move(1, root, 4, 420).commit()
            touch.move(1, root, 4, 620).commit()
            tryCompare(bar, "preview", 15)
            compare(bar.picks, [])
            touch.release(1, root, 4, 620).commit()
            tryCompare(bar, "preview", -1)
            compare(bar.picks, [15])
            compare(list.contentY, 6000)
        }
        // With the controls up, and always with a mouse: at once.
        function test_atOnceWhenReady() {
            bar.ready = true
            const touch = touchEvent(root)
            touch.press(1, root, 4, 300).commit()
            touch.release(1, root, 4, 300).commit()
            compare(bar.picks, [7])
            bar.ready = false
            mouseClick(root, 4, 700)
            compare(bar.picks, [7, 17])
        }
        // On a phone a list's own scroll bar only shows where it is.
        ListView {
            id: plain
            width: 400; height: 800
            visible: false
            model: 100
            delegate: Item { width: 400; height: 100 }
            ScrollBar.vertical: ScScrollBar { id: plainBar }
        }
        function test_listsBar() { compare(plainBar.interactive, !App.mobile) }
    }
}
