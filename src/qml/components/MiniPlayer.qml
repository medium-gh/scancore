import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The song playing, small, over every page: its cover, title and singer,
// play/pause and next, and a thin line of how far it is. Tapping it opens
// Now Playing; swiping it up does too. While an audiobook is open it is the
// book's: its chapter for the singer, and 20 seconds on for next.
AbstractButton {
    id: mini
    readonly property bool book: Audiobooks.active
    readonly property var song: MusicQueue.current
    readonly property string name: book ? Audiobooks.title : song ? song.title : ""
    readonly property string picture: (book ? Audiobooks.cover : song ? song.cover : "") || ""
    readonly property real part: book ? Audiobooks.chapterLength > 0 ? Audiobooks.chapterAt / Audiobooks.chapterLength : 0
        : AudioPlayer.duration > 0 ? AudioPlayer.position / AudioPlayer.duration : 0
    readonly property bool paused: book ? !Audiobooks.playing : AudioPlayer.paused
    readonly property bool waiting: book ? Audiobooks.loading : MusicQueue.busy
    readonly property bool goesOn: book || MusicQueue.hasNext
    readonly property string onText: book ? qsTranslate("JumpButton", "Forward 20 seconds") : qsTr("Next")
    function openIt() { if (book) Router.openAudiobook(); else Router.openNowPlaying() }
    function toggle() { if (book) Audiobooks.toggle(); else AudioPlayer.toggle() }
    function goOn() { if (book) Audiobooks.jump(20); else MusicQueue.next() }
    implicitHeight: 60
    focusPolicy: Qt.TabFocus
    hoverEnabled: true
    Accessible.name: name ? qsTr("Now playing: %1").arg(name) : ""
    onClicked: openIt()

    DragHandler {
        target: null
        xAxis.enabled: false
        // (Its distance reads 0 once the finger is up.)
        property real went: 0
        onActiveTranslationChanged: if (active) went = activeTranslation.y
        onActiveChanged: {
            if (active) went = 0
            else if (went < -30) mini.openIt()
        }
    }

    // Retro: a flat strip like the app bar, with ring buttons.
    background: SurfacePanel {
        radius: Theme.retro ? 0 : Theme.radiusLg
        fill: Theme.retro ? Theme.sidebar : Theme.surface
        border.width: Theme.retro ? 0 : 1
        border.color: Theme.borderStrong
        // How far into the song.
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.retro ? 0 : 10
            anchors.bottomMargin: 0
            height: 2
            width: (parent.width - (Theme.retro ? 0 : 20)) * Math.min(1, mini.part)
            color: Theme.retro ? Theme.tile : Theme.accent
        }
    }
    contentItem: Item {
        Cover {
            id: art
            x: Theme.retro ? 0 : 8
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.retro ? mini.height : 44
            height: width
            radius: Theme.retro ? 0 : Theme.radiusSm
            source: mini.picture
            title: mini.book ? mini.name : mini.song ? mini.song.anime || mini.song.album || mini.song.title || "" : ""
        }
        Column {
            anchors.left: art.right
            anchors.leftMargin: 12
            anchors.right: buttons.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: parent.width
                text: mini.name
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.retro ? Theme.textLg : Theme.textMd
                font.weight: Theme.retro ? Font.Normal : Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                visible: mini.book ? text.length > 0 : !AudioPlayer.device
                width: parent.width
                text: mini.book ? Audiobooks.error || (Audiobooks.chapters.length > 1 ? Audiobooks.chapterTitle : Audiobooks.author) : mini.song ? MusicQueue.artistsOf(mini.song) || mini.song.anime || mini.song.album || "" : ""
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
            DeviceName { visible: !mini.book && AudioPlayer.device !== ""; room: parent.width; size: Theme.textSm }
        }
        Row {
            id: buttons
            anchors.right: parent.right
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.retro ? 10 : 0
            RingButton {
                visible: Theme.retro
                anchors.verticalCenter: parent.verticalCenter
                iconName: mini.waiting ? "loader-circle" : mini.paused ? "play" : "pause"
                diameter: 38
                Accessible.name: mini.paused ? qsTr("Play") : qsTr("Pause")
                onClicked: mini.toggle()
            }
            RingButton {
                visible: Theme.retro
                anchors.verticalCenter: parent.verticalCenter
                iconName: mini.book ? "rotate-cw" : "skip-forward"
                diameter: 38
                enabled: mini.goesOn
                Accessible.name: mini.onText
                onClicked: mini.goOn()
            }
            IconButton {
                visible: !Theme.retro
                iconName: mini.waiting ? "loader-circle" : mini.paused ? "play" : "pause"
                iconSize: 20
                diameter: 42
                tip: mini.paused ? qsTr("Play") : qsTr("Pause")
                onClicked: mini.toggle()
            }
            IconButton {
                visible: !Theme.retro && !mini.book
                iconName: "skip-forward"
                diameter: 42
                enabled: mini.goesOn
                tip: mini.onText
                onClicked: mini.goOn()
            }
            JumpButton {
                visible: !Theme.retro && mini.book
                ahead: true
                iconSize: 24
                diameter: 42
                iconColor: hovered ? Theme.text : Theme.textMuted
            }
            IconButton {
                visible: mini.width >= 360
                iconName: "x"
                diameter: 42
                tip: qsTr("Stop")
                onClicked: mini.book ? Audiobooks.close() : MusicQueue.clear()
            }
        }
    }
}
