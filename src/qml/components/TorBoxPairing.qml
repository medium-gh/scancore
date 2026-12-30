import QtQuick
import QtQuick.Controls.Basic
import Scancore

Dialog {
    id: box
    signal linked()
    signal manual()
    property var task: null
    property string code
    property string url
    property string problem
    property int seconds

    function stop() {
        const old = task
        task = null
        if (old && old.loading) old.cancel()
        code = ""
        url = ""
        seconds = 0
    }
    function start() {
        stop()
        problem = ""
        const now = Anime.pairTorBox()
        task = now
        now.progressed.connect(r => {
            if (box.task !== now) return
            box.code = r.code
            box.url = r.url
            box.seconds = r.seconds
        })
        now.finished.connect(() => {
            if (box.task !== now) return
            box.stop()
            box.close()
            box.linked()
        })
        now.failed.connect(e => {
            if (box.task !== now) return
            box.stop()
            box.problem = e
        })
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(App.tv ? 540 : 416, parent ? parent.width - 24 : 360)
    padding: 20
    modal: true
    focus: true
    onOpened: { start(); cancelButton.forceActiveFocus() }
    onAboutToHide: stop()
    Component.onDestruction: stop()
    Timer {
        interval: 1000
        repeat: true
        running: box.seconds > 0 && box.visible
        onTriggered: if (--box.seconds <= 0) {
            box.stop()
            box.problem = qsTranslate("TvSignIn", "That code ran out")
        }
    }
    Overlay.modal: Rectangle { color: Theme.overlay }
    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }
    contentItem: Column {
        spacing: 12
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textLg
            color: Theme.text
            text: "TorBox"
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            color: box.problem ? Theme.danger : Theme.text
            text: box.problem || qsTranslate("TvSignIn", "Sign in with your phone")
        }
        Spinner { anchors.horizontalCenter: parent.horizontalCenter; visible: !box.code && !box.problem }
        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            source: box.url ? Account.qr(box.url) : ""
            visible: status === Image.Ready
            width: Math.min(parent.width, App.tv ? 240 : 180, Math.max(0, (box.parent?.height || 0) - 340))
            height: width
            smooth: false
            cache: false
        }
        Text {
            visible: !!box.code
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            font.family: Theme.fontDisplay
            font.pixelSize: App.tv ? 36 : 26
            font.weight: Font.DemiBold
            color: Theme.text
            text: box.code.slice(0, 3) + " " + box.code.slice(3)
        }
        Text {
            visible: !!box.code
            anchors.horizontalCenter: parent.horizontalCenter
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            text: "tor.box/link   ·   " + Math.floor(box.seconds / 60) + ":" + String(box.seconds % 60).padStart(2, "0")
        }
        ScButton {
            width: parent.width
            visible: !!box.problem || (!App.tv && !!box.url)
            variant: "primary"
            text: box.problem ? qsTranslate("TvSignIn", "Try again") : qsTranslate("AuthForm", "Open browser")
            onClicked: box.problem ? box.start() : App.openUrl(box.url)
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            ScButton {
                visible: !App.tv
                text: qsTranslate("TvSourcesPage", "API key")
                onClicked: { box.close(); box.manual() }
            }
            ScButton {
                id: cancelButton
                text: qsTranslate("AuthForm", "Cancel")
                onClicked: box.close()
            }
        }
    }
}
