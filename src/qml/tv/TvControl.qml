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
            if (!event.isAutoRepeat) control.press()
        }
    }
    TapHandler {
        onTapped: {
            control.forceActiveFocus(Qt.MouseFocusReason)
            control.press()
        }
    }
}
