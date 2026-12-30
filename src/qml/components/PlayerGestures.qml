import QtQuick
import Scancore

// Touch and mouse on the picture (NativePlayer), and what each does while it
// does it. Phones: a tap shows or hides the controls; a double tap at a side
// skips ten seconds, and each further tap there ten more; in the middle it
// pauses. Sideways seeks, up and down at the left changes the brightness and
// at the right the volume, past full too; in the middle it goes in and out
// of full screen. Held, it plays at 2×, and sliding then changes the speed.
// Two fingers zoom, and stop where the picture fills the screen. Computers:
// a click pauses, a double click goes full screen, the wheel is the volume.
Item {
    id: hands
    required property var np
    readonly property var player: np.player
    // A finger is on it: a gesture's own signs instead of the buttons.
    readonly property bool busy: touch.gesture !== "" || pinch.active || skipping.running
    // The picture's size: 1 is all of it on the screen.
    property real zoom: 1
    property point pan: Qt.point(0, 0)
    // The size at which no bar is left.
    readonly property real fill: {
        const a = player && player.loaded ? player.pictureAspect : 0, w = np.width / Math.max(1, np.height)
        return a > 0 ? Math.max(a / w, w / a) : 1
    }
    function resetZoom() {
        zoom = 1
        pan = Qt.point(0, 0)
        player.setZoom(1, 0, 0)
    }
    // A key or button's doing, said for a moment at the top.
    function say(text) {
        note.text = text
        noteTimer.restart()
    }

    function resetGesture() {
        holdTimer.stop()
        clickDelay.stop()
        if (touch.gesture === "hold") player.speed = touch.speedBefore
        touch.gesture = ""
    }
    // Skips that follow each other add up from where the first began.
    readonly property int seekStep: {
        const n = Number(App.settings.playerSeekStep)
        return [5, 10, 15, 30].indexOf(n) >= 0 ? n : 10
    }
    readonly property real holdRate: {
        const n = Number(App.settings.playerHoldRate)
        return [1.5, 2, 2.5, 3].indexOf(n) >= 0 ? n : 2
    }
    property int skipSide: 0
    property int skipped: 0
    property real skipFrom: 0
    function skip(side) {
        if (skipSide !== side || !skipping.running) {
            skipSide = side
            skipped = 0
            skipFrom = player.position
        }
        skipped += seekStep
        skipping.restart()
        np.manuallySeeking()
        player.seek(Math.max(0, Math.min(player.duration > 0 ? player.duration : Infinity, skipFrom + side * skipped)))
        np.stirred()
    }
    Timer { id: skipping; interval: 750 }

    MouseArea {
        id: touch
        objectName: "playerGestures"
        anchors.fill: parent
        enabled: hands.enabled
        acceptedButtons: Qt.LeftButton
        readonly property bool holdSeek: swipes && App.settings.playerHoldSeek === true
        readonly property bool swipes: np.phone && App.settings.playerSwipes !== false
        // What a press turned into: "" (still a tap), "seek", "brightness",
        // "volume", "hold" (faster while held), "ready" (held, to seek) or
        // "done" (nothing more until it is let go).
        property string gesture: ""
        property point start
        property real startLevel: 0
        property real level: 0
        property real seekStart: 0
        property real seekTo: 0
        property real speedBefore: 1
        // Held: the speeds a slide goes through.
        readonly property var rates: [0.5, 0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4]
        property int rate: 5
        property int rateFrom: 5
        property real rateX: 0
        Timer { id: clickDelay; interval: 240; onTriggered: np.phone ? np.tapped() : np.togglePause() }
        Timer {
            id: holdTimer
            interval: 450
            onTriggered: {
                if (!np.phone || !touch.enabled || !touch.pressed || touch.gesture !== "" || !player.loaded) return
                if (App.settings.playerHoldSpeed === false || player.paused) {
                    if (touch.holdSeek) touch.gesture = "ready"
                    return
                }
                touch.gesture = "hold"
                touch.speedBefore = player.speed
                const target = hands.holdRate
                const idx = touch.rates.indexOf(target)
                touch.rate = touch.rateFrom = idx >= 0 ? idx : touch.rates.indexOf(2)
                touch.rateX = touch.mouseX
                player.speed = target
                App.tick()
                clickDelay.stop()
            }
        }
        // Also after a pinch took the finger.
        function begin(mouse) {
            hands.resetGesture()
            start = Qt.point(mouse.x, mouse.y)
            holdTimer.restart()
        }
        onPressed: (mouse) => begin(mouse)
        onPositionChanged: (mouse) => {
            const dx = mouse.x - start.x, dy = mouse.y - start.y
            const held = gesture === "hold" || gesture === "ready"
            if (gesture === "hold" && !holdSeek) {
                const at = Math.max(0, Math.min(rates.length - 1, rateFrom + Math.round((mouse.x - rateX) / 46)))
                if (at !== rate) { rate = at; player.speed = rates[at]; App.tick() }
                return
            }
            if ((gesture === "" || (held && holdSeek && Math.abs(dx) > Math.abs(dy))) &&
                    swipes && Math.max(Math.abs(dx), Math.abs(dy)) > 18) {
                holdTimer.stop()
                // The system's own edges, in full screen: its bars and shade.
                const edge = np.fullScreen && (start.y < 28 || start.y > height - 20)
                if (Math.abs(dx) > Math.abs(dy)) {
                    if (gesture === "hold") player.speed = speedBefore
                    gesture = player.duration > 0 && (!holdSeek || held) ? "seek" : "done"
                    seekStart = player.position
                } else if (edge) {
                    gesture = "done"
                } else if (start.x > width / 3 && start.x < width * 2 / 3) {
                    gesture = "full"
                } else if (start.x < width / 2 && App.screenBrightness() >= 0) {
                    gesture = "brightness"
                    startLevel = App.screenBrightness()
                } else {
                    gesture = "volume"
                    startLevel = player.volume > 100 ? player.volume / 100 : App.mediaVolume()
                }
            }
            if (gesture === "seek") {
                // The width of the screen is a minute and a half.
                seekTo = Math.max(0, Math.min(player.duration, seekStart + dx / width * 90))
            } else if (gesture === "brightness") {
                level = Math.max(0, Math.min(1, startLevel - dy / (height * 0.8)))
                App.setScreenBrightness(level)
            } else if (gesture === "volume") {
                // Past full, the player itself turns it up (to 130 %).
                level = Math.max(0, Math.min(1.3, startLevel - dy / (height * 0.8)))
                App.setMediaVolume(Math.min(1, level))
                player.volume = Math.max(100, Math.round(level * 100))
            } else if (gesture === "full" && Math.abs(dy) > 70) {
                gesture = "done"
                if ((dy < 0) !== np.fullScreen) { App.tick(); np.fullScreenRequested() }
            }
        }
        onReleased: {
            holdTimer.stop()
            if (gesture === "seek") { np.manuallySeeking(); player.seek(seekTo) }
            if (gesture === "hold") player.speed = speedBefore
            if (gesture !== "") np.stirred()
        }
        onCanceled: hands.resetGesture()
        function sideOf(x) { return !np.phone || App.settings.playerDoubleTapSeek === false ? 0 : x < width / 3 ? -1 : x > 2 * width / 3 ? 1 : 0 }
        onClicked: (mouse) => {
            if (gesture !== "") { gesture = ""; return }
            // One more after a double tap.
            if (skipping.running && sideOf(mouse.x) === hands.skipSide) { hands.skip(hands.skipSide); return }
            clickDelay.restart()
        }
        onDoubleClicked: (mouse) => {
            clickDelay.stop()
            if (gesture !== "") { gesture = ""; return }
            if (!np.phone) { np.fullScreenRequested(); return }
            const side = sideOf(mouse.x)
            if (side) hands.skip(side)
            else np.togglePause()
        }
        // A notch is five, a touchpad goes one by one.
        property real wheelRest: 0
        onWheel: (wheel) => {
            if (np.phone) { wheel.accepted = false; return }
            wheelRest += wheel.angleDelta.y / 24
            const by = Math.trunc(wheelRest)
            if (!by) return
            wheelRest -= by
            np.changeVolume(by)
        }
    }

    FingerZoom {
        id: pinch
        enabled: hands.enabled && np.phone && np.fullScreen && player.loaded
        property real from: 1
        property point panFrom
        onActiveChanged: {
            if (active) {
                hands.resetGesture()
                touch.gesture = "done"
                // Carried on from what it is now, filled or not.
                const kind = np.fit
                if (kind === "crop" && hands.zoom === 1) hands.zoom = hands.fill
                from = hands.zoom
                panFrom = hands.pan
                hands.place(from, panFrom)
                if (kind !== "fit") np.keepFit("fit")
                return
            }
            touch.gesture = ""
            if (hands.fill > 1.02 && Math.abs(hands.zoom - hands.fill) < 0.001) {
                np.keepFit("crop")
                hands.resetZoom()
            } else if (hands.zoom <= 1) hands.resetZoom()
            np.stirred()
        }
        onActiveScaleChanged: if (active) move()
        onActiveTranslationChanged: if (active) move()
        function move() {
            let z = Math.max(1, Math.min(5, from * activeScale))
            // It stays a moment at the whole picture, and where it fills.
            for (const stop of [1, hands.fill])
                if (Math.abs(z / stop - 1) < 0.05) z = stop
            if (z !== hands.zoom && (z === hands.fill || z === 1)) App.tick()
            hands.place(z, Qt.point(panFrom.x + activeTranslation.x, panFrom.y + activeTranslation.y))
        }
    }
    // The picture at `z` times all of it, moved by `by`, never past its edge.
    function place(z, by) {
        const a = player.pictureAspect || np.width / np.height, w = np.width, h = np.height
        const pw = (a > w / h ? w : h * a) * z, ph = pw / a
        const mx = Math.max(0, (pw - w) / 2), my = Math.max(0, (ph - h) / 2)
        zoom = z
        pan = Qt.point(Math.max(-mx, Math.min(mx, by.x)), Math.max(-my, Math.min(my, by.y)))
        player.setZoom(z, pan.x / pw, pan.y / ph)
    }

    // ------------------------------------------------------ what it is doing
    // A skip: that side of the picture, and how far it has come.
    Item {
        id: skipShade
        readonly property bool ahead: hands.skipSide > 0
        x: ahead ? parent.width - width : 0
        width: Math.min(parent.width * 0.36, 320)
        height: np.height
        clip: true
        visible: opacity > 0.01
        opacity: skipping.running ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
        Rectangle {
            readonly property real size: parent.height * 1.7
            x: skipShade.ahead ? 0 : parent.width - width
            y: (parent.height - height) / 2
            width: Math.max(size, parent.width * 2)
            height: size
            radius: size / 2
            color: Qt.rgba(1, 1, 1, 0.13)
        }
        Column {
            anchors.centerIn: parent
            spacing: 6
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: -8
                Repeater {
                    model: 3
                    Icon {
                        id: chevron
                        required property int index
                        // Lit one after the other, the way it goes.
                        readonly property int turn: skipShade.ahead ? index : 2 - index
                        name: skipShade.ahead ? "chevron-right" : "chevron-left"
                        size: 22
                        color: "white"
                        opacity: 0.35
                        SequentialAnimation {
                            running: skipping.running && !Motion.reduced
                            loops: Animation.Infinite
                            PauseAnimation { duration: chevron.turn * 110 }
                            NumberAnimation { target: chevron; property: "opacity"; to: 1; duration: 140 }
                            NumberAnimation { target: chevron; property: "opacity"; to: 0.35; duration: 220 }
                            PauseAnimation { duration: (2 - chevron.turn) * 110 }
                        }
                    }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("%1 seconds").arg(hands.skipped)
                color: "white"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
        }
    }

    component Pill: Rectangle {
        property alias text: pillText.text
        anchors.horizontalCenter: parent.horizontalCenter
        width: pillText.implicitWidth + 30
        height: 36
        radius: PlayerLook.pill(height)
        color: PlayerLook.sign
        Text {
            id: pillText
            anchors.centerIn: parent
            color: "white"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
    }

    // Seeking: where to, and how far that is.
    Column {
        anchors.centerIn: parent
        visible: touch.gesture === "seek"
        spacing: 4
        readonly property real delta: touch.seekTo - touch.seekStart
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(seekText.implicitWidth, seekDelta.implicitWidth) + 40
            height: 64
            radius: Theme.radiusXl
            color: PlayerLook.sign
            Text {
                id: seekText
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                text: np.formatTime(touch.seekTo)
                color: "white"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXl
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            Text {
                id: seekDelta
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 9
                text: (parent.parent.delta < 0 ? "−" : "+") + np.formatTime(Math.abs(parent.parent.delta))
                color: PlayerLook.dim
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.features: { "tnum": 1 }
            }
        }
    }
    // (Its place in the whole, as the controls stay away.)
    Rectangle {
        visible: touch.gesture === "seek" && !np.controlsShown
        anchors.bottom: parent.bottom
        width: parent.width
        height: 3
        color: Qt.rgba(1, 1, 1, 0.22)
        Rectangle { width: parent.width * touch.seekTo / Math.max(1, player.duration); height: parent.height; color: PlayerLook.accent }
    }

    // Brightness and volume: at the top in the middle, or on a phone held
    // upright at the side across from the finger (Settings, off by default).
    Rectangle {
        id: levelSign
        objectName: "levelSign"
        readonly property bool bright: touch.gesture === "brightness"
        readonly property bool upright: App.settings.playerSideLevels === true && (np.small || np.narrow)
        visible: bright || touch.gesture === "volume"
        x: !upright ? (parent.width - width) / 2 : bright ? parent.width - width - 32 : 32
        y: upright ? (parent.height - height) / 2 : np.topLift + (np.height < 300 ? 12 : 24)
        width: upright ? 48 : Math.min(260, parent.width - 48)
        height: upright ? Math.min(210, parent.height * 0.72) : 44
        radius: PlayerLook.pill(Math.min(width, height))
        color: PlayerLook.sign
        Icon {
            id: levelIcon
            x: levelSign.upright ? (parent.width - width) / 2 : 16
            y: levelSign.upright ? parent.height - height - 13 : (parent.height - height) / 2
            name: levelSign.bright ? "sun" : touch.level === 0 ? "volume-x" : "volume-2"
            size: 18
            color: "white"
        }
        Rectangle {
            x: levelSign.upright ? (parent.width - width) / 2 : levelIcon.x + levelIcon.width + 12
            y: levelSign.upright ? levelText.y + levelText.height + 8 : (parent.height - height) / 2
            width: levelSign.upright ? 4 : levelText.x - 10 - x
            height: levelSign.upright ? levelIcon.y - 10 - y : 4
            radius: 2
            color: Qt.rgba(1, 1, 1, 0.25)
            Rectangle {
                anchors.bottom: parent.bottom
                width: levelSign.upright ? parent.width : parent.width * Math.min(1, touch.level)
                height: levelSign.upright ? parent.height * Math.min(1, touch.level) : parent.height
                radius: 2
                color: touch.level > 1 ? "#fbbf24" : "white"
            }
        }
        Text {
            id: levelText
            x: levelSign.upright ? (parent.width - width) / 2 : parent.width - width - 16
            y: levelSign.upright ? 12 : (parent.height - height) / 2
            width: 28
            horizontalAlignment: levelSign.upright ? Text.AlignHCenter : Text.AlignRight
            text: Math.round(touch.level * 100)
            color: "white"
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
    }

    // Held: the speed, among those a slide reaches.
    Pill {
        y: 24
        visible: touch.gesture === "hold"
        height: 50
        width: Math.max(150, 30 + touch.rates.length * 13)
        Item {
            anchors.fill: parent
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                text: (touch.rates[touch.rate] || 2) + "×"
                color: "white"
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                font.features: { "tnum": 1 }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                spacing: 7
                visible: !touch.holdSeek
                Repeater {
                    model: touch.rates.length
                    Rectangle {
                        required property int index
                        width: 5
                        height: 5
                        radius: 2.5
                        color: "white"
                        opacity: index === touch.rate ? 1 : 0.3
                    }
                }
            }
        }
    }
    Pill {
        y: 24
        visible: pinch.active
        text: Math.abs(hands.zoom - 1) < 0.001 ? qsTr("Fit") : Math.abs(hands.zoom - hands.fill) < 0.001 ? qsTr("Fills the screen")
              : Math.round(hands.zoom * 100) + " %"
    }
    Pill {
        id: note
        y: np.topLift + 24
        visible: opacity > 0.01
        opacity: noteTimer.running ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        Timer { id: noteTimer; interval: 1000 }
    }
}
