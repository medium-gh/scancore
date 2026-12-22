import QtQuick
import QtTest
import Scancore

// A comic's strip while its pages load: a page above the one being read
// takes its real height, and nothing on screen may move, whatever the finger
// is doing (#68: it was flung ahead by a page or a whole chapter).
Item {
    id: root
    width: 400
    height: 700
    property bool oldWay: false

    Component {
        id: strip
        ListView {
            id: view
            width: 400
            height: 700
            cacheBuffer: 2000
            boundsBehavior: Flickable.StopAtBounds
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            property var heights: ({})
            property real highest: 0
            onVerticalVelocityChanged: highest = Math.max(highest, Math.abs(verticalVelocity))
            Glide { flick: view; addsUp: false }
            model: 60
            delegate: Rectangle {
                id: row
                required property int index
                width: 400
                height: view.heights[index] || 300
                color: index % 2 ? "#202020" : "#404040"
                HeldRow { target: row; list: view; index: row.index }
            }
            function load(i, h) { const all = Object.assign({}, heights); all[i] = h; heights = all }
            // Where row `i` is on the screen.
            function at(i) { return itemAtIndex(i).y - contentY }
        }
    }

    TestCase {
        name: "HeldRow"
        when: windowShown

        function make() {
            const view = createTemporaryObject(strip, root)
            view.contentY = 3100
            waitForRendering(view)
            return view
        }

        function test_rowsAboveStayPut_data() {
            return [
                { tag: "just above", row: 9, height: 1500 },
                { tag: "further up", row: 6, height: 1500 },
                { tag: "shorter", row: 8, height: 90 },
                { tag: "partly on screen", row: 10, height: 900 },
                { tag: "first one made", row: -1, height: 1500 }
            ]
        }
        function test_rowsAboveStayPut(data) {
            const view = make()
            let row = data.row
            if (row < 0) { row = 9; while (row > 0 && view.itemAtIndex(row - 1)) --row }
            const before = view.at(11), y = view.contentY
            view.load(row, data.height)
            waitForRendering(view)
            fuzzyCompare(view.at(11), before, 0.5)
            compare(view.contentY, y)
            compare(view.itemAtIndex(row).height, data.height)
            // The rows still touch.
            for (let i = row; i < 12; ++i) fuzzyCompare(view.itemAtIndex(i + 1).y, view.itemAtIndex(i).y + view.itemAtIndex(i).height, 0.5)
        }

        function test_severalAtOnce() {
            const view = make()
            const before = view.at(11)
            view.heights = { 5: 900, 7: 40, 8: 2000, 10: 500 }
            waitForRendering(view)
            fuzzyCompare(view.at(11), before, 0.5)
        }

        function test_rowsBelowGrowDown() {
            const view = make()
            const before = view.at(11)
            view.load(12, 1500)
            waitForRendering(view)
            fuzzyCompare(view.at(11), before, 0.5)
        }

        // The finger is down and moving slowly when a page above loads: the
        // page follows the finger, and lifting it flings no faster.
        function test_underAFinger() {
            const view = make()
            const touch = touchEvent(root)
            const before = view.at(11)
            let y = 500
            touch.press(1, root, 200, y).commit()
            for (let i = 0; i < 20; ++i) {
                y -= 4
                touch.move(1, root, 200, y).commit()
                wait(12)
                if (i === 12) view.load(8, 2600)
            }
            waitForRendering(view)
            verify(view.dragging)
            const moved = before - view.at(11)
            verify(moved > 40 && moved <= 81, "followed the finger by " + moved)
            touch.release(1, root, 200, y).commit()
            tryCompare(view, "moving", false, 5000)
            const total = before - view.at(11)
            verify(total < 700, "a slow swipe of 80 went " + total)
        }

        // It lifts just after the page loaded: what the list moved by then is
        // not the finger's speed.
        function test_liftedAsItLoads() {
            const view = make()
            const touch = touchEvent(root)
            const seen = view.itemAtIndex(11)
            let y = 500
            touch.press(1, root, 200, y).commit()
            for (let i = 0; i < 20; ++i) {
                y -= 4
                touch.move(1, root, 200, y).commit()
                wait(12)
                if (i === 17) view.load(8, 2600)
            }
            const before = seen.y - view.contentY
            touch.release(1, root, 200, y).commit()
            let went = 0
            for (let i = 0; i < 100 && (view.moving || i < 5); ++i) {
                wait(16)
                went = Math.max(went, Math.abs(view.itemAtIndex(11) ? before - view.at(11) : 99999))
            }
            verify(went < 500, "a slow swipe of 80 glided " + went)
        }

        // A glide goes on through a page loading above.
        function test_duringAGlide() {
            const view = make()
            view.flick(0, -3000)
            wait(80)
            verify(view.flicking)
            const speed = view.verticalVelocity
            const at = view.at(14)
            view.load(8, 2600)
            wait(32)
            verify(view.flicking, "still gliding")
            verify(view.verticalVelocity > speed * 0.6, view.verticalVelocity + " after " + speed)
            verify(view.itemAtIndex(14) && at - view.at(14) < 400)
            tryCompare(view, "moving", false, 8000)
        }
    }
}
