import QtQuick
import Scancore

// A row that comes to rest at its own cards: a swipe goes on to the next one
// (a quick one further, up to `most`), a slow drag to the nearest. The row
// itself flings nothing (maximumFlickVelocity: 1).
Connections {
    id: snap
    property Flickable flick
    // From one card to the next.
    property real stride: 1
    property int most: 1
    target: flick

    property var samples: []
    property real began: 0
    readonly property real start: flick ? flick.originX - flick.leftMargin : 0
    readonly property real finish: flick ? Math.max(start, flick.originX + flick.contentWidth + flick.rightMargin - flick.width) : 0
    function to(place) {
        settle.to = Math.max(start, Math.min(finish, start + Math.max(0, place) * stride))
        settle.restart()
    }
    // Qt runs a handler of a file that is itself a Connections among the ids
    // of whoever uses it: `flick` was Home's page there, and past the end of
    // its ids in a smaller file (a crash). Functions run in this file.
    function onContentXChanged() { snapMoved() }
    function onDraggingChanged() { snapDragged() }
    function snapMoved() {
        if (!flick || !flick.dragging) return
        const now = Date.now()
        samples.push([now, flick.contentX])
        while (samples.length > 2 && now - samples[0][0] > 100) samples.shift()
    }
    function snapDragged() {
        if (!flick) return
        if (flick.dragging) {
            // (Caught on its way: from the card it was going to.)
            began = settle.running ? settle.to : flick.contentX
            settle.stop()
            samples = [[Date.now(), flick.contentX]]
            return
        }
        const last = samples[samples.length - 1], first = samples[0]
        const speed = last && Date.now() - last[0] < 80 && last[0] > first[0] ? (last[1] - first[1]) / (last[0] - first[0]) : 0
        const at = (flick.contentX - start) / stride, from = Math.round((began - start) / stride), moved = flick.contentX - began
        let place = Math.round(at)
        if (Math.abs(moved) > 12 && Math.abs(speed) > 0.12 && moved * speed > 0) {
            const way = moved > 0 ? 1 : -1
            const further = Math.max(1, Math.min(most, Math.round(Math.abs(moved) / stride + Math.abs(speed) * 260 / stride)))
            place = from + way * further
        }
        to(place)
    }
    property NumberAnimation settle: NumberAnimation {
        target: snap.flick
        property: "contentX"
        duration: Motion.page
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.decelerate
    }
}
