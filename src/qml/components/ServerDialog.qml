import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Adding or changing one of the reader's own servers (Komga, Kavita,
// Suwayomi, any OPDS catalogue, Jellyfin, or an add-on for video): its
// kind, address and login, saved and tried at once.
Dialog {
    id: dialog
    property var server: ({})
    property string kind: "komga"
    property var testTask: null
    property string outcome: ""
    // An add-on, once tried: whether it can be set up on its own page and
    // asks to hear what is played.
    property var addon: null
    readonly property bool isAddon: kind === "addon"

    function start(existing) {
        server = existing || {}
        kind = server.kind || "komga"
        nameField.text = server.label || ""
        urlField.text = server.url || ""
        userField.text = server.username || ""
        passwordField.text = ""
        keyField.text = ""
        addon = null
        outcome = ""
        testTask = null
        open()
    }
    function save() {
        const id = Comics.saveServer({ id: server.id || "", kind: kind, label: nameField.text, url: urlField.text,
                                       username: isAddon ? "" : userField.text, password: isAddon ? "" : passwordField.text,
                                       apiKey: keyField.text })
        server = Object.assign({}, server, { id: id })
        outcome = qsTr("Trying it…")
        testTask = Comics.testServer(id)
    }
    Connections {
        target: dialog.testTask
        function onFinished(r) {
            if (r.addon) {
                dialog.addon = r
                dialog.outcome = qsTr("Connected: %1.").arg(r.name || urlField.text)
            } else if (r.video)
                dialog.outcome = r.count === 1 ? qsTr("Connected: 1 show or film found.")
                    : r.more ? qsTr("Connected: more than %1 shows and films found.").arg(r.count)
                    : qsTr("Connected: %1 shows and films found.").arg(r.count)
            else
                dialog.outcome = r.count === 1 ? qsTr("Connected: 1 series found.") : qsTr("Connected: %1 series found.").arg(r.count)
        }
        function onFailed(error) { dialog.outcome = error }
    }

    parent: Overlay.overlay
    // Centred; with the keyboard up, only as much higher as keeps it clear.
    x: Math.round(((parent ? parent.width : 0) - width) / 2)
    y: Keyboard.dialogY(parent, height)
    width: Math.min(460, (parent ? parent.width : 460) - 32)
    modal: true
    focus: true
    padding: 24
    Overlay.modal: Rectangle { color: Theme.overlay }
    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    contentItem: Column {
        spacing: 14
        Text {
            width: parent.width
            text: dialog.server.id ? qsTr("Your server") : qsTr("Add your server")
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textXl
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            text: dialog.kind === "opds"
                  ? qsTr("Any OPDS catalogue (Calibre-web, Kavita, Komga, Ubooquity…): paste its OPDS address. Comics open under Comics, EPUB books under Novels. The login stays on this device.")
                  : dialog.isAddon
                  ? qsTr("Paste an add-on's address (it ends in manifest.json). Its shows and films play under Shows, found by their ids. Nothing is installed on this device.")
                  : dialog.kind === "jellyfin"
                  ? qsTr("Watch the shows and films on your own Jellyfin server under Shows. Where you stop is kept on the server too, so its other apps carry on from there. The login stays on this device.")
                  : qsTr("Read the comics on your own Komga, Kavita or Suwayomi server. The login stays on this device.")
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            wrapMode: Text.Wrap
        }
        // Chips, not a segmented row: six kinds do not fit one at 360 px.
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: [{ value: "komga", label: "Komga" }, { value: "kavita", label: "Kavita" }, { value: "suwayomi", label: "Suwayomi" },
                        { value: "opds", label: "OPDS" }, { value: "jellyfin", label: "Jellyfin" }, { value: "addon", label: qsTr("Add-on") }]
                Chip {
                    required property var modelData
                    text: modelData.label
                    selected: dialog.kind === modelData.value
                    onClicked: dialog.kind = modelData.value
                }
            }
        }
        InlineField { id: nameField; width: parent.width; placeholderText: qsTr("Name (optional)") }
        InlineField {
            id: urlField
            width: parent.width
            placeholderText: dialog.kind === "suwayomi" ? "http://192.168.1.20:4567" : dialog.kind === "kavita" ? "http://192.168.1.20:5000"
                           : dialog.kind === "opds" ? "http://192.168.1.20:8083/opds" : dialog.kind === "jellyfin" ? "http://192.168.1.20:8096"
                           : dialog.isAddon ? "https://…/manifest.json"
                           : "http://192.168.1.20:25600"
            inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
        }
        InlineField {
            id: userField
            visible: !dialog.isAddon
            width: parent.width
            placeholderText: dialog.kind === "komga" ? qsTr("Email") : qsTr("User name") + (dialog.kind === "suwayomi" || dialog.kind === "opds" ? qsTr(" (if it asks for one)") : "")
            inputMethodHints: Qt.ImhNoAutoUppercase
        }
        InlineField {
            id: passwordField
            visible: !dialog.isAddon
            width: parent.width
            echoMode: TextInput.Password
            placeholderText: dialog.server.hasPassword ? qsTr("Password (saved; type to change)") : qsTr("Password")
        }
        InlineField {
            id: keyField
            visible: dialog.kind === "kavita"
            width: parent.width
            echoMode: TextInput.Password
            placeholderText: dialog.server.hasKey ? qsTr("API key (saved; type to change)") : qsTr("Or an API key, instead of the login")
        }
        Text {
            visible: dialog.outcome.length > 0
            width: parent.width
            text: dialog.outcome
            color: dialog.testTask && dialog.testTask.ok ? Theme.success : dialog.testTask && dialog.testTask.loading ? Theme.textMuted : Theme.danger
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            wrapMode: Text.Wrap
        }
        // A configurable add-on: set up on its own page, whose address is
        // pasted back here.
        ScButton {
            visible: dialog.isAddon && !!dialog.addon && dialog.addon.configurable === true
            text: qsTr("Set it up")
            variant: "ghost"
            onClicked: App.openUrl(urlField.text.trim().replace(/^stremio:\/\//, "https://").replace(/\/manifest\.json$/, "") + "/configure")
        }
        Row {
            visible: dialog.isAddon && !!dialog.addon && dialog.addon.hooks === true
            width: parent.width
            spacing: 12
            Text {
                width: parent.width - hooks.width - 12
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Tell this add-on what you watch and save")
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
            Toggle {
                id: hooks
                Accessible.name: qsTr("Tell this add-on what you watch and save")
                checked: dialog.server.events === true
                onToggled: {
                    Comics.setServerEvents(dialog.server.id, checked)
                    dialog.server = Object.assign({}, dialog.server, { events: checked })
                }
            }
        }
        DialogActions {
            ScButton { text: qsTr("Close"); variant: "ghost"; onClicked: dialog.close() }
            ScButton {
                text: qsTr("Save and try")
                variant: "primary"
                enabled: urlField.text.trim().length > 0 && !(dialog.testTask && dialog.testTask.loading)
                onClicked: dialog.save()
            }
        }
    }
}
