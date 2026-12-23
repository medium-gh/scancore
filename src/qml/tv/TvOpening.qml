import QtQuick
import QtQuick.Shapes
import Scancore

// The TV's opening, SCANCORE's signature (and the time the first screen
// loads behind it). On black: a line of light along the mark's seam
// splits and scans the mark in from the middle; the lockup opens, the
// name sliding out from behind the mark; it holds until the first screen
// is ready (a thin loader if that takes long) and then shrinks into the
// corner, where every screen keeps it, as the first screen rises in.
//
// One clock drives it all (ms, the canvas's timeline):
//   beam 200–600 · scan 600–1250 · open 1500–2300 · exit 3000–3850,
//   held at 3000 until `ready`.
Item {
    id: opening
    // Laid out on the TV's 1080p canvas.
    anchors.fill: parent

    // The first screen has what it needs (the shell says so).
    property bool ready: false
    // The first screen rises in now (the lockup is on its way to the corner).
    signal entering()
    // The lockup is in the corner: the first screen's own takes over.
    signal finished()

    property real t: 0
    property real held: 0
    // The loader, when the wait runs long: shown, then faded before the exit.
    property bool waitShown: false
    property real fadeLeft: 0
    property bool enteredSent: false
    property int frames: 0

    readonly property bool still: Tv.still
    readonly property real exitAt: still ? 1600 : 3000
    readonly property real exitLength: still ? 500 : 850
    // When the first screen starts rising (ms after the exit begins): the
    // picker sits low enough to rise early; Home's titles wait for the
    // lockup to have nearly reached the corner.
    property real enterLead: 350
    readonly property real enterAt: exitAt + (still ? 100 : enterLead)
    readonly property real endAt: exitAt + exitLength

    // How fast it runs to the held lockup: whole on the day's first start,
    // brisk on the others, and in a blink once a key is pressed.
    property real pace: 1
    function skip() { pace = 6 }

    // Where the big lockup starts (its visual centre a little above the
    // screen's) and where the corner one is.
    readonly property real startX: Math.round((width - 1006) / 2)
    readonly property real startY: 466

    // Tests: the timeline held at a moment (Main's tvOpeningAt).
    readonly property real pinnedAt: Window.window && Window.window.tvOpeningAt !== undefined ? Window.window.tvOpeningAt : -1
    onPinnedAtChanged: if (pinnedAt >= 0) {
        t = Math.min(endAt, pinnedAt)
        if (!enteredSent && t >= enterAt) { enteredSent = true; entering() }
        if (t >= endAt) finished()
    }

    FrameAnimation {
        running: opening.visible && opening.t < opening.endAt && opening.pinnedAt < 0
        onTriggered: {
            // The window's first frames come slowly while the app builds:
            // the timeline starts once they settle, and a long frame never
            // skips a step.
            if (++opening.frames < 3) return
            const step = Math.min(frameTime * 1000, 34) * (opening.t < opening.exitAt ? opening.pace : 1)
            if (opening.t < opening.exitAt) {
                opening.t = Math.min(opening.exitAt, opening.t + step)
                return
            }
            if (!opening.ready) {
                opening.held += step
                if (opening.held > 400) opening.waitShown = true
                return
            }
            if (opening.waitShown) {
                opening.waitShown = false
                opening.fadeLeft = Tv.ms(250)
            }
            if (opening.fadeLeft > 0) {
                opening.fadeLeft -= step
                return
            }
            if (!opening.gliding) opening.glide()
            opening.t = Math.min(opening.endAt, opening.t + step)
            if (!opening.enteredSent && opening.t >= opening.enterAt) {
                opening.enteredSent = true
                opening.entering()
            }
        }
    }

    // The trip to the corner runs on the render thread: the first screen
    // coming in (its rows, pictures and focus) works on the interface
    // thread at the same time, and must not hold the lockup back.
    property bool gliding: false
    function glide() {
        gliding = true
        // Where the timeline left them, as values (the animators own them now).
        lockup.x = lockup.x
        lockup.y = lockup.y
        lockup.scale = lockup.scale
        cover.opacity = cover.opacity
        glideAnimation.start()
    }
    readonly property var exitCurve: still ? [0.4, 0, 0.2, 1, 1, 1] : Tv.shrink
    ParallelAnimation {
        id: glideAnimation
        XAnimator { target: lockup; to: 96; duration: opening.exitLength; easing.type: Easing.BezierSpline; easing.bezierCurve: opening.exitCurve }
        YAnimator { target: lockup; to: 66.3 - 1.2 * 0.25; duration: opening.exitLength; easing.type: Easing.BezierSpline; easing.bezierCurve: opening.exitCurve }
        ScaleAnimator { target: lockup; to: 0.25; duration: opening.exitLength; easing.type: Easing.BezierSpline; easing.bezierCurve: opening.exitCurve }
        SequentialAnimation {
            PauseAnimation { duration: Math.max(0, opening.enterAt - 150 - opening.exitAt) }
            OpacityAnimator { target: cover; to: 0; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1] }
        }
        onFinished: {
            if (!opening.enteredSent) { opening.enteredSent = true; opening.entering() }
            opening.t = opening.endAt
            opening.finished()
        }
    }

    // ---------------------------------------------------------------- steps
    readonly property real pushIn: still ? 1 : Tv.phase(t, 0, 2600, [0.25, 0.6, 0.3, 1])
    readonly property real beamGrow: Tv.phase(t, 200, 400, [0.25, 1, 0.5, 1])
    readonly property real scan: still ? 1 : Tv.phase(t, 600, 650, [0.45, 0, 0.2, 1])
    readonly property real beamFade: Tv.phase(t, 1120, 280, [0.5, 0, 0.75, 0])
    readonly property real open: still ? 1 : Tv.phase(t, 1500, 800, [0.65, 0, 0.25, 1])
    readonly property real exit: Tv.phase(t, exitAt, exitLength, still ? [0.4, 0, 0.2, 1] : [0.7, 0, 0.2, 1])
    readonly property real fadeIn: still ? Tv.phase(t, 0, 300, [0.4, 0, 0.2, 1]) : 1

    Rectangle {
        id: cover
        anchors.fill: parent
        color: Tv.bg
        // Gone as the first screen comes in under the lockup.
        opacity: 1 - Tv.phase(opening.t, opening.enterAt - 150, 500, [0.4, 0, 0.2, 1])
    }

    // The lockup: scaled from its top left into the corner.
    Item {
        id: lockup
        x: Tv.mix(opening.startX, 96, opening.exit)
        y: Tv.mix(opening.startY, 66.3 - 1.2 * 0.25, opening.exit)
        width: 1035
        height: 122.4
        scale: Tv.mix(1, 0.25, opening.exit)
        transformOrigin: Item.TopLeft
        opacity: opening.fadeIn

        Item {
            id: push
            width: parent.width
            height: parent.height
            // A slow push in, about the lockup's visual centre (503, 61).
            scale: Tv.mix(0.94, 1, opening.pushIn)
            transformOrigin: Item.TopLeft
            x: 503 * (1 - scale)
            y: 61 * (1 - scale)

            // The mark, scanned in from the middle, then slid left.
            Item {
                id: markBox
                x: 381 * (1 - opening.open)
                y: 1.2
                width: 244
                height: 120

                Item {
                    // The part shown so far: a band from the seam out.
                    x: -2
                    width: 248
                    height: 120 * opening.scan
                    y: (120 - height) / 2
                    clip: true
                    Image {
                        x: 2
                        y: -parent.y
                        width: 244
                        height: 120
                        source: App.icon("scancore-mark", "#f2f2f3")
                        sourceSize.width: Math.ceil(244 * Tv.unit * Screen.devicePixelRatio)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                }

                // The beams: one line along the seam, then two, travelling
                // to the mark's top and bottom edges.
                Repeater {
                    model: [-1, 1]
                    Rectangle {
                        required property int modelData
                        visible: !opening.still && opening.t >= 200 && opening.beamFade < 1
                        x: -40
                        width: 324
                        height: 2
                        radius: 1
                        color: "#ffffff"
                        y: 59 + (modelData < 0 ? -61 : 61) * opening.scan
                        opacity: 1 - opening.beamFade
                        transform: Scale {
                            origin.x: 162
                            xScale: opening.beamGrow * (1 - 0.45 * opening.beamFade)
                        }
                    }
                }
            }

            // The name, sliding out from behind the mark.
            Item {
                readonly property real closed: 1 - opening.open
                x: 320 + 305 * closed
                y: -20
                width: 760
                height: 162.4
                clip: true
                Text {
                    id: word
                    // Wholly behind the mark while closed (the design's 686,
                    // or more where the font runs wider).
                    x: -Math.max(686, word.implicitWidth + 2) * parent.closed
                    y: 20
                    height: 122.4
                    verticalAlignment: Text.AlignVCenter
                    text: "SCANCORE"
                    color: Tv.text
                    font.family: Tv.display
                    font.pixelSize: 96
                    font.weight: Font.DemiBold
                    // Space Grotesk is a variable font: its weight axis, set outright.
                    font.variableAxes: ({ "wght": 600 })
                    font.letterSpacing: 28.8
                }
            }
        }
    }

    // Loading runs long: a ring under the lockup, its arc turning. Both
    // turn on the render thread, so the wait looks steady however busy
    // loading keeps the app.
    Item {
        id: waiting
        readonly property int size: 44
        readonly property real line: 3
        x: Math.round((opening.width - size) / 2)
        y: 700
        width: size
        height: size
        opacity: opening.waitShown ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: opening.waitShown ? Tv.ms(400) : Tv.ms(250); easing.type: Easing.OutCubic } }

        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Tv.surface3
                strokeWidth: waiting.line
                fillColor: "transparent"
                PathAngleArc {
                    centerX: waiting.size / 2
                    centerY: waiting.size / 2
                    radiusX: (waiting.size - waiting.line) / 2
                    radiusY: radiusX
                    startAngle: 0
                    sweepAngle: 360
                }
            }
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            RotationAnimator on rotation {
                from: 0
                to: 360
                duration: 1100
                loops: Animation.Infinite
                running: waiting.visible && !Tv.still
            }
            ShapePath {
                strokeColor: Tv.text
                strokeWidth: waiting.line
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: waiting.size / 2
                    centerY: waiting.size / 2
                    radiusX: (waiting.size - waiting.line) / 2
                    radiusY: radiusX
                    startAngle: -90
                    sweepAngle: 96
                }
            }
        }
    }
}
