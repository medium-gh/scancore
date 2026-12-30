import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The presets in a reader's settings: which one is on, a new one from what
// is set now, and the rest of what can be done with it. What was picked or
// named is told to the reader, which knows what else goes with it.
Column {
    id: picker
    required property ReadingPreset preset
    // The title has settings of its own, which win over any preset.
    property bool overruled: false
    property color ink: Theme.text
    signal picked(string id)
    signal named(string name)
    signal updateRequested(string id)
    function updateFrom(id, settings) {
        if (preset.update(id, settings))
            Router.toast(qsTr("Preset updated"), "success")
        else
            Router.toast(qsTr("Could not update preset"), "error")
    }
    spacing: 12

    Row {
        width: parent.width
        spacing: 6
        Select {
            id: select
            objectName: "readerPreset"
            width: parent.width - (more.visible ? more.width + parent.spacing : 0)
            anchors.verticalCenter: parent.verticalCenter
            Accessible.name: qsTr("Preset")
            model: [{ value: "", label: qsTranslate("NativePlayer", "None") }]
                .concat(picker.preset.all.map(p => ({ value: p.id, label: p.name })),
                        [{ value: "+", label: qsTr("New preset…") },
                         { value: "import", label: qsTr("Import JSON…") }])
            value: picker.overruled ? "" : picker.preset.id
            onPicked: (v) => {
                if (v === "+") {
                    currentIndex = Math.max(0, indexOfValue(value))
                    naming.ask("", "")
                } else if (v === "import") {
                    currentIndex = Math.max(0, indexOfValue(value))
                    importDialog.value = ""
                    importDialog.open()
                } else picker.picked(v)
            }
        }
        IconButton {
            id: more
            objectName: "readerPresetMore"
            visible: !!picker.preset.current && !picker.overruled
            anchors.verticalCenter: parent.verticalCenter
            iconName: "ellipsis"
            iconColor: picker.ink
            tip: qsTranslate("AnimeDetails", "More")
            onClicked: menu.openAt(more, 0, more.height, [
                { text: qsTr("Update from current"), icon: "refresh-cw", run: () => picker.updateRequested(picker.preset.id) },
                { text: qsTr("Duplicate"), icon: "copy", run: () => {
                    const id = picker.preset.duplicate(picker.preset.id)
                    if (id) Router.toast(qsTr("Preset duplicated"), "success")
                } },
                { text: qsTranslate("LibraryPage", "Rename"), icon: "pencil", run: () => naming.ask(picker.preset.id, picker.preset.current.name) },
                null,
                { text: qsTr("Copy JSON"), icon: "copy", run: () => {
                    const json = picker.preset.exportJson(picker.preset.id)
                    if (json) { App.copy(json); Router.toast(qsTr("Preset JSON copied"), "success") }
                } },
                { text: qsTr("Import JSON…"), icon: "download", run: () => { importDialog.value = ""; importDialog.open() } },
                null,
                { text: qsTranslate("LibraryPage", "Remove"), icon: "trash", danger: true, run: () => picker.remove() }])
        }
    }
    Row {
        visible: !!picker.preset.current && !picker.overruled && picker.preset.kind !== ""
        spacing: 10
        Toggle {
            objectName: "readerPresetForKind"
            checked: picker.preset.ofKind !== "" && picker.preset.ofKind === picker.preset.id
            onToggled: picker.preset.pickForKind(checked)
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: picker.preset.kind === "strip" ? qsTr("For every webtoon") : qsTr("For every manga")
            color: picker.ink
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
    }
    function remove() {
        const was = App.settings.readerPresets, kinds = App.settings.readerPresetFor, own = preset.own, name = preset.current.name
        preset.remove(preset.id)
        Router.toast(qsTranslate("LibraryPage", "%1 removed").arg(name), "info", { label: qsTranslate("LibraryPage", "Undo"), run: () => {
            App.setSetting("readerPresets", was)
            App.setSetting("readerPresetFor", kinds)
            if (own) preset.pick(own)
        } })
    }
    ActionMenu { id: menu }
    ConfirmDialog {
        id: naming
        objectName: "readerPresetName"
        property string presetId: ""
        asksText: true
        heading: presetId ? qsTranslate("LibraryPage", "Rename") : qsTr("New preset")
        placeholder: qsTranslate("LibraryPage", "Name")
        confirmText: presetId ? qsTranslate("LibraryPage", "Rename") : qsTranslate("LibraryPage", "Save")
        onConfirmed: if (presetId) { const fallback = picker.preset && picker.preset.current ? picker.preset.current.name : ""; const nextName = picker.preset.cleanText(value, 60) || fallback; if (nextName) picker.preset.change(presetId, { name: nextName }) } else picker.named(picker.preset.cleanText(value, 60))
        function ask(id, name) { presetId = id; value = name; open() }
    }
    ConfirmDialog {
        id: importDialog
        objectName: "readerPresetImport"
        asksText: true
        // Let the parser reject oversize input instead of importing a truncated prefix.
        textLimit: picker.preset.maxJsonBytes + 1
        heading: qsTr("Import preset JSON")
        placeholder: qsTr("Paste exported preset JSON here")
        confirmText: qsTr("Import")
        onConfirmed: {
            const res = picker.preset.importJson(value)
            if (res.ok) {
                picker.picked(res.id)
                Router.toast(qsTr("Imported %1").arg(res.name), "success")
            } else {
                Router.toast(res.error || qsTr("Could not import preset."), "error")
            }
        }
    }
}
