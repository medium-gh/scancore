import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Two-step sign-in, turned on and off: a code after the password (or
// Google) at sign-in, from an authenticator app or by email. The site keeps
// all of it; every change here takes the password, then a code.
SheetDialog {
    id: sheet
    // What the site says: {method, paused, email, emailAvailable, appReady,
    // recoveryLeft, hasPassword}.
    property var status: ({})
    // "app" and "email" turn it on that way; "off"; "codes": new recovery codes.
    property string kind: ""
    // "start", "password", "code", "saved"
    property string step: "start"
    property var key: ({})
    property var codes: []
    property bool recovery: false
    property bool wrong: false
    property string problem: ""
    property int wait: 0
    property var task: null
    property var after: null
    readonly property bool busy: task !== null && task.loading
    readonly property bool turningOn: kind === "app" || kind === "email"
    // Codes come by email: for this account, or for what is being turned on.
    readonly property bool byEmail: kind === "email" || (!turningOn && status.method === "email" && !status.paused)
    readonly property bool complete: recovery ? spare.text.replace(/[^A-Za-z0-9]/g, "").length === 10 : code.complete
    signal changed(var status)

    heading: step === "saved" ? qsTr("Save your recovery codes")
        : ({ app: qsTr("Authenticator app"), email: qsTr("Codes by email"), off: qsTr("Turn off two-step sign-in"),
             codes: qsTr("New recovery codes") })[kind] || qsTr("Two-step sign-in")
    gap: 0
    panelWidth: 440

    function ask(body, then) {
        if (busy) return
        problem = ""
        wrong = false
        after = then
        task = Account.request("POST", "/api/auth/two-step", password.text ? Object.assign({ password: password.text }, body) : body)
    }
    Connections {
        target: sheet.task
        function onFinished(r) {
            if (r.status) { sheet.status = r.status; sheet.changed(r.status) }
            if (sheet.after) sheet.after(r)
        }
        function onFailed(message) {
            sheet.problem = message
            if (sheet.task.status !== 422) return
            if (sheet.step === "code") {
                sheet.wrong = true
                if (!sheet.recovery) { code.clear(); code.focusInput() }
            } else password.focusInput()
        }
    }
    Timer { running: sheet.wait > 0; interval: 1000; repeat: true; onTriggered: sheet.wait -= 1 }

    function begin(what) {
        kind = what
        recovery = false
        problem = ""
        if (status.hasPassword === false) { next(); return }
        step = "password"
        password.focusInput()
    }
    // The password is typed: what the code is asked with.
    function next() {
        if (kind === "app") ask({ action: "start" }, r => { sheet.key = r; sheet.toCode() })
        else if (byEmail) send()
        else if (kind === "off" && status.paused) finish("")
        else toCode()
    }
    function send() { ask({ action: "send" }, r => { sheet.wait = r.wait || 30; sheet.toCode() }) }
    function toCode() {
        step = "code"
        code.clear()
        // (An app's key is read first: no keyboard over it on a phone.)
        if (!(Theme.touch && kind === "app" && !key.ready)) code.focusInput()
    }
    function finish(typed) {
        const on = turningOn
        ask(on ? { action: "confirm", method: kind, code: typed } : { action: kind, code: typed }, r => {
            if (r.recoveryCodes) { sheet.codes = Array.from(r.recoveryCodes); sheet.step = "saved"; return }
            Router.toast(on ? qsTr("Two-step sign-in is on") : qsTr("Two-step sign-in is off"), "success")
            sheet.close()
        })
    }
    function submit() {
        if (step === "password") { if (password.text) next() }
        else if (step === "code" && complete) finish(recovery ? spare.text.replace(/[^A-Za-z0-9]/g, "").toUpperCase() : code.text)
    }

    component Words: Text {
        width: parent ? parent.width : 300
        wrapMode: Text.Wrap
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        lineHeight: 1.15
    }

    Reveal {
        open: sheet.step === "start"
        Words {
            bottomPadding: 10
            text: sheet.status.method ? (sheet.status.paused ? qsTr("On, but this server sends no codes by email now.")
                                        : sheet.status.method === "email" ? qsTr("On. Codes go to %1.").arg(sheet.status.email)
                                                                          : qsTr("On, with your authenticator app."))
                                      : qsTr("Signing in asks for a code too.")
        }
        SheetRow {
            visible: !sheet.status.method
            iconName: "smartphone"
            text: qsTr("Authenticator app")
            onClicked: sheet.begin("app")
        }
        SheetRow {
            visible: !sheet.status.method && sheet.status.emailAvailable === true
            iconName: "mail"
            text: qsTr("Codes by email")
            onClicked: sheet.begin("email")
        }
        SheetRow {
            visible: !!sheet.status.method && !sheet.status.paused
            iconName: "key-round"
            text: qsTr("New recovery codes")
            value: qsTr("%1 left").arg(sheet.status.recoveryLeft || 0)
            onClicked: sheet.begin("codes")
        }
        SheetRow {
            visible: !!sheet.status.method
            iconName: "shield"
            text: qsTr("Turn off")
            danger: true
            onClicked: sheet.begin("off")
        }
    }

    Reveal {
        open: sheet.step === "password"
        FormField {
            id: password
            label: qsTr("Password")
            placeholder: qsTr("Your password")
            echoMode: TextInput.Password
            onAccepted: sheet.submit()
        }
    }

    // The app's key: to scan from another screen, or to open and copy here.
    Reveal {
        open: sheet.step === "code" && sheet.kind === "app" && sheet.key.ready !== true
        Column {
            width: parent.width
            spacing: 14
            bottomPadding: 20
            Row {
                width: parent.width
                spacing: 18
                Rectangle {
                    id: picture
                    visible: !App.mobile || !Theme.compact
                    width: 172
                    height: 172
                    radius: Theme.radiusMd
                    color: "white"
                    Image {
                        anchors.fill: parent
                        anchors.margins: 6
                        smooth: false
                        fillMode: Image.PreserveAspectFit
                        source: picture.visible && sheet.key.uri ? Account.qr(sheet.key.uri) : ""
                    }
                }
                Column {
                    width: parent.width - (picture.visible ? picture.width + 18 : 0)
                    spacing: 10
                    Words { text: picture.visible ? qsTr("Scan it with your app, or add this key:") : qsTr("Add SCANCORE to your app, or paste this key:") }
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: String(sheet.key.secret || "").replace(/(.{4})(?=.)/g, "$1 ")
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.textMd
                        lineHeight: 1.2
                    }
                    Flow {
                        width: parent.width
                        spacing: 8
                        topPadding: 2
                        ScButton {
                            visible: App.mobile
                            variant: "primary"
                            text: qsTr("Open authenticator")
                            onClicked: if (!App.openAuthenticator(sheet.key.uri)) Router.toast(qsTr("No authenticator app here. Copy the key instead."), "error")
                        }
                        ScButton {
                            text: qsTr("Copy key")
                            iconName: "copy"
                            onClicked: { App.copy(sheet.key.secret); Router.toast(qsTr("Copied"), "success") }
                        }
                    }
                }
            }
        }
    }

    Reveal {
        open: sheet.step === "code"
        Column {
            width: parent.width
            spacing: 14
            Words {
                text: sheet.recovery ? qsTr("One of the ten you saved. Each works once.")
                    : sheet.byEmail ? qsTr("Enter the code we sent to %1.").arg(sheet.status.email)
                    : sheet.kind === "app" && sheet.key.ready !== true ? qsTr("Then enter the code it shows.")
                    : qsTr("Enter the code your authenticator app shows.")
            }
            CodeBoxes {
                id: code
                visible: !sheet.recovery
                digits: true
                invalid: sheet.wrong
                label: qsTr("6-digit code")
                enabled: !sheet.busy
                onTextChanged: if (text.length > 0) sheet.wrong = false
                onCompleted: typed => sheet.finish(typed)
                onAccepted: sheet.submit()
            }
            FormField {
                id: spare
                visible: sheet.recovery
                label: qsTr("Recovery code")
                placeholder: "ABCDE-23456"
                inputMethodHints: Qt.ImhPreferUppercase | Qt.ImhNoPredictiveText
                onAccepted: sheet.submit()
            }
            Row {
                spacing: 8
                visible: children[0].visible || children[1].visible
                ScButton {
                    visible: sheet.byEmail && !sheet.recovery
                    variant: "ghost"
                    compact: true
                    enabled: !sheet.busy && sheet.wait === 0
                    text: sheet.wait > 0 ? qsTr("Send again in %1 s").arg(sheet.wait) : qsTr("Send a new code")
                    onClicked: sheet.send()
                }
                ScButton {
                    visible: !sheet.turningOn
                    variant: "ghost"
                    compact: true
                    text: sheet.recovery ? qsTr("Use a code instead") : qsTr("Use a recovery code")
                    onClicked: {
                        sheet.recovery = !sheet.recovery
                        sheet.wrong = false
                        sheet.problem = ""
                        if (sheet.recovery) spare.focusInput()
                        else code.focusInput()
                    }
                }
            }
        }
    }

    // Shown this once.
    Reveal {
        open: sheet.step === "saved"
        Column {
            width: parent.width
            spacing: 16
            Words { text: qsTr("One of these signs you in when you can't get a code. Each works once.") }
            Grid {
                columns: 2
                columnSpacing: 28
                rowSpacing: 8
                anchors.horizontalCenter: parent.horizontalCenter
                Repeater {
                    model: sheet.codes
                    Text {
                        required property string modelData
                        text: modelData
                        color: Theme.text
                        font.family: Theme.fontMono
                        font.pixelSize: Theme.textMd + 1
                    }
                }
            }
        }
    }

    Reveal {
        open: sheet.problem.length > 0
        gap: 14
        Text {
            width: parent.width
            // (The last one stays while it fades out.)
            property string last: ""
            readonly property string now: sheet.problem
            onNowChanged: if (now) last = now
            text: last
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            color: Theme.danger
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
    }

    actions: [
        ScButton {
            visible: sheet.step === "saved"
            text: qsTr("Copy")
            iconName: "copy"
            onClicked: { App.copy("SCANCORE\n" + sheet.codes.join("\n")); Router.toast(qsTr("Copied"), "success") }
        },
        ScButton {
            visible: sheet.step !== "start"
            variant: sheet.kind === "off" && sheet.step === "code" ? "danger" : "primary"
            loading: sheet.busy
            enabled: !sheet.busy && (sheet.step === "saved" || (sheet.step === "password" ? password.text.length > 0 : sheet.complete))
            text: sheet.step === "saved" ? qsTr("Done") : sheet.step === "password" ? qsTr("Continue")
                : sheet.kind === "off" ? qsTr("Turn off") : sheet.kind === "codes" ? qsTr("Make new codes") : qsTr("Turn on")
            onClicked: sheet.step === "saved" ? sheet.close() : sheet.submit()
        }
    ]
}
