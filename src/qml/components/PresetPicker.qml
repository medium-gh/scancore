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
            model: [{ value: "", label: qsTranslate("NativePlayer", "None") }].concat(picker.preset.all.map(p => ({ value: p.id, label: p.name })), [{ value: "+", label: qsTr("New preset…") }])
            value: picker.overruled ? "" : picker.preset.id
            onPicked: (v) => {
                if (v === "+") {
                    currentIndex = Math.max(0, indexOfValue(value))
                    naming.ask("", "")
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
                { text: qsTranslate("LibraryPage", "Rename"), icon: "pencil", run: () => naming.ask(picker.preset.id, picker.preset.current.name) },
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
        onConfirmed: if (presetId) picker.preset.change(presetId, { name: value.trim() }); else picker.named(value.trim())
        function ask(id, name) { presetId = id; value = name; open() }
    }
}
