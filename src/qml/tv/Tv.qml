pragma Singleton
import QtQuick
import Scancore

// The TV interface's tokens. Everything is drawn from a 1920 × 1080 design
// and scaled to the screen (Android TVs lay out at 960 × 540 and more), in
// the app's own dark palette whatever the theme says: a TV is watched in the
// dark. The focus is the accent, white for the default mono accent.
QtObject {
    // The window's height over the design's (set by the TV shell).
    property real unit: 1
    function px(n) { return Math.round(n * unit) }

    // Theme.qml's dark palette.
    readonly property color bg: "#0c0c0d"
    readonly property color surface: "#151517"
    readonly property color surface2: "#1c1c1f"
    readonly property color surface3: "#26262a"
    // Chosen, but not where the remote is (white is its place alone).
    readonly property color chosen: "#34343a"
    readonly property color border: "#25252a"
    readonly property color borderStrong: "#36363c"
    readonly property color text: "#f2f2f3"
    readonly property color textSoft: "#d4d4d8"
    readonly property color textMuted: "#a3a3ab"
    readonly property color textFaint: "#6c6c75"
    readonly property color danger: "#f87171"
    readonly property color success: "#4ade80"
    readonly property color glassy: Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.14)

    readonly property color focus: Theme.customAccent ? Theme.accent : Theme.accentSet.dark
    readonly property color focusInk: Theme.customAccent ? Theme.accentInk : Theme.accentSet.on.dark
    // Text on a focused control that is not filled (a name under a poster).
    readonly property bool mono: Theme.accentIsMono

    readonly property string sans: Theme.fontSans
    readonly property string display: Theme.fontDisplay

    // Space around the picture: TVs can crop up to 5% at the edges.
    readonly property int edge: px(120)
    readonly property int edgeTop: px(56)

    // Motion: a TV's moves are a little longer than a computer's, eased out
    // hard so the focus feels immediate.
    readonly property bool still: Motion.reduced
    function ms(n) { return Motion.ms(n) }
    readonly property int quick: ms(160)
    readonly property int move: ms(240)
    readonly property int settle: ms(420)
    readonly property int page: ms(520)
    // cubic-bezier(.16, 1, .3, 1): out-expo, for things arriving.
    readonly property var arrive: [0.16, 1, 0.3, 1, 1, 1]
    // cubic-bezier(.2, .7, .2, 1): the focus moving.
    readonly property var glide: [0.2, 0.7, 0.2, 1, 1, 1]
    // cubic-bezier(.65, 0, .25, 1): in and out, for things travelling.
    readonly property var travel: [0.65, 0, 0.25, 1, 1, 1]
    // cubic-bezier(.7, 0, .2, 1): the opening's shrink to the corner.
    readonly property var shrink: [0.7, 0, 0.2, 1, 1, 1]

    // How much bigger a focused poster or avatar gets.
    readonly property real lift: 1.06

    // CSS's cubic-bezier(x1, y1, x2, y2) at `x` (0 to 1), for timelines
    // driven by hand (the opening): x solved by halving, 20 steps.
    function bezier(curve, x) {
        if (x <= 0) return 0
        if (x >= 1) return 1
        const x1 = curve[0], y1 = curve[1], x2 = curve[2], y2 = curve[3]
        const at = (a, b, s) => 3 * a * s * (1 - s) * (1 - s) + 3 * b * s * s * (1 - s) + s * s * s
        let lo = 0, hi = 1, s = x
        for (let i = 0; i < 20; ++i) {
            s = (lo + hi) / 2
            if (at(x1, x2, s) < x) lo = s
            else hi = s
        }
        return at(y1, y2, s)
    }
    // A step of a timeline: how far it is at `t` ms, starting at `from`
    // and lasting `length`, eased by `curve`.
    function phase(t, from, length, curve) {
        return bezier(curve, length > 0 ? (t - from) / length : (t >= from ? 1 : 0))
    }
    // 3:07, or 1:02:45.
    function clock(s) {
        s = Math.max(0, Math.floor(s || 0))
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60
        return (h > 0 ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(s % 60).padStart(2, "0")
    }
    function mix(a, b, p) { return a + (b - a) * p }
}
