import QtQuick
import QtTest
import Scancore

// The video player's touch: what a tap, a slide and two fingers turn into.
Item {
    id: root
    width: 800
    height: 400

    Item {
        id: np
        anchors.fill: parent
        property bool phone: true
        property bool fullScreen: true
        property bool controlsShown: false
        property bool small: false
        property bool narrow: false
        property real topLift: 0
        property int taps: 0
        property int fulls: 0
        property int steps: 0
        property QtObject player: QtObject {
            property bool loaded: true
            property bool paused: false
            property real position: 100
            property real duration: 1000
            property real speed: 1
            property real volume: 100
            property real pictureAspect: 16 / 9
            property var zoomed: null
            function seek(at) { position = at }
            function setZoom(scale, x, y) { zoomed = [scale, x, y] }
        }
        property string fit: "fit"
        function keepFit(kind) { fit = kind }
        function tapped() { taps++ }
        function togglePause() { player.paused = !player.paused }
        function manuallySeeking() {}
        function stirred() {}
        function fullScreenRequested() { fulls++ }
        function changeVolume(by) { steps += by }
        function formatTime(s) { return String(Math.round(s)) }
        PlayerGestures { id: hands; np: np; anchors.fill: parent }
    }

    TestCase {
        name: "PlayerGestures"
        when: windowShown
        readonly property var touchArea: findChild(hands, "playerGestures")
        property var settings
        function init() {
            settings = App.settings
            np.phone = true
            np.fullScreen = true
            np.taps = np.fulls = np.steps = 0
            Object.assign(np.player, { paused: false, position: 100, speed: 1, volume: 100, zoomed: null })
            App.brightness = App.loudness = 0.5
            hands.resetZoom()
            wait(800)   // (The last test's skips no longer add up.)
        }
        function cleanup() { App.settings = settings }

        function test_tap() {
            mouseClick(hands, 400, 200)
            compare(np.taps, 0)
            tryCompare(np, "taps", 1)
        }
        function test_skipsAddUp() {
            mouseDoubleClickSequence(hands, 700, 200)
            compare(np.player.position, 110)
            mouseClick(hands, 700, 200)
            mouseClick(hands, 700, 200)
            compare(np.player.position, 130)
            compare(hands.skipped, 30)
            // The other side starts its own count.
            mouseDoubleClickSequence(hands, 100, 200)
            compare(np.player.position, 120)
            compare(hands.skipped, 10)
            wait(300)
            compare(np.taps, 0)
        }
        function test_middlePauses() {
            mouseDoubleClickSequence(hands, 400, 200)
            verify(np.player.paused)
            compare(np.player.position, 100)
        }
        function slide(x1, y1, x2, y2) {
            mousePress(hands, x1, y1)
            for (let i = 1; i <= 8; i++) mouseMove(hands, x1 + (x2 - x1) * i / 8, y1 + (y2 - y1) * i / 8)
            mouseRelease(hands, x2, y2)
        }
        function test_slides() {
            slide(100, 300, 100, 140)
            verify(Math.abs(App.brightness - 1) < 0.01, "brightness " + App.brightness)
            compare(App.loudness, 0.5)
            slide(700, 300, 700, 76)
            compare(App.loudness, 1)
            verify(np.player.volume > 110 && np.player.volume <= 130, "volume " + np.player.volume)
            slide(700, 100, 700, 300)
            compare(np.player.volume, 100)
            verify(App.loudness < 0.8)
            slide(200, 200, 600, 200)
            compare(np.player.position, 145)
            compare(np.fulls, 0)
        }
        // How loud and how bright: never under the finger.
        function test_levelSign() {
            const sign = findChild(hands, "levelSign")
            const during = (x) => {
                mousePress(hands, x, 300)
                for (let i = 1; i <= 8; i++) mouseMove(hands, x, 300 - i * 10)
                verify(sign.visible)
                const at = { middle: sign.x + sign.width / 2, top: sign.y, tall: sign.height > sign.width }
                mouseRelease(hands, x, 220)
                verify(!sign.visible)
                return at
            }
            for (const x of [100, 700])
                compare(during(x), { middle: 400, top: 24, tall: false })
            for (const way of ["small", "narrow"]) {
                np[way] = true
                // Upright too, unless it was asked for at the side.
                App.settings = Object.assign({}, App.settings, { playerSideLevels: false })
                for (const x of [100, 700])
                    compare(during(x), { middle: 400, top: 24, tall: false })
                App.settings = Object.assign({}, App.settings, { playerSideLevels: true })
                const bright = during(100), loud = during(700)
                np[way] = false
                App.settings = Object.assign({}, App.settings, { playerSideLevels: false })
                verify(bright.tall && bright.middle > 700, way + ": brightness at " + bright.middle)
                verify(loud.tall && loud.middle < 100, way + ": volume at " + loud.middle)
            }
        }
        function test_middleLeavesFullScreen() {
            slide(400, 300, 400, 150)
            compare(np.fulls, 0)
            slide(400, 100, 400, 250)
            compare(np.fulls, 1)
            np.fullScreen = false
            slide(400, 300, 400, 150)
            compare(np.fulls, 2)
            compare(App.brightness, 0.5)
        }
        // From the very edge it is the system's.
        function test_edges() {
            slide(100, 5, 100, 200)
            slide(400, 5, 400, 200)
            compare(App.brightness, 0.5)
            compare(np.fulls, 0)
        }
        function test_holdForSpeed() {
            np.player.speed = 1.25
            mousePress(hands, 400, 200)
            tryCompare(np.player, "speed", 2)
            mouseMove(hands, 450, 200)
            compare(np.player.speed, 2.5)
            mouseMove(hands, 300, 200)
            compare(np.player.speed, 1.25)
            mouseMove(hands, 790, 200)
            compare(np.player.speed, 4)
            mouseRelease(hands, 790, 200)
            compare(np.player.speed, 1.25)
            compare(np.player.position, 100)
        }
        function test_pinch() {
            np.fit = "fit"
            const spread = (from, to, x) => {
                const e = touchEvent(hands)
                e.press(0, hands, 400 - from, 200).press(1, hands, 400 + from, 200).commit()
                for (let i = 1; i <= 12; i++) {
                    const d = from + (to - from) * i / 12
                    e.move(0, hands, 400 - d + x * i / 12, 200).move(1, hands, 400 + d + x * i / 12, 200).commit()
                }
                e.release(0, hands, 400 - to + x, 200).release(1, hands, 400 + to + x, 200).commit()
            }
            // 16:9 in 2:1: filled at an eighth more.
            verify(Math.abs(hands.fill - 1.125) < 0.001)
            spread(100, 200, 0)
            // How soon it takes the fingers over depends on the machine.
            verify(hands.zoom > 1.25, "zoom " + hands.zoom)
            compare(np.player.zoomed[0], hands.zoom)
            compare(np.fit, "fit")
            compare(np.taps, 0)
            // Moved along, and never past the picture's edge.
            const wide = 400 * 16 / 9 * hands.zoom
            spread(100, 100, 300)
            verify(hands.pan.x > 0 && hands.pan.x <= (Math.max(wide, hands.zoom * 711.2) - 800) / 2 + 1, "pan " + hands.pan.x)
            // Together again: the whole picture, where it was.
            spread(200, 40, 0)
            compare(hands.zoom, 1)
            compare(hands.pan.x, 0)
            compare(App.brightness, 0.5)
        }
        function test_wheel() {
            np.phone = false
            mouseWheel(hands, 400, 200, 0, 120)
            compare(np.steps, 5)
            mouseWheel(hands, 400, 200, 0, -12)
            mouseWheel(hands, 400, 200, 0, -12)
            compare(np.steps, 4)
        }
    }
}
