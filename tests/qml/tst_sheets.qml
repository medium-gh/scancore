import QtQuick
import QtTest
import Scancore

// A sheet rests on the bottom edge whatever becomes of its height, also
// while it is still sliding up (an answer that comes at once makes "Read
// from" shorter on its way, and it stayed hanging above the edge).
Item {
    id: root
    width: 360
    height: 700

    SheetDialog {
        id: sheet
        heading: "Filters"
        Rectangle { id: filling; width: parent.width; height: 300 }
    }
    QtObject {
        id: looking
        property bool loading: true
        property bool ok: false
        property string error: ""
        property var result: ({ matches: [] })
    }
    QtObject {
        id: core
        property var item: ({ title: "The Quiet Harbour", cover: "" })
        property string mode: "sources"
        property var task: looking
        property var picked: ({})
        property bool extensionsOnly: false
        property string query: ""
        property string language: ""
        property bool choosing: false
        property bool hasExtensions: false
        property bool novel: false
        property var matches: []
        property var extensionList: []
        property var shownExtensions: []
        property var otherLanguages: []
        property bool showLanguages: false
        function named(m) { return "" }
    }
    ReadFromSheet { id: readFrom; core: core }
    Select {
        id: select
        width: 200
        model: ["One", "Two", "Three"].map(t => ({ value: t, label: t }))
    }

    TestCase {
        name: "Sheets"
        when: windowShown
        property var settings
        // With the slides on: at rest at once, nothing could go wrong.
        function initTestCase() {
            settings = App.settings
            App.settings = Object.assign({}, settings, { reducedMotion: false })
            Theme.compact = true
        }
        function cleanupTestCase() {
            App.settings = settings
            Theme.compact = false
        }
        function gap(popup) { return Math.round(popup.parent.height - popup.y - popup.height) }
        function rests(popup, change) {
            for (let round = 0; round < 2; ++round) {
                popup.open()
                wait(60)
                change(round)
                tryCompare(popup, "opened", true)
                wait(50)
                compare(gap(popup), 0, "on the edge, opening " + (round + 1))
                popup.close()
                tryCompare(popup, "visible", false)
            }
        }
        function test_shrinksOnItsWay() { rests(sheet, round => filling.height = round ? 300 : 120) }
        function test_growsOnItsWay() { filling.height = 100; rests(sheet, round => filling.height = round ? 100 : 380) }
        function test_answerComesAtOnce() { rests(readFrom, round => { looking.loading = round > 0; looking.ok = !round }) }
        function test_growsWhenOpen() {
            filling.height = 120
            sheet.open()
            tryCompare(sheet, "opened", true)
            filling.height = 320
            wait(30)
            compare(gap(sheet), 0)
            sheet.close()
            tryCompare(sheet, "visible", false)
        }
        // Closed as a sheet, opened as a panel (a phone on its side, a
        // window made wider): in the middle, not below the screen.
        function test_panelAfterSheet() {
            sheet.open()
            tryCompare(sheet, "opened", true)
            sheet.close()
            tryCompare(sheet, "visible", false)
            Theme.compact = false
            sheet.open()
            tryCompare(sheet, "opened", true)
            compare(Math.round(sheet.y), Math.round((sheet.parent.height - sheet.height) / 2))
            sheet.close()
            tryCompare(sheet, "visible", false)
            Theme.compact = true
        }
        function test_select() { rests(select.popup, () => {}) }
    }
}
