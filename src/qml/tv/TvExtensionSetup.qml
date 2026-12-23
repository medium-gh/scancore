import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Each device may report a different set during the same sync. Read the
// combined offer once sync is quiet and the TV is ready for the remote.
Popup {
    id: dialog
    required property var service
    property bool available: false
    property bool pending: true
    property var offer: ({})
    property var task: null
    property string lastKey: ""
    readonly property bool applying: !!task && task.loading
    readonly property int count: (offer.packages || []).length
    readonly property int repos: (offer.repos || []).length

    function schedule() {
        if (applying) return
        pending = true
        if (available && !visible) settle.restart()
    }
    onAvailableChanged: {
        if (!available) settle.stop()
        else if (pending && !visible) settle.restart()
    }
    onClosed: if (pending && available) settle.restart()
    Component.onCompleted: if (available) settle.restart()
    Timer {
        id: settle
        interval: 900
        onTriggered: {
            if (!dialog.pending || !dialog.available || dialog.visible) return
            dialog.pending = false
            const found = dialog.service.setupOffer()
            if (!found.key || found.key === dialog.lastKey || !(found.devices || []).length
                    || !((found.packages || []).length || (found.repos || []).length)) return
            dialog.offer = found
            dialog.lastKey = found.key
            dialog.open()
        }
    }
    // Asked for (Extensions' "to set up", a setup link).
    function review(found) {
        if (applying) return
        offer = found
        lastKey = found.key || ""
        pending = false
        open()
    }
    function dismiss() {
        if (applying || !visible) return
        if (offer.key) service.dismissSetupOffer(offer.key)
        close()
    }
    function install() {
        if (applying || !visible) return
        task = service.applySetup(offer.repos || [], offer.packages || [])
        task.finished.connect(result => {
            dialog.close()
            if (result.error || result.missing)
                Router.toast(result.error || qsTr("Some extensions are no longer available."), "error")
            else if (result.queued)
                Router.toast(qsTr("Installing extensions in the background"), "success")
            else if (result.repos)
                Router.toast(qsTr("Repositories added"), "success")
        })
        task.failed.connect(message => {
            Router.toast(message, "error")
            Qt.callLater(() => cancel.forceActiveFocus())
        })
    }

    parent: Overlay.overlay
    modal: true
    focus: true
    closePolicy: Popup.NoAutoClose
    anchors.centerIn: parent
    padding: 0
    readonly property real unit: Math.min(Tv.unit, parent ? parent.width * 0.9 / 920 : 1,
                                         parent ? parent.height * 0.9 / (body.implicitHeight + 96) : 1)
    width: Math.round(920 * unit)
    height: Math.round((body.implicitHeight + 96) * unit)
    Overlay.modal: Rectangle { color: "#b0000000" }
    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Tv.ms(300); easing.type: Easing.OutCubic }
        NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
    }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Tv.ms(200); easing.type: Easing.OutCubic } }
    background: Rectangle { radius: 36 * dialog.unit; color: Tv.surface; border.color: Tv.borderStrong; border.width: Math.max(1, 2 * dialog.unit) }
    onOpened: cancel.forceActiveFocus()

    contentItem: Item {
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
                event.accepted = true
                if (!event.isAutoRepeat) dialog.dismiss()
            }
        }
        Column {
            id: body
            anchors.centerIn: parent
            width: 824
            scale: dialog.unit
            spacing: 24
            Text {
                width: parent.width
                text: qsTr("Set up your extensions?")
                font.family: Tv.sans
                font.pixelSize: 43
                font.weight: Font.DemiBold
                color: Tv.text
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                text: {
                    const items = []
                    if (dialog.count) items.push(dialog.count === 1 ? qsTr("1 extension") : qsTr("%1 extensions").arg(dialog.count))
                    if (dialog.repos) items.push(dialog.repos === 1 ? qsTr("1 repository") : qsTr("%1 repositories").arg(dialog.repos))
                    const what = items.join(qsTr(" and "))
                    return (dialog.offer.devices || []).length ? qsTr("%1 from your other devices").arg(what) : what
                }
                font.family: Tv.sans
                font.pixelSize: 30
                color: Tv.textSoft
                wrapMode: Text.Wrap
            }
            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: (dialog.offer.repos || []).concat((dialog.offer.rows || []).map(row => row.name)).join("  ·  ")
                maximumLineCount: 4
                elide: Text.ElideRight
                wrapMode: Text.Wrap
                font.family: Tv.sans
                font.pixelSize: 26
                color: Tv.textMuted
            }
            Text {
                width: parent.width
                text: qsTr("Extensions run other people’s code. Only install ones you trust.")
                wrapMode: Text.Wrap
                font.family: Tv.sans
                font.pixelSize: 25
                color: Tv.textMuted
            }
            Row {
                anchors.right: parent.right
                spacing: 32
                topPadding: 12
                TvButton {
                    id: cancel
                    objectName: "dismissSetup"
                    text: qsTr("Dismiss")
                    enabled: !dialog.applying
                    KeyNavigation.right: accept
                    onActivated: dialog.dismiss()
                }
                TvButton {
                    id: accept
                    objectName: "installSetup"
                    text: dialog.applying ? qsTr("Installing…") : dialog.count ? qsTr("Install all") : qsTr("Add")
                    kind: "primary"
                    enabled: !dialog.applying
                    KeyNavigation.left: cancel
                    onActivated: dialog.install()
                }
            }
        }
    }
}
