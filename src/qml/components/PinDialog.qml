import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A profile's four-digit PIN: to open a locked profile, to manage profiles
// from a restricted one, or to set a new PIN (twice). `check` returns
// whether the PIN is right; a wrong one shakes and clears.
Dialog {
    id: dialog
    property var profile: ({})
    property string heading: ""
    // Setting a PIN: asked twice, then `chosen(pin)`.
    property bool choosing: false
    property var check: null
    signal accepted2(string pin)
    signal chosen(string pin)
    property string first: ""

    function ask(p, title, test) {
        profile = p || ({})
        heading = title
        check = test
        choosing = false
        first = ""
        pad.clear()
        open()
    }
    function choose(p) {
        profile = p || ({})
        heading = qsTr("Choose a PIN")
        check = null
        choosing = true
        first = ""
        pad.clear()
        open()
    }

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(380, (parent ? parent.width : 380) - 32)
    property EasedHeight grown: EasedHeight { of: dialog.implicitHeight; shown: dialog.visible }
    height: grown.height
    modal: true
    focus: true
    padding: 28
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
    onOpened: pad.forceActiveFocus()

    contentItem: Column {
        clip: dialog.grown.moving
        spacing: 22
        PersonMark {
            anchors.horizontalCenter: parent.horizontalCenter
            size: 64
            profile: dialog.profile
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: dialog.choosing && dialog.first ? qsTr("Enter it again") : dialog.heading
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textXl
            font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }
        PinPad {
            id: pad
            anchors.horizontalCenter: parent.horizontalCenter
            length: 4
            onEntered: (pin) => {
                if (dialog.choosing) {
                    if (!dialog.first) { dialog.first = pin; pad.clear(); return }
                    if (pin !== dialog.first) { dialog.first = ""; pad.shake(); return }
                    dialog.close()
                    dialog.chosen(pin)
                    return
                }
                if (dialog.check && !dialog.check(pin)) { pad.shake(); return }
                dialog.close()
                dialog.accepted2(pin)
            }
        }
    }
}
