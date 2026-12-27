import QtQuick
import QtQuick.Shapes
import Scancore

// The TV's opening, SCANCORE's signature (and the time the first screen
// loads behind it). On black: the mark puts itself together out of its own
// bars (MarkBuild), and as its halves part from the middle a wall of covers
// opens up behind it. It moves over for its name, which comes up letter by
// letter; it holds until the first screen is ready (a thin loader if that
// takes long) and then shrinks into the corner, where every screen keeps
// it, as the covers sink away and the first screen rises in.
//
// One clock drives it all (ms, the canvas's timeline):
//   mark 150–1090 · covers 390–1290 · aside 950–1590 · name 1340–2180 · exit 2500–3350,
//   held at 2500 until `ready`.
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
    readonly property real exitAt: still ? 1600 : 2500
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

    readonly property bool over: t >= endAt
    FrameAnimation {
        // (Not by `t` itself, which changes while this starts.)
        running: opening.visible && !opening.over && opening.pinnedAt < 0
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
    readonly property real aside: still ? 1 : Tv.phase(t, 950, 640, [0.7, 0, 0.15, 1])
    readonly property real exit: Tv.phase(t, exitAt, exitLength, still ? [0.4, 0, 0.2, 1] : [0.7, 0, 0.2, 1])
    readonly property real fadeIn: still ? Tv.phase(t, 0, 300, [0.4, 0, 0.2, 1]) : 1

    Rectangle {
        id: cover
        anchors.fill: parent
        color: Tv.bg
        // Gone as the first screen comes in under the lockup.
        opacity: 1 - Tv.phase(opening.t, opening.enterAt - 150, 500, [0.4, 0, 0.2, 1])

        // The covers, from the line the mark parts along to the whole screen:
        // one picture, moving as one.
        Item {
            id: band
            readonly property real open: opening.still ? 1 : mark.way(240, 900)
            width: parent.width
            height: Math.round(parent.height * open / 2) * 2
            anchors.verticalCenter: parent.verticalCenter
            clip: open < 1
            Image {
                id: wall
                property real there: status === Image.Ready ? 1 : 0
                width: opening.width * 1.12
                height: Math.round(width * 1000 / 1600)
                anchors.horizontalCenter: parent.horizontalCenter
                y: (band.height - height) / 2 + (opening.still ? 0 : 46 - 0.026 * Math.min(opening.t, 3600))
                source: App.coversPicture()
                // (Painted anew while this runs: the old one stays.)
                cache: false
                asynchronous: true
                opacity: 0.62 * there * (opening.still ? opening.fadeIn : 1)
                Behavior on there { NumberAnimation { duration: 240 } }
                // Away from the eye as the first screen comes.
                scale: 1 + 0.1 * opening.exit
            }
            Rectangle {
                anchors.centerIn: parent
                width: opening.width
                height: opening.height
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.3) }
                    GradientStop { position: 0.34; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.66) }
                    GradientStop { position: 0.48; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.78) }
                    GradientStop { position: 0.62; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.66) }
                    GradientStop { position: 1; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.42) }
                }
            }
        }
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

        // The mark, in the middle until its name comes.
        MarkBuild {
            id: mark
            x: 381 * (1 - opening.aside)
            y: 1.2
            width: 244
            color: Tv.text
            density: Tv.unit * Screen.devicePixelRatio
            reach: opening.width / 2
            t: opening.still ? length : opening.t - 150
        }

        // The name, up from behind its own line, a letter after the other.
        Item {
            id: word
            readonly property string text: "SCANCORE"
            x: 320
            width: 760
            height: first.baselineOffset + 5
            clip: true
            Text { id: first; visible: false; text: word.text; height: 122.4; verticalAlignment: Text.AlignVCenter; font: face.font }
            TextMetrics {
                id: face
                font.family: Tv.display
                font.pixelSize: 96
                font.weight: Font.DemiBold
                // Space Grotesk is a variable font: its weight axis, set outright.
                font.variableAxes: ({ "wght": 600 })
                font.letterSpacing: 28.8
            }
            Repeater {
                model: word.text.length
                Text {
                    required property int index
                    readonly property real up: opening.still ? 1 : Tv.phase(opening.t, 1340 + 45 * index, 520, [0.16, 1, 0.3, 1])
                    x: before.advanceWidth
                    y: 96 * (1 - up)
                    visible: up > 0
                    height: 122.4
                    verticalAlignment: Text.AlignVCenter
                    text: word.text.charAt(index)
                    color: Tv.text
                    font: face.font
                    TextMetrics { id: before; font: face.font; text: word.text.slice(0, index) }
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
