import QtQuick
import QtTest
import Scancore

// The remote's sheet by keys: they are the TV's, also after something was
// typed there, and Escape leaves the field first, then the sheet. (The field
// kept the focus while it was hidden: no arrow and no Escape worked then.)
Item {
    id: root
    width: 360
    height: 760

    TvRemoteSheet { id: sheet }

    TestCase {
        name: "TvRemote"
        when: windowShown
        function init() {
            TvRemote.sent = []
            TvRemote.text = ""
            TvRemote.field = false
            TvRemote.keyboard = false
            sheet.show(null, "")
            tryCompare(sheet, "opened", true)
        }
        function cleanup() {
            sheet.close()
            tryCompare(sheet, "visible", false)
        }

        function test_arrows() {
            keyClick(Qt.Key_Up)
            keyClick(Qt.Key_Return)
            compare(TvRemote.sent.join(" "), "up ok")
            keyClick(Qt.Key_Escape)
            tryCompare(sheet, "visible", false)
        }
        function test_afterTyping() {
            sheet.type()
            wait(400)
            keyClick(Qt.Key_Left)
            compare(TvRemote.sent.length, 0)
            keyClick(Qt.Key_Escape)
            compare(sheet.typing, false)
            compare(sheet.visible, true)
            wait(400)
            keyClick(Qt.Key_Left)
            compare(TvRemote.sent.join(" "), "left")
            keyClick(Qt.Key_Escape)
            tryCompare(sheet, "visible", false)
        }
        // A field was open there before the remote was: letters go in there.
        function test_letters() {
            keyClick("n")
            compare(sheet.typing, false)
            compare(TvRemote.sent.length, 0)
            TvRemote.field = true
            TvRemote.text = "o"
            keyClick("n")
            compare(sheet.typing, true)
            keyClick("e")
            compare(TvRemote.sent.join(" "), "=on =one")
            keyClick(Qt.Key_Escape)
            wait(400)
            keyClick(Qt.Key_Up)
            compare(TvRemote.sent[2], "up")
        }
        // Its keyboard was up already, or came while the sheet still slid in.
        function test_keyboardWasUp_data() { return [{ tag: "before", early: true }, { tag: "meanwhile", early: false }] }
        function test_keyboardWasUp(data) {
            sheet.close()
            tryCompare(sheet, "visible", false)
            TvRemote.field = true
            TvRemote.keyboard = data.early
            sheet.show(null, "")
            TvRemote.keyboard = true
            tryCompare(sheet, "opened", true)
            compare(sheet.typing, true)
            keyClick("n")
            keyClick(Qt.Key_Backspace)
            compare(TvRemote.sent.join(" "), "=n =")
            TvRemote.keyboard = false
            compare(sheet.typing, false)
        }
        function test_openedAgain() {
            sheet.type()
            wait(400)
            sheet.close()
            tryCompare(sheet, "visible", false)
            sheet.show(null, "")
            tryCompare(sheet, "opened", true)
            keyClick(Qt.Key_Down)
            compare(TvRemote.sent.join(" "), "down")
            keyClick(Qt.Key_Escape)
            tryCompare(sheet, "visible", false)
        }
    }
}
