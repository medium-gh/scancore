import QtQuick
import Scancore

// The player on a TV before there is a picture: the show's own art, and its
// logo (or title) where its page had it, filling up as the video loads; or
// what went wrong and what can be done about it, with the remote on the
// first of those. Then the logo goes on to the player's corner.
FocusScope {
    id: note
    property Item watch: null
    // What to say, and [{ label, icon, run }] (or its choices, for a sheet).
    property string message
    property bool busy: false
    // 0 to 1: how far along the video is, for the logo.
    property real lit: 0
    // The picture is there: this goes.
    property bool away: false
    signal gone()
    readonly property bool ready: art.ready
    onOpacityChanged: if (away && opacity === 0) Qt.callLater(gone)
    opacity: away ? 0 : 1
    // As one picture: without its shades the art got brighter as it went.
    layer.enabled: away
    Behavior on opacity { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.OutCubic } }
    property var actions: []
    readonly property var media: watch ? watch.media : ({})
    readonly property var series: watch ? watch.series : ({})

    property int at: 0
    function takeFocus() {
        if (away) return
        const button = buttons.itemAt(Math.max(0, Math.min(at, buttons.count - 1)))
        if (button) button.forceActiveFocus()
        else note.forceActiveFocus()
    }
    // The buttons change with what is found: the remote stays on one.
    onActionsChanged: { at = 0; if (activeFocus) Qt.callLater(takeFocus) }

    Keys.onPressed: (event) => {
        const k = event.key
        if (k === Qt.Key_Escape) { event.accepted = true; watch.leave(); return }
        if (k !== Qt.Key_Left && k !== Qt.Key_Right && k !== Qt.Key_Up && k !== Qt.Key_Down) return
        event.accepted = true
        if (k !== Qt.Key_Left && k !== Qt.Key_Right) return
        at = Math.max(0, Math.min(buttons.count - 1, at + (k === Qt.Key_Right ? 1 : -1)))
        takeFocus()
    }

    Rectangle { anchors.fill: parent; color: Tv.bg }
    Item {
        width: note.width / Tv.unit
        height: 1080
        scale: Tv.unit
        transformOrigin: Item.TopLeft

        // The picture its page had, where it had it, then the whole screen's.
        TvBackdrop {
            id: art
            property bool grown: false
            anchors.right: parent.right
            width: grown ? parent.width : 1500
            height: grown ? 1080 : 844
            Behavior on width { NumberAnimation { duration: Tv.ms(1600); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Behavior on height { NumberAnimation { duration: Tv.ms(1600); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Component.onCompleted: Qt.callLater(() => { if (art) art.grown = true })
            settleDelay: 0
            same: true
            wide: note.media.banner || (note.media.extra || {}).banner || note.series.banner || ""
            poster: note.series.cover || note.media.cover || ""
        }
        Column {
            // Where the title's own page has them (TvDetails).
            x: 120
            y: 188
            width: 1200
            TvTitle {
                id: name
                width: parent.width
                text: note.series.title || note.media.title || ""
                of: VideoPrefs.logoOf(note.media.anilistId || note.media.extra ? note.media : note.series)
                here: note.watch !== null && note.watch.visible && !note.away
                logo.filling: note.busy
                logo.fill: note.lit
            }
            Text {
                topPadding: 26
                width: parent.width
                visible: text.length > 0
                text: (name.logo.rest ? name.logo.rest + " · " : "") + (note.watch ? note.watch.episodeLine : "")
                color: Tv.textSoft
                font.family: Tv.sans
                font.pixelSize: 28
                elide: Text.ElideRight
            }
            Item { width: 1; height: 36 }
            Row {
                spacing: 20
                visible: note.busy || note.message.length > 0
                Spinner {
                    anchors.verticalCenter: parent.verticalCenter
                    // (The logo filling up says as much.)
                    visible: note.busy && !name.logo.ready
                    size: 36
                    color: Tv.text
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 900)
                    text: note.message
                    color: Tv.textSoft
                    font.family: Tv.sans
                    font.pixelSize: 28
                    lineHeight: 1.3
                    wrapMode: Text.Wrap
                    maximumLineCount: 4
                    elide: Text.ElideRight
                }
            }
            Item { width: 1; height: 36; visible: buttons.count > 0 }
            Row {
                spacing: 16
                Repeater {
                    id: buttons
                    model: note.actions
                    TvButton {
                        required property var modelData
                        required property int index
                        kind: index === 0 ? "primary" : "secondary"
                        text: modelData.label
                        icon: modelData.icon
                        onActiveFocusChanged: if (activeFocus) note.at = index
                        onActivated: modelData.choices ? note.choose(modelData.label, modelData.choices) : modelData.run()
                    }
                }
            }
        }
        TvSheet { id: sheet }
    }

    // The qualities, for "Choose a quality" (Settings, Pick it myself).
    function choose(title, options) {
        sheet.show({ kicker: series.title || media.title || "", title: title,
                     options: options.map((o, i) => ({ label: o.label, value: i })), onPick: (i) => options[i].run() })
    }
    function back() {
        if (!sheet.open) return false
        sheet.close()
        return true
    }
}
