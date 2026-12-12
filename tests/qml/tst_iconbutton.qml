import QtQuick
import QtQuick.Controls.Basic
import QtTest
import Scancore

// A button that opens a popup closes it when tapped again: the press outside
// closes the popup, and the click must not open it again at once.
Item {
    id: root
    width: 400
    height: 400
    Popup {
        id: sheet
        x: 100
        y: 200
        width: 200
        height: 150
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: 120 } }
    }
    IconButton {
        id: opener
        x: 10
        y: 10
        iconName: "sliders-horizontal"
        togglesPopup: sheet
        onClicked: if (!popupWasUp) sheet.open()
    }
    TestCase {
        name: "IconButtonToggle"
        when: windowShown
        function test_secondTapCloses() {
            mouseClick(opener)
            tryCompare(sheet, "opened", true)
            mouseClick(opener)
            tryCompare(sheet, "visible", false)
            wait(200)
            compare(sheet.visible, false, "the second tap left it open")
            mouseClick(opener)
            tryCompare(sheet, "opened", true)
            sheet.close()
            tryCompare(sheet, "visible", false)
        }
    }
}
