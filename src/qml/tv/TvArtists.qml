import QtQuick
import Scancore

// Artists for Music's Home to start from, on the TV (ArtistPicker): Select
// picks one; the search opens Music's own, whose artists can be saved too.
TvStage {
    id: stage
    property var tv: null
    ArtistPicker { id: picker }
    readonly property var cards: {
        const out = [], on = picker.picks
        if (picker.turn < 0) return out
        for (let i = 0; i < picker.rows.count; ++i) {
            const r = picker.rows.get(i)
            out.push({ key: r.key, title: r.title, poster: r.cover, round: true, watched: !!on[r.key] })
        }
        return out
    }
    // "top", "grid" or "again".
    property string zone: "top"
    function focusIn() {
        if (zone === "grid" && cards.length) grid.forceActiveFocus()
        else if (zone === "again" && failed) again.forceActiveFocus()
        else done.forceActiveFocus()
    }
    onCardsChanged: if (zone === "top" && !stood && cards.length) { stood = true; zone = "grid"; focusIn() }
    // The first ones in: the remote goes there once.
    property bool stood: false
    Component.onCompleted: { enter(100); focusIn() }

    Text {
        x: 120
        y: 72
        width: 1100
        text: qsTranslate("ArtistPicker", "Pick artists")
        color: Tv.text
        font.family: Tv.display
        font.pixelSize: 52
        font.weight: Font.Bold
        font.variableAxes: ({ "wght": 700 })
        elide: Text.ElideRight
        opacity: stage.rise(0)
        transform: Translate { y: stage.lift(0) }
    }
    Row {
        anchors.right: parent.right
        anchors.rightMargin: 96
        y: 68
        spacing: 16
        opacity: stage.rise(60)
        TvButton {
            id: find
            icon: "search"
            Accessible.name: qsTranslate("CommandPalette", "Search")
            keys: (event) => {
                if (event.key === Qt.Key_Right) { done.forceActiveFocus(); return true }
                if (event.key === Qt.Key_Down && stage.cards.length) { stage.zone = "grid"; stage.focusIn(); return true }
                return event.key === Qt.Key_Left || event.key === Qt.Key_Up
            }
            onActivated: Router.push("tv/TvMusicSearch.qml", {})
        }
        TvButton {
            id: done
            text: qsTranslate("Router", "Done")
            icon: "check"
            kind: "primary"
            keys: (event) => {
                if (event.key === Qt.Key_Left) { find.forceActiveFocus(); return true }
                if (event.key === Qt.Key_Down && stage.cards.length) { stage.zone = "grid"; stage.focusIn(); return true }
                return event.key === Qt.Key_Right || event.key === Qt.Key_Up
            }
            onActivated: { picker.done(); Router.back() }
        }
    }
    Item {
        y: 180
        width: parent.width
        height: parent.height - y
        clip: true
        opacity: stage.rise(120)
        transform: Translate { y: stage.lift(120) }
        TvGrid {
            id: grid
            x: 120
            y: 20 - (currentRow > 0 ? currentRow * rowPitch - 40 : 0)
            Behavior on y { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            shape: "square"
            columns: 7
            cardWidth: 206
            columnGap: 40
            items: stage.cards
            onOpened: (item) => picker.toggle(item.key)
            onLeaving: (d) => { if (d === "up") { stage.zone = "top"; stage.focusIn() } }
        }
    }
    Spinner {
        anchors.horizontalCenter: parent.horizontalCenter
        y: 420
        size: 44
        visible: picker.loading
    }
    Column {
        visible: picker.error.length > 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: 380
        spacing: 26
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTranslate("TvMusicCollection", "That didn't load")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 40
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        TvButton {
            id: again
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTranslate("TvMusicCollection", "Try again")
            icon: "refresh-cw"
            keys: (event) => { if (event.key !== Qt.Key_Up) return false; stage.zone = "top"; stage.focusIn(); return true }
            onActivated: { stage.zone = "top"; picker.retry(); stage.focusIn() }
        }
    }
    readonly property bool failed: picker.error.length > 0
    onFailedChanged: if (failed) { zone = "again"; Qt.callLater(focusIn) }
}
