import QtQuick
import QtQuick.Controls.Basic
import Scancore

SettingsPane {
    id: pane
    objectName: "accountPane"
    title: qsTr("Account")
    iconName: "user-round"
    readonly property string host: String(Account.site).split("//").pop()
    property var user: Account.user
    property bool signedIn: Account.signedIn
    property bool canDelete: false
    property var deleting: null
    property var blocked: []
    property var sessions: []
    property var methods: ({})
    // Two-step sign-in, where the site has it.
    property var twoStep: null
    property bool busy: false
    property string editor: ""
    function reload() {
        if (!Account.signedIn) return
        Account.request("GET", "/api/auth/profile")
        Account.request("GET", "/api/app/friends").finished.connect(r => pane.blocked = r.blocked || [])
        Account.request("GET", "/api/auth/identities").finished.connect(r => pane.methods = r)
        Account.request("GET", "/api/auth/sessions").finished.connect(r => pane.sessions = r.sessions || [])
        Account.signupOptions().finished.connect(r => {
            pane.canDelete = !!r.accountDeletion
            if (r.twoStep) Account.request("GET", "/api/auth/two-step").finished.connect(s => pane.twoStep = s)
        })
    }
    Component.onCompleted: reload()
    onSignedInChanged: if (signedIn) reload()
    function change(method, path, body, done) {
        busy = true
        const task = Account.request(method, path, body || {})
        task.finished.connect(r => { pane.busy = false; if (done) done(r); Router.toast(qsTr("Saved"), "success") })
        task.failed.connect(e => { pane.busy = false; Router.toast(e, "error") })
    }

    Loader {
        width: parent.width
        active: !pane.signedIn
        visible: active
        sourceComponent: Rectangle {
            width: parent.width
            height: signIn.height + 40
            radius: Theme.radiusLg
            color: Theme.surface
            border.width: 1
            border.color: Theme.border

            Column {
                id: signIn
                x: 20
                y: 20
                width: parent.width - 40
                spacing: 18
                Row {
                    spacing: 14
                    width: parent.width
                    Rectangle {
                        width: 44
                        height: 44
                        radius: 13
                        color: Theme.alpha(Theme.accent, 0.12)
                        Icon { anchors.centerIn: parent; name: Account.customSite ? "server" : "cloud"; size: 20; color: Theme.accent }
                    }
                    Column {
                        width: parent.width - 58
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            width: parent.width
                            text: Account.localOnly ? qsTr("Sign in to ") + pane.host : qsTr("Sync with ") + pane.host
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textLg
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: Account.localOnly ? qsTr("Sign in to participate while your library stays on this device.")
                                : qsTr("Keep your library, progress and activity the same on every device")
                                + (Account.customSite ? "." : qsTr(" and on the website. Everything works without an account."))
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                }
                AuthForm {
                    width: App.tv ? parent.width : Math.min(parent.width, 420)
                    onDone: Router.toast(qsTr("Signed in"), "success")
                }
            }
        }
    }
    Loader {
        width: parent.width
        active: pane.signedIn
        visible: active
        sourceComponent: Column {
            width: parent.width
            spacing: 28
            ProfileHeader {
                width: parent.width
                user: pane.user
                Flow {
                    width: parent.width
                    spacing: 8
                    ScButton { text: qsTr("Edit profile"); variant: "primary"; onClicked: pane.editor = "profile" }
                    ScButton { text: qsTr("View profile"); onClicked: Router.openProfile(pane.user.username) }
                    ScButton { text: qsTr("Share profile"); variant: "ghost"; iconName: "share-2"; onClicked: { App.copy(Account.site + "/u/" + pane.user.username); Router.toast(qsTr("Copied"), "success") } }
                }
            }
            PlusCard { id: plusCard; width: parent.width }
            SettingsGroup {
                title: qsTr("Who sees what")
                Repeater {
                    model: [
                        ["profileVisibility", qsTr("Profile"), ["everyone", "signed_in", "friends", "only_me"]],
                        ["activityVisibility", qsTr("Activity"), ["friends", "only_me"]],
                        ["libraryVisibility", qsTr("Library"), ["friends", "only_me"]],
                        ["friendRequests", qsTr("Friend requests"), ["everyone", "nobody"]]
                    ]
                    delegate: SettingRow {
                        id: row
                        required property var modelData
                        title: modelData[1]
                        Select {
                            enabled: !pane.busy
                            Accessible.name: row.title
                            model: row.modelData[2].map(k => ({value:k, label:({everyone:qsTr("Everyone"), signed_in:qsTr("Signed in"), friends:qsTr("Friends"), only_me:qsTr("Only me"), nobody:qsTr("Nobody")})[k]}))
                            value: pane.user[row.modelData[0]] || row.modelData[2][0]
                            onPicked: v => { const body = {}; body[row.modelData[0]] = v; pane.change("PATCH", "/api/auth/profile", body); currentIndex = indexOfValue(value) }
                        }
                    }
                }
                SettingRow {
                    title: qsTr("Blocked people")
                    clickable: true
                    onClicked: pane.editor = "blocked"
                }
            }
            SettingsGroup {
                title: qsTr("Sign-in & security")
                SettingRow {
                    title: qsTr("Email")
                    Text {
                        // (Only as wide as leaves the title its room.)
                        width: Math.min(implicitWidth, Math.max(120, parent.controlLimit - 90))
                        text: pane.user.email || ""
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideMiddle
                    }
                }
                SettingRow { title: qsTr("Change password"); clickable: true; onClicked: pane.editor = "password" }
                Loader {
                    width: parent.width
                    active: !!pane.methods.googleAvailable
                    sourceComponent: SettingRow {
                        title: qsTr("Google")
                        description: pane.methods.google?.email || ""
                        ScButton {
                            text: pane.methods.google ? qsTr("Unlink") : qsTr("Manage")
                            enabled: !pane.busy
                            onClicked: pane.methods.google ? pane.change("DELETE", "/api/auth/identities", {}, r => pane.methods = r) : App.openUrl(Account.site + "/settings")
                        }
                    }
                }
                Loader {
                    width: parent.width
                    active: pane.twoStep !== null
                    visible: active
                    sourceComponent: SettingRow {
                        title: qsTr("Two-step sign-in")
                        description: !pane.twoStep.method ? qsTr("Off") : pane.twoStep.paused ? qsTr("Paused")
                            : pane.twoStep.method === "email" ? qsTr("Codes by email") : qsTr("Authenticator app")
                        clickable: true
                        onClicked: twoStepSheet.active = true
                    }
                }
                SettingRow { title: qsTr("Signed-in devices"); clickable: true; onClicked: pane.editor = "sessions" }
            }
            SettingsGroup {
                SettingRow {
                    title: qsTr("Sign out")
                    iconName: "log-out"
                    clickable: pane.signingOut === null
                    onClicked: signOutConfirm.active = true
                }
                Loader {
                    active: pane.canDelete
                    width: parent.width
                    sourceComponent: SettingRow {
                        title: qsTr("Delete account…")
                        danger: true
                        iconName: "trash"
                        clickable: pane.deleting === null
                        onClicked: deleteConfirm.active = true
                    }
                }
            }
        }
    }
    Loader {
        id: editorLoader
        objectName: "profileEditorLoader"
        active: pane.editor !== ""
        sourceComponent: ProfileEditor { accountPane: pane }
    }
    Loader {
        id: twoStepSheet
        active: false
        sourceComponent: TwoStepSheet {
            Component.onCompleted: open()
            onClosed: Qt.callLater(() => twoStepSheet.active = false)
            status: pane.twoStep
            onChanged: (status) => pane.twoStep = status
        }
    }
    Loader {
        id: deleteConfirm
        active: false
        sourceComponent: ConfirmDialog {
            Component.onCompleted: open()
            onClosed: Qt.callLater(() => deleteConfirm.active = false)
            heading: qsTr("Delete your account on %1?").arg(pane.host)
            // An account made with Google has no password: its username is typed.
            readonly property bool noPassword: Account.user.hasPassword === false
            message: (Account.localOnly ? qsTr("This permanently deletes your account and cloud library. Your local library stays on this device.")
                                        : qsTr("This permanently deletes your account and library.")) + "\n" + (noPassword ? qsTr("Username") : qsTr("Password"))
            asksText: true
            secret: !noPassword
            placeholder: noPassword ? qsTr("Username") : qsTr("Password")
            onOpened: value = ""
            confirmText: qsTr("Delete account")
            destructive: true
            onConfirmed: {
                pane.deleting = Account.request("DELETE", "/api/auth/account", noPassword ? { confirm: value } : { password: value })
                value = ""
                pane.deleting.finished.connect(() => {
                    pane.deleting = null
                    Account.signOut(false)
                    Router.toast(qsTr("Your account is deleted."), "success")
                })
                pane.deleting.failed.connect((error) => { pane.deleting = null; Router.toast(error, "error") })
            }
        }
    }

    // Signing out takes the account's library, progress and lists off this
    // device (they stay in the account), after a last sync so nothing
    // unsent is lost; or keeps them here.
    Loader {
        id: signOutConfirm
        active: false
        sourceComponent: ConfirmDialog {
            Component.onCompleted: open()
            onClosed: Qt.callLater(() => signOutConfirm.active = false)
            heading: qsTr("Sign out of ") + pane.host + "?"
            message: Account.localOnly ? qsTr("Your local library stays on this device. Nothing will be synced.") : optionOn ? qsTr("Your library, reading progress and lists stay on this device and stop syncing. Signing in to another account later asks what to do with them.")
                              : qsTr("Your library, reading progress and lists stay in your account and leave this device. Anything not synced yet is sent first.")
            option: Account.localOnly ? "" : qsTr("Keep them on this device")
            onOpened: optionOn = false
            confirmText: qsTr("Sign out")
            destructive: true
            onConfirmed: {
                if (Account.localOnly || optionOn) { Account.signOut(true); return }
                pane.lastSync(Account.syncing)
            }
        }
    }
    // A sync already running may have started before the latest changes:
    // it ends first, then one more sends everything.
    function lastSync(again) {
        signingOut = Account.sync()
        signingOut.finished.connect(() => {
            if (again) { pane.lastSync(false); return }
            pane.signingOut = null
            Account.signOut(false)
        })
        signingOut.failed.connect((error) => { pane.signingOut = null; pane.unsentError = error; unsentConfirm.active = true })
    }
    property var signingOut: null
    property string unsentError: ""
    Loader {
        id: unsentConfirm
        active: false
        sourceComponent: ConfirmDialog {
            Component.onCompleted: open()
            onClosed: Qt.callLater(() => unsentConfirm.active = false)
            heading: qsTr("Some changes have not reached your account")
            message: pane.unsentError + "\n\n" + qsTr("Signing out now removes them from this device too.")
            confirmText: qsTr("Sign out anyway")
            destructive: true
            onConfirmed: Account.signOut(false)
        }
    }

}
