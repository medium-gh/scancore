import QtQuick
import Scancore

// Swiping a list row sideways on a touch screen: right does one thing, left
// another. The row follows the finger (its content moves by `offset`), what
// will happen shows beside it, and a light tick says letting go does it. An
// empty icon: nothing that way. Declared in the row it is for.
Item {
    id: swipe
    property string rightIcon: ""
    property string leftIcon: ""
    // Where the row's highlight begins.
    property real inset: Theme.gutter - 12
    signal rightDone()
    signal leftDone()

    property real offset: 0
    readonly property real reach: Math.min(96, width * 0.28)
    readonly property bool armed: Math.abs(offset) >= reach

    anchors.fill: parent
    z: -2

    DragHandler {
        id: drag
        parent: swipe.parent
        target: null
        enabled: swipe.enabled && swipe.visible
        acceptedDevices: PointerDevice.TouchScreen
        yAxis.enabled: false
        // Later than the list's own, so a scroll that slants stays one.
        dragThreshold: 22
        onActiveTranslationChanged: {
            if (!active) return
            const x = activeTranslation.x, far = Math.abs(x)
            if (!(x > 0 ? swipe.rightIcon : swipe.leftIcon)) { swipe.offset = 0; return }
            // Past the point it holds back.
            swipe.offset = Math.sign(x) * (far <= swipe.reach ? far : swipe.reach + (far - swipe.reach) * 0.25)
        }
        onActiveChanged: {
            if (active) { back.stop(); swipe.chosen = ""; return }
            swipe.chosen = !swipe.armed ? "" : swipe.offset > 0 ? "right" : "left"
            back.start()
            // A touch the system took over says so right after.
            Qt.callLater(swipe.act)
        }
        onCanceled: swipe.chosen = ""
    }
    property string chosen: ""
    function act() {
        const what = chosen
        chosen = ""
        if (what === "right") rightDone()
        else if (what === "left") leftDone()
    }
    onArmedChanged: if (drag.active) App.tick()
    NumberAnimation { id: back; target: swipe; property: "offset"; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }

    Loader {
        active: swipe.offset !== 0
        x: swipe.offset > 0 ? swipe.inset : swipe.width - swipe.inset - width
        y: 2
        width: Math.max(0, Math.abs(swipe.offset) - 6)
        height: swipe.height - 4
        sourceComponent: Rectangle {
            radius: Theme.radiusMd
            clip: true
            color: swipe.armed ? Theme.accent : Theme.surface3
            Behavior on color { ColorAnimation { duration: Motion.fast } }
            Icon {
                anchors.centerIn: parent
                name: swipe.offset > 0 ? swipe.rightIcon : swipe.leftIcon
                size: 18
                color: swipe.armed ? Theme.accentInk : Theme.textMuted
                opacity: Math.min(1, Math.max(0, (parent.width - 16) / 24))
                scale: swipe.armed ? 1.15 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
            }
        }
    }
}
