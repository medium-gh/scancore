import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A series' notes: the reader's own text about it, and the pages (or, in
// novels, the places) bookmarked in its chapters. Both sync with the
// series' settings.
Column {
    id: notes
    property string seriesId
    property string media: "comic"
    property var series: ({})
    property var chapters: []

    readonly property var marks: { App.dependOn(Library.revision); return seriesId ? Library.pageMarks(seriesId) : [] }

    spacing: 14
    topPadding: 4
    bottomPadding: 24

    Component.onCompleted: noteBox.text = seriesId ? Library.note(seriesId) : ""
    onSeriesIdChanged: noteBox.text = seriesId ? Library.note(seriesId) : ""

    function saveNote() {
        if (seriesId && noteBox.text.trim() !== Library.note(seriesId)) Library.setNote(seriesId, noteBox.text)
    }
    function open(mark) {
        const index = chapters.findIndex(c => c.key === mark.unitKey)
        if (index < 0) {
            Router.toast(qsTr("That chapter is not on this source any more"), "error")
            return
        }
        Router.openReaderAt(media, series, chapters, index, mark.position || null)
    }
    function placeLabel(mark) {
        const where = media === "novel" ? qsTr("Paragraph %1").arg(mark.page + 1) : qsTr("Page %1").arg(mark.page + 1)
        const chapter = mark.unitTitle || (mark.unitNumber !== "" && mark.unitNumber !== undefined ? qsTr("Chapter %1").arg(mark.unitNumber) : "")
        return chapter ? chapter + " · " + where : where
    }
    function ago(seconds) {
        const minutes = Math.max(1, Math.round((Date.now() / 1000 - seconds) / 60))
        if (minutes < 60) return minutes + qsTr(" min ago")
        if (minutes < 1440) return Math.round(minutes / 60) + qsTr(" h ago")
        if (minutes < 43200) return Math.round(minutes / 1440) + qsTr(" days ago")
        return new Date(seconds * 1000).toLocaleDateString(Qt.locale(), Locale.ShortFormat)
    }

    Text {
        text: qsTr("Your notes")
        color: Theme.text
        font.family: Theme.fontDisplay
        font.pixelSize: Theme.textLg
        font.weight: Font.DemiBold
    }
    TextArea {
        id: noteBox
        width: parent.width
        implicitHeight: Math.max(110, contentHeight + 24)
        wrapMode: TextEdit.Wrap
        placeholderText: qsTr("Anything to remember about this series")
        placeholderTextColor: Theme.textFaint
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        padding: 12
        selectByMouse: true
        // Saved a moment after typing stops, and when leaving the box.
        onTextChanged: if (activeFocus) noteSaver.restart()
        onActiveFocusChanged: if (!activeFocus) notes.saveNote()
        background: Rectangle {
            radius: Theme.radiusMd
            color: Theme.surface2
            border.width: 1
            border.color: noteBox.activeFocus ? Theme.alpha(Theme.accent, 0.7) : Theme.border
        }
        Timer { id: noteSaver; interval: 1200; onTriggered: notes.saveNote() }
    }
    Component.onDestruction: saveNote()

    Text {
        topPadding: 10
        text: notes.marks.length ? qsTr("Bookmarks (%1)").arg(notes.marks.length) : qsTr("Bookmarks")
        color: Theme.text
        font.family: Theme.fontDisplay
        font.pixelSize: Theme.textLg
        font.weight: Font.DemiBold
    }
    Text {
        visible: notes.marks.length === 0
        width: parent.width
        text: notes.media === "novel"
            ? qsTr("While reading, the bookmark button keeps your place in a chapter. They show up here.")
            : qsTr("While reading, open a page's menu and choose Bookmark this page. They show up here.")
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
        wrapMode: Text.Wrap
    }

    Repeater {
        model: notes.marks
        delegate: Rectangle {
            id: row
            required property var modelData
            property bool editing: false
            width: notes.width
            height: rowBody.implicitHeight + 24
            radius: Theme.radiusLg
            color: rowHover.hovered && !editing ? Theme.surface2 : Theme.surface
            border.width: 1
            border.color: Theme.border

            HoverHandler { id: rowHover }
            TapHandler { enabled: !row.editing; onTapped: notes.open(row.modelData) }

            Row {
                id: rowBody
                x: 14
                y: 12
                width: parent.width - 28
                spacing: 12
                Icon { name: "bookmark"; color: Theme.accent; size: 18; y: 2 }
                Column {
                    width: parent.width - 30 - actions.width - 24
                    spacing: 4
                    Text {
                        width: parent.width
                        text: notes.placeLabel(row.modelData)
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: !!row.modelData.excerpt
                        width: parent.width
                        text: row.modelData.excerpt || ""
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.italic: true
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                    }
                    Text {
                        visible: !row.editing && !!row.modelData.note
                        width: parent.width
                        text: row.modelData.note || ""
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                    }
                    InlineField {
                        id: markNote
                        visible: row.editing
                        width: parent.width
                        placeholderText: qsTr("A note on this place")
                        onAccepted: {
                            Library.setPageMarkNote(notes.seriesId, row.modelData.unitKey, row.modelData.page, text)
                            row.editing = false
                        }
                        Keys.onEscapePressed: row.editing = false
                    }
                    Text {
                        visible: !!row.modelData.at
                        text: row.modelData.at ? notes.ago(row.modelData.at) : ""
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                    }
                }
                Row {
                    id: actions
                    spacing: 2
                    IconButton {
                        iconName: row.editing ? "check" : "pencil"
                        tip: row.editing ? qsTr("Save note") : (row.modelData.note ? qsTr("Edit note") : qsTr("Add a note"))
                        onClicked: {
                            if (row.editing) {
                                Library.setPageMarkNote(notes.seriesId, row.modelData.unitKey, row.modelData.page, markNote.text)
                                row.editing = false
                            } else {
                                markNote.text = row.modelData.note || ""
                                row.editing = true
                                markNote.forceActiveFocus()
                            }
                        }
                    }
                    IconButton {
                        iconName: "trash"
                        tip: qsTr("Remove bookmark")
                        onClicked: Library.removePageMark(notes.seriesId, row.modelData.unitKey, row.modelData.page)
                    }
                }
            }
        }
    }
}
