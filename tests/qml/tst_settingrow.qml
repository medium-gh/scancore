import QtQuick
import QtTest
import Scancore

Item {
    width: 360
    height: 480
    SettingRow {
        id: row
        title: "Use a long setting name on a narrow phone"
        description: "An explanation of the switch"
        Toggle { id: toggle }
    }
    SettingRow {
        id: multiple
        y: 220
        title: "Two choices"
        Row {
            Toggle { id: first }
            Toggle { id: second }
        }
    }
    ReaderProgress {
        id: progress
        y: 300
        width: 340
        height: 80
        count: 10
        current: 3
        reversed: true
        edge: "bottom"
        onPicked: index => current = index
    }
    SignalSpy { id: toggled; target: toggle; signalName: "toggled" }
    TestCase {
        name: "SettingRow"
        when: windowShown
        function test_accessibility() {
            compare(toggle.Accessible.name, row.title)
            compare(toggle.Accessible.description, row.description)
            row.title = "Updated title"
            compare(toggle.Accessible.name, row.title)
            verify(row.height >= 48)
            const point = toggle.mapToItem(row, 0, 0)
            verify(point.x >= 0 && point.x + toggle.width <= row.width)
        }
        function test_progress() {
            progress.forceActiveFocus(Qt.TabFocusReason)
            verify(progress.activeFocus)
            compare(progress.opacity, 1)
            keyClick(Qt.Key_Left)
            compare(progress.current, 4)
            progress.step(-1)
            compare(progress.current, 3)
            mousePress(progress, 0, 78)
            compare(progress.current, 3)
            compare(progress.preview, 9)
            progress.count = 8
            mouseRelease(progress, 1, 78)
            compare(progress.preview, -1)
            compare(progress.current, 3)
            progress.interactive = false
            progress.step(1)
            compare(progress.current, 3)
        }
        function test_actions() {
            mouseClick(row, 20, row.height / 2)
            compare(toggled.count, 1)
            verify(toggle.checked)
            mouseClick(toggle)
            compare(toggled.count, 2)
            verify(!toggle.checked)
            toggle.enabled = false
            mouseClick(row, 20, row.height / 2)
            compare(toggled.count, 2)
            toggle.enabled = true
            toggle.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Space)
            compare(toggled.count, 3)
            mouseClick(multiple, 20, 20)
            verify(!first.checked && !second.checked)
        }
    }
}
