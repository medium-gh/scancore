import QtQuick
import Scancore

// The height of a sheet or a dialog that follows what is in it: something
// that comes in late (a list that was looked up, a part folded out) opens it
// up softly instead of in one jump.
//   EasedHeight { id: grown; of: dialog.implicitHeight; shown: dialog.visible }
//   height: Math.min(grown.height, …)
QtObject {
    id: ease
    // How high it is meant to be.
    required property real of
    // On screen: before that it takes any height at once.
    required property bool shown
    readonly property real height: of + lag
    readonly property bool moving: lag !== 0
    // What is still missing of the last jump.
    property real lag: 0
    property real last: 0
    property double at: 0
    // Something in it moves by itself (Reveal): in step with that.
    property bool follows: false
    property bool ready: false

    onOfChanged: {
        const by = of - last, now = Date.now()
        last = of
        follows = Math.abs(by) <= 8 || (follows && now - at < 60)
        at = now
        if (!ready || follows || Motion.reduced) return
        lag -= by
        home.restart()
    }
    onShownChanged: if (!shown) { ready = false; home.stop(); lag = 0 }
    // (Its first pictures lay it out: what changes then is not seen.)
    property FrameAnimation first: FrameAnimation { running: ease.shown && !ease.ready; onTriggered: if (currentFrame > 1) ease.ready = true }
    property NumberAnimation home: NumberAnimation { target: ease; property: "lag"; to: 0; duration: Motion.normal; easing.type: Easing.OutCubic }
}
