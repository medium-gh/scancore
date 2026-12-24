import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Connect and Disconnect for ListenBrainz (its token, pasted) and Last.fm
// (a page to allow SCANCORE on).
Column {
    id: root
    // One of Scrobbler.services.
    property var service: ({})
    readonly property bool brainz: service.key === "listenbrainz"
    property bool entering: false
    property var task: null
    readonly property bool waiting: !!task && task.loading
    readonly property string status: service.name ? qsTr("Connected as ") + service.name : waiting && !brainz ? qsTr("Waiting for you to sign in on the page that opened…") : ""
    spacing: 10

    function track(t) {
        task = t
        t.finished.connect(r => { root.entering = false; field.text = ""; Router.toast(qsTr("Connected to %1 as %2").arg(root.service.label).arg(r.name), "success") })
        t.failed.connect(e => { if (e !== "Cancelled") Router.toast(e, "error") })
    }
    function start() {
        if (waiting) { task.cancel(); task = null; return }
        if (brainz) { App.openUrl(Scrobbler.tokenPage()); entering = true; field.forceActiveFocus(); return }
        const t = Scrobbler.askLastFm()
        task = t
        t.finished.connect(r => { App.openUrl(r.url); root.track(Scrobbler.joinLastFm(r.token)) })
        t.failed.connect(e => Router.toast(e, "error"))
    }
    ScButton {
        anchors.right: parent.right
        text: root.service.name ? qsTr("Disconnect") : root.waiting && !root.brainz ? qsTr("Cancel") : root.entering ? qsTr("Open again") : qsTr("Connect")
        variant: root.service.name || root.entering ? "ghost" : "primary"
        onClicked: root.service.name ? Scrobbler.leave(root.service.key) : root.start()
    }
    Row {
        anchors.right: parent.right
        visible: root.entering && !root.service.name
        spacing: 8
        InlineField {
            id: field
            width: Theme.compact ? 170 : 180
            placeholderText: qsTr("Paste the token")
            echoMode: TextInput.Password
            onAccepted: if (use.enabled) use.clicked()
        }
        ScButton {
            id: use
            variant: "primary"
            text: qsTr("Use token")
            loading: root.waiting
            enabled: field.text.trim().length > 0
            onClicked: root.track(Scrobbler.useToken(field.text))
        }
    }
}
