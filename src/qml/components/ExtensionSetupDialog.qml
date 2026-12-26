import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Setting up several extensions at once: those the account's other devices
// have, those series in the library come from, or a setup someone shared.
// Says what comes and adds it only when the user agrees; installs carry on
// in the background.
Dialog {
    id: dialog
    // {repos, packages, rows: [{id, name}], devices?, series?, key?}
    property var offer: ({})
    // "account" (the offer: other devices and the library) or "link".
    property string from: "account"
    property var task: null
    readonly property bool applying: task ? task.loading : false
    readonly property var rows: offer.rows || []
    readonly property int repoCount: (offer.repos || []).length

    function start(found, origin) {
        offer = found || ({})
        from = origin || "account"
        task = null
        open()
    }
    function apply() {
        task = Extensions.applySetup(offer.repos || [], offer.packages || [])
        task.finished.connect((r) => {
            dialog.close()
            if (r.error || r.missing)
                Router.toast(r.error || qsTranslate("TvExtensionSetup", "Some extensions are no longer available."), "error")
            else if (r.queued === 0 && r.repos === 0)
                Router.toast(qsTr("Nothing to install: everything is here already."), "info")
            else if (r.queued === 0)
                Router.toast(r.repos === 1 ? qsTr("1 repository added") : qsTr("%1 repositories added").arg(r.repos), "success")
            else
                Router.toast(r.queued === 1 ? qsTr("Installing 1 extension in the background") : qsTr("Installing %1 extensions in the background").arg(r.queued), "success")
        })
        task.failed.connect((e) => Router.toast(e, "error"))
    }

    parent: Overlay.overlay
    x: Math.round(((parent ? parent.width : 460) - width) / 2)
    y: Math.round(((parent ? parent.height : 600) - height) / 2)
    width: Math.min(460, (parent ? parent.width : 460) - 32)
    modal: true
    focus: true
    padding: 24
    title: ""
    closePolicy: dialog.applying ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside

    Overlay.modal: Rectangle { color: Theme.overlay }

    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
        }
    }
    exit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast }
            NumberAnimation { property: "scale"; to: 0.97; duration: Motion.fast }
        }
    }

    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    contentItem: Column {
        spacing: 16

        Row {
            spacing: 12
            Rectangle {
                width: 40
                height: 40
                radius: 12
                color: Theme.alpha(Theme.accent, 0.14)
                Icon { anchors.centerIn: parent; name: dialog.from === "link" ? "link" : "puzzle"; size: 20; color: Theme.accent }
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: dialog.availableWidth - 52
                text: dialog.from === "link" ? qsTr("Add this setup?") : qsTr("Set up your extensions?")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
        }

        Text {
            width: parent.width
            text: {
                const parts = []
                const devices = dialog.offer.devices || []
                if (dialog.from === "link") parts.push(qsTr("Someone shared their extensions with you."))
                else if (devices.length) parts.push(qsTr("From %1.").arg(devices.join(", ")))
                if ((dialog.offer.series || 0) > 0)
                    parts.push(dialog.offer.series === 1 ? qsTr("1 series in your library needs one of these.")
                                                         : qsTr("%1 series in your library need these.").arg(dialog.offer.series))
                const what = []
                if (dialog.repoCount > 0) what.push(dialog.repoCount === 1 ? qsTr("1 repository") : qsTr("%1 repositories").arg(dialog.repoCount))
                if (dialog.rows.length > 0) what.push(dialog.rows.length === 1 ? qsTr("1 extension") : qsTr("%1 extensions").arg(dialog.rows.length))
                if (what.length) parts.push(what.join(qsTr(" and ")) + ".")
                return parts.join(" ")
            }
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            lineHeight: 1.25
            wrapMode: Text.Wrap
        }

        // The extensions, a few lines of names.
        Text {
            width: parent.width
            visible: dialog.rows.length > 0
            readonly property int shown: 12
            text: dialog.rows.slice(0, shown).map(r => r.name).join(" · ")
                  + (dialog.rows.length > shown ? "  " + qsTr("and %1 more").arg(dialog.rows.length - shown) : "")
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            lineHeight: 1.3
            wrapMode: Text.Wrap
            maximumLineCount: 5
            elide: Text.ElideRight
        }

        Text {
            width: parent.width
            text: qsTr("Extensions are other people's code. Add setups you trust.")
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textXs
            wrapMode: Text.Wrap
        }

        DialogActions {
            ScButton {
                text: dialog.from === "link" ? qsTr("Cancel") : qsTr("Not now")
                enabled: !dialog.applying
                onClicked: {
                    if (dialog.from !== "link" && dialog.offer.key) Extensions.dismissSetupOffer(dialog.offer)
                    dialog.close()
                }
            }
            ScButton {
                text: dialog.rows.length > 0 ? qsTr("Install all") : qsTr("Add")
                variant: "primary"
                loading: dialog.applying
                enabled: !dialog.applying
                onClicked: dialog.apply()
            }
        }
    }
}
