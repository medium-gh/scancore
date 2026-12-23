import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The stack readers and the player open on (Main's immersive layer): a fade
// with a slight zoom in, a fade out under the next one.
StackView {
    id: stack
    // Once nothing moves, the current page is shown at its size, however
    // the change ended (a pop cut short by the next one left it zoomed).
    function settle() {
        if (!currentItem || waiting) return
        currentItem.opacity = 1
        currentItem.scale = 1
    }
    onBusyChanged: if (!busy) settle()
    onCurrentItemChanged: {
        // (One that was still coming is covered, or gone: not this one's.)
        if (depth !== 1) { waiting = false; come.stop() }
        if (!busy) settle()
        // StackView gives the first page no transition: it fades in over the
        // page it was opened from by itself.
        if (depth === 1 && !busy && currentItem && !Motion.reduced) {
            come.stop()
            currentItem.opacity = 0.01
            waited = 0
            waiting = true
        }
    }
    // Started once the page has been drawn and has its picture: begun with
    // the page, the fade was over before its first frame was.
    property bool waiting: false
    property int waited: 0
    readonly property bool arriving: waiting || come.running
    // Nothing on the screen, or gone before it was up.
    onDepthChanged: if (depth === 0) { waiting = false; come.stop() }
    FrameAnimation {
        running: stack.waiting
        onTriggered: {
            if (++stack.waited < (App.tv ? 3 : 2) || (elapsedTime < 0.6 && stack.currentItem?.unready === true)) return
            stack.waiting = false
            if (stack.currentItem) come.restart()
        }
    }
    // As one picture: faded each on its own, the parts under others showed.
    Binding { target: stack.currentItem; property: "layer.enabled"; value: true; when: come.running; restoreMode: Binding.RestoreValue }
    ParallelAnimation {
        id: come
        NumberAnimation { target: stack.currentItem; property: "opacity"; from: 0; to: 1; duration: App.tv ? Motion.slow : Motion.normal; easing.type: Easing.OutCubic }
        NumberAnimation { target: stack.currentItem; property: "scale"; from: App.tv ? 1 : 1.025; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    }

    // NumberAnimations, not Animators: the first reader pushed onto the
    // empty stack gets the starting opacity without the animation
    // running, and an Animator never puts the end value back, so it
    // opened invisible (2.12.1).
    pushEnter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 1.03; to: 1; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
        }
    }
    pushExit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }
    popEnter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal } }
    popExit: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.normal }
            NumberAnimation { property: "scale"; to: 1.02; duration: Motion.normal }
        }
    }
    replaceEnter: pushEnter
    replaceExit: pushExit
}
