import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs as Native
import Scancore

Dialog {
    id: editor
    enter: Motion.popIn
    exit: Motion.popOut
    objectName: "profileEditor"
    required property var accountPane
    readonly property var user: accountPane.user
    readonly property string mode: accountPane.editor
    readonly property bool editing: mode === "profile"
    readonly property bool password: mode === "password"
    property string kind: "avatar"
    property string file: ""
    property var avatar: null
    property var banner: null
    property bool removeBanner: false
    property string shade: user.bannerGradient || "accent"
    property bool busy: false
    property string error: ""
    property string original: ""
    property bool initialized: false
    parent: Overlay.overlay
    modal: true
    focus: true
    closePolicy: Popup.NoAutoClose
    padding: 20
    x: Math.round((parent.width - width) / 2)
    // What the keyboard covers of the window: a phone sheet rests on it.
    readonly property real keyboardCover: Keyboard.up ? Math.max(0, parent.height - Keyboard.top) : 0
    y: Theme.compact ? parent.height - height - keyboardCover : Keyboard.dialogY(parent, height)
    width: Theme.compact ? parent.width : Math.min(parent.width - 48, 560)
    property EasedHeight grown: EasedHeight {
        shown: editor.visible
        of: editor.editing && !editor.file ? 748 : editor.file ? (editor.kind === "avatar" ? 540 : (Theme.compact ? 326 : 375)) : editor.password ? 324 : 170 + Math.min(360, Math.max(72, (editor.mode === "blocked" ? editor.accountPane.blocked : editor.accountPane.sessions).length * 82))
    }
    height: Math.min(parent.height - (Theme.compact ? 24 : 64) - keyboardCover, grown.height)
    background: Rectangle { color: Theme.palette.surface; radius: Theme.radiusLg; border.color: Theme.border }
    Overlay.modal: Rectangle { color: Theme.overlay }
    Component.onCompleted: {
        open()
        Qt.callLater(() => { original = snapshot(); initialized = true })
    }
    onClosed: accountPane.editor = ""
    function snapshot() { return form.item ? JSON.stringify(form.item.payload()) : "" }
    function cancel() {
        if (busy) return
        if (file) { file = ""; return }
        if (avatar || banner || removeBanner || (initialized && snapshot() !== original)) discard.active = true
        else close()
    }
    function selectImage(path) {
        error = ""
        if (Account.animatedImage(path)) {
            if (!user.plus) { error = qsTr("Animated images require Plus."); return }
            stage({image: String(path)})
        } else file = String(path)
    }
    function stage(data) {
        if (kind === "avatar") avatar = data
        else { banner = data; removeBanner = false }
        file = ""
    }
    function save() {
        if (busy) return
        if (file) { if (crop.item?.ready) stage(crop.item.result()); return }
        if (!form.item || !form.item.valid) return
        const data = form.item.payload()
        const tasks = []
        if (avatar) tasks.push(["POST", "/api/auth/avatar", avatar])
        if (banner || removeBanner) tasks.push([removeBanner ? "DELETE" : "POST", "/api/auth/banner", banner || {}])
        tasks.push(["PATCH", password ? "/api/auth/settings" : "/api/auth/profile", data])
        error = ""
        busy = true
        function next() {
            if (tasks.length === 0) {
                editor.busy = false
                accountPane.reload()
                Router.toast(qsTr("Saved"), "success")
                editor.close()
                return
            }
            const a = tasks.shift()
            const task = Account.request(a[0], a[1], a[2])
            task.failed.connect(e => { editor.busy = false; editor.error = e })
            task.finished.connect(() => {
                if (a[1].endsWith("avatar")) editor.avatar = null
                if (a[1].endsWith("banner")) { editor.banner = null; editor.removeBanner = false }
                next()
            })
        }
        next()
    }

    Shortcut { sequence: "Escape"; enabled: editor.visible && !discard.active && !picker.active; onActivated: editor.cancel() }
    contentItem: Column {
        id: layout
        spacing: 14
        Keys.onEscapePressed: editor.cancel()
        Keys.onBackPressed: editor.cancel()
        Text {
            width: parent.width
            text: editor.file ? qsTr("Crop") : editor.editing ? qsTr("Edit profile") : editor.password ? qsTr("Change password") : editor.mode === "blocked" ? qsTr("Blocked people") : qsTr("Signed-in devices")
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textXl
            font.weight: Font.Bold
            color: Theme.text
        }
        SmoothFlickable {
            id: scroll
            width: parent.width
            height: Math.min(contentHeight, Math.max(100, editor.availableHeight - 104 - problem.height))
            contentHeight: form.implicitHeight + 4
            visible: !editor.file && form.active
            clip: true
            Loader {
                id: form
                width: parent.width
                active: editor.editing || editor.password
                enabled: !editor.busy
                sourceComponent: editor.editing ? profileForm : passwordForm
            }
        }
        Loader {
            id: crop
            width: parent.width
            visible: active
            active: !!editor.file
            sourceComponent: ImageCrop { file: editor.file; banner: editor.kind === "banner" }
        }
        Loader {
            width: parent.width
            visible: active
            active: !editor.editing && !editor.password
            sourceComponent: ListView {
                width: parent.width
                implicitHeight: Math.min(360, Math.max(72, contentHeight))
                clip: true
                model: editor.mode === "blocked" ? accountPane.blocked : accountPane.sessions
                Loader {
                    active: parent.count === 0
                    sourceComponent: Text { text: qsTr("Nobody"); font.family: Theme.fontSans; color: Theme.textMuted }
                }
                delegate: SettingRow {
                    id: session
                    required property var modelData
                    width: ListView.view.width
                    readonly property bool block: editor.mode === "blocked"
                    title: block ? "@" + modelData.username : modelData.origin === "web" ? qsTr("Website") : qsTr("App")
                    description: block ? "" : new Date(modelData.lastSeenAt).toLocaleString(Router.locale, Locale.ShortFormat)
                    ScButton {
                        compact: true
                        text: session.block ? qsTr("Unblock") : session.modelData.current ? qsTr("This device") : qsTr("Sign out")
                        enabled: !session.modelData.current && !accountPane.busy
                        onClicked: accountPane.change("DELETE", (session.block ? "/api/app/friends/blocks/" : "/api/auth/sessions?id=") + session.modelData.id, {}, () => accountPane.reload())
                    }
                }
            }
        }
        Text {
            id: problem
            width: parent.width
            height: text ? implicitHeight : 0
            text: editor.error
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: Theme.fontSans
            color: Theme.danger
        }
        Row {
            anchors.right: parent.right
            spacing: 10
            ScButton { text: editor.editing || editor.password ? qsTr("Cancel") : qsTr("Close"); enabled: !editor.busy; onClicked: editor.cancel() }
            Loader {
                active: editor.editing || editor.password
                sourceComponent: ScButton {
                    text: editor.file ? qsTr("Done") : qsTr("Save")
                    variant: "primary"
                    loading: editor.busy
                    enabled: !editor.busy && (editor.file ? !!crop.item?.ready : !!form.item?.valid)
                    onClicked: editor.save()
                }
            }
        }
    }
    Component {
        id: passwordForm
        Column {
            spacing: 14
            readonly property bool valid: (!current.active || !!current.item?.text) && Account.passwordChecks(next.text).every(c => c.passed)
            function payload() { return current.active ? {currentPassword:current.item.text, password:next.text} : {password:next.text} }
            Loader { id: current; width: parent.width; active: editor.user.hasPassword !== false; sourceComponent: FormField { label: qsTr("Current password"); echoMode: TextInput.Password } }
            FormField { id: next; width: parent.width; label: qsTr("New password"); echoMode: TextInput.Password; onAccepted: editor.save() }
        }
    }
    Component {
        id: profileForm
        Column {
            spacing: 14
            readonly property bool valid: !!display.text.trim() && display.text.trim().length <= 40 && !!username.text.trim() && !username.problem && bio.length <= 300 && pronouns.text.length <= 24
            function payload() {
                const links = []
                for (let i = 0; i < 3; ++i) {
                    const value = fields.itemAt(i)?.text.trim()
                    if (value) links.push({url:value, label:editor.user.links?.[i]?.label || ""})
                }
                const data = {bannerGradient:editor.shade, displayName:display.text.trim(), bio:bio.text, pronouns:pronouns.text, links:links}
                if (username.text !== editor.user.username) data.username = username.text
                return data
            }
            Flow {
                width: parent.width
                spacing: 8
                ScButton { text: qsTr("Avatar") + (editor.avatar ? " ✓" : ""); onClicked: { editor.kind = "avatar"; picker.active = true } }
                ScButton {
                    text: qsTr("Banner") + (!editor.user.plus ? " · " + qsTr("Plus") : editor.banner ? " ✓" : "")
                    onClicked: {
                        if (!editor.user.plus) { App.openUrl(Account.site + "/plus"); return }
                        editor.kind = "banner"
                        picker.active = true
                    }
                }
                Loader {
                    active: !!editor.user.plus && !!(editor.user.bannerUrl || editor.banner) && !editor.removeBanner
                    sourceComponent: ScButton { text: qsTr("Remove"); variant: "ghost"; onClicked: { editor.banner = null; editor.removeBanner = true } }
                }
            }
            Row {
                spacing: 10
                Repeater {
                    model: ["accent", "violet", "sky", "emerald", "ember", "rose"]
                    delegate: AbstractButton {
                        id: swatch
                        required property string modelData
                        required property int index
                        readonly property color tone: Theme.accents[modelData]?.[Theme.dark ? "dark" : "light"] || Theme.accent
                        width: Math.min(46, (form.width - 50) / 6)
                        height: 36
                        Accessible.name: qsTr("Gradient") + " " + (index + 1)
                        onClicked: {
                            editor.shade = modelData
                            editor.banner = null
                            editor.removeBanner = !!editor.user.plus && !!editor.user.bannerUrl
                        }
                        background: Rectangle {
                            radius: Theme.radiusMd
                            border.width: swatch.activeFocus || editor.shade === swatch.modelData ? 2 : 0
                            border.color: Theme.text
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: swatch.tone }
                                GradientStop { position: 1; color: Theme.alpha(swatch.tone, 0.15) }
                            }
                        }
                    }
                }
            }
            // Device profile avatar preset picker (#55).
            Column {
                id: avatarPresetSection
                width: parent.width
                spacing: 8
                readonly property var activeProfile: {
                    const list = Profiles.list || []
                    for (const p of list) {
                        if (p && p.active) return p
                    }
                    return null
                }
                readonly property string currentAvatar: activeProfile ? String(activeProfile.avatar || "") : ""
                readonly property string activeId: activeProfile ? String(activeProfile.id || "") : Profiles.active
                readonly property var presets: [
                    { id: "", icon: "user-round", label: qsTr("Initial") },
                    { id: "book-open", icon: "book-open", label: qsTr("Reader") },
                    { id: "tv", icon: "tv", label: qsTr("Shows") },
                    { id: "music", icon: "music", label: qsTr("Music") },
                    { id: "star", icon: "star", label: qsTr("Star") },
                    { id: "flame", icon: "flame", label: qsTr("Flame") },
                    { id: "sparkles", icon: "sparkles", label: qsTr("Spark") },
                    { id: "moon", icon: "moon", label: qsTr("Moon") }
                ]
                Text {
                    text: qsTr("Device profile avatar icon")
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    color: Theme.textMuted
                }
                Flow {
                    id: presetFlow
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: avatarPresetSection.presets
                        AbstractButton {
                            id: avatarPreset
                            required property var modelData
                            readonly property bool selected: avatarPresetSection.currentAvatar === modelData.id
                            width: 40
                            height: 40
                            hoverEnabled: true
                            Accessible.name: modelData.label
                            Accessible.checkable: true
                            Accessible.checked: selected
                            onClicked: {
                                if (!avatarPresetSection.activeId) return
                                Profiles.setLook(avatarPresetSection.activeId, avatarPreset.modelData.id)
                                Router.toast(qsTr("Avatar preset updated"), "success")
                            }
                            background: Rectangle {
                                radius: 20
                                color: avatarPreset.selected ? Theme.alpha(Theme.accent, 0.2) : Theme.surface2
                                border.width: avatarPreset.selected || avatarPreset.visualFocus ? 2 : 1
                                border.color: avatarPreset.selected || avatarPreset.visualFocus ? Theme.accent : Theme.border
                            }
                            contentItem: Icon {
                                anchors.centerIn: parent
                                name: avatarPreset.modelData.icon
                                size: 18
                                color: avatarPreset.selected ? Theme.accent : Theme.textMuted
                            }
                        }
                    }
                }
            }
            FormField { id: display; width: parent.width; label: qsTr("Display name") + "  " + text.length + "/40"; text: editor.user.displayName || editor.user.username || ""; onAccepted: editor.save() }
            FormField {
                id: username
                width: parent.width
                label: qsTr("Username")
                text: editor.user.username || ""
                property string taken: ""
                problem: text === editor.user.username ? "" : Account.usernameProblem(text) || taken
                onTextChanged: {
                    taken = ""
                    if (editor.initialized && text !== editor.user.username && !Account.usernameProblem(text))
                        checkName.restart()
                }
                Timer {
                    id: checkName
                    interval: 550
                    onTriggered: {
                        const name = username.text.trim()
                        if (!name || name.toLowerCase() === editor.user.username.toLowerCase()) return
                        const task = Account.request("GET", "/api/app/friends/search?q=" + encodeURIComponent(name))
                        task.finished.connect(r => {
                            if (username.text.trim() === name && r.people.some(p => p.username.toLowerCase() === name.toLowerCase()))
                                username.taken = qsTr("Username is already taken.")
                        })
                    }
                }
                onAccepted: editor.save()
            }
            FormField { id: pronouns; width: parent.width; label: qsTr("Pronouns"); text: editor.user.pronouns || ""; onAccepted: editor.save() }
            Text { text: qsTr("Bio") + "  " + bio.length + "/300"; font.family: Theme.fontSans; font.pixelSize: Theme.textSm; color: Theme.textMuted }
            ScTextArea {
                id: bio
                width: parent.width
                height: 90
                Accessible.name: qsTr("Bio")
                text: editor.user.bio || ""
                wrapMode: TextEdit.Wrap
                color: Theme.text
                clip: true
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                background: Rectangle { radius: Theme.radiusMd; color: Theme.surface2; border.color: Theme.border }
            }
            Repeater {
                id: fields
                model: 3
                delegate: FormField {
                    required property int index
                    width: parent.width
                    label: qsTr("Link") + " " + (index + 1)
                    placeholder: "instagram.com/username"
                    text: editor.user.links?.[index]?.url || ""
                    onAccepted: editor.save()
                }
            }
        }
    }
    Loader {
        id: picker
        active: false
        sourceComponent: Native.FileDialog {
            Component.onCompleted: open()
            onAccepted: { editor.selectImage(selectedFile); picker.active = false }
            onRejected: picker.active = false
        }
    }
    Loader {
        id: discard
        active: false
        sourceComponent: ConfirmDialog {
            heading: qsTr("Discard changes?")
            confirmText: qsTr("Discard")
            destructive: true
            Component.onCompleted: open()
            onConfirmed: editor.close()
            onClosed: Qt.callLater(() => discard.active = false)
        }
    }
}
