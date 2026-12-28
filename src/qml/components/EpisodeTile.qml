import QtQuick
import QtQuick.Controls.Basic
import Scancore

// An episode with its picture: beside its name in a list, or over it as a
// card. On a details page and in the player's lists, which bring their own
// colours.
AbstractButton {
    id: tile
    property var ep: ({})
    property var progress: null         // {percent, completed}
    property var job: null              // its download: {status, done, total}
    property string picture: ""         // when it has none of its own
    property string referer: ""
    property real minutes: 0            // what one takes, when known
    property bool card: false
    property bool current: false
    property bool lit: true             // the current one stands on a ground
    property bool playing: false
    property bool selecting: false
    property bool picked: false
    property bool canLoad: false
    property bool marks: true           // can be marked watched from here
    property bool kept: false           // in the list of downloads: its button deletes
    property bool swipes: Theme.touch && !card
    property real sides: Theme.gutter
    property bool dark: false           // in the player, whatever the theme
    property color ink: dark ? PlayerLook.text : Theme.text
    property color soft: dark ? PlayerLook.soft : Theme.textMuted
    property color faint: dark ? PlayerLook.quiet : Theme.textFaint
    property color wash: Theme.alpha(ink, 0.08)
    property color line: dark ? PlayerLook.text : Theme.accent
    property color tint: dark ? "#1d1d21" : Theme.surface2
    signal menuRequested(real x, real y)
    signal rangeRequested()
    signal watchedRequested(bool on)
    signal loadRequested()
    signal unloadRequested()
    signal stopRequested()

    readonly property bool done: !!progress && progress.completed === true
    readonly property real part: !progress || done ? 0 : progress.percent || 0
    readonly property string number: String(Router.episodeNumber(ep))
    // Its own name, without the number many sources put before it.
    readonly property string name: Router.episodeName(ep)
    readonly property string plain: number ? qsTr("Episode %1").arg(number) : qsTr("Episode")
    // When it came out, while that is news.
    readonly property var out: ep.airDate || ep.released || 0
    readonly property real ago: !out ? 1e6 : (Date.now() - (typeof out === "number" ? out * 1000 : Date.parse(out))) / 86400000
    readonly property string when: ep.airDate || ep.released ? Router.ago(ep.airDate || ep.released) : ""
    readonly property string about: {
        const parts = []
        const length = Number(ep.duration) || Number(ep.runtime) || minutes
        if (current && playing) parts.push(qsTr("Playing"))
        if (ep.recap) parts.push(qsTr("Recap"))
        if (part > 0.01) parts.push(length > 0 ? qsTr("%1 min left").arg(Math.max(1, Math.round(length * (1 - part)))) : Math.round(part * 100) + "%")
        else if (length > 0) parts.push(qsTr("%1 min").arg(Math.round(length)))
        if (when && (ago < 120 || !parts.length)) parts.push(when)
        return parts.join(" · ")
    }
    Accessible.name: (name ? plain + ", " + name : plain) + (ep.filler ? ", " + qsTr("Filler") : "") + (done ? ", " + qsTr("Watched") : "")

    implicitHeight: card ? Math.round(width * 9 / 16) + 10 + Math.ceil(Theme.textScale * 44) : Math.round(Math.max(84, 66 * Theme.textScale + 12))
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    onPressAndHold: selecting ? rangeRequested() : menuRequested(width / 2, card ? width * 9 / 32 : height / 2)
    TapHandler {
        acceptedButtons: Qt.RightButton
        // Mice only: touch taps ignore acceptedButtons (a tap would open it).
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => tile.selecting ? tile.rangeRequested() : tile.menuRequested(point.position.x, point.position.y)
    }

    property Item swiper: null
    readonly property real slid: swiper ? swiper.offset : 0
    Loader {
        active: tile.swipes
        anchors.fill: parent
        z: -2
        onLoaded: tile.swiper = item
        sourceComponent: SwipeActions {
            parent: tile
            inset: tile.sides - 8
            enabled: !tile.selecting
            rightIcon: !tile.marks ? "" : tile.done ? "eye-off" : "eye"
            leftIcon: tile.job?.status === "done" ? "trash" : tile.canLoad && (!tile.job || tile.job.status === "failed") ? "download" : ""
            onRightDone: tile.watchedRequested(!tile.done)
            onLeftDone: tile.job?.status === "done" ? tile.unloadRequested() : tile.loadRequested()
        }
    }

    background: Rectangle {
        // (Under the video a row's ground goes from edge to edge.)
        readonly property bool across: tile.dark && !tile.card
        x: across ? 0 : tile.card ? -6 : tile.sides - 8
        y: tile.card ? -6 : 0
        width: parent.width - 2 * x
        height: parent.height - 2 * y
        transform: Translate { x: tile.slid }
        radius: across ? 0 : Theme.radiusLg
        color: tile.picked ? Theme.alpha(tile.line, 0.16) : tile.current && tile.lit ? tile.wash
             : tile.pressed ? Theme.alpha(tile.ink, 0.08) : tile.hovered && !tile.card && !App.mobile ? Theme.alpha(tile.ink, 0.045) : "transparent"
        border.width: tile.visualFocus ? 2 : 0
        border.color: tile.line
    }
    contentItem: Item {
        transform: Translate { x: tile.slid }
        Item {
            id: still
            x: tile.card ? 0 : tile.sides
            y: tile.card ? 0 : (parent.height - height) / 2
            width: tile.card ? parent.width : 128
            height: tile.card ? Math.round(width * 9 / 16) : 72
            Cover {
                anchors.fill: parent
                radius: Theme.radiusMd
                source: tile.ep.naming ? "" : tile.ep.image || tile.picture
                referer: VideoPrefs.refererOf(source, tile.referer)
                title: source || tile.ep.naming ? "" : tile.number
                titleSize: tile.card ? 26 : 20
                tint: tile.tint
                zoom: tile.card && tile.hovered ? 1.04 : 1
                Behavior on zoom { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.radiusMd
                color: "black"
                opacity: tile.current && tile.playing ? 0.55 : tile.done ? 0.5 : tile.card && tile.hovered ? 0.24 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            }
            // Playing: bars going up and down.
            Loader {
                anchors.centerIn: parent
                active: tile.current && tile.playing
                sourceComponent: PlayingBars { tall: 16; color: "white"; running: tile.visible }
            }
            Icon {
                visible: tile.done && !(tile.current && tile.playing) && !tile.selecting
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                name: "check"
                size: 16
                color: "white"
            }
            Rectangle {
                visible: tile.part > 0.01
                x: 8
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 7
                width: parent.width - 16
                height: 3
                radius: 1.5
                color: Qt.rgba(1, 1, 1, 0.34)
                Rectangle { width: Math.max(3, parent.width * Math.min(1, tile.part)); height: 3; radius: 1.5; color: "white" }
            }
            // Picking: a tick on those picked.
            Rectangle {
                visible: tile.selecting
                x: 8
                y: 8
                width: 24
                height: 24
                radius: Theme.pill(24)
                color: tile.picked ? Theme.accent : Qt.rgba(0, 0, 0, 0.55)
                border.width: tile.picked ? 0 : 2
                border.color: "white"
                Icon { anchors.centerIn: parent; visible: tile.picked; name: "check"; size: 14; color: Theme.accentInk }
            }
        }
        Column {
            id: words
            anchors.left: tile.card ? parent.left : still.right
            anchors.leftMargin: tile.card ? 0 : 14
            anchors.right: buttons.left
            anchors.rightMargin: buttons.width > 0 ? 4 : 0
            y: tile.card ? still.height + 10 : (parent.height - height) / 2
            spacing: tile.card ? 2 : 3
            Text {
                id: called
                width: parent.width
                opacity: tile.ep.naming ? 0 : tile.done && !tile.current ? 0.62 : 1
                Behavior on opacity { NumberAnimation { duration: Motion.normal } }
                textFormat: Text.StyledText
                text: !tile.name ? tile.plain
                    : (tile.number ? "<font color=\"" + tile.faint + "\">" + tile.number + "</font>&nbsp;&nbsp;" : "")
                      + tile.name.replace(/&/g, "&amp;").replace(/</g, "&lt;")
                color: tile.ink
                font.family: Theme.fontSans
                font.pixelSize: Math.round((tile.card ? 14 : 15) * Theme.textScale)
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
                maximumLineCount: tile.card ? 1 : 2
                elide: Text.ElideRight
            }
            Row {
                spacing: 7
                FillerMark { visible: !!tile.ep.filler; dark: tile.dark; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, words.width - (tile.ep.filler ? 60 : 0))
                    text: tile.about
                    elide: Text.ElideRight
                    color: tile.soft
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                }
            }
        }
        // Its name is on its way: the number stands, with lines for the rest
        // (where the two lines of text will be).
        Loader {
            id: waiting
            readonly property bool wanted: tile.ep.naming === true
            x: words.x
            y: tile.card ? words.y : Math.round((parent.height - height) / 2)
            active: false
            onWantedChanged: if (wanted) active = true
            Component.onCompleted: active = wanted
            sourceComponent: Item {
                id: lines
                implicitHeight: its.height + words.spacing + small.height
                property real shown: waiting.wanted ? 1 : 0
                Behavior on shown { NumberAnimation { duration: Motion.fast } }
                // (A name of two lines has its number higher up.)
                Text { id: its; visible: waiting.wanted || called.lineCount < 2; text: tile.number; color: tile.faint; font: called.font }
                Shimmer {
                    x: its.width > 0 ? its.width + 8 : 0
                    y: Math.round((its.height - height) / 2)
                    width: Math.round(words.width * (0.36 + Number(tile.number || 0) * 7 % 5 * 0.06))
                    height: 11
                    radius: 5.5
                    color: tile.tint
                    opacity: lines.shown
                }
                Text {
                    id: small
                    y: its.height + words.spacing
                    text: " "
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    Shimmer {
                        visible: tile.about.length === 0
                        y: Math.round((parent.height - height) / 2)
                        width: 46
                        height: 9
                        radius: 4.5
                        color: tile.tint
                        opacity: lines.shown
                    }
                }
                Timer { running: !waiting.wanted; interval: Motion.normal + 40; onTriggered: waiting.active = false }
            }
        }
        Row {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: tile.card ? -6 : tile.sides - 12
            y: tile.card ? still.height + 5 : (parent.height - height) / 2
            // With a mouse: watched or not, without playing it.
            IconButton {
                visible: tile.marks && !tile.selecting && !Theme.touch && tile.hovered
                diameter: tile.card ? 32 : 38
                iconSize: 18
                iconName: tile.done ? "eye-off" : "eye"
                iconColor: tile.soft
                tip: tile.done ? qsTr("Mark unwatched") : qsTr("Mark watched")
                onClicked: tile.watchedRequested(!tile.done)
            }
            // Download: start it, see it go, or delete it.
            IconButton {
                id: loader
                readonly property string at: tile.job ? tile.job.status : ""
                visible: !tile.selecting && (at !== "" || (tile.canLoad && (!tile.card || tile.hovered || Theme.touch)))
                diameter: tile.card ? 32 : 44
                iconSize: 19
                iconName: at === "" ? "download" : at === "done" ? (tile.kept ? "trash" : "circle-check") : at === "failed" ? "triangle-alert" : at === "running" ? "" : "clock"
                iconColor: at === "failed" ? Theme.danger : tile.faint
                tip: at === "" ? qsTr("Download")
                    : at === "done" ? (tile.kept ? qsTr("Delete") : qsTr("Downloaded · manage download"))
                    : at === "failed" ? qsTr("Download failed: try again")
                    : at === "running" && tile.job.total > 0 ? Math.floor(tile.job.done / tile.job.total * 100) + "%" + qsTr(": stop")
                    : qsTr("Waiting: stop")
                onClicked: at === "" || at === "failed" ? tile.loadRequested() : at === "done" ? tile.unloadRequested() : tile.stopRequested()
                Loader {
                    anchors.centerIn: parent
                    active: loader.at === "running"
                    sourceComponent: Item {
                        width: 20
                        height: 20
                        Spinner { anchors.centerIn: parent; size: 18; color: tile.soft }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 21
                            text: tile.job && tile.job.total > 0 ? Math.floor(tile.job.done / tile.job.total * 100) + "%" : ""
                            color: tile.faint
                            font.family: Theme.fontSans
                            font.pixelSize: 9
                        }
                    }
                }
            }
        }
    }
}
