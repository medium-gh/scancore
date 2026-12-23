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

    property var task: null
    readonly property var found: task && task.ok ? task.result : null
    readonly property var lines: found && found.synced ? Array.from(found.synced) : []
    readonly property string plain: found && !lines.length ? found.plain || "" : ""
    activeFocusOnTab: lines.length > 0 || plain.length > 0
    readonly property bool stop: activeFocusOnTab
    // Asked again once the length is known (it picks the right version).
    property bool withLength: false
    function load() { task = song ? Music.lyrics(song, duration > 0 ? duration : 0) : null }
    onSongChanged: { withLength = duration > 0; load() }
    onDurationChanged: if (song && duration > 0 && !withLength && !(found && found.found)) { withLength = true; load() }
    Component.onCompleted: load()

    readonly property int now: {
        const all = lines
        if (!all.length || position < all[0].time) return -1
        let lo = 0, hi = all.length - 1
        while (lo < hi) {
            const mid = (lo + hi + 1) >> 1
            if (all[mid].time <= position + 0.15) lo = mid
            else hi = mid - 1
        }
        return lo
    }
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
            height: words.height + 24
            Rectangle {
                anchors.fill: parent
                radius: 22
                color: Tv.focus
                opacity: line.lit ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Tv.quick } }
            }
            Text {
                id: words
                x: 22
                y: 12
                width: parent.width - 44
                text: lyrics.lines[line.index]?.text || "♪"
                color: line.lit ? Tv.focusInk : line.index === lyrics.now ? Tv.text : line.index < lyrics.now ? "#5d5d66" : "#85858e"
                wrapMode: Text.Wrap
                font.family: Tv.display
                font.pixelSize: 44
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                Behavior on color { ColorAnimation { duration: Tv.move } }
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
            text: lyrics.plain
            color: lyrics.focused ? Tv.text : Tv.textSoft
            wrapMode: Text.Wrap
            font.family: Tv.sans
            font.pixelSize: 32
            lineHeight: 1.45
        }
    }
    Spinner { anchors.centerIn: parent; size: 44; visible: !!lyrics.task && lyrics.task.loading }
    Text {
        visible: !!lyrics.task && lyrics.task.done && !lyrics.lines.length && !lyrics.plain.length
        anchors.centerIn: parent
        text: lyrics.found && lyrics.found.instrumental ? qsTr("Instrumental") : qsTr("No lyrics")
        color: Tv.textFaint
        font.family: Tv.display
        font.pixelSize: 40
        font.weight: Font.DemiBold
        font.variableAxes: ({ "wght": 600 })
    }
}
