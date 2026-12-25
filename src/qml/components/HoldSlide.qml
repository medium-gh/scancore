import QtQuick

// A slider that lies over something a finger scrolls (the comic reader's
// bars): it takes a finger only once it has rested here, so a swipe along
// the edge scrolls and a thumb in passing jumps nowhere (#72). It only
// watches until then; whatever is below is to let go of the finger while
// `held`. A mouse is not its business.
Item {
    id: root
    property bool held: false
    readonly property alias touching: finger.active
    // Where the finger is: as it takes hold, as it moves, and that it left
    // (`kept`: lifted, not taken away by the system).
    signal grabbed(real x, real y)
    signal slid(real x, real y)
    signal dropped(bool kept)

    onEnabledChanged: if (!enabled) finish(false)
    Component.onDestruction: held = false
    function finish(kept) {
        rest.stop()
        if (!held) return
        held = false
        dropped(kept)
    }
    PointHandler {
        id: finger
        acceptedDevices: PointerDevice.TouchScreen | PointerDevice.Stylus
        property point from
        property bool lost: false
        onActiveChanged: {
            if (active) {
                lost = false
                from = point.position
                rest.restart()
            } else {
                rest.stop()
                // (That it was taken away is said just after.)
                if (root.held) Qt.callLater(() => root.finish(!lost))
            }
        }
        onCanceled: lost = true
        onPointChanged: {
            if (!active) return
            if (root.held) root.slid(point.position.x, point.position.y)
            else if (Math.abs(point.position.x - from.x) > 8 || Math.abs(point.position.y - from.y) > 8) rest.stop()
        }
    }
    Timer {
        id: rest
        interval: 280
        onTriggered: {
            if (!finger.active) return
            root.held = true
            App.tick()
            root.grabbed(finger.point.position.x, finger.point.position.y)
        }
    }
}
