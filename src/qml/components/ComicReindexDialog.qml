import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

SheetDialog {
    id: dialog
    heading: picking >= 0 ? qsTr("Choose chapter") : qsTr("Re-index downloads")
    panelWidth: 540
    gap: 10
    property string seriesId
    property string folder
    property var rows: []
    property var units: []
    property int picking: -1
    property int limit: 20
    property bool busy: false
    property string message
    property int generation: 0
    readonly property var selected: rows.filter(row => !!row.key)
    readonly property var taken: new Set(selected.map(row => row.key))
    readonly property var labels: {
        const result = new Map()
        for (const unit of units) {
            const name = unit.title || qsTr("Chapter %1").arg(unit.number)
            result.set(unit.key, unit.scanlator ? name + " · " + unit.scanlator : name)
        }
        return result
    }
    readonly property var options: {
        if (picking < 0) return []
        const q = search.text.trim().toLowerCase()
        return units.filter(unit => !taken.has(unit.key)
            && (!q || (labels.get(unit.key) + " " + unit.number).toLowerCase().includes(q)))
    }

    function start(id) {
        if (busy) return
        seriesId = id
        open()
        scan("")
    }
    function scan(path) {
        folder = path
        rows = []
        units = []
        picking = -1
        limit = 20
        message = qsTr("Checking chapter files…")
        run(false)
    }
    function run(apply) {
        busy = true
        const ticket = ++generation
        const task = Downloads.reindexComics(seriesId, folder, apply ? selected : [], apply)
        task.failed.connect(error => {
            if (ticket !== dialog.generation) return
            dialog.busy = false
            dialog.message = error
        })
        task.finished.connect(result => {
            if (ticket !== dialog.generation) return
            dialog.busy = false
            if (apply) {
                dialog.close()
                Router.toast(qsTr("Chapters linked: %1").arg(result.linked), "success")
                return
            }
            dialog.folder = result.folder || ""
            dialog.units = result.units || []
            dialog.rows = result.rows || []
            dialog.message = !dialog.folder ? qsTr("Choose the series folder containing CBZ files or chapter folders.")
                : !dialog.rows.length ? qsTr("No new readable chapters found.")
                : !dialog.units.length ? qsTr("All chapters are already downloaded or queued.")
                : qsTr("Review matches before linking. Tap a file to change or skip its chapter. Your files stay in place.")
            if (result.skipped) dialog.message += " " + qsTr("Already linked or unreadable: %1").arg(result.skipped)
        })
    }
    function choose(key) {
        rows = rows.map((row, i) => i === picking ? Object.assign({}, row, {key: key}) : row)
        picking = -1
    }
    onClosed: {
        ++generation
        busy = false
        rows = []
        units = []
        picking = -1
    }
    FolderDialog {
        id: picker
        title: qsTr("Choose series folder")
        onAccepted: dialog.scan(App.localPath(selectedFolder))
    }
    Text {
        width: parent.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: dialog.picking >= 0 ? dialog.rows[dialog.picking]?.name || "" : dialog.message
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
    Text {
        visible: dialog.picking < 0 && !!dialog.folder
        width: parent.width
        elide: Text.ElideLeft
        textFormat: Text.PlainText
        text: dialog.folder
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
    }
    ScButton {
        visible: dialog.picking < 0 && !dialog.busy
        text: qsTr("Choose series folder")
        iconName: "folder-open"
        variant: "ghost"
        onClicked: picker.open()
    }
    SearchField {
        id: search
        width: parent.width
        visible: dialog.picking >= 0
        placeholderText: qsTr("Search chapters")
        onTextChanged: if (visible) dialog.limit = 20
    }
    Text {
        visible: dialog.picking < 0 && dialog.rows.length > 0
        width: parent.width
        wrapMode: Text.Wrap
        text: qsTr("%1 of %2 selected").arg(dialog.selected.length).arg(dialog.rows.length)
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
    Repeater {
        model: (dialog.picking < 0 ? dialog.rows : dialog.options).slice(0, dialog.limit)
        delegate: SettingRow {
            required property var modelData
            required property int index
            title: dialog.picking < 0 ? modelData.name : dialog.labels.get(modelData.key) || ""
            description: dialog.picking >= 0 ? String(modelData.number || "")
                : modelData.key ? dialog.labels.get(modelData.key) || ""
                : modelData.conflict ? qsTr("Conflict · skipped") : qsTr("Unmatched · skipped")
            clickable: !dialog.busy && dialog.units.length > 0
            onClicked: {
                if (dialog.picking >= 0) dialog.choose(modelData.key)
                else {
                    search.text = ""
                    dialog.picking = index
                }
            }
        }
    }
    ScButton {
        visible: dialog.limit < (dialog.picking < 0 ? dialog.rows.length : dialog.options.length)
        text: qsTr("Show more")
        variant: "ghost"
        onClicked: dialog.limit += 30
    }
    actions: [
        ScButton {
            text: dialog.picking >= 0 ? qsTr("Back") : qsTr("Cancel")
            variant: "ghost"
            onClicked: if (dialog.picking >= 0) dialog.picking = -1; else dialog.close()
        },
        ScButton {
            text: dialog.picking >= 0 ? qsTr("Skip file") : qsTr("Link selected")
            enabled: !dialog.busy && (dialog.picking >= 0 || dialog.selected.length > 0)
            onClicked: if (dialog.picking >= 0) dialog.choose(""); else dialog.run(true)
        }
    ]
}
