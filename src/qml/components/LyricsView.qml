import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A song's lyrics, following the song: the line being sung is lit and kept
// in the middle, the ones before dimmed. Tap a line to go there; scroll
// freely and the view comes back to the song a few seconds later. Plain
// lyrics (no timing) just scroll. Where the times of the words are known the
// line lights up word by word.
Item {
    id: view
    property var song: null
    property real position: AudioPlayer.position
    property real duration: AudioPlayer.duration
    // Bigger type for the full-screen lyrics.
    property bool large: false
    property color ink: Theme.text
    // Where the switches for Latin letters and your language sit.
    property real switchesY: 0
    property alias wanted: words.wanted
    signal seekRequested(real seconds)

    readonly property bool synced: words.synced
    readonly property string plain: words.plain
    readonly property int current: words.current
    SongWords {
        id: words
        song: view.song
        position: view.position
        duration: view.duration
        moving: view.visible && AudioPlayer.playing
    }

    // The reader's own scrolling holds the view still for a while; then the
    // list centres the line being sung again by itself (its highlight range).
    property bool following: true
    Timer { id: comeBack; interval: 3500; onTriggered: view.following = true }

    ListView {
        id: list
        visible: view.synced
        anchors.fill: parent
        model: words.lines
        clip: true
        spacing: view.large ? 18 : 12
        currentIndex: view.current
        // The line being sung stays in the middle band.
        highlightRangeMode: view.following ? ListView.ApplyRange : ListView.NoHighlightRange
        preferredHighlightBegin: height * 0.36
        preferredHighlightEnd: height * 0.5
        highlightMoveDuration: Motion.reduced ? 0 : 420
        highlightMoveVelocity: -1
        highlightFollowsCurrentItem: true
        highlight: Item {}
        topMargin: height * 0.36
        bottomMargin: height * 0.5
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        cacheBuffer: 600
        WheelScroll {}
        onMovementStarted: { view.following = false; comeBack.restart() }
        onMovementEnded: comeBack.restart()
        delegate: Column {
            id: line
            required property var modelData
            required property int index
            readonly property bool now: index === view.current
            readonly property bool past: index < view.current
            readonly property string spelling: words.spelled && modelData.latin ? modelData.latin : ""
            readonly property string yours: words.translated ? words.inYours(index) : ""
            width: list.width
            spacing: 4
            opacity: now ? 1 : past ? 0.38 : 0.55
            scale: now && !Motion.reduced ? 1.0 : 0.96
            transformOrigin: Item.Left
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
            Accessible.role: Accessible.Button
            Accessible.name: modelData.text
            Text {
                width: parent.width
                readonly property bool byWord: line.now && !!line.modelData.words && !Motion.reduced
                textFormat: byWord ? Text.StyledText : Text.PlainText
                text: byWord ? words.lit(line.modelData, view.ink) : line.modelData.text.length ? line.modelData.text : "♪"
                color: view.ink
                font.family: Theme.fontDisplay
                font.pixelSize: view.large ? (Theme.compact ? 26 : 34) : (Theme.compact ? 19 : 22)
                font.weight: line.now ? Font.Bold : Font.DemiBold
                wrapMode: Text.Wrap
                lineHeight: 1.15
            }
            Repeater {
                model: [line.spelling, line.yours].filter(t => t.length)
                Text {
                    required property string modelData
                    width: line.width
                    text: modelData
                    textFormat: Text.PlainText
                    color: view.ink
                    opacity: 0.75
                    font.family: Theme.fontSans
                    font.pixelSize: view.large ? (Theme.compact ? 17 : 20) : (Theme.compact ? 14 : 15)
                    font.weight: Font.Medium
                    wrapMode: Text.Wrap
                }
            }
            TapHandler {
                onTapped: {
                    view.seekRequested(line.modelData.time)
                    view.following = true
                }
            }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
        }
    }

    // No timing: the words, to scroll through.
    Flickable {
        visible: !view.synced && view.plain.length > 0
        anchors.fill: parent
        contentHeight: plainText.height + 40
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        WheelScroll {}
        Text {
            id: plainText
            width: parent.width
            text: words.plainInYours.length ? words.plainInYours : view.plain
            color: view.ink
            opacity: 0.85
            font.family: Theme.fontSans
            font.pixelSize: view.large ? Theme.textXl : Theme.textLg
            wrapMode: Text.Wrap
            lineHeight: 1.4
        }
    }

    // Looking, none, or an instrumental.
    Column {
        visible: !view.synced && view.plain.length === 0
        anchors.centerIn: parent
        width: parent.width - 32
        spacing: 10
        Spinner {
            visible: words.looking
            anchors.horizontalCenter: parent.horizontalCenter
        }
        Text {
            visible: !words.looking
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: words.result && words.result.instrumental ? qsTr("An instrumental: no words to sing along to.")
                : words.task && words.task.error ? qsTr("Lyrics could not be loaded. Check the connection.")
                : qsTr("No lyrics for this song yet.")
            color: view.ink
            opacity: 0.7
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            wrapMode: Text.Wrap
        }
    }

    // Latin letters and your language, where they can be had.
    Row {
        anchors.right: parent.right
        y: view.switchesY
        spacing: 6
        Repeater {
            model: [words.canSpell ? "latin" : "", words.canTranslate ? "yours" : ""].filter(k => k.length)
            IconButton {
                required property string modelData
                readonly property bool latin: modelData === "latin"
                readonly property bool on: latin ? words.spelled : words.translated
                iconName: latin ? "type" : "languages"
                iconColor: view.ink
                opacity: on ? 1 : 0.6
                tip: latin ? qsTr("Latin letters") : qsTr("Translate")
                background: Rectangle {
                    radius: height / 2
                    color: Theme.alpha(view.ink, parent.on ? 0.22 : parent.hovered ? 0.12 : 0.06)
                    border.width: parent.visualFocus ? 2 : 0
                    border.color: view.ink
                }
                onClicked: latin ? words.toggleSpelled() : words.toggleTranslated()
            }
        }
        Spinner { visible: words.translated && !!words.saying && words.saying.loading; size: 18; anchors.verticalCenter: parent.verticalCenter }
    }
}
