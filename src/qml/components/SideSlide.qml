import QtQuick
import Scancore

// One list of a page taking over from another: they slide past each other
// side by side, and a sideways swipe takes the list along with the finger.
// The one that goes is a still picture of what was on screen. Fills the
// flickable, over it.
Item {
    id: slide
    // What changes (inside `flick`; its x offset is `offset`).
    property Item body: null
    property Flickable flick: null
    property real offset: 0
    // Phones: a whole screen. Wider windows: a short way, fading.
    readonly property real way: Theme.compact ? width : 56
    readonly property bool busy: step > 0 || run.running

    // The finger, while the swipe lasts; `end`: nothing on that side.
    function follow(distance, end) { if (!busy) offset = end ? distance * 0.22 : distance }
    function letGo() { if (!busy && offset !== 0) back.restart() }

    // `change` swaps the list; `direction`: 1, the new one comes from the
    // right; -1 from the left; 0 fades.
    property int direction: 0
    property var change: null
    property int step: 0
    function turn(way, swap) {
        back.stop()
        if (busy) finish()
        const top = body ? body.mapToItem(slide, 0, 0).y : height
        const from = Math.max(0, top), to = Math.min(height, top + (body ? body.height : 0))
        if (Motion.reduced || !visible || to - from < 8) { offset = 0; swap(); return }
        direction = way
        change = swap
        still.sourceRect = Qt.rect(0, from - top, body.width, to - from)
        still.y = from
        still.height = to - from
        still.at = offset
        still.visible = true
        still.scheduleUpdate()
        step = 1
    }
    function finish() {
        const last = change
        step = 0
        change = null
        run.stop()
        still.visible = false
        body.opacity = 1
        offset = 0
        if (last) last()
    }
    // The picture first; then the change, out of sight; then the move.
    FrameAnimation {
        running: slide.step > 0
        onTriggered: {
            if (slide.step === 1) { slide.step = 2; return }
            if (slide.step === 2) {
                const swap = slide.change
                slide.change = null
                slide.offset = still.at + slide.direction * slide.way
                slide.body.opacity = Theme.compact && slide.direction ? 1 : 0
                swap()
                slide.step = 3
                return
            }
            slide.step = 0
            run.restart()
        }
    }
    ParallelAnimation {
        id: run
        readonly property real gone: -slide.direction * slide.way
        NumberAnimation { target: slide; property: "offset"; to: 0; duration: Motion.turn; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
        NumberAnimation { target: still; property: "at"; to: run.gone; duration: Motion.turn; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
        NumberAnimation { target: slide.body; property: "opacity"; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        NumberAnimation { target: still; property: "opacity"; from: 1; to: Theme.compact && slide.direction ? 1 : 0; duration: Motion.fast }
        onFinished: still.visible = false
    }
    NumberAnimation { id: back; target: slide; property: "offset"; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }

    ShaderEffectSource {
        id: still
        property real at: 0
        x: at
        width: slide.width
        visible: false
        live: false
        sourceItem: visible ? slide.body : null
        textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
    }
}
