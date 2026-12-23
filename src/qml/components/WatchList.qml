import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What is under the video on a phone held upright, and beside it on a
// computer: the episode and where it plays from, the show's other episodes,
// and what is said about it.
Item {
    id: below
    required property var watch
    // The episode, where it plays from and what can be done with it come
    // first (on a computer they are over the video).
    property bool headed: false
    // Only the episodes: the player's panel has its own title.
    property bool bare: false
    property color ground: PlayerLook.page
    readonly property real sides: 16
    // An episode was pressed.
    signal chosen()

    property string tab: "episodes"
    property bool talkSeen: false
    readonly property bool several: !watch.film && watch.episodes.length > 1
    readonly property string about: watch.film ? String(watch.media.description || watch.series.description || "").replace(/<[^>]*>/g, "") : ""
    readonly property var kinds: bare ? [] : [several ? "episodes" : "", about ? "about" : "", watch.talks ? "talk" : ""].filter(Boolean)
    // The one showing: the first there is, when its own is not there.
    readonly property string shown: bare ? "episodes" : kinds.includes(tab) ? tab : kinds[0] || ""
    readonly property var tabs: kinds.map(k => k === "episodes" ? { key: k, label: qsTr("Episodes"), count: watch.episodes.length }
        : k === "about" ? { key: k, label: qsTr("About") } : { key: k, label: qsTr("Discussion"), count: talk.item ? talk.item.count : 0 })
    onShownChanged: if (shown === "talk") talkSeen = true
    function openTab(key, moving) { if (moving) flick.switchTab(key); else tab = key }

    EpisodeShelf {
        id: shelf
        episodes: below.several ? below.watch.episodes : []
        at: below.watch.index
        progress: below.watch.progress
        noFiller: below.watch.noFiller
        playing: true
        onTurning: flick.showList()
    }
    readonly property string arrangement: [shelf.boxes, shelf.season, shelf.range].join()
    onArrangementChanged: if (settled && shown === "episodes") arrive.rise()
    property bool settled: false
    Timer { interval: Motion.page + 200; running: true; onTriggered: below.settled = true }
    Arrive { id: arrive }

    // Another episode plays: it comes to the top of the list, as those
    // before it fold away.
    readonly property int at: watch.index
    onAtChanged: if (shelf.foldable > 0 || shelf.boxes) Qt.callLater(goAlong)
    function goAlong() {
        if (shelf.boxes || flick.contentY <= tabSlot.y || shown !== "episodes" || shelf.open) return
        along.to = tabSlot.y
        along.restart()
    }
    NumberAnimation {
        id: along
        target: flick
        property: "contentY"
        duration: Motion.slow
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasized
    }
    function play(ep) {
        const i = watch.episodes.findIndex(e => e.key === ep.key)
        if (i < 0) return
        shelf.open = false
        chosen()
        if (i !== watch.index) watch.load(i)
        else goAlong()
    }

    Rectangle { anchors.fill: parent; color: below.ground; visible: !below.bare }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        bottomMargin: 0
        property bool keepTabs: false
        contentHeight: Math.max(column.height + 24, keepTabs ? tabSlot.y + height : 0)
        onMovementStarted: along.stop()

        // Another list in the same place: its start, if the last one was
        // scrolled into.
        function showList() {
            keepTabs = true
            contentY = Math.min(contentY, tabSlot.y)
        }
        // Another tab: the row of them stays where it is.
        function switchTab(key) {
            if (key === below.shown) return
            const at = Math.max(0, tabSlot.y - contentY), order = below.tabs.map(t => t.key)
            along.stop()
            keepTabs = true
            arrive.side(order.indexOf(key) > order.indexOf(below.shown) ? 1 : -1)
            below.tab = key
            const place = () => { contentY = Math.max(0, tabSlot.y - at) }
            place()
            Qt.callLater(place)
        }

        DetailsTabs {
            id: tabRow
            visible: below.tabs.length > 0
            z: 4
            y: Math.max(tabSlot.y, flick.contentY)
            width: below.width
            dark: true
            edgeToEdge: true
            ground: below.ground
            sides: below.sides
            stuck: flick.contentY > tabSlot.y + 0.5
            model: below.tabs
            current: below.shown
            onPicked: (key) => flick.switchTab(key)
            ToolWord {
                id: partWord
                visible: below.shown === "episodes" && shelf.parts
                ink: PlayerLook.soft
                lit: PlayerLook.text
                text: shelf.word
                onClicked: parts.openAt(partWord, 0, height, shelf.choices())
            }
            PlayerButton {
                visible: below.shown === "episodes"
                anchors.verticalCenter: parent.verticalCenter
                diameter: 40
                iconSize: 18
                iconColor: PlayerLook.soft
                iconName: shelf.boxes ? "rows-3" : "layout-grid"
                tip: shelf.boxes ? qsTr("With pictures") : qsTr("As numbers")
                onClicked: { flick.showList(); App.setSetting("episodeLayout", shelf.boxes ? "pictures" : "numbers") }
            }
        }

        Column {
            id: column
            width: below.width

            // ---------------------------------------------- what is playing
            Column {
                visible: below.headed
                width: parent.width
                topPadding: 16
                bottomPadding: 14
                spacing: 14
                Text {
                    x: below.sides
                    width: parent.width - 2 * x
                    readonly property string number: below.watch.film || !below.watch.episodeName ? "" : below.watch.numberOf(below.watch.episode)
                    readonly property string name: below.watch.film ? below.watch.media.title || below.watch.series.title || "" : below.watch.episodeName || below.watch.episodeLine
                    textFormat: Text.StyledText
                    text: (number ? "<font color=\"" + PlayerLook.quiet + "\">" + number + "</font>&nbsp;&nbsp;" : "") + name.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                    color: PlayerLook.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Math.round(21 * Theme.textScale)
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Row {
                    x: below.sides
                    width: parent.width - 2 * x
                    height: 44
                    spacing: 8
                    PlayerPill {
                        watch: below.watch
                        big: true
                        width: parent.width - rounds.width - (rounds.width > 0 ? parent.spacing : 0)
                    }
                    Row {
                        id: rounds
                        spacing: 8
                        Round {
                            visible: below.watch.canDownload
                            iconName: !below.watch.downloadJob ? "download" : below.watch.downloadJob.status === "done" ? "check" : "loader-circle"
                            enabled: !below.watch.downloadJob && below.watch.currentUrl.length > 0
                            tip: below.watch.downloadJob ? qsTr("Downloading…") : qsTr("Download this episode")
                            onClicked: below.watch.downloadEpisode()
                        }
                        Round {
                            visible: below.watch.talks
                            iconName: "users"
                            active: Party.active
                            tip: Party.active ? qsTr("Watch party (%1)").arg(Party.code) : qsTr("Watch together")
                            onClicked: below.watch.openParty()
                            Rectangle {
                                visible: Party.unread > 0
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 9
                                width: 8
                                height: 8
                                radius: 4
                                color: PlayerLook.accent
                            }
                        }
                        // SCANCORE's own player has these over the picture.
                        Round { visible: below.webPlays; iconName: "skip-back-filled"; enabled: below.watch.hasPrev; tip: qsTr("Previous episode"); onClicked: below.watch.load(below.watch.prevAt) }
                        Round { visible: below.webPlays; iconName: "skip-forward-filled"; enabled: below.watch.hasNext; tip: qsTr("Next episode"); onClicked: below.watch.goNext() }
                        Round { visible: below.webPlays; iconName: "settings"; tip: qsTr("Settings"); onClicked: below.watch.openPanel() }
                    }
                }
            }
            Item { id: tabSlot; width: 1; height: tabRow.visible ? tabRow.height : 0 }

            // -------------------------------------------------- the episodes
            Column {
                visible: below.shown === "episodes" && below.several
                width: parent.width
                topPadding: shelf.boxes ? 14 : shelf.foldable > 0 || below.bare ? 0 : 6
                spacing: shelf.boxes || shelf.groups.length > 1 ? 14 : 0
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                FoldRow {
                    there: shelf.foldable > 0
                    width: parent.width
                    dark: true
                    sides: below.sides
                    open: shelf.open
                    done: shelf.foldDone
                    text: shelf.foldName
                    onPressed: shelf.touched = true
                    onClicked: shelf.open = !shelf.open
                }
                Repeater {
                    model: shelf.groups.length
                    Column {
                        id: group
                        required property int index
                        readonly property var part: shelf.groups[index] || ({ label: "", episodes: [] })
                        width: below.width
                        spacing: 10
                        Text {
                            visible: text.length > 0
                            x: below.sides
                            topPadding: 4
                            text: group.part.label
                            color: PlayerLook.text
                            font.family: Theme.fontDisplay
                            font.pixelSize: Theme.textLg
                            font.weight: Font.DemiBold
                        }
                        EpisodeFlow {
                            width: parent.width
                            view: flick
                            dark: true
                            sides: below.sides
                            lit: true
                            episodes: group.part.episodes
                            boxes: shelf.boxes
                            folded: shelf.folded
                            about: shelf.touched
                            progress: below.watch.progress
                            jobs: below.watch.downloads
                            currentKey: shelf.key
                            playing: below.watch.playingNow
                            picture: below.watch.media.banner || below.watch.media.cover || below.watch.series.cover || ""
                            referer: below.watch.media.source ? Anime.imageReferer(below.watch.media.source) : ""
                            minutes: Number(below.watch.media.duration) || 0
                            onOpened: (ep) => below.play(ep)
                            onMenuRequested: (anchor, x, y, ep) => below.menu(anchor, x, y, ep)
                            onWatchedRequested: (ep, on) => below.watch.mark(ep, on)
                        }
                    }
                }
                Row {
                    visible: shelf.boxes && shelf.anyFiller
                    x: below.sides
                    FillerMark { dark: true }
                }
            }

            // ------------------------------------------------------ the film
            Text {
                visible: below.shown === "about"
                x: below.sides
                width: parent.width - 2 * x
                topPadding: 18
                text: below.about
                textFormat: Text.PlainText
                color: PlayerLook.post
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeight: 1.45
                wrapMode: Text.Wrap
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
            }

            // ------------------------------------------------- what is said
            Loader {
                id: talk
                x: below.sides
                width: Math.min(parent.width - 2 * x, 820)
                active: below.talkSeen && !below.bare
                visible: below.shown === "talk"
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                sourceComponent: TalkPanel {
                    dark: true
                    media: "anime"
                    anilistId: below.watch.knownId
                    title: below.watch.media.title || below.watch.series.title || ""
                    unit: below.watch.film ? "" : String(below.watch.knownNumber || "")
                    about: below.watch.film ? "" : below.watch.episodeLine
                    active: below.shown === "talk"
                }
            }
        }
    }

    readonly property bool webPlays: !watch.nativeStream && watch.currentUrl.length > 0
    function menu(anchor, x, y, ep) {
        const seen = shelf.watched(ep), i = watch.episodes.findIndex(e => e.key === ep.key)
        parts.openAt(anchor, x, y, [
            { text: qsTr("Play"), icon: "play", run: () => play(ep) },
            { text: seen ? qsTr("Mark unwatched") : qsTr("Mark watched"), icon: seen ? "eye-off" : "eye", run: () => watch.mark(ep, !seen) },
            { text: qsTr("Earlier ones watched"), icon: "check-check", enabled: i > 0, run: () => Router.markUnits(watch.series, watch.episodes.slice(0, i), true) }
        ])
    }
    ActionMenu { id: parts; implicitWidth: 220 }

    component Round: PlayerButton {
        id: round
        diameter: 44
        iconSize: 20
        background: Rectangle {
            radius: PlayerLook.pill(height)
            color: round.pressed || round.active ? PlayerLook.held : round.hovered && !App.mobile ? Qt.rgba(1, 1, 1, 0.13) : PlayerLook.wash
            border.width: round.visualFocus ? 2 : 0
            border.color: PlayerLook.text
            Behavior on color { ColorAnimation { duration: Motion.fast } }
        }
    }
}
