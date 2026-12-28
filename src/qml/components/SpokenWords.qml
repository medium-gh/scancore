import QtQuick
import Scancore

// How names and words are said when a novel is read aloud (setting
// ttsWords): as written on the left, as the voice should say it on the right.
SheetDialog {
    id: sheet
    signal changed()
    property var words: []
    heading: qsTr("How names are said")
    panelWidth: 480
    gap: 10
    onAboutToShow: { words = Array.from(App.settings.ttsWords || []).map(w => ({ word: w.word, said: w.said })); if (!words.length) add() }
    onClosed: {
        const kept = words.filter(w => w.word.trim() && w.said.trim()).map(w => ({ word: w.word.trim(), said: w.said.trim() }))
        if (JSON.stringify(kept) === JSON.stringify(Array.from(App.settings.ttsWords || []).map(w => ({ word: w.word, said: w.said })))) return
        App.setSetting("ttsWords", kept)
        changed()
    }
    function add() { words = words.concat([{ word: "", said: "" }]) }

    Repeater {
        model: sheet.words.length
        Row {
            id: row
            required property int index
            readonly property var entry: sheet.words[index] || ({ word: "", said: "" })
            width: parent.width
            spacing: 8
            InlineField {
                width: (row.width - 40 - 16) / 2
                text: row.entry.word
                placeholderText: qsTr("As written")
                onTextEdited: row.entry.word = text
            }
            InlineField {
                width: (row.width - 40 - 16) / 2
                text: row.entry.said
                placeholderText: qsTr("As said")
                onTextEdited: row.entry.said = text
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                iconName: "x"
                tip: qsTranslate("ExtensionSheet", "Remove")
                onClicked: sheet.words = sheet.words.filter((w, i) => i !== row.index)
            }
        }
    }
    ScButton {
        text: qsTr("Add a word")
        iconName: "plus"
        variant: "ghost"
        compact: true
        onClicked: sheet.add()
    }
}
