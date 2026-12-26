import QtQuick
import Scancore

// The audiobook being heard on the TV: its cover, how far the chapter and
// the book are and the buttons, with the chapters at the right.
TvStage {
    id: page
    // (TvShell: opened once.)
    readonly property bool nowPlaying: true
    property var tv: null
    Connections {
        target: Audiobooks
        function onBookChanged() { if (!Audiobooks.active && page.tv && page.tv.page === page) page.tv.back() }
    }
    function times(speed) { return String(Math.round(speed * 100) / 100) + "×" }
    function remaining(seconds) { return seconds < 0 ? "" : "−" + Tv.clock(seconds) }

    // --------------------------------------------------------------- scrub
    property bool scrubbing: false
    property real scrubTo: 0
    property int repeats: 0
    readonly property real shownAt: scrubbing ? scrubTo : Audiobooks.chapterAt
    function scrub(d, again) {
        if (Audiobooks.chapterLength <= 0) return
        if (!scrubbing) { scrubTo = Audiobooks.chapterAt; scrubbing = true; repeats = 0 }
        repeats = again ? repeats + 1 : 0
        scrubTo = Math.max(0, Math.min(Audiobooks.chapterLength - 1, scrubTo + d * Math.min(80, 20 * (1 + Math.floor(repeats / 8)))))
        settleScrub.restart()
    }
    function commitScrub() { settleScrub.stop(); if (scrubbing) { scrubbing = false; Audiobooks.seekInChapter(scrubTo) } }
    Timer { id: settleScrub; interval: 900; onTriggered: page.commitScrub() }

    // --------------------------------------------------------------- focus
    // "side", "bar" or "buttons".
    property string zone: "buttons"
    property int button: 1
    readonly property var stops: [backButton, playButton, onButton, speedButton, sleepButton]
    function focusIn() {
        if (zone === "side") side.forceActiveFocus()
        else if (zone === "bar") bar.forceActiveFocus()
        else stops[button].forceActiveFocus()
    }
    function go(z) { zone = z; focusIn() }
    Keys.onPressed: (event) => {
        const k = event.key
        if (k !== Qt.Key_Up && k !== Qt.Key_Down && k !== Qt.Key_Left && k !== Qt.Key_Right) return
        event.accepted = true
        if (zone === "buttons") {
            if (k === Qt.Key_Up) go("bar")
            else if (k !== Qt.Key_Down) { button = Math.max(0, Math.min(stops.length - 1, button + (k === Qt.Key_Left ? -1 : 1))); focusIn() }
        } else if (zone === "bar") {
            if (k === Qt.Key_Left || k === Qt.Key_Right) scrub(k === Qt.Key_Left ? -1 : 1, event.isAutoRepeat)
            else { commitScrub(); if (k === Qt.Key_Down || side.visible) go(k === Qt.Key_Up ? "side" : "buttons") }
        }
    }
    function back() {
        if (!scrubbing) return false
        settleScrub.stop()
        scrubbing = false
        return true
    }
    Component.onCompleted: { enter(100); side.jump(Audiobooks.chapter) }

    function askSpeed() {
        tv.ask({ title: qsTranslate("NativePlayer", "Speed"), selected: Audiobooks.speed,
                 options: [0.5, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3].map(s => ({ value: s, label: times(s) })),
                 onPick: (s) => Audiobooks.speed = s })
    }
    function askSleep() {
        const word = (text) => qsTranslate("NovelReader", text)
        tv.ask({ title: word("Sleep timer"), selected: Audiobooks.sleepMode === "off" ? 0 : Audiobooks.sleepMode === "chapter" ? -1 : undefined,
                 options: [{ value: 0, label: word("Off") }, { value: 15, label: word("In 15 minutes") }, { value: 30, label: word("In 30 minutes") },
                           { value: 45, label: word("In 45 minutes") }, { value: 60, label: word("In an hour") }, { value: -1, label: word("At the end of the chapter") }],
                 onPick: (n) => Audiobooks.setSleep(n) })
    }

    component Small: Text {
        color: Tv.textMuted
        textFormat: Text.PlainText
        font.family: Tv.sans
        font.pixelSize: 22
        font.features: ({ "tnum": 1 })
    }
    component Jump: TvButton {
        id: jump
        property bool ahead: false
        anchors.verticalCenter: parent.verticalCenter
        icon: ahead ? "rotate-cw" : "rotate-ccw"
        iconSize: 42
        Accessible.name: ahead ? qsTranslate("JumpButton", "Forward 20 seconds") : qsTranslate("JumpButton", "Back 20 seconds")
        onActivated: Audiobooks.jump(ahead ? 20 : -20)
        Text {
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 1
            text: "20"
            color: jump.ink
            font.family: Tv.sans
            font.pixelSize: 14
            font.weight: Font.Bold
        }
    }

    // ---------------------------------------------------------------- book
    Item {
        anchors.fill: parent
        opacity: page.rise(0)
        Cover {
            x: 120
            y: 112
            width: 500
            height: 500
            radius: 24
            source: Audiobooks.cover
            title: Audiobooks.title
            titleSize: 40
            titleMargin: 48
            pixelScale: Tv.unit
            tint: Tv.surface2
            scale: Audiobooks.playing ? 1 : 0.96
            Behavior on scale { NumberAnimation { duration: Tv.settle; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        }
        TvSongs {
            id: side
            visible: Audiobooks.chapters.length > 1
            x: 940
            y: 88
            width: 864
            height: 690
            foot: 0
            numbers: true
            menus: false
            // (A title that says its number itself: once is enough.)
            rows: Array.from(Audiobooks.chapters).map((c, i) => ({ id: "chapter " + i, title: c.title.replace(new RegExp("^0*" + (i + 1) + "\\s*[.)-]\\s*(?=\\S)"), ""), duration: c.seconds, here: i === Audiobooks.chapter }))
            // The chapter heard stays in sight while the list is only looked at.
            readonly property int heard: Audiobooks.chapter
            onHeardChanged: if (!activeFocus) Qt.callLater(() => { if (side && !side.activeFocus) side.jump(side.heard) })
            onActiveFocusChanged: if (activeFocus) page.zone = "side"
            onLeaving: (d) => page.go(d === "left" ? "buttons" : "bar")
            onPlayed: (i) => Audiobooks.goToChapter(i)
        }
    }
    Column {
        x: 120
        y: 640
        width: 760
        opacity: page.rise(60)
        transform: Translate { y: page.lift(60) }
        Text {
            width: parent.width
            text: Audiobooks.title
            textFormat: Text.PlainText
            color: Tv.text
            elide: Text.ElideRight
            font.family: Tv.display
            font.pixelSize: 56
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -1
        }
        Text {
            width: parent.width
            topPadding: 6
            text: Audiobooks.error || [Audiobooks.author, Audiobooks.chapters.length > 1 ? Audiobooks.chapterTitle : ""].filter(Boolean).join(" · ")
            textFormat: Text.PlainText
            color: Audiobooks.error ? PlayerLook.warning : Tv.textMuted
            elide: Text.ElideRight
            font.family: Tv.sans
            font.pixelSize: 26
        }
    }

    Item {
        width: parent.width
        height: parent.height
        opacity: page.rise(120)
        transform: Translate { y: page.lift(120) }

        // The chapter.
        TvControl {
            id: bar
            x: 120
            y: 792
            width: parent.width - 240
            height: 46
            Accessible.role: Accessible.Slider
            Accessible.name: qsTranslate("TvNowPlaying", "Position")
            onActiveFocusChanged: { if (activeFocus) page.zone = "bar"; else page.commitScrub() }
            onActivated: { if (page.scrubbing) page.commitScrub(); else Audiobooks.toggle() }
            readonly property real part: Audiobooks.chapterLength > 0 ? Math.max(0, Math.min(1, page.shownAt / Audiobooks.chapterLength)) : 0
            Small { anchors.verticalCenter: parent.verticalCenter; text: Tv.clock(page.shownAt) }
            Small {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: page.remaining(page.scrubbing ? (Audiobooks.chapterLength - page.scrubTo) / Audiobooks.speed : Audiobooks.chapterLeft)
            }
            Item {
                id: line
                x: 110
                width: parent.width - 220
                height: parent.height
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: bar.focused ? 10 : 6
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.18)
                    Rectangle { width: parent.width * bar.part; height: parent.height; radius: height / 2; color: bar.focused ? Tv.focus : Tv.textSoft }
                }
                Rectangle {
                    visible: bar.focused
                    x: line.width * bar.part - 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    radius: 14
                    color: Tv.focus
                }
            }
        }
        // The book.
        Item {
            visible: Audiobooks.chapters.length > 1
            x: 120
            y: 978
            width: parent.width - 240
            height: 30
            Small { anchors.verticalCenter: parent.verticalCenter; text: Math.floor(Audiobooks.part * 100) + "%" }
            Small { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: page.remaining(Audiobooks.bookLeft) }
            Rectangle {
                x: 110
                width: parent.width - 220
                height: 4
                radius: 2
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(1, 1, 1, 0.14)
                Rectangle { width: parent.width * Math.max(0, Math.min(1, Audiobooks.part)); height: parent.height; radius: 2; color: Tv.textMuted }
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 860
            spacing: 18
            Jump { id: backButton; onActiveFocusChanged: if (activeFocus) page.button = 0 }
            TvButton {
                id: playButton
                size: 88
                iconSize: 36
                icon: Audiobooks.playing ? "pause" : "play"
                kind: "primary"
                Accessible.name: Audiobooks.playing ? qsTranslate("TvNowPlaying", "Pause") : qsTranslate("TvNowPlaying", "Play")
                onActiveFocusChanged: if (activeFocus) page.button = 1
                onActivated: Audiobooks.toggle()
            }
            Jump { id: onButton; ahead: true; onActiveFocusChanged: if (activeFocus) page.button = 2 }
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 120
            y: 868
            spacing: 12
            TvButton {
                id: speedButton
                icon: "gauge"
                text: page.times(Audiobooks.speed)
                kind: "plain"
                Accessible.name: qsTranslate("NativePlayer", "Speed")
                onActiveFocusChanged: if (activeFocus) page.button = 3
                onActivated: page.askSpeed()
            }
            TvButton {
                id: sleepButton
                icon: "moon"
                text: Audiobooks.sleepMode === "minutes" ? Tv.clock(Audiobooks.sleepLeft) : Audiobooks.sleepMode === "chapter" ? page.remaining(Audiobooks.chapterLeft) : ""
                kind: "plain"
                on: Audiobooks.sleepMode !== "off"
                Accessible.name: qsTranslate("NovelReader", "Sleep timer")
                onActiveFocusChanged: if (activeFocus) page.button = 4
                onActivated: page.askSleep()
            }
        }
    }
}
