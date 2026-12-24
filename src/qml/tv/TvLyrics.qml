import QtQuick
import Scancore

// A song's words on the TV, following it: the line sung is lit in the
// middle. With the remote on them Up and Down choose a line and Select
// goes there. Words with no timing scroll.
TvControl {
    id: lyrics
    property var song: null
    property real position: 0
    property real duration: 0
    signal chosen(real seconds)
    signal leaving(string direction)

    property alias sheet: words
    readonly property var lines: words.lines
    readonly property string plain: words.plain
    readonly property int now: words.current
    SongWords {
        id: words
        song: lyrics.song
        position: lyrics.position
        duration: lyrics.duration
        moving: lyrics.visible && AudioPlayer.playing
    }
    activeFocusOnTab: lines.length > 0 || plain.length > 0
    readonly property bool stop: activeFocusOnTab
    property int pick: 0
    onActiveFocusChanged: if (activeFocus) pick = Math.max(0, now)
    onActivated: if (lines.length) chosen(lines[pick].time)
    keys: (event) => {
        const d = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0
        if (event.key === Qt.Key_Left) { leaving("left"); return true }
        if (!d) return false
        if (!lines.length) {
            const to = scroll.contentY + d * 220
            if (d > 0 && scroll.contentY >= scroll.most) leaving("down")
            else if (d < 0 && scroll.contentY <= 0) leaving("up")
            else scroll.contentY = Math.max(0, Math.min(scroll.most, to))
            return true
        }
        if (pick + d < 0) leaving("up")
        else if (pick + d >= lines.length) leaving("down")
        else pick += d
        return true
    }

    ListView {
        id: view
        visible: lyrics.lines.length > 0
        anchors.fill: parent
        clip: true
        interactive: false
        model: lyrics.lines.length
        currentIndex: lyrics.focused ? lyrics.pick : lyrics.now
        spacing: 6
        cacheBuffer: 500
        highlightRangeMode: ListView.ApplyRange
        preferredHighlightBegin: height * 0.34
        preferredHighlightEnd: height * 0.5
        highlightMoveDuration: Tv.ms(420)
        highlightMoveVelocity: -1
        highlight: Item {}
        topMargin: height * 0.34
        bottomMargin: height * 0.5
        delegate: Item {
            id: line
            required property int index
            readonly property bool lit: lyrics.focused && lyrics.pick === index
            width: view.width
            height: said.height + 24
            Rectangle {
                anchors.fill: parent
                radius: 22
                color: Tv.focus
                opacity: line.lit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tv.quick } }
            }
            Column {
                id: said
                x: 22
                y: 12
                width: parent.width - 44
                spacing: 4
                readonly property var its: lyrics.lines[line.index] || ({})
                readonly property color ink: line.lit ? Tv.focusInk : line.index === lyrics.now ? Tv.text : line.index < lyrics.now ? "#5d5d66" : "#85858e"
                Text {
                    width: parent.width
                    readonly property bool byWord: line.index === lyrics.now && !line.lit && !!said.its.words && !Motion.reduced
                    textFormat: byWord ? Text.StyledText : Text.PlainText
                    text: byWord ? words.lit(said.its, Tv.text) : said.its.text || "♪"
                    color: said.ink
                    wrapMode: Text.Wrap
                    font.family: Tv.display
                    font.pixelSize: 44
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    Behavior on color { ColorAnimation { duration: Tv.move } }
                }
                Repeater {
                    model: [words.spelled ? said.its.latin || "" : "", words.translated ? words.inYours(line.index) : ""].filter(t => t.length)
                    Text {
                        required property string modelData
                        width: said.width
                        text: modelData
                        textFormat: Text.PlainText
                        color: said.ink
                        opacity: 0.8
                        wrapMode: Text.Wrap
                        font.family: Tv.sans
                        font.pixelSize: 28
                    }
                }
            }
            TapHandler { onTapped: { lyrics.forceActiveFocus(Qt.MouseFocusReason); lyrics.chosen(lyrics.lines[line.index].time) } }
        }
    }
    Flickable {
        id: scroll
        readonly property real most: Math.max(0, contentHeight - height)
        visible: lyrics.plain.length > 0
        anchors.fill: parent
        clip: true
        interactive: false
        contentHeight: all.height
        Behavior on contentY { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
        Text {
            id: all
            x: 22
            width: parent.width - 44
            text: words.plainInYours.length ? words.plainInYours : lyrics.plain
            color: lyrics.focused ? Tv.text : Tv.textSoft
            wrapMode: Text.Wrap
            font.family: Tv.sans
            font.pixelSize: 32
            lineHeight: 1.45
        }
    }
    Spinner { anchors.centerIn: parent; size: 44; visible: words.looking }
    Text {
        visible: !!words.task && words.task.done && !lyrics.lines.length && !lyrics.plain.length
        anchors.centerIn: parent
        text: words.result && words.result.instrumental ? qsTr("Instrumental") : qsTr("No lyrics")
        color: Tv.textFaint
        font.family: Tv.display
        font.pixelSize: 40
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
    }
}
