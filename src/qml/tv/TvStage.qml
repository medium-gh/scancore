import QtQuick
import Scancore

// A TV screen: its parts rise in one after another when it shows (32 px
// and a fade over 0.8 s, out-expo), each with its own delay, from one
// clock so they never drift apart.
//   opacity: stage.rise(160); transform: Translate { y: stage.lift(160) }
FocusScope {
    id: stage
    // ms since the screen began to show (negative: still waiting).
    property real enterT: 4000
    function enter(after) {
        entering.stop()
        enterT = -(after || 0)
        entering.from = enterT
        entering.duration = Math.max(1, 2400 - enterT)
        entering.start()
    }
    // Shown at once, all in place.
    function settle() {
        entering.stop()
        enterT = 4000
    }
    function rise(delay) {
        return Tv.still ? Tv.phase(enterT, (delay || 0) * 0.25, 400, [0.4, 0, 0.2, 1])
                        : Tv.phase(enterT, delay || 0, 800, Tv.arrive)
    }
    function lift(delay, distance) {
        return Tv.still ? 0 : (distance || 32) * (1 - rise(delay))
    }
    NumberAnimation {
        id: entering
        target: stage
        property: "enterT"
        to: 2400
    }
}
