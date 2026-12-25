import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Thin overlay scrollbar that widens on hover. On phones and tablets it only
// shows where the list is, unless a mouse is on it: a swipe that starts at the
// edge scrolls, as in other apps, and does not jump.
ScrollBar {
    id: bar
    hoverEnabled: true
    interactive: !App.mobile || hovered
    minimumSize: 0.06
    implicitWidth: hovered || pressed ? 10 : 6
    padding: 2
    Behavior on implicitWidth { NumberAnimation { duration: Motion.fast } }

    contentItem: Rectangle {
        radius: width / 2
        color: bar.pressed ? Theme.textMuted : Theme.alpha(Theme.text, bar.hovered ? 0.35 : 0.2)
        opacity: bar.policy === ScrollBar.AlwaysOn || bar.active || bar.hovered ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }
    }
    background: null
}
