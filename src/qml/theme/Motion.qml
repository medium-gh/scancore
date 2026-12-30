pragma Singleton
import QtQuick
import Scancore

// Motion tokens. Durations collapse to zero when "Reduce motion" is on and
// stretch or shrink with the animation speed setting, so every animation in
// the app respects both by using these.
QtObject {
    id: motion
    // E-ink screens redraw slowly and ghost: no motion there either.
    readonly property bool reduced: App.settings.reducedMotion === true || App.settings.lighter === true || App.settings.eink === true
    // Settings → Interface → Animation speed: a duration multiplier.
    readonly property real scale: ({ relaxed: 1.35, snappy: 0.7 })[App.settings.motionSpeed] || 1
    // Settings → Accessibility → Motion intensity: "full" | "subtle" | "off".
    readonly property string motionIntensity: {
        const v = App.settings.motionIntensity
        return v === "subtle" || v === "off" ? v : "full"
    }
    // Settings → Theme → Page transitions: "slide" | "fade" | "minimal" | "scale" | "none".
    readonly property string transitionStyle: {
        const v = App.settings.transitionStyle
        return v === "fade" || v === "minimal" || v === "scale" || v === "none" ? v : "slide"
    }

    function ms(base) { return reduced ? 0 : Math.round(base * scale) }

    readonly property int instant: ms(90)
    readonly property int fast: ms(150)
    readonly property int normal: ms(240)
    readonly property int slow: ms(380)
    readonly property int page: ms(420)
    readonly property int hero: ms(520)
    // One page taking over from another: the old one is gone before the new
    // one shows, so neither is ever seen through the other.
    readonly property int leave: ms(80)
    readonly property int arriveDelay: ms(60)
    readonly property int arrive: ms(220)
    // From one tab to the next, side by side.
    readonly property int turn: ms(300)

    // Cubic bezier control points for Easing.BezierSpline.
    readonly property var standard: [0.2, 0, 0, 1, 1, 1]
    readonly property var emphasized: [0.3, 0, 0, 1, 1, 1]
    readonly property var decelerate: [0.05, 0.7, 0.1, 1, 1, 1]
    readonly property var accelerate: [0.3, 0, 0.8, 0.15, 1, 1]
    readonly property var spring: [0.34, 1.36, 0.64, 1, 1, 1]
    // Yugen zero-initial-velocity S-curves for Easing.BezierSpline.
    readonly property var smoothLiquid: [0.32, 0, 0.14, 1, 1, 1]
    readonly property var smoothSettle: [0.26, 0, 0.12, 1, 1, 1]
    readonly property var labelMorph: [0.16, 0, 0.12, 1, 1, 1]
    readonly property var smoothFadeIn: [0.12, 0, 0.2, 1, 1, 1]
    readonly property var smoothFadeOut: [0.28, 0, 0.6, 1, 1, 1]

    // Flings. Android lets a finger throw a list at up to 8000 dp/s and lets
    // it glide out for a second or two; Qt's own limits (2500 px/s, braking
    // at 1500 px/s²) and the harder braking used before stopped a swipe
    // within a second of the finger lifting (#22). Settings → Interface →
    // Fling glide picks the braking.
    // Phones a little quicker still (users found 8000 and 2000 slow on
    // 120 Hz phones such as the realme GT 6T): a swipe goes further.
    readonly property real flickVelocity: Theme.touch ? 11000 : 5000
    readonly property real flickDeceleration: Theme.touch ? (({ short: 3000, long: 1000 })[App.settings.flingGlide] || 1600)
                                                          : (({ short: 3500, long: 1250 })[App.settings.flingGlide] || 2000)

    function stagger(index) {
        if (reduced || motionIntensity === "off") return 0
        const step = motionIntensity === "subtle" ? 12 : 24
        return ms(Math.min(index, 16) * step)
    }

    // Yugen list/grid entrance stagger: 16ms per row modulo 5 (8ms subtle, 0 when off/reduced).
    function staggerMs(row) {
        if (reduced || motionIntensity === "off") return 0
        const step = motionIntensity === "subtle" ? 8 : 16
        return (Math.max(0, row) % 5) * step
    }

    // Yugen Pulse inward press dip (1.0 when off/reduced, 0.985 subtle, 0.96 full by default).
    function pulseScale(pressed, depth) {
        if (reduced || motionIntensity === "off" || !pressed) return 1.0
        const full = typeof depth === "number" && isFinite(depth) && depth > 0 && depth < 1 ? depth : 0.96
        if (motionIntensity === "subtle") return 1.0 - (1.0 - full) * 0.375
        return full
    }

    // How a dialog, a sheet or a panel comes and goes: the same everywhere
    // (some used to appear and vanish in one frame).
    readonly property Transition popIn: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: motion.motionIntensity === "off" ? 0 : motion.normal; easing.type: Easing.OutCubic }
            NumberAnimation {
                property: "scale"
                from: motion.motionIntensity === "off" ? 1 : (motion.motionIntensity === "subtle" ? 0.98 : 0.95)
                to: 1
                duration: motion.motionIntensity === "off" ? 0 : (motion.motionIntensity === "subtle" ? motion.normal : motion.slow)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: motion.motionIntensity === "subtle" ? motion.smoothSettle : motion.spring
            }
        }
    }
    readonly property Transition popOut: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: motion.motionIntensity === "off" ? 0 : motion.fast; easing.type: Easing.OutCubic }
            NumberAnimation {
                property: "scale"
                to: motion.motionIntensity === "off" ? 1 : (motion.motionIntensity === "subtle" ? 0.99 : 0.97)
                duration: motion.motionIntensity === "off" ? 0 : motion.fast
                easing.type: motion.motionIntensity === "subtle" ? Easing.OutCubic : Easing.InQuad
            }
        }
    }
}
