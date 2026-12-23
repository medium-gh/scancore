import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Sign in, create an account or recover a forgotten password on the
// scancore.onl account (or the site set in Settings → Sync). Used by the
// welcome flow and Settings. Every step stays in place: the parts that come
// and go ease their height and fade (Reveal), so the form never jumps.
// Emits done() after a successful sign in or sign up.
Column {
    id: form
    // "signin" | "signup" | "forgot" | "sent" | "newpass" | "done", and
    // "verify" (sign-up's emailed code) | "browser" (Continue with Google)
    // | "code" (two-step sign-in: the password was right)
    property string mode: "signin"
    property var task: null
    property string error: ""
    readonly property bool busy: task !== null && task.loading
    readonly property bool account: mode === "signin" || mode === "signup"
    readonly property bool recovering: !account
    // The one-time token a correct reset code was swapped for.
    property string resetToken: ""
    // Two-step sign-in: {id, method: "app"|"email", to, sent}, and whether a
    // recovery code is typed instead.
    property var twoStep: ({})
    property bool useRecovery: false
    property bool codeWrong: false
    // The password being chosen: a new account's, or the reset one.
    readonly property string chosen: mode === "newpass" ? newPassword.text : password.text
    readonly property var checks: Account.passwordChecks(chosen)
    readonly property int passed: checks.filter(c => c.passed).length
    readonly property bool passwordOk: passed === checks.length
    // 0 empty, 1 weak, 2 medium, 3 strong (as on the website).
    readonly property int score: chosen.length === 0 ? 0 : passed <= 2 ? 1 : passed < checks.length ? 2 : 3
    readonly property color scoreColor: score === 1 ? Theme.danger : score === 2 ? Theme.warning : Theme.success
    readonly property bool emailOk: /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email.text.trim())
    readonly property string siteName: String(Account.site).replace(/^https?:\/\//, "").replace(/\/+$/, "")
    // The site's sign-up rules (an access code on scancore.onl, or closed)
    // and whether it resets forgotten passwords by email.
    property var signupRules: ({ open: true, accessCode: false, codeLength: 6, help: "", recovery: !Account.customSite,
                                 emailCode: false, google: false })
    // Continue with Google: the four letters the browser page shows too,
    // and that page, to open it again.
    property string browserCode: ""
    property string browserUrl: ""
    property bool browserOpened: false
    function launchBrowser() {
        browserOpened = App.openBrowser(browserUrl)
    }
    property var rulesTask: null
    readonly property bool recovery: signupRules.recovery === true
    readonly property bool needsCode: mode === "signup" && signupRules.accessCode === true
    readonly property bool signupClosed: mode === "signup" && signupRules.open === false
    readonly property bool canSubmit: mode === "done" ? true
        : mode === "sent" ? !busy && resetCode.complete
        : mode === "verify" ? !busy && signupCode.complete
        : mode === "browser" ? false
        : mode === "code" ? !busy && (useRecovery ? spareCode.text.replace(/[^A-Za-z0-9]/g, "").length === 10 : stepCode.complete)
        : mode === "newpass" ? !busy && passwordOk && resetToken.length > 0
        : !busy && emailOk && (mode === "forgot" ? recovery
        : mode === "signin" ? password.text.length > 0
        : !signupClosed && passwordOk && username.text.trim().length >= 3 && !Account.usernameProblem(username.text)
          && (!needsCode || code.complete))
    // Seconds before "Send again" works after a reset email.
    property int cooldown: 0
    // Its own Continue with Google (the welcome has one before the form).
    property bool offerGoogle: true
    signal done()

    function loadRules() {
        rulesTask = Account.signupOptions()
    }
    Connections {
        target: form.rulesTask
        function onFinished(rules) { form.signupRules = rules }
    }
    function go(next) {
        mode = next
        error = ""
        stepIn.restart()
    }
    Component.onCompleted: loadRules()
    onModeChanged: if (mode === "signup") loadRules()
    Connections {
        target: Account
        // The site can change in Settings → Sync while the form is open.
        function onChanged() { if (!Account.signedIn) form.loadRules() }
    }
    Timer {
        running: form.cooldown > 0
        interval: 1000
        repeat: true
        onTriggered: form.cooldown -= 1
    }

    spacing: 0
    width: 380

    function sendReset() {
        error = ""
        task = Account.requestPasswordReset(email.text)
        task.finished.connect(() => {
            form.cooldown = 30
            form.codeWrong = false
            resetCode.clear()
            if (form.mode !== "sent") form.go("sent")
            resetCode.focusInput()
        })
        task.failed.connect((message) => form.error = message)
    }

    // The code from the email, typed here: swapped for a one-time token,
    // then the same new-password step the emailed link opens on the site.
    function checkCode(code) {
        if (busy) return
        error = ""
        codeWrong = false
        task = Account.exchangeResetCode(email.text, code)
        task.finished.connect((token) => {
            form.resetToken = token
            form.go("newpass")
            newPassword.focusInput()
        })
        task.failed.connect((message) => {
            form.error = message
            form.codeWrong = true
            resetCode.clear()
            resetCode.focusInput()
        })
    }

    function saveNewPassword() {
        error = ""
        task = Account.completePasswordReset(resetToken, newPassword.text)
        task.finished.connect(() => {
            form.resetToken = ""
            newPassword.text = ""
            password.text = ""
            form.go("done")
        })
        task.failed.connect((message) => {
            // A spent or expired reset: start again from the email step.
            if (/invalid or expired/i.test(message)) {
                form.resetToken = ""
                form.go("forgot")
                form.error = qsTr("That reset has expired. Ask for a new email.")
            } else {
                form.error = message
            }
        })
    }

    // Sign-up on a site that proves addresses: a code to the email first,
    // and the account is made with it (finishSignup).
    function sendSignupCode() {
        error = ""
        task = Account.sendSignupCode(email.text, username.text)
        task.finished.connect(() => {
            form.cooldown = 30
            form.codeWrong = false
            signupCode.clear()
            if (form.mode !== "verify") form.go("verify")
            signupCode.focusInput()
        })
        task.failed.connect((message) => form.error = message)
    }

    function finishSignup(emailCode) {
        if (busy) return
        error = ""
        codeWrong = false
        task = Account.signUp(email.text, username.text, password.text, needsCode || code.text.length > 0 ? code.text : "", emailCode)
        task.finished.connect(() => {
            password.text = ""
            form.done()
        })
        task.failed.connect((message) => {
            form.error = message
            // A wrong code is typed again here; anything else (a username
            // taken meanwhile) goes back to the form.
            if (/code/i.test(message)) {
                form.codeWrong = true
                signupCode.clear()
                signupCode.focusInput()
            } else {
                form.go("signup")
                form.error = message
            }
        })
    }

    // Continue with Google: the site's page opens in the browser, and the
    // app waits here until it's done there.
    function continueInBrowser() {
        if (busy) return
        const back = mode
        error = ""
        browserCode = ""
        browserUrl = ""
        browserOpened = false
        if (!App.tv) go("browser")
        task = Account.signInWithBrowser()
        task.progressed.connect((partial) => {
            if (!partial || !partial.url) return
            form.browserCode = partial.code
            form.browserUrl = partial.url
            form.go("browser")
            if (App.tv) {
                phone.image = partial.qr || ""
                phone.open()
            } else form.launchBrowser()
        })
        task.finished.connect(() => form.done())
        task.failed.connect((message) => {
            if (phone.visible) phone.close()
            if (form.mode === "browser") form.go(back)
            if (App.tv && google.visible) Qt.callLater(() => google.forceActiveFocus())
            if (message !== "Cancelled") form.error = message
        })
    }

    // Two-step sign-in: the code after the password.
    function askCode(step) {
        password.text = ""
        twoStep = step
        useRecovery = false
        codeWrong = false
        cooldown = step.method === "email" && step.sent ? 30 : 0
        stepCode.clear()
        spareCode.text = ""
        go("code")
        if (step.method === "email" && !step.sent) error = qsTr("The email couldn't be sent. Send it again.")
        stepCode.focusInput()
    }
    function finishCode(code) {
        if (busy) return
        error = ""
        codeWrong = false
        const sent = Account.finishSignIn(twoStep.id, code)
        task = sent
        sent.finished.connect(() => form.done())
        sent.failed.connect((message) => {
            // Too long or too many tries: from the password again.
            if (sent.status === 410) form.go("signin")
            else if (sent.status === 422) {
                form.codeWrong = true
                if (!form.useRecovery) { stepCode.clear(); stepCode.focusInput() }
            }
            form.error = message
        })
    }
    function resendCode() {
        error = ""
        const sent = Account.resendSignInCode(twoStep.id)
        task = sent
        sent.finished.connect((r) => {
            form.cooldown = r.wait || 30
            form.codeWrong = false
            stepCode.clear()
            stepCode.focusInput()
        })
        sent.failed.connect((message) => {
            if (sent.status === 410) form.go("signin")
            form.error = message
        })
    }

    function submit() {
        if (!canSubmit) return
        if (mode === "code") return finishCode(useRecovery ? spareCode.text.replace(/[^A-Za-z0-9]/g, "").toUpperCase() : stepCode.text)
        if (mode === "done") return go("signin")
        if (mode === "sent") return checkCode(resetCode.text)
        if (mode === "verify") return finishSignup(signupCode.text)
        if (mode === "newpass") return saveNewPassword()
        if (mode === "forgot") return sendReset()
        if (mode === "signup" && signupRules.emailCode === true) return sendSignupCode()
        error = ""
        const started = mode === "signin" ? Account.signIn(email.text, password.text)
                                          : Account.signUp(email.text, username.text, password.text, needsCode ? code.text : "")
        task = started
        task.finished.connect((r) => {
            if (r && r.twoStep) { form.askCode(r.twoStep); return }
            password.text = ""
            form.done()
        })
        task.failed.connect((message) => {
            // Emailed codes were switched on since the rules were read: the
            // code goes out now and the form asks for it.
            if (started.status === 428 && form.mode === "signup") {
                form.signupRules = Object.assign({}, form.signupRules, { emailCode: true })
                form.task = null
                form.sendSignupCode()
                return
            }
            form.error = message
        })
    }

    // A quiet note with an info mark.
    component Note: Rectangle {
        property alias text: noteText.text
        width: parent ? parent.width : 380
        height: noteText.implicitHeight + 22
        radius: Theme.radiusMd
        color: Theme.surface2
        border.width: 1
        border.color: Theme.border
        Icon {
            x: 12
            y: 12
            name: "info"
            size: 15
            color: Theme.textMuted
        }
        Text {
            id: noteText
            x: 36
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 48
            wrapMode: Text.Wrap
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
    }

    // A new step slides up into place.
    ParallelAnimation {
        id: stepIn
        NumberAnimation { target: form; property: "opacity"; from: 0.25; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        NumberAnimation { target: stepShift; property: "y"; from: 8; to: 0; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
    }
    transform: Translate { id: stepShift }

    // ------------------------------------------------------------ recovery header

    Reveal {
        open: form.recovering && !(App.tv && form.mode === "browser")
        Column {
            width: parent.width
            spacing: 10
            Rectangle {
                width: 44
                height: 44
                radius: Theme.radiusLg
                border.width: 1
                color: form.mode === "done" ? Theme.alpha(Theme.success, 0.12) : Theme.surface2
                border.color: form.mode === "done" ? Theme.alpha(Theme.success, 0.3) : Theme.border
                Icon {
                    anchors.centerIn: parent
                    name: form.mode === "sent" || form.mode === "verify" ? "mail" : form.mode === "done" ? "circle-check"
                        : form.mode === "browser" ? "external-link"
                        : form.mode === "code" && !form.useRecovery ? (form.twoStep.method === "email" ? "mail" : "smartphone") : "key-round"
                    size: 20
                    color: form.mode === "done" ? Theme.success : Theme.text
                }
            }
            Text {
                width: parent.width
                topPadding: 4
                text: form.mode === "sent" || form.mode === "verify" ? qsTr("Check your email")
                    : form.mode === "browser" ? qsTr("Finish in your browser")
                    : form.mode === "code" ? (form.useRecovery ? qsTr("Use a recovery code") : qsTr("Enter your code"))
                    : form.mode === "newpass" ? qsTr("Choose a new password")
                    : form.mode === "done" ? qsTr("Password updated") : qsTr("Reset your password")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textXl
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                text: form.mode === "sent"
                    ? qsTr("Check %1 for a 6-digit code.")
                        .arg("<b>" + email.text.trim().replace(/&/g, "&amp;").replace(/</g, "&lt;") + "</b>")
                    : form.mode === "verify"
                    ? qsTr("We sent a 6-digit code to %1. Enter it to create your account.")
                        .arg("<b>" + email.text.trim().replace(/&/g, "&amp;").replace(/</g, "&lt;") + "</b>")
                    : form.mode === "browser"
                    ? (!form.browserUrl ? qsTr("Starting sign-in…")
                       : !form.browserOpened ? qsTr("Couldn’t open the browser. Copy the link and open it in your browser.")
                       : qsTr("Continue only if the letters match."))
                    : form.mode === "code"
                    ? (form.useRecovery ? qsTr("One of the ten you saved. Each works once.")
                       : form.twoStep.method === "email" ? qsTr("Check %1 for a 6-digit code.").arg("<b>" + String(form.twoStep.to || "").replace(/&/g, "&amp;").replace(/</g, "&lt;") + "</b>")
                       : qsTr("Your authenticator app shows it."))
                    : form.mode === "newpass" ? qsTr("Use at least 8 characters. Every device signs out once it's saved.")
                    : form.mode === "done" ? qsTr("Your new password is set, and every device was signed out. Sign in with it now.")
                    : qsTr("We'll email you a code.")
                textFormat: Text.StyledText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                lineHeight: 1.2
                wrapMode: Text.Wrap
            }
        }
    }

    // ------------------------------------------------------------ account

    Reveal {
        open: form.account
        Segmented {
            options: [{ value: "signin", label: qsTr("Sign in") }, { value: "signup", label: qsTr("Create account") }]
            value: form.mode
            onPicked: (v) => {
                form.mode = v
                form.error = ""
            }
        }
    }

    // Continue with Google, when the site offers it.
    Reveal {
        open: form.offerGoogle && form.account && form.signupRules.google === true
        gap: 18
        Column {
            width: parent.width
            spacing: 14
            ScButton {
                id: google
                width: parent.width
                implicitHeight: 44
                variant: "secondary"
                iconName: "external-link"
                iconAfter: true
                text: qsTr("Continue with Google")
                enabled: !form.busy
                onClicked: form.continueInBrowser()
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: qsTr("or with email")
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs + 1
            }
        }
    }

    Reveal {
        open: form.account || form.mode === "forgot"
        gap: 18
        FormField {
            id: email
            label: qsTr("Email")
            placeholder: "you@example.com"
            inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase
            problem: text.length > 3 && !form.emailOk ? qsTr("Enter a valid email address") : ""
            onAccepted: form.mode === "forgot" ? form.submit()
                : form.mode === "signup" ? username.focusInput() : password.focusInput()
        }
    }

    Reveal {
        open: form.mode === "signup"
        gap: 16
        FormField {
            id: username
            label: qsTr("Username")
            placeholder: qsTr("Shown on comments and reviews")
            inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
            problem: Account.usernameProblem(text)
            hint: qsTr("3–32 letters, numbers or underscores")
            onAccepted: password.focusInput()
        }
    }

    Reveal {
        open: form.account
        gap: 16
        FormField {
            id: password
            label: qsTr("Password")
            // The reset step; on a sync server without email it says who to ask.
            action: form.mode === "signin" ? qsTr("Forgot password?") : ""
            onActionClicked: form.go("forgot")
            placeholder: form.mode === "signin" ? qsTr("Your password") : qsTr("At least 8 characters")
            echoMode: TextInput.Password
            onAccepted: form.needsCode && !code.complete ? code.focusInput() : form.submit()
        }
    }

    Reveal {
        open: form.mode === "sent"
        gap: 20
        Column {
            width: parent.width
            spacing: 8
            Text {
                text: qsTr("Code from the email")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
            }
            CodeBoxes {
                id: resetCode
                digits: true
                invalid: form.codeWrong
                label: qsTr("6-digit code from the email")
                enabled: !form.busy
                onTextChanged: if (text.length > 0) form.codeWrong = false
                onCompleted: (code) => form.checkCode(code)
                onAccepted: form.submit()
            }
        }
    }

    // Sign-up's code from the email.
    Reveal {
        open: form.mode === "verify"
        gap: 20
        Column {
            width: parent.width
            spacing: 8
            Text {
                text: qsTr("Code from the email")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
            }
            CodeBoxes {
                id: signupCode
                digits: true
                invalid: form.codeWrong
                label: qsTr("6-digit code from the email")
                enabled: !form.busy
                onTextChanged: if (text.length > 0) form.codeWrong = false
                onCompleted: (code) => form.finishSignup(code)
                onAccepted: form.submit()
            }
        }
    }

    // Two-step sign-in's code, or a recovery code.
    Reveal {
        open: form.mode === "code"
        gap: 20
        CodeBoxes {
            id: stepCode
            visible: !form.useRecovery
            digits: true
            invalid: form.codeWrong
            label: qsTr("6-digit code")
            enabled: !form.busy
            onTextChanged: if (text.length > 0) form.codeWrong = false
            onCompleted: (code) => form.finishCode(code)
            onAccepted: form.submit()
        }
        FormField {
            id: spareCode
            visible: form.useRecovery
            label: qsTr("Recovery code")
            placeholder: "ABCDE-23456"
            inputMethodHints: Qt.ImhPreferUppercase | Qt.ImhNoPredictiveText
            onAccepted: form.submit()
        }
    }

    Popup {
        id: phone
        enter: Motion.popIn
        exit: Motion.popOut
        property string image: ""
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        focus: true
        width: Math.min(600, (parent?.width || 640) - 40)
        padding: 20
        onOpened: cancelPhone.forceActiveFocus()
        onClosed: {
            if (form.mode === "browser" && form.busy) form.task.cancel()
            image = ""
        }
        background: Rectangle { color: Theme.surface; radius: Theme.radiusLg }
        contentItem: Column {
            spacing: 12
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Scan, match the letters and sign in on your phone.")
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
            }
            Image {
                anchors.horizontalCenter: parent.horizontalCenter
                source: phone.image
                cache: false
                smooth: false
                visible: source != ""
                width: Math.min(315, Math.floor(((phone.parent?.height || 540) - 230) / 45) * 45)
                height: width
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: form.browserCode
                color: Theme.text
                font.pixelSize: 28
                font.letterSpacing: 8
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WrapAnywhere
                textFormat: Text.PlainText
                text: form.browserUrl
                color: Theme.textMuted
                font.pixelSize: Theme.textSm
            }
            ScButton {
                id: cancelPhone
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Cancel")
                onClicked: phone.close()
            }
        }
    }

    // Waiting for the browser: its letters, and a way out.
    Reveal {
        open: !App.tv && form.mode === "browser"
        gap: 18
        Column {
            width: parent.width
            spacing: 16
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: form.browserCode
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: 30
                font.weight: Font.DemiBold
                font.letterSpacing: 10
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 8
                Spinner { size: 16; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: form.browserUrl ? qsTr("Waiting for sign-in…") : qsTr("Connecting…")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
            }
            Flow {
                width: parent.width
                spacing: 10
                ScButton {
                    variant: "secondary"
                    iconName: "external-link"
                    visible: !!form.browserUrl
                    text: qsTr("Open browser")
                    onClicked: form.launchBrowser()
                }
                ScButton {
                    visible: !!form.browserUrl
                    text: qsTr("Copy link")
                    onClicked: { App.copy(form.browserUrl); Router.toast(qsTr("Link copied"), "success") }
                }
                ScButton {
                    variant: "plain"
                    text: qsTr("Cancel")
                    onClicked: if (form.task) form.task.cancel()
                }
            }
        }
    }

    Reveal {
        open: form.mode === "newpass"
        gap: 18
        FormField {
            id: newPassword
            label: qsTr("New password")
            placeholder: qsTr("At least 8 characters")
            echoMode: TextInput.Password
            onAccepted: form.submit()
        }
    }

    // Strength of a new password, and what is still missing.
    Reveal {
        open: (form.mode === "signup" && password.text.length > 0) || form.mode === "newpass"
        gap: 12
        Column {
            width: parent.width
            spacing: 10
            Item {
                width: parent.width
                height: strengthLabel.implicitHeight
                Row {
                    id: bars
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - strengthLabel.implicitWidth - 12
                    spacing: 4
                    Repeater {
                        model: 3
                        Rectangle {
                            required property int index
                            width: (bars.width - 8) / 3
                            height: 4
                            radius: 2
                            color: index < form.score ? form.scoreColor : Theme.border
                            Behavior on color { ColorAnimation { duration: Motion.normal } }
                        }
                    }
                }
                Text {
                    id: strengthLabel
                    anchors.right: parent.right
                    text: form.score === 0 ? "" : form.score === 1 ? qsTr("Weak") : form.score === 2 ? qsTr("Medium") : qsTr("Strong")
                    color: form.scoreColor
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs + 1
                    font.weight: Font.DemiBold
                    Behavior on color { ColorAnimation { duration: Motion.normal } }
                }
            }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: form.checks
                    Row {
                        required property var modelData
                        width: (parent.width - 6) / 2
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "check"
                            size: 12
                            color: modelData.passed ? Theme.success : Theme.textFaint
                            opacity: modelData.passed ? 1 : 0.5
                            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 18
                            elide: Text.ElideRight
                            text: modelData.label
                            color: modelData.passed ? Theme.text : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs + 1
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }
                    }
                }
            }
            Row {
                width: parent.width
                spacing: 6
                Icon {
                    name: "shield-check"
                    size: 13
                    color: Theme.textFaint
                }
                Text {
                    width: parent.width - 19
                    wrapMode: Text.Wrap
                    text: qsTr("Breached passwords are refused.")
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
            }
        }
    }

    Reveal {
        open: form.needsCode
        gap: 16
        Column {
            width: parent.width
            spacing: 6
            Text {
                text: qsTr("Access code")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
            }
            CodeBoxes {
                id: code
                length: form.signupRules.codeLength || 6
                enabled: !form.busy
                onAccepted: form.submit()
            }
            Text {
                width: parent.width
                // scancore.onl's usual line is shown in the app's language.
                readonly property string standard: "Contact logesh@mediumdev.com for access"
                text: form.signupRules.help && form.signupRules.help !== standard ? form.signupRules.help
                                                                                  : qsTr("Contact logesh@mediumdev.com for access")
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs + 1
                elide: Text.ElideRight
            }
        }
    }

    Reveal {
        open: form.signupClosed
        gap: 16
        Note { text: qsTr("This server is not taking new accounts.") }
    }

    Reveal {
        open: form.mode === "forgot" && !form.recovery
        gap: 16
        Note { text: qsTr("%1 doesn't send password emails. Ask whoever runs it to reset your password.").arg(form.siteName) }
    }

    // ------------------------------------------------------------ result

    Reveal {
        open: form.error.length > 0
        gap: 16
        Rectangle {
            width: parent.width
            height: errorRow.implicitHeight + 22
            radius: Theme.radiusMd
            color: Theme.alpha(Theme.danger, 0.1)
            border.width: 1
            border.color: Theme.alpha(Theme.danger, 0.3)
            Row {
                id: errorRow
                x: 12
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 24
                spacing: 9
                Icon {
                    name: "circle-alert"
                    size: 16
                    color: Theme.danger
                }
                Text {
                    id: errorText
                    width: parent.width - 25
                    color: Theme.danger
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    wrapMode: Text.Wrap
                }
            }
        }
    }
    // Keeps the last message while its box fades out.
    onErrorChanged: if (error) errorText.text = error

    Reveal {
        open: form.mode !== "browser"
        gap: 20
        ScButton {
            width: parent.width
            implicitHeight: 44
            variant: "primary"
            iconName: "arrow-right"
            iconAfter: true
            text: ({ forgot: qsTr("Send code"), sent: qsTr("Continue"), newpass: qsTr("Save new password"),
                     done: qsTr("Sign in"), signin: qsTr("Sign in"), code: qsTr("Sign in"), verify: qsTr("Create account"),
                     signup: form.signupRules.emailCode === true ? qsTr("Continue") : qsTr("Create account"),
                     browser: "" })[form.mode]
            loading: form.busy
            enabled: form.canSubmit
            onClicked: form.submit()
        }
    }

    // ------------------------------------------------------------ email sent

    Reveal {
        open: form.mode === "sent" || form.mode === "verify"
        gap: 16
        Column {
            width: parent.width
            spacing: 12
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: form.mode === "verify"
                    ? qsTr("The code expires in 15 minutes. Nothing there? Look in spam, or send it again.")
                    : qsTr("Expires in 30 minutes. Check spam.")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
            Flow {
                width: parent.width
                spacing: 10
                ScButton {
                    variant: "secondary"
                    iconName: "send"
                    loading: form.busy && form.resetToken === "" && !resetCode.complete && !signupCode.complete
                    enabled: !form.busy && form.cooldown === 0
                    text: form.cooldown > 0 ? qsTr("Send again in %1 s").arg(form.cooldown) : qsTr("Send a new code")
                    onClicked: form.mode === "verify" ? form.sendSignupCode() : form.sendReset()
                }
                ScButton {
                    variant: "plain"
                    text: qsTr("Use a different email")
                    onClicked: form.go(form.mode === "verify" ? "signup" : "forgot")
                }
            }
        }
    }

    Reveal {
        open: form.mode === "code"
        gap: 16
        Flow {
            width: parent.width
            spacing: 10
            ScButton {
                visible: form.twoStep.method === "email" && !form.useRecovery
                variant: "secondary"
                iconName: "send"
                enabled: !form.busy && form.cooldown === 0
                text: form.cooldown > 0 ? qsTr("Send again in %1 s").arg(form.cooldown) : qsTr("Send a new code")
                onClicked: form.resendCode()
            }
            ScButton {
                variant: "plain"
                text: form.useRecovery ? qsTr("Use a code instead") : qsTr("Use a recovery code")
                onClicked: {
                    form.useRecovery = !form.useRecovery
                    form.codeWrong = false
                    form.error = ""
                    if (form.useRecovery) spareCode.focusInput()
                    else stepCode.focusInput()
                }
            }
        }
    }

    Reveal {
        open: form.mode === "forgot" || form.mode === "sent" || form.mode === "verify" || form.mode === "code"
        gap: 14
        ScButton {
            variant: "plain"
            compact: true
            iconName: "arrow-left"
            text: qsTr("Back to sign in")
            onClicked: form.go("signin")
        }
    }

    Reveal {
        open: form.account
        gap: 16
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: (Account.customSite ? qsTr("Your account lives on %1.").arg(form.siteName) : qsTr("Your account lives on scancore.onl."))
                + " " + qsTr("Your password is sent only there and is never stored by this app.")
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textXs + 1
        }
    }
}
