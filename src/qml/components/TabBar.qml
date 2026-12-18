import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Bottom navigation for phones: a capsule of tabs floating over the page
// (which runs on under it, GlassScene.clearance) with a search orb beside
// it. The current tab is an accent pill holding its icon and name; the
// pill's two edges ride their own springs, the one in the direction of
// travel quicker, so it stretches on its way, and the tabs' widths settle
// with a little overshoot. A sideways swipe on the capsule changes tab.
// Scrolling down folds the capsule to the current page (GlassScene
// .barMinimized); music that is playing floats above the bar and, once it
// has folded, pours into the room left beside it. The orb opens the command
// palette, grown out of the orb, which lists every other page. Corners
// follow Settings → Interface → Corners.
Item {
    id: bar
    property string current: "home"
    signal navigate(string section)
    signal openPalette(var from)

    // Home, the media the reader chose (Settings → Interface) and Library:
    // five at most. Everything else is in search.
    readonly property var tabs: [
        { key: "home", label: qsTr("Home"), icon: "house" },
        { key: "comics", label: qsTr("Comics"), icon: "book-open" },
        { key: "novels", label: qsTr("Novels"), icon: "book-text" },
        { key: "anime", label: qsTranslate("ShowsPage", "Shows"), icon: "tv" },
        { key: "music", label: qsTr("Music"), icon: "volume-2" },
        { key: "library", label: qsTr("Library"), icon: "library" }
    ].filter(t => Router.sectionShown(t.key)
                  // Music waits in search while all three other media show.
                  && (t.key !== "music" || Array.from(App.settings.shownMedia || ["comic", "novel", "anime"]).length < 3))
    // -1 on a page that has no tab (History, Settings…).
    readonly property int currentIndex: tabs.findIndex(t => t.key === current)
    // What the folded capsule shows on a page without a tab.
    readonly property var pageIcons: ({ history: "history", activity: "activity", feed: "rss", latest: "flame",
                                        downloads: "download", settings: "settings", music: "volume-2" })
    readonly property string currentIcon: currentIndex >= 0 ? tabs[currentIndex].icon : pageIcons[current] || "house"

    // Sizes (the design's): a 64 px capsule and orb, 14 from the sides and
    // 18 from the bottom, 10 apart; the player 58 px, 10 above.
    readonly property real side: 14
    readonly property real gap: 10
    readonly property real barH: 64
    readonly property real pad: 5
    readonly property real accH: 58
    readonly property real baseY: height - 18
    readonly property real capFull: width - 2 * side - barH - gap
    readonly property real inner: capFull - 2 * pad
    function round(h) { return Math.min(h / 2, h / 2 * Theme.roundness) }
    readonly property real radius: round(barH)
    readonly property real innerRadius: Math.max(0, radius - pad)

    // ------------------------------------------------------------ folding
    // The capsule folds at once and the player pours down a beat later; on
    // the way back the player lifts off first and the capsule follows.
    readonly property bool music: MusicQueue.active
    readonly property bool folded: GlassScene.barMinimized
    property bool capFolded: false
    property bool docked: false
    readonly property int beat: Motion.ms(140)
    onFoldedChanged: {
        if (folded) {
            capFolded = true
            capBeat.stop()
            dockBeat.restart()
        } else {
            dockBeat.stop()
            const wasDocked = docked
            docked = false
            if (wasDocked && beat > 0) capBeat.restart()
            else capFolded = false
        }
    }
    onMusicChanged: if (!music) docked = false
    Timer { id: dockBeat; interval: Math.max(1, bar.beat); onTriggered: bar.docked = bar.music && bar.folded }
    Timer { id: capBeat; interval: Math.max(1, bar.beat); onTriggered: bar.capFolded = bar.folded }
    // A new page starts at its top: the bar opens again.
    onCurrentChanged: GlassScene.barMinimized = false

    // What the pages leave clear below them (Main hands it to GlassScene).
    readonly property real clearance: barH + 18 + 12 + (music && !docked ? accH + gap : 0)

    // ------------------------------------------------------------ tab widths
    // The current tab takes its icon and name (two and a half shares at
    // least); the rest share what is left, never under 40 px. Folded: the
    // current tab alone, a circle. A name that still does not fit (a narrow
    // phone, a long translation) leaves the pill its icon alone.
    FontMetrics { id: labelFont; font.family: Theme.fontSans; font.pixelSize: 14; font.weight: Font.DemiBold }
    // Icon, gap and the pill's padding around them.
    readonly property real pillChrome: 22 + 8 + 28
    readonly property real activeW: {
        const n = tabs.length
        if (currentIndex < 0 || n === 0) return 0
        if (n === 1) return inner
        const natural = pillChrome + Math.ceil(labelFont.advanceWidth(tabs[currentIndex].label))
        return Math.min(Math.max(natural, inner / (n + 1.5) * 2.5), inner - (n - 1) * 40)
    }
    readonly property real otherW: {
        const n = tabs.length
        if (n === 0) return 0
        return currentIndex < 0 ? inner / n : (inner - activeW) / Math.max(1, n - 1)
    }
    function widthOf(i) {
        if (capFolded) return i === currentIndex || (currentIndex < 0 && i === 0) ? barH - 2 * pad : 0
        return i === currentIndex ? activeW : otherW
    }
    function leftOf(i) {
        let x = 0
        for (let j = 0; j < i; ++j) x += widthOf(j)
        return x
    }

    // ------------------------------------------------------------ springs
    // Stiffness and damping at mass 1, as the design gives them.
    LiquidSpring { id: capW; stiffness: 170; damping: 22; target: bar.capFolded ? bar.barH : bar.capFull }
    // The pill's edges, in the capsule's inner coordinates.
    property bool towardRight: true
    property int lastIndex: -1
    onCurrentIndexChanged: {
        if (currentIndex >= 0 && lastIndex >= 0) towardRight = currentIndex > lastIndex
        if (currentIndex >= 0) lastIndex = currentIndex
    }
    readonly property bool pillShown: currentIndex >= 0 || capFolded
    readonly property real pillIndex: currentIndex >= 0 ? currentIndex : 0
    LiquidSpring {
        id: pillL
        stiffness: bar.towardRight ? 170 : 420
        damping: bar.towardRight ? 22 : 30
        target: bar.leftOf(bar.pillIndex)
    }
    LiquidSpring {
        id: pillR
        stiffness: bar.towardRight ? 420 : 170
        damping: bar.towardRight ? 30 : 22
        target: bar.leftOf(bar.pillIndex) + bar.widthOf(bar.pillIndex)
    }
    // The finger's drag along the capsule, and the pill leaning with it.
    property real drag: 0
    LiquidSpring { id: lean; stiffness: 420; damping: 30; target: bar.drag * 0.3 }
    LiquidSpring { id: orbPress; stiffness: 520; damping: 20 }

    // The player: above the bar, or docked beside the folded capsule.
    readonly property real dockX: side + barH + gap
    readonly property real dockW: width - 2 * (side + barH + gap)
    LiquidSpring { id: accX; stiffness: 300; damping: 18; target: bar.docked ? bar.dockX : bar.side }
    LiquidSpring { id: accW; stiffness: 300; damping: 18; target: bar.docked ? bar.dockW : bar.width - 2 * bar.side }
    LiquidSpring { id: accY; stiffness: 170; damping: 22; target: bar.docked ? bar.baseY - bar.barH : bar.baseY - bar.barH - bar.gap - bar.accH }
    LiquidSpring { id: accH2; stiffness: 170; damping: 22; target: bar.docked ? bar.barH : bar.accH }
    LiquidSpring { id: accShow; stiffness: 260; damping: 24; target: bar.music ? 1 : 0 }

    readonly property color fill: Theme.layered ? Theme.sidebar : Theme.alpha(Theme.surface, 0.97)

    // ------------------------------------------------------------ player
    Shadow { target: player; visible: player.visible; lift: 0.6; opacity: strength * 0.8 * player.opacity }
    Rectangle {
        id: player
        visible: accShow.value > 0.01
        opacity: Math.min(1, accShow.value)
        x: accX.value
        y: accY.value + (1 - accShow.value) * 14
        width: accW.value
        height: accH2.value
        radius: bar.round(height)
        color: bar.fill
        border.width: 1
        border.color: Theme.borderStrong
        clip: true
        readonly property var song: MusicQueue.current
        // How far it is docked, 0 to 1, for what shows on it.
        readonly property real dock: Math.max(0, Math.min(1, (bar.width - 2 * bar.side - width) / Math.max(1, bar.width - 2 * bar.side - bar.dockW)))
        Accessible.role: Accessible.Button
        Accessible.name: song ? qsTr("Now playing: %1").arg(song.title) : ""

        TapHandler { onTapped: Router.openNowPlaying() }
        // Swiping it up opens Now Playing too.
        DragHandler {
            target: null
            xAxis.enabled: false
            onActiveChanged: if (!active && translation.y < -40) Router.openNowPlaying()
        }
        // How far into the song (at rest only).
        Rectangle {
            x: player.radius
            anchors.bottom: parent.bottom
            height: 2
            width: (parent.width - 2 * player.radius) * (AudioPlayer.duration > 0 ? AudioPlayer.position / AudioPlayer.duration : 0)
            color: Theme.accent
            opacity: 1 - player.dock
        }
        Cover {
            id: art
            x: (player.height - height) / 2
            anchors.verticalCenter: parent.verticalCenter
            width: 40
            height: 40
            // Round once docked, its corners as the player's at rest.
            radius: Math.min(20, bar.round(40) * (1 - player.dock) + 20 * player.dock * Math.min(1, Theme.roundness))
            source: player.song ? player.song.cover || "" : ""
            title: player.song ? player.song.anime || player.song.album || player.song.title || "" : ""
        }
        Column {
            anchors.left: art.right
            anchors.leftMargin: 12
            anchors.right: buttons.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: player.song ? player.song.title : ""
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                // Docked there is room for the title alone.
                height: implicitHeight * (1 - player.dock)
                opacity: 1 - player.dock
                text: player.song ? MusicQueue.artistsOf(player.song) || player.song.anime || player.song.album || "" : ""
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Row {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            IconButton {
                iconName: MusicQueue.busy ? "loader-circle" : AudioPlayer.paused ? "play" : "pause"
                iconSize: 20
                diameter: 44
                tip: AudioPlayer.paused ? qsTr("Play") : qsTr("Pause")
                onClicked: AudioPlayer.toggle()
            }
            // Next and Stop fold away as it docks.
            IconButton {
                visible: width > 1
                width: 44 * (1 - player.dock)
                opacity: 1 - player.dock
                iconName: "skip-forward"
                diameter: 44
                enabled: MusicQueue.hasNext
                tip: qsTr("Next")
                onClicked: MusicQueue.next()
            }
            IconButton {
                visible: width > 1 && bar.width >= 400
                width: 44 * (1 - player.dock)
                opacity: 1 - player.dock
                iconName: "x"
                diameter: 44
                tip: qsTr("Stop")
                onClicked: MusicQueue.clear()
            }
        }
    }

    // ------------------------------------------------------------ capsule
    Shadow { target: capsule; lift: 0.6 }
    Rectangle {
        id: capsule
        x: bar.side
        y: bar.baseY - bar.barH
        width: capW.value
        height: bar.barH
        radius: bar.radius
        color: bar.fill
        border.width: 1
        border.color: Theme.borderStrong
        clip: true

        // The pill: under the current tab, stretching between tabs.
        Rectangle {
            x: bar.pad + Math.min(pillL.value, pillR.value) + lean.value
            y: bar.pad
            width: Math.max(0, Math.abs(pillR.value - pillL.value))
            height: bar.barH - 2 * bar.pad
            radius: bar.innerRadius
            color: Theme.accent
            opacity: bar.pillShown ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }

        Row {
            x: bar.pad
            y: bar.pad
            height: bar.barH - 2 * bar.pad
            Repeater {
                model: bar.tabs
                delegate: AbstractButton {
                    id: tab
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: index === bar.currentIndex
                    // Folded on a page without a tab, the first tab stands in for it.
                    readonly property bool standIn: bar.capFolded && bar.currentIndex < 0 && index === 0
                    readonly property bool lit: isCurrent || standIn
                    readonly property bool labelled: isCurrent && !bar.capFolded
                        && bar.activeW - bar.pillChrome >= Math.ceil(labelFont.advanceWidth(modelData.label))
                    LiquidSpring { id: tabW; stiffness: 300; damping: 18; target: bar.widthOf(tab.index) }
                    // Coming back: one after another, out from the current tab.
                    LiquidSpring { id: tabShow; stiffness: 300; damping: 22 }
                    readonly property bool shown: !bar.capFolded || tab.lit
                    Timer {
                        id: showBeat
                        interval: Math.max(1, Motion.ms(45 * Math.abs(tab.index - Math.max(0, bar.currentIndex))))
                        onTriggered: tabShow.target = 1
                    }
                    onShownChanged: {
                        if (!shown) { showBeat.stop(); tabShow.target = 0 }
                        else if (Motion.reduced) tabShow.target = 1
                        else showBeat.restart()
                    }
                    Component.onCompleted: tabShow.snap(shown ? 1 : 0)

                    width: Math.max(0, tabW.value)
                    height: parent.height
                    visible: width > 0.5
                    opacity: Math.max(0, Math.min(1, tabShow.value))
                    clip: true
                    focusPolicy: Qt.TabFocus
                    Accessible.name: modelData.label
                    onClicked: {
                        if (bar.dragged) { bar.dragged = false; return }
                        if (bar.capFolded) {
                            GlassScene.barMinimized = false
                            if (isCurrent || standIn) return
                        }
                        bar.navigate(modelData.key)
                    }
                    background: null
                    // A press springs the content in a little; becoming
                    // current pops the icon.
                    contentItem: Item {
                        Row {
                            id: face
                            anchors.centerIn: parent
                            spacing: 8 * Math.min(1, name.width / 16)
                            scale: tab.pressed ? 0.86 : 1
                            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
                            Item {
                                width: 22
                                height: 22
                                anchors.verticalCenter: parent.verticalCenter
                                Icon {
                                    id: icon
                                    anchors.centerIn: parent
                                    name: tab.standIn ? bar.currentIcon : tab.modelData.icon
                                    size: 22
                                    color: tab.lit ? Theme.accentInk : Theme.textMuted
                                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                                }
                                Rectangle {
                                    readonly property int count: tab.modelData.key === "library" ? Library.unreadUpdates : 0
                                    visible: count > 0 && !tab.lit
                                    x: parent.width - 4
                                    y: -2
                                    width: 8; height: 8; radius: 4
                                    color: Theme.accent
                                }
                            }
                            // The name opens out beside the icon.
                            Item {
                                id: name
                                LiquidSpring { id: nameW; stiffness: 170; damping: 22; target: tab.labelled ? Math.ceil(label.implicitWidth) : 0 }
                                width: Math.max(0, nameW.value)
                                height: label.implicitHeight
                                anchors.verticalCenter: parent.verticalCenter
                                clip: true
                                visible: width > 0.5
                                Text {
                                    id: label
                                    opacity: tab.labelled ? Math.min(1, name.width / Math.max(1, implicitWidth)) : 0
                                    text: tab.modelData.label
                                    color: Theme.accentInk
                                    font.family: Theme.fontSans
                                    font.pixelSize: 14
                                    font.weight: Font.DemiBold
                                }
                            }
                        }
                    }
                    SequentialAnimation {
                        id: pop
                        NumberAnimation { target: icon; property: "scale"; to: 0.78; duration: Motion.ms(150); easing.type: Easing.OutCubic }
                        NumberAnimation { target: icon; property: "scale"; to: 1.15; duration: Motion.ms(180); easing.type: Easing.OutCubic }
                        NumberAnimation { target: icon; property: "scale"; to: 1; duration: Motion.ms(190); easing.type: Easing.InOutCubic }
                    }
                    onIsCurrentChanged: if (isCurrent && !Motion.reduced && bar.ready) pop.restart()
                }
            }
        }

        // A sideways swipe moves to the next or previous tab; the pill
        // leans with the finger on the way. Over the tabs, so it sees the
        // press first (it takes no tap: a tap goes on to the tab).
        Item {
            anchors.fill: parent
            DragHandler {
                enabled: !bar.capFolded && bar.tabs.length > 1 && bar.currentIndex >= 0
                target: null
                yAxis.enabled: false
                onTranslationChanged: if (active) bar.drag = Math.max(-70, Math.min(70, translation.x))
                onActiveChanged: {
                    if (active) return
                    const d = bar.drag
                    bar.drag = 0
                    if (Math.abs(d) < 36) return
                    bar.dragged = true
                    const next = Math.max(0, Math.min(bar.tabs.length - 1, bar.currentIndex + (d < 0 ? 1 : -1)))
                    if (next !== bar.currentIndex) bar.navigate(bar.tabs[next].key)
                }
            }
        }
    }
    // A swipe that ends over a tab must not also tap it.
    property bool dragged: false
    onDraggedChanged: if (dragged) Qt.callLater(() => bar.dragged = false)

    // ------------------------------------------------------------ search orb
    Shadow { target: orb; lift: 0.6 }
    AbstractButton {
        id: orb
        x: bar.width - bar.side - bar.barH
        y: bar.baseY - bar.barH
        width: bar.barH
        height: bar.barH
        scale: 1 - 0.1 * orbPress.value
        focusPolicy: Qt.TabFocus
        Accessible.name: qsTr("Search")
        // The palette grows out of it (CommandPalette.openFrom).
        readonly property bool flowsPalette: true
        readonly property real flowRadius: bar.radius
        onPressedChanged: orbPress.target = pressed ? 1 : 0
        onClicked: bar.openPalette(orb)
        background: Rectangle {
            radius: bar.radius
            color: bar.fill
            border.width: 1
            border.color: Theme.borderStrong
        }
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                name: "search"
                size: 23
                color: Theme.text
            }
            // Unread notifications: a dot (they are in search).
            Rectangle {
                visible: Notifications.unread > 0
                x: parent.width / 2 + 7
                y: parent.height / 2 - 15
                width: 8; height: 8; radius: 4
                color: Theme.accent
            }
        }
    }

    // No pop on the first frame.
    property bool ready: false
    Component.onCompleted: Qt.callLater(() => ready = true)
}
