import QtQuick
import QtTest
import Scancore

// Sheets open up softly when something comes in late, and never jump: the
// height of one that is on screen, picture by picture.
Item {
    id: scene
    width: 420
    height: 900
    SheetDialog {
        id: sheet
        parent: scene
        heading: "Chapters"
        property bool late: false
        property bool folded: true
        Rectangle { width: 100; height: 120 }
        Rectangle { visible: sheet.late; width: 100; height: 90 }
        Reveal { open: !sheet.folded; Rectangle { width: 100; height: 160 } }
    }
    SummaryText {
        id: about
        width: 300
        lines: 2
        series: ({ description: "Some years ago a gate opened between this world and another. ".repeat(8) })
    }
    TestCase {
        name: "EasedHeight"
        when: windowShown
        function initTestCase() { App.setSetting("reducedMotion", false) }
        function cleanupTestCase() { App.setSetting("reducedMotion", true) }
        function cleanup() { sheet.close(); tryCompare(sheet, "visible", false); sheet.late = false; sheet.folded = true }
        function opened() { sheet.open(); tryCompare(sheet, "opened", true); tryCompare(sheet.grown, "ready", true); tryCompare(sheet.grown, "moving", false); tryVerify(() => sheet.height === sheet.implicitHeight); return sheet.height }
        // Every height on the way to `to`, once `change` is made. (Written down
        // as they come: a slow computer is through before one could look.)
        function heights(to, change) {
            const seen = [], note = () => seen.push(sheet.height)
            sheet.heightChanged.connect(note)
            change()
            tryCompare(sheet, "height", to)
            sheet.heightChanged.disconnect(note)
            return seen
        }
        function test_somethingLateComesInSoftly() {
            const low = opened()
            compare(sheet.grown.height, sheet.implicitHeight)
            // (From where it is, and on the way from there: no picture has
            // it at its full height at once.)
            const up = heights(low + 106, () => sheet.late = true)
            verify(up.length > 1 && up[0] < low + 106, JSON.stringify(up))
            const down = heights(low, () => sheet.late = false)
            verify(down.length > 1 && down[0] > low, JSON.stringify(down))
        }
        // Here before it is on screen: at its full height from the start.
        function test_whatIsKnownIsThereAtOnce() {
            sheet.late = true
            sheet.open()
            compare(sheet.height, Math.min(sheet.implicitHeight, scene.height * 0.86))
            compare(sheet.grown.lag, 0)
        }
        function test_reducedMotionTakesItAtOnce() {
            const low = opened()
            App.setSetting("reducedMotion", true)
            sheet.late = true
            tryCompare(sheet, "implicitHeight", low + 106)
            const at = sheet.height
            App.setSetting("reducedMotion", false)
            compare(at, low + 106)
        }
        // What moves by itself in it takes the sheet along, never past it.
        function test_goesAlongWithWhatFolds() {
            const low = opened()
            sheet.folded = false
            tryVerify(() => sheet.height > low)
            verify(sheet.height <= sheet.implicitHeight, sheet.height + " past " + sheet.implicitHeight)
            tryCompare(sheet, "height", low + 160 + 16)
        }
        function test_a_description_opens_and_closes_softly() {
            tryCompare(about.grown, "ready", true)
            const closed = about.height
            compare(closed, 2 * about.lineHeight)
            mouseClick(about, 20, 10)
            verify(about.expanded)
            verify(about.implicitHeight > closed * 2)
            compare(about.height, closed)
            verify(about.clip)
            tryCompare(about, "height", about.implicitHeight)
            tryCompare(about, "clip", false)
            mouseClick(about, 20, 10)
            compare(about.implicitHeight, closed)
            verify(about.height > closed)
            // All its lines until it has closed.
            verify(about.whole)
            tryCompare(about, "height", closed)
            tryCompare(about, "whole", false)
        }
    }
}
