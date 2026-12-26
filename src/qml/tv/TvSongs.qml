import QtQuick
import Scancore

// Songs on the TV, one under another, with one plate that moves: Select
// plays, Right (or Select held) opens a song's menu. Albums and artists
// can be among them (search, what goes with a song).
TvControl {
    id: list
    // Song maps, or a source's items ({ kind, title, subtitle, cover, round }).
    property var rows: []
    property int current: 0
    // An album's: numbers in place of covers.
    property bool numbers: false
    // Where each is from, before who sings it (lists of several sources).
    property bool sources: false
    // Room under the list before the edge of the screen.
    property int foot: 48
    readonly property int rowHeight: 88
    readonly property int pitch: rowHeight + 4
    // Whether a row has a menu (an audiobook's chapters have none).
    property bool menus: true
    // One picked up to be moved: Up and Down take it along.
    property bool carrying: false

    signal played(int index)
    signal menu(int index)
    signal moved(int by)
    signal leaving(string direction)
    // The last ones are near: more, if there are.
    signal wanted()

    holdable: menus
    onActivated: { if (carrying) carrying = false; else if (rows[current]) played(current) }
    onHeld: if (!carrying && rows[current]) menu(current)
    onCurrentChanged: { if (!still) currentKey = keyOf(rows[current]); if (current > rows.length - 6) wanted() }

    function isSong(r) { return !!r && (r.kind === undefined || r.kind === "" || r.kind === "song") }
    function keyOf(r) { return r ? String(r.id || (r.raw && r.raw.browseId) || r.title || "") : "" }
    property string currentKey
    property bool still: false
    function jump(i) {
        still = true
        current = Math.max(0, Math.min(rows.length - 1, i))
        currentKey = keyOf(rows[current])
        Qt.callLater(() => { if (list) list.still = false })
    }
    onRowsChanged: {
        const at = currentKey ? rows.findIndex(r => keyOf(r) === currentKey) : -1
        jump(at >= 0 ? at : current)
    }
    keys: (event) => {
        switch (event.key) {
        case Qt.Key_Up:
            if (carrying) moved(-1)
            else if (current === 0) leaving("up")
            else current--
            return true
        case Qt.Key_Down:
            if (carrying) moved(1)
            else if (current < rows.length - 1) current++
            else leaving("down")
            return true
        case Qt.Key_Left: if (!carrying) leaving("left"); return true
        case Qt.Key_Right: if (menus && !carrying && !event.isAutoRepeat && rows[current]) menu(current); return true
        }
        return false
    }

    ListView {
        id: view
        anchors.fill: parent
        clip: true
        interactive: false
        model: list.rows.length
        cacheBuffer: list.pitch * 3
        reuseItems: true
        readonly property real most: Math.max(0, list.rows.length * list.pitch - height + list.foot)
        contentY: Math.max(0, Math.min(most, (list.current - 3) * list.pitch))
        Behavior on contentY {
            enabled: !list.still
            NumberAnimation { duration: Tv.ms(260); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide }
        }
        Rectangle {
            parent: view.contentItem
            y: list.current * list.pitch
            width: view.width
            height: list.rowHeight
            radius: 22
            color: Tv.focus
            opacity: list.focused && list.rows.length > 0 ? 1 : 0
            scale: list.carrying ? 1.012 : list.pressedNow ? 0.99 : 1
            Behavior on y { enabled: !list.still; NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Behavior on opacity { NumberAnimation { duration: Tv.quick } }
            Behavior on scale { NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        }
        delegate: Item {
            id: slot
            required property int index
            readonly property var row: list.rows[index] || ({})
            readonly property bool song: list.isSong(row)
            readonly property bool lit: list.focused && list.current === index
            readonly property bool playing: row.here === true || song && MusicQueue.current !== null && MusicQueue.current.id === row.id
            readonly property color ink: lit ? Tv.focusInk : Tv.text
            readonly property color faint: lit ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.62) : Tv.textMuted
            width: view.width
            height: list.pitch
            z: 1

            Item {
                id: art
                x: 14
                y: (list.rowHeight - 68) / 2
                width: 68
                height: 68
                Cover {
                    visible: !list.numbers
                    anchors.fill: parent
                    radius: slot.row.round ? 34 : 14
                    source: list.numbers ? "" : slot.row.cover || ""
                    title: slot.row.title || ""
                    pixelScale: Tv.unit
                    tint: Tv.surface3
                }
                Text {
                    visible: list.numbers && !slot.playing
                    anchors.centerIn: parent
                    text: slot.index + 1
                    color: slot.faint
                    font.family: Tv.sans
                    font.pixelSize: 24
                    font.features: ({ "tnum": 1 })
                }
                Rectangle {
                    visible: slot.playing
                    anchors.fill: parent
                    radius: 14
                    color: list.numbers ? "transparent" : Qt.rgba(0, 0, 0, 0.5)
                    TvBars { anchors.centerIn: parent; color: list.numbers ? slot.ink : "#ffffff" }
                }
            }
            Column {
                x: 104
                y: (list.rowHeight - height) / 2
                width: parent.width - x - end.width - 48
                spacing: 3
                Text {
                    width: parent.width
                    text: slot.row.title || ""
                    color: slot.ink
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 26
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: !slot.song ? slot.row.subtitle || ({ album: qsTr("Album"), artist: qsTr("Artist"), playlist: qsTr("Playlist") })[slot.row.kind] || ""
                        : [list.sources ? MusicQueue.sourceName(slot.row) : "", (slot.row.artists || []).join(", "), slot.row.anime || (list.numbers ? "" : slot.row.album) || ""].filter(Boolean).join(" · ")
                    color: slot.faint
                    elide: Text.ElideRight
                    font.family: Tv.sans
                    font.pixelSize: 22
                }
            }
            Row {
                id: end
                anchors.right: parent.right
                anchors.rightMargin: 24
                y: (list.rowHeight - height) / 2
                spacing: 18
                Text {
                    visible: slot.song && slot.row.duration > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: visible ? Tv.clock(slot.row.duration) : ""
                    color: slot.faint
                    font.family: Tv.sans
                    font.pixelSize: 22
                    font.features: ({ "tnum": 1 })
                }
                Icon {
                    visible: slot.lit && list.menus
                    anchors.verticalCenter: parent.verticalCenter
                    name: list.carrying ? "arrow-up-down" : slot.song ? "ellipsis" : "chevron-right"
                    size: 28
                    color: slot.ink
                }
            }
            TapHandler {
                onTapped: { list.forceActiveFocus(Qt.MouseFocusReason); list.current = slot.index; list.played(slot.index) }
                onLongPressed: { list.forceActiveFocus(Qt.MouseFocusReason); list.current = slot.index; if (list.menus) list.menu(slot.index) }
            }
        }
    }
}
