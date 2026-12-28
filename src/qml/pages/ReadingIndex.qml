import QtQuick
import QtQuick.Controls.Basic
import QtCore
import QtQuick.Dialogs
import Scancore

Item {
    id: page
    property var origin: null
    property var target: null
    property var skipped: null
    readonly property bool notes: !origin && !skipped
    readonly property var links: {
        App.dependOn(Library.revision)
        return origin ? Library.linkedEditions(origin.id) : []
    }
    property var task: skipped ? null : Library.readingIndex(notes, origin?.media || "")
    property var checking: null
    property string query: ""
    readonly property var rows: {
        const input = skipped || (task?.ok ? task.result : [])
        const term = query.trim().toLowerCase()
        const result = input.filter(r => r.id !== origin?.id
            && (!origin || term || links.includes(r.id))
            && [r.title, r.source, r.note, r.mark?.excerpt, r.mark?.unitTitle, r.mark?.unitNumber].join(" ").toLowerCase().includes(term))
        if (origin) result.sort((a,b) => Number(links.includes(b.id)) - Number(links.includes(a.id)))
        return result
    }
    function open(row) {
        const series = Library.seriesRow(row.id)
        if (!series.id) { Router.toast(qsTr("Title unavailable")); return }
        if (skipped) {
            checking = Library.checkUpdates(false, row.id)
            return
        }
        if (origin && !links.includes(row.id)) {
            Library.linkEdition(origin.id, row.id, true)
            query = ""
            search.text = ""
            return
        }
        if (row.mark || target) {
            const list = Library.storedUnits(row.id)
            if (row.mark) {
                const i = list.findIndex(u => u.key === row.mark.unitKey)
                if (i < 0) { Router.toast(qsTr("Chapter unavailable")); return }
                Router.openReaderAt(series.media, series, list, i, row.mark.position || null)
                return
            }
            const key = ReadingTools.chapterIdentity(target)
            const matches = list.filter(u => key && ReadingTools.chapterIdentity(u) === key)
            if (matches.length === 1) {
                candidate = { series, list, index: list.findIndex(u => u.key === matches[0].key), unit: matches[0] }
                confirm.open()
                return
            }
            Router.toast(qsTr("Choose the chapter in this edition"))
        }
        Router.openSeries(series)
    }
    // All of them, as one text: shared from a phone, a file elsewhere.
    property string whole: ""
    function saveNotes() {
        const work = Library.notesText()
        work.finished.connect((text) => {
            page.whole = text
            if (!App.mobile || !App.shareText(text, qsTr("My SCANCORE notes"))) notesFile.ask()
        })
        work.failed.connect((error) => Router.toast(error, "error"))
    }
    FileDialog {
        id: notesFile
        fileMode: FileDialog.SaveFile
        defaultSuffix: "md"
        nameFilters: ["Markdown (*.md)"]
        currentFolder: App.mobile ? "" : StandardPaths.writableLocation(StandardPaths.DocumentsLocation)
        function ask() {
            const folder = String(currentFolder || "")
            selectedFile = folder ? folder + "/scancore-notes.md" : "scancore-notes.md"
            open()
        }
        onAccepted: App.saveText(page.whole, selectedFile) ? Router.toast(qsTr("Saved"), "success") : Router.toast(qsTr("Could not save the file"), "error")
    }
    property var candidate: null
    ConfirmDialog {
        id: confirm
        heading: qsTr("Open this edition?")
        message: page.candidate ? [page.candidate.series.title, page.candidate.series.source,
            page.candidate.unit.title, qsTr("Chapter %1").arg(page.candidate.unit.number),
            page.candidate.unit.volume, page.candidate.unit.language || page.candidate.series.language,
            qsTr("Progress stays separate.")].filter(Boolean).join(" · ") : ""
        confirmText: qsTr("Open")
        onConfirmed: {
            const pick = page.candidate
            Router.openReaderAt(pick.series.media, pick.series, pick.list, pick.index, null)
        }
    }
    Connections {
        target: page.checking
        function onFinished(result) { Router.toast(qsTr("Checked %1").arg(result.checked)) }
        function onFailed(error) { Router.toast(error, "error") }
    }
    Column {
        id: top
        width: parent.width
        spacing: 10
        PageHeader {
            title: page.notes ? qsTr("Notes") : page.skipped ? qsTr("Skipped updates") : qsTr("Other editions")
            subtitle: page.origin ? page.origin.title : ""
            showBack: true
            keepBeside: true
            ScButton {
                visible: page.notes && page.rows.length > 0
                text: qsTr("Save as a file")
                iconName: "download"
                onClicked: page.saveNotes()
            }
        }
        SearchField {
            id: search
            // Nothing to search yet: no field either.
            visible: page.query.length > 0 || page.rows.length > 0 || !!page.origin
            x: Theme.gutter
            width: parent.width - x * 2
            placeholderText: page.notes ? qsTr("Search notes and bookmarks") : qsTr("Search titles")
            onTextChanged: page.query = text
        }
    }
    ListView {
        id: indexList
        bottomMargin: GlassScene.clearance
        Component.onCompleted: GlassScene.track(indexList)
        anchors { top: top.bottom; bottom: parent.bottom; left: parent.left; right: parent.right; margins: Theme.gutter }
        clip: true
        spacing: 12
        model: page.rows
        ScrollBar.vertical: ScScrollBar {}
        StateView {
            width: parent.width
            within: indexList
            task: page.rows.length ? null : page.task
            empty: !page.rows.length && !(page.task && (page.task.loading || !page.task.ok))
            emptyTitle: page.origin && !page.query ? qsTr("Link another edition") : page.query ? qsTr("Nothing matches") : page.notes ? qsTr("No notes yet") : qsTr("Nothing here yet")
        }
        delegate: Row {
            id: entry
            required property var modelData
            readonly property bool linked: page.links.includes(modelData.id)
            spacing: 6
            width: ListView.view.width
            Column {
                width: parent.width - buttons.width - 8
                spacing: 4
                Text {
                    width: parent.width
                    color: Theme.text
                    textFormat: Text.PlainText
                    text: entry.modelData.title
                    font.pixelSize: Theme.textMd
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    color: Theme.textMuted
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                    text: page.skipped ? ({ list: qsTr("List excluded"), finished: qsTr("Finished"), unstarted: qsTr("Not started"),
                        unread: qsTr("Unread chapters"), due: qsTr("Not due yet") })[entry.modelData.reason]
                        : [entry.modelData.source, Router.unitText(entry.modelData.mark?.unitTitle), entry.modelData.note || entry.modelData.mark?.excerpt].filter(Boolean).join(" · ")
                }
            }
            Row {
                id: buttons
                ScButton {
                    text: page.skipped ? qsTr("Check") : page.origin && !entry.linked ? qsTr("Link") : qsTr("Open")
                    enabled: !page.checking?.loading
                    onClicked: page.open(entry.modelData)
                }
                IconButton {
                    visible: entry.linked
                    iconName: "x"
                    tip: qsTr("Unlink")
                    onClicked: Library.linkEdition(page.origin.id, entry.modelData.id, false)
                }
            }
        }
    }
}
