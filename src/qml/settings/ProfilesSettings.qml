import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Several people on one device, each with their own library (Profiles):
// what each may see (all titles, no 18+, kids) and a PIN to keep a profile
// to its owner.
SettingsPane {
    id: pane
    title: qsTr("Profiles")
    iconName: "users"

    readonly property var colors: ["#6366f1", "#ec4899", "#10b981", "#f59e0b", "#0ea5e9", "#ef4444", "#8b5cf6", "#14b8a6"]
    readonly property var levels: [{ value: 0, label: qsTr("All titles") }, { value: 1, label: qsTr("No 18+") }, { value: 2, label: qsTr("Kids") }]
    function nameOf(p) { return p.name || qsTr("Main") }
    function levelOf(p) { return p.maturity === 2 ? qsTr("Kids") : p.maturity === 1 ? qsTr("No 18+") : "" }
    // A locked profile other than this one: its PIN first, then `then`.
    function withPin(p, then) {
        if (!Profiles.needsPin(p.id) || p.active) { then(); return }
        pinAsk.next = then
        pinAsk.ask(p, qsTr("%1 is locked").arg(nameOf(p)), pin => Profiles.unlock(p.id, pin))
    }

    PinDialog {
        id: pinAsk
        property var next: null
        onAccepted2: if (next) next()
    }
    PinDialog {
        id: pinChoose
        onChosen: (pin) => {
            if (editor.profile && Profiles.setPin(editor.profile.id, pin)) {
                editor.locked = true
                Router.toast(qsTr("PIN set"), "success")
            }
        }
    }

    SettingsGroup {
        title: qsTr("Who reads here")
        note: qsTr("Switching restarts SCANCORE")
            + (Customize.canRestart ? "" : qsTr(" On this device SCANCORE closes, and opens on the new profile."))
        SettingRow {
            visible: !Profiles.canManage
            iconName: "lock"
            title: qsTr("Unlock to change profiles")
            clickable: true
            onClicked: pinAsk.ask({ name: "", color: Theme.surface3 }, qsTr("A PIN of a profile that sees all titles"), pin => Profiles.unlockManage(pin))
        }
        Repeater {
            model: Profiles.list
            delegate: SettingRow {
                id: row
                required property var modelData
                iconName: modelData.locked ? "lock" : modelData.active ? "user-check" : "user"
                iconTint: modelData.color || Theme.accent
                title: pane.nameOf(modelData)
                description: [modelData.active ? qsTr("In use") : "", pane.levelOf(modelData)].filter(Boolean).join(" · ")
                Row {
                    spacing: 4
                    ScButton {
                        visible: !row.modelData.active
                        compact: true
                        text: qsTr("Switch")
                        variant: "primary"
                        onClicked: pane.withPin(row.modelData, () => Profiles.switchTo(row.modelData.id))
                    }
                    IconButton {
                        visible: Profiles.canManage
                        iconName: "pencil"
                        tip: qsTr("Edit")
                        onClicked: pane.withPin(row.modelData, () => editor.start(row.modelData))
                    }
                    IconButton {
                        visible: Profiles.canManage && !row.modelData.active && row.modelData.id !== "default"
                        iconName: "trash"
                        tip: qsTr("Delete")
                        onClicked: pane.withPin(row.modelData, () => {
                            removal.target = row.modelData
                            removal.open()
                        })
                    }
                }
            }
        }
        SettingRow {
            visible: Profiles.canManage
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

    // A new profile, or a profile's name, colour, what it may see and its PIN.
    Dialog {
        id: editor
        enter: Motion.popIn
        exit: Motion.popOut
        property var profile: null
        property string color: pane.colors[0]
        property int maturity: 0
        property bool locked: false
        property string nameError: ""
        function start(p) {
            profile = p
            nameField.text = p ? (p.name || "") : ""
            nameError = ""
            color = p && p.color ? p.color : pane.colors[Profiles.list.length % pane.colors.length]
            maturity = p ? (p.maturity || 0) : 0
            locked = p ? p.locked === true : false
            open()
            nameField.forceActiveFocus()
        }
        function save() {
            const name = nameField.text.trim()
            if (!name && (!profile || profile.id !== "default")) {
                nameError = qsTr("Enter a name for this profile.")
                return
            }
            const lower = (name || qsTr("Main")).toLowerCase()
            const duplicate = Profiles.list.some(p => (!profile || p.id !== profile.id) && pane.nameOf(p).trim().toLowerCase() === lower)
            if (duplicate) {
                nameError = qsTr("A profile with that name already exists.")
                return
            }
            nameError = ""
            if (profile) {
                Profiles.rename(profile.id, name, color)
                Profiles.setMaturity(profile.id, maturity)
            } else {
                const id = Profiles.add(name, color)
                if (id && maturity) Profiles.setMaturity(id, maturity)
                Router.toast(qsTr("%1 added. Switch to it to start their library.").arg(name), "success")
            }
            close()
        }

        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(440, (parent ? parent.width : 440) - 32)
        property EasedHeight grown: EasedHeight { of: editor.implicitHeight; shown: editor.visible }
        height: grown.height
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
            clip: editor.grown.moving
            spacing: 18
            Row {
                spacing: 14
                PersonMark {
                    size: 48
                    profile: ({ name: nameField.text, color: editor.color })
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: editor.profile ? qsTr("Edit profile") : qsTr("New profile")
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
                problem: editor.nameError
                placeholder: editor.profile && editor.profile.id === "default" ? qsTr("Main") : ""
                onTextChanged: if (editor.nameError) editor.nameError = ""
                onAccepted: editor.save()
            }
            Flow {
                width: parent.width
                spacing: 10
                Repeater {
                    model: pane.colors
                    delegate: Rectangle {
                        id: swatch
                        required property string modelData
                        width: 30
                        height: 30
                        radius: 15
                        color: modelData
                        activeFocusOnTab: true
                        Accessible.role: Accessible.RadioButton
                        Accessible.name: qsTr("Profile color %1").arg(modelData)
                        Accessible.checked: editor.color === modelData
                        Accessible.onPressAction: editor.color = swatch.modelData
                        Keys.onReturnPressed: editor.color = swatch.modelData
                        Keys.onEnterPressed: editor.color = swatch.modelData
                        Keys.onSpacePressed: editor.color = swatch.modelData
                        border.width: editor.color === modelData ? 3 : 0
                        border.color: Theme.text
                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: -3
                            radius: 18
                            color: "transparent"
                            border.width: 2
                            border.color: Theme.accent
                            visible: swatch.activeFocus
                        }
                        TapHandler { onTapped: editor.color = swatch.modelData }
                    }
                }
            }
            Column {
                width: parent.width
                spacing: 8
                Text {
                    text: qsTr("What they can see")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                Segmented {
                    width: parent.width
                    fill: true
                    options: pane.levels
                    value: editor.maturity
                    onPicked: (v) => editor.maturity = v
                }
                Text {
                    width: parent.width
                    wrapMode: Text.Wrap
                    text: editor.maturity === 2 ? qsTr("Shows only kid-friendly titles and hides mature content.")
                        : editor.maturity === 1 ? qsTr("Hides 18+ and adult-only titles from browse and search.")
                        : qsTr("Shows every title available from your sources.")
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
            }
            Row {
                visible: !!editor.profile
                width: parent.width
                spacing: 12
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "lock"; size: 18; color: Theme.textMuted }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 18 - 12 - lockToggle.width - 12
                    text: qsTr("Lock with a PIN")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                }
                Toggle {
                    id: lockToggle
                    anchors.verticalCenter: parent.verticalCenter
                    checked: editor.locked
                    onToggled: {
                        if (checked) {
                            checked = Qt.binding(() => editor.locked)
                            pinChoose.choose(editor.profile)
                        } else if (Profiles.setPin(editor.profile.id, "")) {
                            editor.locked = false
                        } else {
                            checked = Qt.binding(() => editor.locked)
                        }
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
