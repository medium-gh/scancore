import QtQuick
import Scancore

// A page at a time through a list of paragraphs, by whole lines: the next
// page begins with the first line that did not fit on this one, and turning
// back lands where the page began. The list's rows (and its footer, by
// passageAt) say which text they show in `passage`.
Item {
    id: pager
    required property ListView list
    // The list's WheelScroll, which moves it.
    required property var wheel
    // Room at the top and the bottom where no line should stand.
    property real above: 0
    property real below: 0
    // Hide the line cut off at the bottom, which begins the next page, and
    // the end of the one before this page at the top.
    property bool covers: false
    property color paper: "white"
    // Being turned (not scrolled by a finger or a wheel).
    property bool turning: false
    // The pages turned from: { from, to (places), far, end }.
    property var trail: []
    // What the text is laid out by (its width, its letters): changed, the
    // line read is gone back to.
    property string laidFor: ""
    // That line, by its paragraph and letter, or the beginning.
    property var held: null
    property real cutAt: 0
    property real headTo: 0
    property real cutFor: 0

    readonly property real room: list.height - above - below

    // The line of text at a height of the list, or what stands there
    // instead: [top, bottom, is text]; null between paragraphs.
    function lineAt(y) {
        const row = list.itemAt(list.width / 2, y), foot = list.footerItem
        const words = row ? row.passage : foot && foot.passageAt ? foot.passageAt(y - foot.y) : null
        if (words && words.visible) {
            const from = words.mapToItem(list.contentItem, 0, 0).y
            const box = words.positionToRectangle(words.positionAt(words.width / 2, y - from))
            return [from + box.y, from + box.y + box.height, true]
        }
        return row && row.height > 0 ? [row.y, row.y + row.height, false] : null
    }
    // A height of the list by its paragraph: the list counts heights anew
    // while rows it only guessed come in.
    function placeOf(y) {
        for (let d = 0; d < 200; d += 8) {
            const at = list.indexAt(list.width / 2, y + d), row = at < 0 ? null : list.itemAtIndex(at)
            if (row) return { row: at, off: y - row.y }
        }
        return null
    }
    // Rows round a height, made when they are not yet: looked at, they are,
    // and nobody sees it.
    function make(y) {
        const at = list.contentY
        list.contentY = y
        list.forceLayout()
        list.contentY = at
    }
    function forget() {
        trail = []
        uncover()
    }
    function uncover() {
        cutAt = 0
        headTo = 0
    }
    // False when there is nothing further that way.
    function turn(step, animated) {
        const at = wheel.ease.running ? wheel.target : list.contentY
        let to = at + step * room * 0.9
        if (step > 0) {
            if (at >= wheel.maxY - 2) return false
            const edge = at + list.height - below
            let last = null
            for (let y = edge; !last && y > at + above + 4;) {
                const line = lineAt(y)
                if (line && line[1] <= edge + 1) last = line
                else y = line ? Math.min(y - 3, line[0] - 1) : y - 3
            }
            // (None is whole: a picture taller than the screen.)
            if (last && last[1] > at + above + 4) {
                let next = last[1]
                for (let y = last[1] + 1; y < last[1] + 120; y += 3) {
                    const line = lineAt(y)
                    if (line && line[0] >= last[1] - 1) { next = line[0]; break }
                }
                to = next - above
            }
            // (A list stands on whole pixels, lines on halves too.)
            to = Math.floor(Math.min(to, wheel.maxY))
            trail = trail.slice(-60).concat([{ from: placeOf(at), to: placeOf(to), far: to - at, end: to >= wheel.maxY - 2 }])
        } else {
            if (at <= list.originY + 2) return false
            const here = placeOf(at), left = trail.slice()
            const was = left[left.length - 1], end = was && was.end && at >= wheel.maxY - 2
            // (The end moves when the last rows are made: still that page,
            // or by now the one before it.)
            if (end || was && was.to && here && was.to.row === here.row && Math.abs(was.to.off - here.off) < 2) {
                do {
                    const page = left.pop()
                    if (page.from && !list.itemAtIndex(page.from.row)) make(at - page.far)
                    const row = page.from ? list.itemAtIndex(page.from.row) : null
                    to = row ? row.y + page.from.off : at - page.far
                } while (end && to >= at - 2 && left.length)
                trail = left
            } else {
                trail = []
                to = at - room
                // (After a jump the rows above are not made yet.)
                if (to > list.originY && !lineAt(to + above) && !lineAt(to + above + 60)) make(to)
                for (let y = to + above; y < at + above; y += 3) {
                    const line = lineAt(y)
                    if (line && line[0] >= to + above - 1) { to = line[0] - above; break }
                }
            }
            to = Math.max(Math.floor(to), list.originY)
        }
        uncover()
        turning = true
        wheel.scrollTo(to, animated)
        if (!wheel.ease.running) settle()
        return true
    }
    // Come to rest: where the page begins and ends.
    function settle() {
        turning = false
        uncover()
        if (!covers) return
        cutFor = list.contentY
        // (Looked for all the way up: a line's own room begins above its letters.)
        for (let y = cutFor; cutFor > list.originY + 1 && y < cutFor + above; y += 3) {
            const line = lineAt(y)
            if (line && line[2] && line[0] < cutFor + above - 1 && line[1] > cutFor) headTo = Math.max(headTo, above, line[1] - cutFor)
        }
        const edge = list.contentY + list.height - below, line = lineAt(edge)
        if (line && !line[2]) return
        cutAt = (line && line[0] < edge && line[1] > edge + 1 ? line[0] - 1 : edge) - list.contentY
    }
    function hold() {
        const top = list.contentY + above
        // (Laid out anew it begins a little before the letter: not that one.)
        if (held && held.y === list.contentY) return
        held = null
        if (list.contentY <= list.originY + 1) { held = { start: true, y: list.contentY }; return }
        for (let y = top + 4; !held && y < top + room; y += 6) {
            const line = lineAt(y)
            if (!line || line[0] < top - 1) continue
            const at = list.indexAt(list.width / 2, line[0] + 1), row = at < 0 ? null : list.itemAtIndex(at)
            if (!row) return
            const words = line[2] ? row.passage : null
            held = { row: at, letter: words ? words.positionAt(0, line[0] + 1 - words.mapToItem(list.contentItem, 0, 0).y) : -1,
                     off: line[0] - top, y: list.contentY }
        }
    }
    function back() {
        if (!held) return
        const to = held
        wheel.ease.stop()
        list.cancelFlick()
        turning = true
        if (!to.start && !list.itemAtIndex(to.row)) list.positionViewAtIndex(to.row, ListView.Beginning)
        list.forceLayout()
        const row = to.start ? null : list.itemAtIndex(to.row)
        if (row) {
            let y = row.y - above - to.off
            if (to.letter >= 0 && row.passage) y += row.passage.mapToItem(row, 0, 0).y + row.passage.positionToRectangle(to.letter).y
            list.contentY = Math.max(list.originY, Math.min(Math.floor(y), wheel.maxY))
        } else if (to.start) list.contentY = list.originY
        held = Object.assign({}, to, { y: list.contentY })
        trail = []
        settle()
    }
    onLaidForChanged: Qt.callLater(back)
    onAboveChanged: if (covers && cutAt > 0) Qt.callLater(back)
    Timer { id: rest; interval: 200; onTriggered: pager.hold() }
    Connections {
        target: pager.list
        function onContentYChanged() { if (!rest.running) rest.start() }
        function onModelChanged() { pager.held = null }
    }
    Connections {
        target: pager.wheel.ease
        function onStopped() { pager.settle() }
    }
    onCoversChanged: if (!covers) forget()
    onWidthChanged: uncover()
    onHeightChanged: uncover()

    Rectangle {
        width: parent.width
        height: pager.headTo
        color: pager.paper
        visible: pager.covers && pager.headTo > 0 && !pager.turning && Math.abs(pager.list.contentY - pager.cutFor) < 1
    }
    Rectangle {
        y: pager.cutAt
        width: parent.width
        height: Math.max(0, parent.height - y)
        color: pager.paper
        visible: pager.covers && pager.cutAt > 0 && !pager.turning && Math.abs(pager.list.contentY - pager.cutFor) < 1
    }
}
