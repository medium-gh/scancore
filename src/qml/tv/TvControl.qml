import QtQuick
import Scancore

// One place the remote can stop on the TV. It draws its own focus (the
// shell's ring stays off it) and takes Select; controls made of several
// parts (a row of posters, a keypad) move inside themselves with `keys`.
Item {
    id: control
    activeFocusOnTab: true
    // SpatialFocus: no ring of its own around this one.
    readonly property bool tvOwnFocus: true
    readonly property bool focused: activeFocus
    // A press shows briefly (the remote has no hover).
    property bool pressedNow: false
    // (event) => bool: the control's own keys, before Select.
    property var keys: null
    signal activated()
    // Select held down opens a menu here: the press counts as it is let go.
    property bool holdable: false
    signal held()
    onActiveFocusChanged: if (!activeFocus) { hold.stop(); if (!pressRelease.running) pressedNow = false }
    Timer { id: hold; interval: 520; onTriggered: { control.pressedNow = false; control.held() } }

    function tvActivate() { press() }
    function press() {
        pressedNow = true
        pressRelease.restart()
        activated()
    }
    Timer { id: pressRelease; interval: 140; onTriggered: control.pressedNow = false }

    Keys.onPressed: (event) => {
        if (control.keys && control.keys(event)) {
            event.accepted = true
            return
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Select) {
            event.accepted = true
            if (event.isAutoRepeat) return
            if (control.holdable) { control.pressedNow = true; hold.restart() }
            else control.press()
        }
    }
    Keys.onReleased: (event) => {
        if (event.isAutoRepeat || !hold.running) return
        if (event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter && event.key !== Qt.Key_Select) return
        hold.stop()
        event.accepted = true
        control.press()
    }
    TapHandler {
        onLongPressed: if (control.holdable) { control.forceActiveFocus(Qt.MouseFocusReason); control.held() }
        onTapped: {
            control.forceActiveFocus(Qt.MouseFocusReason)
            control.press()
        }
    }
}
