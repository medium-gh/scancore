import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Several people on one device, each with their own library (Profiles).
SettingsPane {
    id: pane
    title: qsTr("Profiles")
    subtitle: qsTr("Several people on one device")
    iconName: "users"

    readonly property var colors: ["#6366f1", "#ec4899", "#10b981", "#f59e0b", "#0ea5e9", "#ef4444", "#8b5cf6", "#14b8a6"]
    function nameOf(p) { return p.name || qsTr("Main") }

    SettingsGroup {
        title: qsTr("Who reads here")
        note: qsTr("Each profile has its own library, progress, history, settings, sync account and site sign-ins. Extensions are shared. Switching starts SCANCORE again.")
            + (Customize.canRestart ? "" : qsTr(" On this device SCANCORE closes, and opens on the new profile."))
        Repeater {
            model: Profiles.list
            delegate: SettingRow {
                required property var modelData
                iconName: modelData.active ? "user-check" : "user"
                iconTint: modelData.color || Theme.accent
                title: pane.nameOf(modelData)
                description: modelData.active ? qsTr("In use") : ""
                Row {
                    spacing: 4
                    ScButton {
                        visible: !modelData.active
                        compact: true
                        text: qsTr("Switch")
                        variant: "primary"
                        onClicked: Profiles.switchTo(modelData.id)
                    }
                    IconButton {
                        iconName: "pencil"
                        tip: qsTr("Rename")
                        onClicked: editor.start(modelData)
                    }
                    IconButton {
                        visible: !modelData.active && modelData.id !== "default"
                        iconName: "trash"
                        tip: qsTr("Delete")
                        onClicked: {
                            removal.target = modelData
                            removal.open()
                        }
                    }
                }
            }
        }
        SettingRow {
            iconName: "user-plus"
            title: qsTr("Add a profile")
            clickable: true
            onClicked: editor.start(null)
        }
        SettingRow {
            visible: Profiles.list.length > 1
            iconName: "users"
            title: qsTr("Ask who is reading at start")
            Toggle { checked: Profiles.askOnStart; onToggled: Profiles.askOnStart = checked }
        }
    }

    ConfirmDialog {
        id: removal
        property var target: ({})
        heading: qsTr("Delete %1?").arg(pane.nameOf(target))
        message: qsTr("Its library, progress, history and settings go for good. Downloaded files stay.")
        confirmText: qsTr("Delete")
        destructive: true
        onConfirmed: {
            if (Profiles.remove(target.id)) Router.toast(qsTr("Profile deleted"), "success")
        }
    }

    // A new profile's name and colour, or a profile's new ones.
    Dialog {
        id: editor
        property var profile: null
        property string color: pane.colors[0]
        function start(p) {
            profile = p
            nameField.text = p ? (p.name || "") : ""
            color = p && p.color ? p.color : pane.colors[Profiles.list.length % pane.colors.length]
            open()
            nameField.forceActiveFocus()
        }
        function save() {
            const name = nameField.text.trim()
            if (!profile && !name) return
            if (profile) {
                Profiles.rename(profile.id, name, color)
            } else {
                Profiles.add(name, color)
                Router.toast(qsTr("%1 added. Switch to it to start their library.").arg(name), "success")
            }
            close()
        }

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(400, (parent ? parent.width : 400) - 32)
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
            spacing: 16
            Row {
                spacing: 14
                PersonMark {
                    size: 48
                    profile: ({ name: nameField.text, color: editor.color })
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: editor.profile ? qsTr("Rename profile") : qsTr("New profile")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
            }
            FormField {
                id: nameField
                width: parent.width
                label: qsTr("Name")
                placeholder: editor.profile && editor.profile.id === "default" ? qsTr("Main") : ""
                onAccepted: editor.save()
            }
            Flow {
                width: parent.width
                spacing: 10
                Repeater {
                    model: pane.colors
                    delegate: Rectangle {
                        required property string modelData
                        width: 30
                        height: 30
                        radius: 15
                        color: modelData
                        border.width: editor.color === modelData ? 3 : 0
                        border.color: Theme.text
                        TapHandler { onTapped: editor.color = parent.modelData }
                    }
                }
            }
            DialogActions {
                ScButton { text: qsTr("Cancel"); variant: "ghost"; onClicked: editor.close() }
                ScButton { text: editor.profile ? qsTr("Save") : qsTr("Add"); variant: "primary"; onClicked: editor.save() }
            }
        }
    }
}
