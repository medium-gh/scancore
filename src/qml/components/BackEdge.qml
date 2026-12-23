import QtQuick
import Scancore

// iPhones and iPads: Back is a swipe in from the left edge. Where Back
// leaves a page, the page goes with the finger (PageStack's peek); anywhere
// else (a reader, the player, a search) an arrow comes out by the finger, and
// letting go once it has filled goes back.
Item {
    id: edge
    // Main's shell: backLeads, backSwiped, systemBack.
    required property var over
    width: 20
    // (Where Back leads nowhere, or the reader turns its pages sideways, the
    // edge is the page's own.)
    readonly property bool leads: over.backLeads()

    // A swipe Back answers is on its way; the page goes with it.
    property bool tracking: false
    property bool follows: false
    // The finger was lifted (not taken back by the system, nor joined by
    // another).
    property bool lifted: false
    // How far it is, how fast it goes (pixels a second), when it last moved.
    property real way: 0
    property real speed: 0
    property double movedAt: 0
    property bool ready: false
    property real span: 400

    function begin() {
        leaving.stop()
        lifted = false
        ready = false
        way = 0
        speed = 0
        if (over.popupOpen()) return
        tracking = true
        over.backSwiped(0, 0, false)
        follows = !!over.peeked
        if (follows) span = Math.max(1, over.peeked.width)
        else arrow.y = Math.max(70, Math.min(height - 70, drag.centroid.position.y)) - arrow.height / 2
    }
    function move(x, v) {
        if (!tracking) return
        way = Math.max(0, x)
        speed = v
        movedAt = Date.now()
        if (follows) { over.backSwiped(1, Math.min(1, way / span), false); return }
        const full = way > 64
        if (full !== ready) { ready = full; App.tick() }
    }
    function end() {
        if (!tracking) return
        tracking = false
        // (A finger that rested has no speed.)
        const v = Date.now() - movedAt > 90 ? 0 : speed
        const go = lifted && (follows ? v > 350 || (way > span * 0.4 && v > -200) : ready || (v > 600 && way > 30))
        if (go) over.systemBack()
        else if (follows) over.backSwiped(2, 0, false)
        if (!follows) leaving.restart()
    }

    DragHandler {
        id: drag
        enabled: edge.leads || edge.tracking
        target: null
        acceptedDevices: PointerDevice.TouchScreen
        yAxis.enabled: false
        // Before a row of covers under the finger starts to scroll.
        dragThreshold: 7
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onActiveChanged: active ? edge.begin() : Qt.callLater(edge.end)
        onActiveTranslationChanged: if (active) edge.move(activeTranslation.x, centroid.velocity.x)
        // (Told after it has let go.)
        onGrabChanged: (change, point) => edge.lifted = point.state === EventPoint.Released
    }

    Rectangle {
        id: arrow
        readonly property real out: Math.min(1, edge.way / 64)
        visible: (edge.tracking && !edge.follows) || leaving.running
        width: 44
        height: 44
        radius: Theme.retro ? 0 : 22
        x: -width + (width + 12) * out
        scale: edge.ready ? 1.1 : 0.7 + 0.3 * out
        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
        color: edge.ready ? Theme.accent : Theme.surface2
        Behavior on color { ColorAnimation { duration: Motion.fast } }
        border.width: 1
        border.color: Theme.borderStrong
        Icon {
            anchors.centerIn: parent
            name: "chevron-left"
            size: 22
            color: edge.ready ? Theme.accentInk : Theme.text
        }
        NumberAnimation { id: leaving; target: edge; property: "way"; to: 0; duration: Motion.fast; easing.type: Easing.InCubic; onFinished: edge.ready = false }
    }
}
