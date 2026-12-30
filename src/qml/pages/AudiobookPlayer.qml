import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Effects
import Scancore

// The audiobook being heard, full screen, as Now Playing is for songs: its
// cover over a wash of its colours, how far the chapter is, a line for the
// whole book, play and 20 seconds back or on, and under them the chapters,
// the speed and the sleep timer. Wide windows have the chapters beside it.
Rectangle {
    id: page
    // Its colours go on under the system's bars.
    readonly property bool edgeToEdge: true
    // Glass on this page shows its blurred cover (GlassScene.backdropFor).
    property Item glassBackdrop: null
    // Retro follows the theme; the usual look is always dark over the
    // cover's colours.
    readonly property bool systemBarsDark: !Theme.retro || Theme.dark
    color: Theme.retro ? Theme.base : "#0b0b0d"

    readonly property color ink: Theme.retro ? Theme.text : "#ffffff"
    readonly property color accent: Theme.retro ? Theme.tile : PlayerLook.accent
    readonly property bool wide: width >= 760 && width > height
    // A phone on its side: the cover left, the rest right of it.
    readonly property bool low: wide && height < 560
    readonly property bool many: Audiobooks.chapters.length > 1
    readonly property bool listed: wide && !low && many
    readonly property real above: SafeArea.margins.top
    readonly property real below: SafeArea.margins.bottom

    // Closed from elsewhere (a song was started, a book is read aloud).
    Connections {
        target: Audiobooks
        function onBookChanged() { if (!Audiobooks.active) Router.leave(page) }
    }
    readonly property bool keysHere: visible && !chapterSheet.visible && !speedSheet.visible && !menu.visible
    Shortcut { sequences: Keymap.sequences("player.pause"); enabled: page.keysHere; onActivated: Audiobooks.toggle() }
    Shortcut { sequences: Keymap.sequences("player.backward"); enabled: page.keysHere; onActivated: back.click() }
    Shortcut { sequences: Keymap.sequences("player.forward"); enabled: page.keysHere; onActivated: forth.click() }

    function times(speed) { return String(Math.round(speed * 100) / 100) + "×" }
    function remaining(seconds) { return seconds < 0 ? "" : "−" + Audiobooks.clock(seconds) }

    ActionMenu { id: menu }
    function askSleep(button) {
        const word = (text) => qsTranslate("NovelReader", text)
        const mode = Audiobooks.sleepMode
        menu.openAt(button, button.width - menu.implicitWidth, -menu.implicitHeight - 8, [
            { text: word("Off"), checked: mode === "off", run: () => Audiobooks.setSleep(0) },
            { text: word("In 15 minutes"), run: () => Audiobooks.setSleep(15) },
            { text: word("In 30 minutes"), run: () => Audiobooks.setSleep(30) },
            { text: word("In 45 minutes"), run: () => Audiobooks.setSleep(45) },
            { text: word("In an hour"), run: () => Audiobooks.setSleep(60) },
            { text: word("At the end of the chapter"), checked: mode === "chapter", run: () => Audiobooks.setSleep(-1) }
        ])
    }

    // ------------------------------------------------------------ behind it
    Item {
        id: backdrop
        anchors.fill: parent
        visible: !Theme.retro
        Component.onCompleted: page.glassBackdrop = backdrop
        // Glass: the controls' card shows this (a layer).
        layer.enabled: Theme.glass
        layer.textureSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        // As Now Playing: a tiny copy of the cover, made big.
        Image {
            id: wash
            anchors.fill: parent
            visible: !Theme.glass
            source: Audiobooks.cover
            sourceSize.width: Theme.glass ? 400 : 24
            fillMode: Image.PreserveAspectCrop
            smooth: true
            asynchronous: true
            opacity: status === Image.Ready ? 0.55 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.slow } }
        }
        MultiEffect {
            anchors.fill: parent
            visible: Theme.glass && wash.status === Image.Ready
            source: wash
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 64
            saturation: 0.3
            brightness: -0.12
        }
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.rgba(0.04, 0.04, 0.05, Theme.glass ? 0.1 : 0.35) }
                GradientStop { position: 1; color: Qt.rgba(0.04, 0.04, 0.05, Theme.glass ? 0.55 : 0.9) }
            }
        }
    }

    IconButton {
        id: closer
        x: page.SafeArea.margins.left + 12
        y: page.above + 11
        z: 1
        iconName: "chevron-down"
        iconColor: page.ink
        tip: qsTranslate("NowPlayingPage", "Close")
        onClicked: Router.leave(page)
    }

    // ------------------------------------------------------------ the book
    Item {
        id: side
        x: page.SafeArea.margins.left
        y: page.above + (page.low ? 12 : 56)
        width: (page.width - x - page.SafeArea.margins.right) * (page.listed ? 0.48 : 1)
        height: page.height - y - page.below

        Cover {
            id: picture
            readonly property real room: page.low ? Math.min(side.height - 24, side.width * 0.36) : Math.min(side.width - 48, controls.y - (Theme.glass ? 52 : 40), 520)
            width: Math.max(0, room)
            height: width
            visible: width > 60
            x: page.low ? 60 : (side.width - width) / 2
            y: page.low ? (side.height - height) / 2 - 6 : Math.max(8, (controls.y - height) / 2 - (Theme.glass ? 16 : 10))
            radius: Theme.retro ? 0 : Theme.radiusXl
            source: Audiobooks.cover
            title: Audiobooks.title
            titleSize: 18
            titleMargin: 24
            scale: Audiobooks.playing ? 1 : 0.94
            Behavior on scale { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutBack } }
        }

        // Glass: all of it on one card over the blurred cover.
        GlassSurface {
            visible: Theme.glass
            anchors.fill: parent
            backdrop: backdrop
            shapes: [{ x: controls.x - 16, y: controls.y - 16, w: controls.width + 32, h: Math.max(1, controls.height + 24), r: 30 }]
        }
        Column {
            id: controls
            readonly property real edge: page.low ? picture.x + picture.width + 40 : 24
            readonly property real most: 560
            x: page.low ? edge : Math.max(24, Math.round((side.width - (page.wide ? Math.max(340, picture.width) : most)) / 2))
            width: page.low ? side.width - edge - 32 : side.width - 2 * x
            y: page.low ? (side.height - height) / 2 - 6 : side.height - height - 16
            spacing: page.low ? 10 : 14

            Column {
                width: parent.width
                spacing: 4
                Text {
                    width: parent.width
                    text: Audiobooks.title
                    textFormat: Text.PlainText
                    color: page.ink
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.compact || page.low ? 24 : 28
                    font.weight: Theme.retro ? Font.Light : Font.Bold
                    elide: Text.ElideRight
                }
                // Who wrote it, or what went wrong.
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: Audiobooks.error || Audiobooks.author
                    textFormat: Text.PlainText
                    color: Audiobooks.error ? PlayerLook.warning : Theme.alpha(page.ink, 0.7)
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    wrapMode: Audiobooks.error ? Text.Wrap : Text.NoWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
            }
            // The chapter: where it is in it, its name, and what is left.
            Column {
                width: parent.width
                spacing: 2
                ScSlider {
                    id: scrub
                    fill: page.accent
                    track: Theme.alpha(page.ink, 0.22)
                    width: parent.width
                    from: 0
                    to: Math.max(1, Audiobooks.chapterLength)
                    enabled: Audiobooks.chapterLength > 0
                    value: pressed ? value : Audiobooks.chapterAt
                    onMoved: if (!pressed) Audiobooks.seekInChapter(value)
                    onPressedChanged: if (!pressed) Audiobooks.seekInChapter(value)
                    Accessible.name: qsTranslate("NowPlayingPage", "Position")
                }
                Item {
                    width: parent.width
                    height: at.height
                    Said { id: at; text: Audiobooks.clock(scrub.pressed ? scrub.value : Audiobooks.chapterAt) }
                    Said {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Math.min(implicitWidth, parent.width - 2 * Math.max(at.width, rest.width) - 24)
                        visible: page.many
                        text: Audiobooks.chapterTitle
                        opacity: 1
                        elide: Text.ElideRight
                    }
                    Said {
                        id: rest
                        anchors.right: parent.right
                        text: page.remaining(scrub.pressed ? (scrub.to - scrub.value) / Audiobooks.speed : Audiobooks.chapterLeft)
                    }
                }
            }
            // The whole book.
            Column {
                visible: page.many
                width: parent.width
                spacing: 6
                Rectangle {
                    width: parent.width
                    height: 3
                    radius: Theme.retro ? 0 : 1.5
                    color: Theme.alpha(page.ink, 0.16)
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, Audiobooks.part))
                        height: parent.height
                        radius: parent.radius
                        color: Theme.alpha(page.ink, 0.6)
                    }
                }
                Item {
                    width: parent.width
                    height: percent.height
                    Said { id: percent; text: Math.floor(Audiobooks.part * 100) + "%" }
                    Said { anchors.right: parent.right; text: page.remaining(Audiobooks.bookLeft) }
                }
            }
            // The buttons.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.compact ? 26 : 34
                JumpButton { id: back; anchors.verticalCenter: parent.verticalCenter; iconColor: page.ink; iconSize: 32; diameter: 56 }
                AbstractButton {
                    width: 68
                    height: 68
                    focusPolicy: Qt.TabFocus
                    Accessible.name: Audiobooks.playing ? qsTranslate("NowPlayingPage", "Pause") : qsTranslate("NowPlayingPage", "Play")
                    onClicked: Audiobooks.toggle()
                    background: Rectangle {
                        radius: width / 2
                        color: Theme.retro ? "transparent" : "#ffffff"
                        border.width: Theme.retro ? 3 : parent.visualFocus ? 2 : 0
                        border.color: Theme.retro ? page.ink : page.accent
                        scale: parent.pressed ? 0.94 : 1
                        Behavior on scale { NumberAnimation { duration: Motion.fast } }
                    }
                    contentItem: Item {
                        Spinner { anchors.centerIn: parent; visible: Audiobooks.loading }
                        Icon {
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: Audiobooks.playing ? 0 : 2
                            visible: !Audiobooks.loading
                            name: Audiobooks.playing ? "pause" : "play"
                            size: 28
                            color: Theme.retro ? page.ink : "#0b0b0d"
                        }
                    }
                }
                JumpButton { id: forth; ahead: true; anchors.verticalCenter: parent.verticalCenter; iconColor: page.ink; iconSize: 32; diameter: 56 }
            }
            // The chapters, the speed, the timer, save place, copy book ID.
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.compact ? 4 : 8
                Tool {
                    visible: page.many && !page.listed
                    iconName: "list"
                    text: (Audiobooks.chapter + 1) + " / " + Audiobooks.chapters.length
                    Accessible.name: qsTranslate("NativePlayer", "Chapters")
                    onClicked: chapterSheet.open()
                }
                Tool {
                    iconName: "gauge"
                    text: page.times(Audiobooks.speed)
                    lit: Audiobooks.speed !== 1
                    Accessible.name: qsTranslate("NativePlayer", "Speed")
                    onClicked: speedSheet.open()
                }
                Tool {
                    id: sleeper
                    iconName: "moon"
                    text: Audiobooks.sleepMode === "minutes" ? Audiobooks.clock(Audiobooks.sleepLeft)
                        : Audiobooks.sleepMode === "chapter" ? page.remaining(Audiobooks.chapterLeft) : ""
                    lit: Audiobooks.sleepMode !== "off"
                    Accessible.name: qsTranslate("NovelReader", "Sleep timer")
                    onClicked: page.askSleep(sleeper)
                }
                Tool {
                    iconName: "bookmark"
                    visible: Audiobooks.active
                    implicitWidth: 44
                    Accessible.name: qsTr("Save place")
                    onClicked: {
                        Audiobooks.save()
                        Router.toast(qsTr("Position saved"), "success")
                    }
                }
                Tool {
                    iconName: "copy"
                    visible: Audiobooks.bookId.length > 0
                    implicitWidth: 44
                    Accessible.name: qsTr("Copy book ID")
                    onClicked: {
                        App.copy(Audiobooks.bookId)
                        Router.toast(qsTr("Book ID copied"), "success")
                    }
                }
            }
        }
    }

    // A time, or a name beside it.
    component Said: Text {
        textFormat: Text.PlainText
        color: page.ink
        opacity: 0.6
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs
        font.features: ({ "tnum": 1 })
    }
    component Tool: AbstractButton {
        id: tool
        property string iconName
        property bool lit: false
        implicitHeight: 44
        implicitWidth: Math.max(56, face.implicitWidth + 28)
        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.pill(height)
            color: Theme.alpha(page.ink, tool.pressed ? 0.16 : tool.hovered ? 0.1 : 0)
            border.width: tool.visualFocus ? 2 : 0
            border.color: page.accent
        }
        contentItem: Item {
            Row {
                id: face
                anchors.centerIn: parent
                spacing: 8
                Icon { anchors.verticalCenter: parent.verticalCenter; name: tool.iconName; size: 20; color: tool.lit ? page.accent : page.ink }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text.length > 0
                    text: tool.text
                    color: tool.lit ? page.accent : page.ink
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    font.features: ({ "tnum": 1 })
                }
            }
        }
    }

    // ------------------------------------------------------------ chapters
    Loader {
        active: page.listed
        x: side.x + side.width
        y: side.y
        width: page.width - x - page.SafeArea.margins.right - 24
        height: side.height - 24
        sourceComponent: BookChapters {
            ink: page.ink
            accent: page.accent
            Component.onCompleted: Qt.callLater(find)
        }
    }
    SheetDialog {
        id: chapterSheet
        heading: qsTranslate("NativePlayer", "Chapters")
        onOpened: names.find()
        BookChapters {
            id: names
            x: -12
            width: parent.width + 24
            // (It scrolls, not the sheet.)
            height: Math.min(contentHeight, (chapterSheet.parent ? chapterSheet.parent.height : 640) * 0.86 - 100 - chapterSheet.safeBottom)
            onPicked: chapterSheet.close()
        }
    }
    SheetDialog {
        id: speedSheet
        heading: qsTranslate("NativePlayer", "Speed")
        panelWidth: 420
        Item {
            width: parent.width
            height: 34
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: page.times(Audiobooks.speed)
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: 28
                font.weight: Font.DemiBold
                font.features: ({ "tnum": 1 })
            }
        }
        ScSlider {
            width: parent.width
            from: 0.5
            to: 3
            stepSize: 0.05
            snapMode: Slider.SnapAlways
            value: Audiobooks.speed
            onMoved: Audiobooks.speed = value
            Accessible.name: speedSheet.heading
        }
        SheetChips {
            options: [0.75, 1, 1.25, 1.5, 1.75, 2].map(s => ({ text: page.times(s), on: Math.abs(Audiobooks.speed - s) < 0.01, run: () => Audiobooks.speed = s }))
        }
        SheetRow {
            visible: App.platform !== "ios"
            iconName: "zap"
            text: qsTranslate("SoundSheet", "Skip silence")
            switches: true
            checked: Audiobooks.skipSilence
            onClicked: Audiobooks.skipSilence = !Audiobooks.skipSilence
        }
    }
}
