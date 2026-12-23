import QtQuick
import Scancore

// Episodes in a page that scrolls: with their pictures (a list, or cards
// where there is room), or as boxes with their numbers. Each is made as it
// nears the screen, off the frame, and stays.
Flow {
    id: flow
    property Flickable view: null
    property var episodes: []
    // They are on their way: cells without a word stand where they come.
    property bool waiting: false
    readonly property bool blank: waiting && episodes.length === 0
    readonly property var rows: !blank ? episodes
        : Array.from({ length: list ? 6 : columns * (boxes ? 4 : 2) }, (_, i) => ({ key: "blank " + i, naming: true }))
    enabled: !blank
    property bool boxes: false
    property var progress: ({})
    property var jobs: ({})
    property var selection: ({})
    property bool selecting: false
    property bool canLoad: false
    property string currentKey: ""
    property bool playing: false        // it plays now
    property bool lit: false            // the current one stands on a ground
    property bool dark: false           // in the player, whatever the theme
    property real sides: Theme.gutter
    property string picture: ""
    property string referer: ""
    property real minutes: 0
    // Upcoming ones are listed too (the TV catalogue's).
    property bool marks: true
    // The first ones of a list are folded away: their rows close and open,
    // and the rest move with them.
    property int folded: 0
    signal opened(var ep)
    signal picked(var ep)
    signal pickedTo(var ep)
    signal menuRequested(Item anchor, real x, real y, var ep)
    signal watchedRequested(var ep, bool on)
    signal loadRequested(var ep)
    signal unloadRequested(var ep)
    signal stopRequested(var ep)

    readonly property bool list: !boxes && width < 640
    readonly property real gap: boxes ? 8 : list ? 0 : 18
    readonly property real room: width - 2 * leftPadding
    readonly property int columns: list ? 1 : Math.max(2, Math.floor((room + gap) / ((boxes ? Math.round(46 * Math.min(1.25, Theme.textScale)) : 230) + gap)))
    readonly property real cellWidth: list ? width : Math.floor((room - (columns - 1) * gap) / columns)
    // (Under the video the rows stand a little further apart.)
    readonly property real rowHeight: Math.round(Math.max(dark ? 88 : 84, 66 * Theme.textScale + (dark ? 16 : 12)))
    readonly property real cellHeight: boxes ? Math.round(46 * Math.min(1.25, Theme.textScale))
        : list ? rowHeight : Math.round(cellWidth * 9 / 16) + 10 + Math.ceil(Theme.textScale * 44)
    spacing: gap
    leftPadding: list ? 0 : sides
    // (Anything over is the right margin's.)
    rightPadding: 0

    // Where it is in the page, whatever it is in.
    readonly property real startsAt: {
        let t = 0
        for (let p = flow; p && view && p !== view.contentItem; p = p.parent) t += p.y
        return t
    }
    readonly property real above: view ? view.contentY - startsAt : 0
    readonly property int firstRow: Math.floor((above - (view ? view.height * 0.8 : 0)) / (cellHeight + gap))
    readonly property int lastRow: Math.floor((above + (view ? view.height * 1.8 : 4000)) / (cellHeight + gap))

    // From so many folded to so many, as `turn` goes from 0 to 1.
    property int was: 0
    property int goal: 0
    property real turn: 1
    readonly property bool turning: fold.running
    // Those folded are about to open: made while the finger is still down.
    property bool about: false
    function settle() {
        fold.stop()
        was = goal = folded
        turn = 1
    }
    NumberAnimation {
        id: fold
        target: flow
        property: "turn"
        from: 0
        to: 1
        duration: Motion.slow
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasized
        onFinished: flow.settle()
    }
    onFoldedChanged: {
        if (!list || !visible || Motion.reduced) return settle()
        was = goal
        goal = folded
        turn = 0
        fold.restart()
    }
    onEpisodesChanged: settle()
    onListChanged: settle()
    Component.onCompleted: { shape = boxes; settle(); keepCount() }

    // They are made one after another from the top of what is in sight: left
    // to themselves, loaders finish the last one first.
    property int making: -1
    function makeNext() {
        const first = Math.max(0, firstRow), last = Math.min(lastRow, Math.ceil((cells.count - goal) / columns))
        const top = Math.max(first, Math.floor(above / (cellHeight + gap)))
        const waits = (i) => { const cell = cells.itemAt(i); return !!cell && cell.wanted && cell.age !== age }
        const inRow = (r) => { for (let i = goal + r * columns; i < goal + (r + 1) * columns; ++i) if (waits(i)) return i; return -1 }
        let found = -1
        for (let r = top; found < 0 && r <= last; ++r) found = inRow(r)
        for (let r = Math.min(top, last + 1) - 1; found < 0 && r >= first; --r) found = inRow(r)
        for (let i = goal - 1; about && found < 0 && i >= 0; --i) if (waits(i)) found = i
        making = found
    }
    // Pictures for numbers, or back: all of them again.
    property bool shape: false
    property int age: 0
    onBoxesChanged: { making = -1; ++age; shape = boxes; Qt.callLater(makeNext) }

    // (Cells stay as a list comes, gets its names or grows: a Repeater given
    // another number makes all of them again.)
    readonly property int count: visible ? rows.length : 0
    // (Later: a list that comes is none at all for a moment.)
    onCountChanged: Qt.callLater(keepCount)
    function keepCount() {
        if (kept.count > count) kept.remove(count, kept.count - count)
        else if (kept.count < count) kept.append(Array.from({ length: count - kept.count }, () => ({})))
    }
    ListModel { id: kept }
    Repeater {
        id: cells
        model: kept
        delegate: Item {
            id: slot
            required property int index
            readonly property var ep: flow.rows[index] || ({})
            readonly property bool gone: index < flow.goal
            readonly property real open: gone === (index < flow.was) ? (gone ? 0 : 1) : gone ? 1 - flow.turn : flow.turn
            // Near the screen, now or once those folded are open.
            readonly property int row: Math.floor((gone ? index : index - flow.goal) / flow.columns)
            readonly property bool wanted: (!gone || flow.about) && row >= flow.firstRow && row <= flow.lastRow
            onWantedChanged: Qt.callLater(flow.makeNext)
            property int age: -1
            Component.onCompleted: if (wanted) Qt.callLater(flow.makeNext)
            width: flow.cellWidth
            height: flow.cellHeight * open
            visible: open > 0
            clip: open < 1
            opacity: open
            Loader {
                width: flow.cellWidth
                height: flow.cellHeight
                asynchronous: true
                active: slot.age === flow.age || (slot.wanted && flow.making === slot.index)
                onLoaded: { slot.age = flow.age; flow.makeNext() }
                sourceComponent: flow.shape ? asBox : asTile
            }
            Component {
                id: asTile
                EpisodeTile {
                    id: tile
                    card: !flow.list
                    dark: flow.dark
                    sides: flow.sides
                    ep: slot.ep
                    picture: flow.picture
                    referer: flow.referer
                    minutes: flow.minutes
                    progress: flow.progress[slot.ep.key] || null
                    job: flow.jobs[slot.ep.key] || null
                    current: !flow.selecting && slot.ep.key === flow.currentKey
                    playing: flow.playing
                    lit: flow.lit
                    selecting: flow.selecting
                    picked: flow.selecting && flow.selection[slot.ep.key] === true
                    canLoad: flow.canLoad && !flow.blank
                    marks: flow.marks
                    onClicked: flow.selecting ? flow.picked(slot.ep) : flow.opened(slot.ep)
                    onMenuRequested: (x, y) => flow.menuRequested(tile, x, y, slot.ep)
                    onRangeRequested: flow.pickedTo(slot.ep)
                    onWatchedRequested: (on) => flow.watchedRequested(slot.ep, on)
                    onLoadRequested: flow.loadRequested(slot.ep)
                    onUnloadRequested: flow.unloadRequested(slot.ep)
                    onStopRequested: flow.stopRequested(slot.ep)
                }
            }
            Component {
                id: asBox
                EpisodeBox {
                    id: box
                    dark: flow.dark
                    ep: slot.ep
                    progress: flow.progress[slot.ep.key] || null
                    job: flow.jobs[slot.ep.key] || null
                    current: !flow.selecting && slot.ep.key === flow.currentKey
                    selecting: flow.selecting
                    picked: flow.selecting && flow.selection[slot.ep.key] === true
                    onClicked: flow.selecting ? flow.picked(slot.ep) : flow.opened(slot.ep)
                    onMenuRequested: (x, y) => flow.menuRequested(box, x, y, slot.ep)
                    onRangeRequested: flow.pickedTo(slot.ep)
                }
            }
        }
    }
}
