import QtQuick
import Scancore

// Settings → Sync on the TV: an account, a server of one's own or WebDAV.
TvPage {
    id: page
    readonly property string host: String(Account.site).replace(/^https?:\/\//, "").replace(/\/+$/, "")
    readonly property string active: Sync.kind !== "" ? Sync.kind : Account.customSite ? "server" : "scancore"
    readonly property bool files: Sync.kind !== ""
    readonly property bool usable: files || Account.signedIn
    readonly property bool syncing: files ? Sync.syncing : Account.syncing
    readonly property string last: files ? Sync.lastSync : Account.lastSync
    function pick(to) {
        if (to === active && to === "scancore") return
        if (files) {
            confirm(qsTr("Stop syncing?"), qsTr("What is there stays, so other devices keep their copy."), qsTr("Stop syncing"), () => { Sync.stop(); if (to !== "webdav") page.pick(to) }, qsTr("Keep syncing"))
            return
        }
        if (to === "webdav") { pane.openPage(davPage); return }
        if (Account.signedIn && to !== active) { Router.toast(qsTr("Sign out of %1 first").arg(host), "info"); return }
        if (to === "scancore") Account.setSite("")
        else pane.openPage(serverPage)
    }
    function syncNow() {
        const task = files ? Sync.sync() : Account.sync()
        task.finished.connect(() => Router.toast(qsTr("Synced"), "success"))
        task.failed.connect((e) => { if (e !== "Cancelled") Router.toast(e, "error") })
    }
    groups: [
        { rows: [
            { kind: "choice", label: qsTr("Sync with"), icon: page.active === "server" ? "server" : page.active === "webdav" ? "globe" : "cloud",
              options: [{ value: "scancore", label: "scancore.onl" }, { value: "server", label: qsTr("Your server") }, { value: "webdav", label: "WebDAV" }],
              sub: page.files ? Sync.location : page.active === "server" ? page.host : "", error: page.files ? Sync.error : "", at: page.active, set: (v) => Qt.callLater(() => page.pick(v)) },
            { kind: "page", label: qsTr("Sign in"), icon: "user", shown: !page.usable, run: () => Router.openSettings("account") },
            { kind: "action", label: qsTr("Sync now"), icon: "refresh-cw", shown: page.usable && !Account.localOnly, busy: page.syncing,
              sub: page.syncing ? qsTr("Syncing…") : page.last ? qsTr("Synced ") + App.relativeTime(Number(page.last)) : qsTr("Not synced yet"), run: () => { if (!page.syncing) page.syncNow() } },
            { kind: "toggle", label: qsTr("Local-only library"), icon: "hard-drive", sub: qsTr("Pauses sync"), on: Account.localOnly, off: page.files || page.syncing,
              set: (v) => v ? Account.setLocalOnly(true)
                  : page.confirm(qsTr("Allow sync again?"), qsTr("When signed in, this device can upload local changes and merge them with your cloud library, including activity saved while sync was off."),
                                 qsTr("Allow sync"), () => Account.setLocalOnly(false), "", true) }] },
        { label: qsTr("Devices"), shown: page.usable && !Account.localOnly, rows: Array.from(Sync.devices).map(d => {
            const live = !d.self && Live.devices.some(o => o.id === d.id)
            return { kind: "info", label: d.name, icon: d.platform === "android" || d.platform === "ios" ? "smartphone" : "monitor",
                     value: d.self ? qsTr("This TV") : live ? qsTr("Open now") : Number(d.updatedAt) > 0 ? App.relativeTime(Number(d.updatedAt)) : "" }
        }) }
    ]
    Component {
        id: serverPage
        TvPage {
            id: server
            title: qsTr("Your server")
            form: true
            property string address: Account.customSite ? Account.site : ""
            property string problem
            groups: [{ rows: [
                { kind: "text", label: qsTr("Server address"), icon: "server", value: server.address, placeholder: "http://192.168.1.20:8787", error: server.problem,
                  hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase, set: (t) => { server.address = t.trim(); server.problem = "" } },
                { kind: "action", label: qsTr("Use this server"), icon: "check", off: !server.address || Account.signedIn, run: () => {
                    server.problem = Account.setSite(server.address)
                    if (server.problem) return
                    Router.toast(qsTr("Sign in to ") + page.host, "success")
                    server.pane.closePage(1)
                    Router.openSettings("account")
                } }] }]
        }
    }
    Component {
        id: davPage
        TvPage {
            id: dav
            title: "WebDAV"
            form: true
            property string address
            property string user
            property string password
            property string problem
            groups: [{ rows: [
                { kind: "text", label: qsTr("Address"), icon: "globe", value: dav.address, placeholder: "https://cloud.example.com/remote.php/dav/files/you/", hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase,
                  error: dav.problem, set: (t) => { dav.address = t.trim(); dav.problem = "" } },
                { kind: "text", label: qsTr("User name"), icon: "user", value: dav.user, hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => dav.user = t.trim() },
                { kind: "text", label: qsTr("Password"), icon: "key", secret: true, value: dav.password, set: (t) => dav.password = t },
                { kind: "action", label: qsTr("Connect"), icon: "link", busy: dav.busy, off: !dav.address, run: () => dav.send(Sync.useWebDav(dav.address, dav.user, dav.password), () => {
                    Router.toast(qsTr("Syncing with WebDAV"), "success")
                    dav.pane.closePage(1)
                }, (e) => dav.problem = e) }] }]
        }
    }
}
