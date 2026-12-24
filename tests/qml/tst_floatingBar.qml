import QtQuick
import QtTest
import Scancore

// The song in the floating bar: a tap on it is its own, whatever lies behind.
Item {
    id: root
    width: 390
    height: 800
    property int behind: 0
    MouseArea { anchors.fill: parent; onClicked: root.behind++ }
    Component { id: fixture; TabBar { anchors.fill: parent } }
    TestCase {
        name: "FloatingBar"
        when: windowShown
        property var bar: null
        function init() {
            root.behind = 0
            AudioPlayer.toggles = 0
            AudioPlayer.seeks = []
            MusicQueue.songs = [1, 2, 3].map(n => ({ id: "s" + n, title: "Song " + n, artists: ["Someone"], source: ":ytm" }))
            MusicQueue.order = [0, 1, 2]
            MusicQueue.index = 0
            bar = createTemporaryObject(fixture, root)
            verify(bar)
            wait(700)
        }
        // The pill lies over the bar, 10 above it.
        function pillY() { return bar.baseY - bar.barH - bar.gap - bar.accH / 2 }
        function still(what) {
            compare(root.behind, 0, what + ": the page behind heard it")
            compare(MusicQueue.index, 0, what + ": another song")
            compare(AudioPlayer.seeks.length, 0, what + ": sought")
        }
        function test_tapOpensOnly() {
            mouseClick(root, 160, pillY())
            compare(bar.playerOpen, true)
            still("mouse")
        }
        function tap(x, y) {
            const t = touchEvent(root)
            t.press(0, root, x, y).commit()
            t.release(0, root, x, y).commit()
        }
        function test_touchOpensOnly() {
            tap(160, pillY())
            wait(50)
            compare(bar.playerOpen, true)
            still("touch")
        }
        // Tapped twice: the second one is not Next, a seek or a close.
        function test_twice_data() {
            const all = []
            for (const x of [60, 120, 160, 195, 240])
                for (const ms of [30, 120, 220, 320]) all.push({ tag: x + " px, " + ms + " ms", x: x, ms: ms })
            return all
        }
        function test_twice(d) {
            tap(d.x, pillY())
            wait(d.ms)
            tap(d.x, pillY())
            wait(20)
            compare(bar.playerOpen, true)
            still("twice")
        }
        function test_pauseIsPause() {
            tap(root.width - bar.side - 8 - 44 - 22, pillY())
            compare(AudioPlayer.toggles, 1)
            compare(bar.playerOpen, false)
            still("pause")
        }
        function test_nextIsNext() {
            tap(root.width - bar.side - 8 - 22, pillY())
            compare(MusicQueue.index, 1)
            compare(bar.playerOpen, false)
            compare(root.behind, 0)
        }
        // On the open sheet: a tap beside its buttons does nothing.
        function test_sheet() {
            bar.openPlayer()
            wait(1200)
            const top = bar.baseY - bar.sheetH
            tap(195, top + 290)
            compare(bar.playerOpen, true)
            still("sheet")
            tap(195, top + 354)
            compare(AudioPlayer.seeks.length, 1)
            tap(195, top + 406)
            compare(AudioPlayer.toggles, 1)
            tap(195, top - 60)
            compare(bar.playerOpen, false)
        }
        function test_upOpens() {
            const y = pillY(), t = touchEvent(root)
            t.press(0, root, 160, y).commit()
            for (let i = 1; i <= 12; i++) { t.move(0, root, 160, y - i * 8).commit(); wait(10) }
            t.release(0, root, 160, y - 96).commit()
            compare(bar.playerOpen, true)
            still("up")
        }
    }
}
