import QtQuick
import Scancore

// Settings → Privacy on the TV, and the app's lock.
TvPage {
    id: page
    readonly property var waits: [{ value: -1, label: qsTr("Only when it starts") }, { value: 0, label: qsTr("Right away") }, { value: 1, label: qsTr("After 1 minute") },
                                  { value: 5, label: qsTr("After 5 minutes") }, { value: 15, label: qsTr("After 15 minutes") }]
    readonly property var plain: ({ plain: true, kicker: qsTr("App lock") })
    // The PIN in use, before it is changed or taken away.
    function known(then) {
        pane.askPin("unlock", Object.assign({ title: qsTr("Enter your current PIN"), length: Lock.length }, plain), (pin) => Lock.check(pin), then)
    }
    function choose() {
        pane.askPin("choose", Object.assign({ note: qsTr("4 to 8 digits, then the tick."), length: 0 }, plain), null, (pin) => {
            page.send(Lock.setPin(pin), () => Router.toast(qsTr("App lock is on"), "success"))
        })
    }
    groups: [
        { rows: [
            { kind: "toggle", label: qsTr("Incognito mode"), icon: "venetian-mask", sub: qsTr("No history or progress"), on: App.settings.incognito === true, set: (v) => Router.setIncognito(v) },
            page.toggle(qsTr("Anonymous by default"), "eye-off", "anonymousPosts", false, qsTr("Hides your name on new posts"))] },
        { label: qsTr("App lock"), rows: [
            { kind: "toggle", label: qsTr("Lock with a PIN"), icon: "lock", on: Lock.enabled,
              set: (v) => v ? page.choose() : page.known(() => { Lock.removePin(); Router.toast(qsTr("App lock is off"), "info") }) },
            { kind: "page", label: qsTr("Change PIN"), icon: "key", shown: Lock.enabled, run: () => page.known(() => page.choose()) },
            page.choice(qsTr("Lock again"), "clock", "lockAfter", page.waits, App.settings.lockAfter === undefined ? 1 : App.settings.lockAfter, { shown: Lock.enabled }),
            { kind: "action", label: qsTr("Lock now"), icon: "lock", shown: Lock.enabled, run: () => Lock.lockNow() }] }
    ]
}
