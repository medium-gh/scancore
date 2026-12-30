import QtQuick
import Scancore

// Settings → Account on the TV: signing in, who sees what, and the
// account's own settings as pages of the pane.
TvPage {
    id: page
    readonly property var user: Account.user
    readonly property bool signedIn: Account.signedIn
    readonly property string host: String(Account.site).replace(/^https?:\/\//, "").replace(/\/+$/, "")
    // The site's rules for new accounts, and whether it signs in through a
    // browser.
    property var rules: ({ open: true, accessCode: false, recovery: !Account.customSite, emailCode: false, google: false })
    property var methods: ({})
    property var blocked: []
    property var sessions: []
    property bool canDelete: false
    onOpened: reload()
    onSignedInChanged: { if (pane && pane.cat === "account") pane.closeAll(); reload() }
    function reload() {
        Account.signupOptions().finished.connect((r) => { page.rules = r; page.canDelete = !!r.accountDeletion })
        if (!Account.signedIn) return
        Account.request("GET", "/api/auth/profile")
        Account.request("GET", "/api/app/friends").finished.connect((r) => page.blocked = r.blocked || [])
        Account.request("GET", "/api/auth/identities").finished.connect((r) => page.methods = r)
        Account.request("GET", "/api/auth/sessions").finished.connect((r) => page.sessions = r.sessions || [])
    }
    readonly property var who: ({ everyone: qsTr("Everyone"), signed_in: qsTr("Signed in"), friends: qsTr("Friends"), only_me: qsTr("Only me"), nobody: qsTr("Nobody") })
    function seenBy(key, label, icon, choices) {
        return { kind: "choice", label: label, icon: icon, options: choices.map(k => ({ value: k, label: page.who[k] })), at: page.user[key] || choices[0],
                 set: (v) => { const body = {}; body[key] = v; page.send(Account.request("PATCH", "/api/auth/profile", body)) } }
    }

    groups: !signedIn ? [
        { rows: [
            { kind: "page", label: qsTr("Sign in with your phone"), icon: "smartphone", shown: page.rules.google === true, run: () => page.pane.tv?.push("tv/TvSignIn.qml", {}) },
            { kind: "page", label: qsTr("Sign in with email"), icon: "mail", run: () => page.pane.openPage(emailPage, { mode: "signin" }) },
            { kind: "page", label: qsTr("Create account"), icon: "user-plus", shown: page.rules.open !== false, run: () => page.pane.openPage(emailPage, { mode: "signup" }) }] }
    ] : [
        { rows: [
            { kind: "person", label: page.user.displayName || page.user.username || page.user.email || "", sub: page.user.username ? "@" + page.user.username : "",
              person: { name: page.user.displayName || page.user.username || "?", color: Theme.accents[page.user.bannerGradient]?.dark || "#6366f1" },
              run: () => Router.openProfile(page.user.username) },
            { kind: "page", label: qsTr("Edit profile"), icon: "pencil", run: () => page.pane.openPage(profilePage) }] },
        { label: qsTr("Who can see"), rows: [
            page.seenBy("profileVisibility", qsTr("Profile"), "user", ["everyone", "signed_in", "friends", "only_me"]),
            page.seenBy("activityVisibility", qsTr("Activity"), "activity", ["friends", "only_me"]),
            page.seenBy("libraryVisibility", qsTr("Library"), "library", ["friends", "only_me"]),
            page.seenBy("friendRequests", qsTr("Friend requests"), "user-plus", ["everyone", "nobody"]),
            { kind: "page", label: qsTr("Blocked people"), icon: "eye-off", value: page.blocked.length ? String(page.blocked.length) : "", run: () => page.pane.openPage(blockedPage) }] },
        { label: qsTr("Sign-in"), rows: [
            { kind: "info", label: qsTr("Email"), icon: "mail", value: page.user.email || "" },
            { kind: "page", label: page.user.hasPassword === false ? qsTr("Set a password") : qsTr("Change password"), icon: "key", run: () => page.pane.openPage(passwordPage) },
            { kind: "page", label: qsTr("Google"), icon: "link", shown: !!page.methods.googleAvailable, value: page.methods.google ? page.methods.google.email || qsTr("Linked") : qsTr("Not linked"),
              run: () => page.methods.google
                ? page.confirm(qsTr("Unlink Google?"), "", qsTr("Unlink"), () => page.send(Account.request("DELETE", "/api/auth/identities", {}), (r) => { page.methods = r; Router.toast(qsTr("Saved"), "success") }), qsTr("Keep"))
                : page.pane.link(qsTr("Google"), Account.site + "/settings") },
            { kind: "page", label: qsTr("Signed-in devices"), icon: "monitor", value: page.sessions.length ? String(page.sessions.length) : "", run: () => page.pane.openPage(sessionsPage) }] },
        { rows: [
            { kind: "page", label: qsTr("Plus"), icon: "sparkles", value: !page.user.plus ? qsTr("Free") : page.user.plusUntil ? qsTr("Until %1").arg(new Date(page.user.plusUntil).toLocaleDateString(Router.locale, Locale.ShortFormat)) : qsTr("On"),
              sub: page.user.plus ? "" : qsTranslate("PlusCard", "Support SCANCORE"),
              run: () => page.pane.link(qsTr("Plus"), Account.site + "/plus") },
            { kind: "action", label: page.signingOut ? qsTr("Signing out…") : qsTr("Sign out"), icon: "log-out", busy: !!page.signingOut, run: () => page.askSignOut() },
            { kind: "action", label: qsTr("Delete account"), icon: "trash", danger: true, shown: page.canDelete, run: () => page.pane.openPage(deletePage) }] }
    ]

    // ------------------------------------------------------------ sign out
    property var signingOut: null
    function askSignOut() {
        if (signingOut) return
        const local = Account.localOnly
        pane.ask({ title: qsTr("Sign out of %1?").arg(host),
                   text: local ? qsTr("Your local library stays on this device. Nothing will be synced.") : qsTr("Your library stays in your account and leaves this TV, unless you keep it here."),
                   options: [{ value: "out", label: qsTr("Sign out"), icon: "log-out", danger: true }]
                       .concat(local ? [] : [{ value: "keep", label: qsTr("Sign out, keep the library here"), danger: true }])
                       .concat([{ value: "stay", label: qsTr("Stay signed in") }]),
                   onPick: (v) => { if (v === "keep" || (v === "out" && local)) Account.signOut(true); else if (v === "out") page.lastSync(Account.syncing) } })
    }
    // Everything unsent goes out first. A sync already running may have
    // begun before the latest changes: one more after it.
    function lastSync(again) {
        signingOut = Account.sync()
        signingOut.finished.connect(() => {
            if (again) { page.lastSync(false); return }
            page.signingOut = null
            Account.signOut(false)
        })
        signingOut.failed.connect((e) => {
            page.signingOut = null
            page.confirm(qsTr("Some changes have not reached your account"), e + "\n\n" + qsTr("Signing out now removes them from this device too."),
                         qsTr("Sign out anyway"), () => Account.signOut(false), qsTr("Stay signed in"))
        })
    }

    // --------------------------------------------------- email and password
    Component {
        id: emailPage
        TvPage {
            id: mail
            property string mode: "signin"
            readonly property bool fresh: mode === "signup"
            title: fresh ? qsTr("Create account") : qsTr("Sign in")
            form: true
            property string email
            property string name
            property string password
            property string code
            // What was wrong, and with which field.
            property string wrong
            property string problem
            readonly property var rules: page.rules
            function say(field, text) { wrong = field; problem = text; const i = ["email", "name", "password", "code"].filter(k => (k !== "name" || fresh) && (k !== "code" || (fresh && rules.accessCode))).indexOf(field); if (i >= 0) pane.rows.go(i) }
            function field(key, label, icon, more) {
                return Object.assign({ kind: "text", label: label, icon: icon, value: mail[key], error: mail.wrong === key ? mail.problem : "",
                                       set: (t) => { mail[key] = key === "password" ? t : t.trim(); mail.wrong = "" } }, more || {})
            }
            groups: [{ rows: [
                mail.field("email", qsTr("Email"), "mail", { placeholder: "you@example.com", hints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase }),
                mail.field("name", qsTr("Username"), "user", { shown: mail.fresh, sub: qsTr("3–32 letters, numbers or underscores"), hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText }),
                mail.field("password", qsTr("Password"), "key", { secret: true, sub: mail.fresh ? qsTr("8 or more, with a capital, a number and a symbol") : "" }),
                mail.field("code", qsTr("Access code"), "shield", { shown: mail.fresh && mail.rules.accessCode === true, hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, sub: mail.rules.help || "" }),
                { kind: "action", label: mail.fresh ? qsTr("Create account") : qsTr("Sign in"), icon: "check", busy: mail.busy, run: () => mail.submit() }] },
                { shown: !mail.fresh && mail.rules.recovery === true, rows: [{ kind: "page", label: qsTr("Forgot password"), icon: "rotate-ccw", run: () => mail.forgot() }] }]
            readonly property bool emailOk: /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)
            function entered() { Router.toast(qsTr("Signed in"), "success"); pane.closeAll() }
            function submit() {
                if (!emailOk) { say("email", qsTr("Enter a valid email address")); return }
                if (!fresh) {
                    if (!password) { say("password", qsTr("Enter your password")); return }
                    send(Account.signIn(email, password), () => entered(), (e) => say("password", e))
                    return
                }
                const named = name.length < 3 ? qsTr("At least 3 characters") : Account.usernameProblem(name)
                if (named) { say("name", named); return }
                const missing = Account.passwordChecks(password).find(c => !c.passed)
                if (missing) { say("password", missing.label); return }
                if (rules.accessCode === true && !code) { say("code", qsTr("Enter your access code")); return }
                if (rules.emailCode === true) { sendCode(); return }
                const task = Account.signUp(email, name, password, code)
                send(task, () => entered(), (e) => task.status === 428 ? sendCode() : say(/code/i.test(e) ? "code" : /user/i.test(e) ? "name" : /pass/i.test(e) ? "password" : "email", e))
            }
            // The site proves addresses: six digits from the email make the
            // account.
            function sendCode() {
                send(Account.sendSignupCode(email, name), () => {
                    pane.askPin("code", { kicker: qsTr("Create account"), title: qsTr("Check your email"), note: qsTr("Six digits are on their way to %1.").arg(email) },
                                (digits) => Account.signUp(mail.email, mail.name, mail.password, mail.code, digits), () => mail.entered())
                }, (e) => say(/user/i.test(e) ? "name" : "email", e))
            }
            function forgot() {
                if (!emailOk) { say("email", qsTr("Enter your email first")); return }
                send(Account.requestPasswordReset(email), () => {
                    let token = ""
                    pane.askPin("code", { kicker: qsTr("Forgot password"), title: qsTr("Check your email"), note: qsTr("Six digits are on their way to %1.").arg(email) }, (digits) => {
                        const task = Account.exchangeResetCode(mail.email, digits)
                        task.finished.connect((t) => token = t)
                        return task
                    }, () => mail.pane.openPage(resetPage, { token: token }))
                }, (e) => say("email", e))
            }
        }
    }
    Component {
        id: resetPage
        TvPage {
            id: reset
            title: qsTr("Choose a new password")
            form: true
            property string token
            property string password
            property string problem
            groups: [{ rows: [
                { kind: "text", label: qsTr("New password"), icon: "key", secret: true, value: reset.password, error: reset.problem,
                  sub: qsTr("Every device signs out once it is saved"), set: (t) => { reset.password = t; reset.problem = "" } },
                { kind: "action", label: qsTr("Save"), icon: "check", busy: reset.busy, run: () => {
                    const missing = Account.passwordChecks(reset.password).find(c => !c.passed)
                    if (missing) { reset.problem = missing.label; return }
                    reset.send(Account.completePasswordReset(reset.token, reset.password), () => { Router.toast(qsTr("Password updated"), "success"); reset.pane.closePage(1) }, (e) => reset.problem = e)
                } }] }]
        }
    }
    Component {
        id: passwordPage
        TvPage {
            id: change
            title: page.user.hasPassword === false ? qsTr("Set a password") : qsTr("Change password")
            form: true
            property string old
            property string next
            property string wrong
            property string problem
            readonly property bool asksOld: page.user.hasPassword !== false
            groups: [{ rows: [
                { kind: "text", label: qsTr("Current password"), icon: "lock", secret: true, shown: change.asksOld, value: change.old, error: change.wrong === "old" ? change.problem : "", set: (t) => { change.old = t; change.wrong = "" } },
                { kind: "text", label: qsTr("New password"), icon: "key", secret: true, value: change.next, error: change.wrong === "next" ? change.problem : "",
                  sub: qsTr("8 or more, with a capital, a number and a symbol"), set: (t) => { change.next = t; change.wrong = "" } },
                { kind: "action", label: qsTr("Save"), icon: "check", busy: change.busy, run: () => {
                    const missing = Account.passwordChecks(change.next).find(c => !c.passed)
                    if (change.asksOld && !change.old) { change.wrong = "old"; change.problem = qsTr("Enter your password"); return }
                    if (missing) { change.wrong = "next"; change.problem = missing.label; return }
                    change.send(Account.request("PATCH", "/api/auth/settings", change.asksOld ? { currentPassword: change.old, password: change.next } : { password: change.next }),
                                () => { Router.toast(qsTr("Saved"), "success"); change.pane.closePage(1) },
                                (e) => { change.wrong = change.asksOld ? "old" : "next"; change.problem = e })
                } }] }]
        }
    }
    Component {
        id: profilePage
        TvPage {
            id: edit
            title: qsTr("Edit profile")
            readonly property var user: page.user
            readonly property var shades: ["accent", "violet", "sky", "emerald", "ember", "rose"]
            property string wrong
            property string problem
            // Each row is saved as it is left.
            function patch(key, body) {
                wrong = ""
                send(Account.request("PATCH", "/api/auth/profile", body), null, (e) => { edit.wrong = key; edit.problem = e })
            }
            function line(key, label, icon, maximum, more) {
                return Object.assign({ kind: "text", label: label, icon: icon, value: edit.user[key] || "", maximum: maximum, error: edit.wrong === key ? edit.problem : "",
                                       set: (t) => { const body = {}; body[key] = t.trim(); edit.patch(key, body) } }, more || {})
            }
            function link(i) {
                const links = Array.from(edit.user.links || [])
                return { kind: "text", label: qsTr("Link") + " " + (i + 1), icon: "link", value: links[i]?.url || "", placeholder: "instagram.com/username", error: edit.wrong === "link" + i ? edit.problem : "",
                         hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase,
                         set: (t) => {
                             const next = []
                             for (let n = 0; n < 3; ++n) { const url = n === i ? t.trim() : links[n]?.url || ""; if (url) next.push({ url: url, label: links[n]?.label || "" }) }
                             edit.patch("link" + i, { links: next })
                         } }
            }
            groups: [
                { rows: [
                    edit.line("displayName", qsTr("Display name"), "user", 40, { value: edit.user.displayName || edit.user.username || "", set: (t) => { if (t.trim()) edit.patch("displayName", { displayName: t.trim() }) } }),
                    edit.line("username", qsTr("Username"), "user-round", 32, { hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => {
                        const problem = Account.usernameProblem(t)
                        if (problem) { edit.wrong = "username"; edit.problem = problem } else if (t.trim()) edit.patch("username", { username: t.trim() })
                    } }),
                    edit.line("pronouns", qsTr("Pronouns"), "info", 24),
                    edit.line("bio", qsTr("Bio"), "book-text", 300)] },
                { label: qsTr("Links"), rows: [edit.link(0), edit.link(1), edit.link(2)] },
                { label: qsTr("Banner"), rows: [
                    { kind: "swatches", label: qsTr("Colour"), icon: "palette", colors: edit.shades.map(s => Theme.accents[s]?.dark || Tv.focus),
                      at: Math.max(0, edit.shades.indexOf(edit.user.bannerGradient || "accent")), set: (i) => edit.patch("banner", { bannerGradient: edit.shades[i] }) }] }
            ]
        }
    }
    Component {
        id: blockedPage
        TvPage {
            id: blocks
            title: qsTr("Blocked people")
            empty: qsTr("Nobody")
            groups: [{ rows: page.blocked.map(p => ({ kind: "page", label: "@" + p.username, icon: "user",
                run: () => blocks.confirm(qsTr("Unblock @%1?").arg(p.username), "", qsTr("Unblock"),
                    () => blocks.send(Account.request("DELETE", "/api/app/friends/blocks/" + p.id, {}), () => page.reload()), qsTr("Keep"), true) })) }]
        }
    }
    Component {
        id: sessionsPage
        TvPage {
            id: devices
            title: qsTr("Signed-in devices")
            groups: [{ rows: page.sessions.map(s => ({ kind: s.current ? "info" : "page", label: s.origin === "web" ? qsTr("Website") : qsTr("App"),
                icon: s.origin === "web" ? "globe" : "smartphone", sub: new Date(s.lastSeenAt).toLocaleString(Router.locale, Locale.ShortFormat), value: s.current ? qsTr("This TV") : "",
                run: () => devices.confirm(qsTr("Sign out this device?"), "", qsTr("Sign out"),
                    () => devices.send(Account.request("DELETE", "/api/auth/sessions?id=" + s.id, {}), () => page.reload()), qsTr("Keep")) })) }]
        }
    }
    Component {
        id: deletePage
        TvPage {
            id: gone
            title: qsTr("Delete account")
            form: true
            // An account made with Google has no password: its username.
            readonly property bool byName: page.user.hasPassword === false
            property string proof
            property string problem
            groups: [{ rows: [
                { kind: "text", label: gone.byName ? qsTr("Username") : qsTr("Password"), icon: "key", secret: !gone.byName, value: gone.proof, error: gone.problem,
                  hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => { gone.proof = t; gone.problem = "" } },
                { kind: "action", label: qsTr("Delete account"), icon: "trash", danger: true, busy: gone.busy, off: !gone.proof, run: () => gone.confirm(
                    qsTr("Delete your account on %1?").arg(page.host),
                    Account.localOnly ? qsTr("This permanently deletes your account and cloud library. Your local library stays on this device.") : qsTr("This permanently deletes your account and library."),
                    qsTr("Delete account"), () => gone.send(Account.request("DELETE", "/api/auth/account", gone.byName ? { confirm: gone.proof } : { password: gone.proof }), () => {
                        Account.signOut(false)
                        Router.toast(qsTr("Your account is deleted."), "success")
                    }, (e) => gone.problem = e), qsTr("Keep it")) }] }]
        }
    }
}
