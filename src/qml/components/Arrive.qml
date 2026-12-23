import QtQuick
import Scancore

// Something else in the same place (another tab, the list the other way
// round): it comes the last little way into its place, from the side or from
// below, already to be seen when it starts.
Item {
    id: arrive
    property real at: 1
    property real fromX: 0
    property real fromY: 0
    readonly property real dx: (1 - at) * fromX
    readonly property real dy: (1 - at) * fromY
    readonly property real shown: 0.35 + 0.65 * at
    visible: false
    function rise() { start(0, 14) }
    // 1: from the right.
    function side(way) { start(22 * way, 0) }
    function start(x, y) {
        fromX = x
        fromY = y
        run.restart()
    }
    NumberAnimation { id: run; target: arrive; property: "at"; from: 0; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
}
