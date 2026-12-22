import QtQuick
import Scancore

// The rows of a page of TV settings (TvPage). The rows are made once and
// change what they show with the page, so another category costs no new
// ones; the focus is one white plate that moves between them. The list
// itself holds the keys: rows may come and go under it without losing them.
TvControl {
    id: list
    property TvPage page: null
    // Its sheet is open: the row it is for stays marked.
    property bool sheetOpen: false
    // A page is taking another's place: no key does anything.
    property bool frozen: false
    // Off to the left, back to the categories.
    signal wentLeft()
    // A row that opens a sheet of its options.
    signal chosen(var row)

    readonly property var groups: {
        const out = []
        for (const g of page ? page.groups : []) {
            if (!g || g.shown === false) continue
            const rows = g.rows.filter(r => r && r.shown !== false)
            if (rows.length) out.push({ label: g.label || "", rows: rows })
        }
        return out
    }
    readonly property var flat: { const out = []; groups.forEach((g, i) => g.rows.forEach((r, j) => out.push({ g: i, i: j, row: r }))); return out }
    readonly property string words: page ? page.text : ""
    readonly property bool scrolled: flick.contentY > 8
    readonly property bool hasStop: { for (let n = 0; n < flat.length; ++n) if (stop(n)) return true; return false }
    property int at: 0
    readonly property var now: flat[at] ? flat[at].row : null
    // The row the remote is on by name, while others come in over it.
    property string atName
    onNowChanged: if (now) atName = now.label
    readonly property int atGroup: flat[at] ? flat[at].g : -1
    readonly property int atRow: flat[at] ? flat[at].i : -1
    // A list's entry picked up: Up and Down move it.
    property bool carrying: false
    property int carried: 0
    // The row being typed into; the keyboard covers the lower half.
    property Item typed: null
    // Nothing moves while a page takes the place of another.
    property bool still: false

    function stop(n) { const r = flat[n] ? flat[n].row : null; return !!r && r.kind !== "info" && !r.off }
    function near(n) {
        for (let d = 0; d < flat.length; ++d) {
            if (stop(n + d)) return n + d
            if (stop(n - d)) return n - d
        }
        return Math.max(0, Math.min(n, flat.length - 1))
    }
    function itemOf(n) {
        const f = flat[n], g = f ? groupList.itemAt(f.g) : null
        return g ? g.rowAt(f.i) : null
    }
    function layoutNow() {
        for (let g = 0; g < groupList.count; ++g) groupList.itemAt(g)?.layoutNow()
        column.forceLayout()
    }
    // A page (another, or this one as it was left).
    function show(next) {
        if (page) { page.at = at; page.scroll = flick.contentY }
        carrying = false
        still = true
        page = next
        at = near(next ? next.at : 0)
        layoutNow()
        place(false)
        flick.contentY = next ? Math.max(0, Math.min(next.scroll, flick.contentHeight - flick.height)) : 0
        reveal()
        unlock.restart()
    }
    Timer { id: unlock; interval: 32; onTriggered: list.still = false }
    // Rows came or went under the remote.
    onFlatChanged: {
        if (still) return
        const same = atName && flat[at]?.row.label !== atName ? flat.findIndex(f => f.row.label === atName) : -1
        if (same >= 0) at = same
        if (!stop(at)) at = near(at)
        Qt.callLater(settleSoon)
    }
    // (Rows are made between frames the first time, after the page is shown.)
    function settleSoon() { if (list) { list.layoutNow(); list.place(false); list.reveal() } }

    function go(n) {
        if (n === at || !flat[n]) return
        const hop = flat[n].g !== flat[at].g
        at = n
        place(!hop, hop)
        reveal()
    }
    function move(d) {
        if (carrying) {
            const n = at + d, from = flat[at], to = flat[n]
            if (!to || to.g !== from.g || to.row.kind !== "order") return
            const height = itemOf(at).height
            from.row.move(d)
            carried += d
            at = n
            place(true)
            itemOf(n)?.slip(-d * height)
            itemOf(n - d)?.slip(d * height)
            reveal()
            return
        }
        let n = at + d
        while (n >= 0 && n < flat.length && !stop(n)) n += d
        if (n >= 0 && n < flat.length) { go(n); return }
        // Words under or over the last row.
        const most = Math.max(0, flick.contentHeight - flick.height), step = words ? flick.height * 0.7 : most
        flick.contentY = Math.max(0, Math.min(most, flick.contentY + d * step))
    }
    function putDown(keep) {
        if (!carrying) return
        const n = carried
        carrying = false
        carried = 0
        if (keep || !n) return
        const move = flat[at].row.move
        at -= n
        for (let i = 0; i < Math.abs(n); ++i) move(n > 0 ? -1 : 1)
        place(true)
        reveal()
    }
    function pickUp() { carrying = true; carried = 0; forceActiveFocus() }
    // True when Back had something to do here.
    function back() {
        if (typed) { typed.stopTyping(); return true }
        if (carrying) { putDown(false); return true }
        return false
    }

    // The plate under the row: it slides within a card, and goes out in one
    // to come up in another.
    function place(slides, hops) {
        const card = flat[at] ? groupList.itemAt(flat[at].g) : null, it = card ? card.rowAt(flat[at].i) : null
        if (!it) { plate.card = null; hop.stop(); plate.shine = 0; return }
        const y = 8 + it.y
        if (plate.card === card && plate.goal === y && plate.tall === it.height) return
        const first = !plate.card
        plate.card = card
        plate.goal = y
        plate.tall = it.height
        if (hops && !still && !first) { hop.restart(); return }
        hop.stop()
        settlePlate(slides && !still && !first)
        plate.shine = 1
    }
    function settlePlate(slides) {
        plate.parent = plate.card.under
        plate.slides = slides
        plate.y = plate.goal
        plate.height = plate.tall
        plate.slides = false
    }
    function reveal() {
        const it = itemOf(at)
        if (!it) return
        let first = true, end = it, below = at + 1
        for (let n = 0; n < at; ++n) if (stop(n)) { first = false; break }
        // What cannot be reached comes into view with the row before it.
        for (; below < flat.length && !stop(below); ++below) { const b = itemOf(below); if (b) end = b }
        const last = below >= flat.length
        const top = it.mapToItem(content, 0, 0).y, foot = end.mapToItem(content, 0, end.height).y
        const room = typed ? 372 : flick.height, most = Math.max(0, flick.contentHeight - flick.height)
        let y = flick.contentY
        if (typed) y = Math.max(0, Math.min(y, top - 40), top + it.height + 40 - room)
        else if (first && foot + 60 <= room) y = 0
        else if (last && !words) y = most
        else if (top - 60 < y) y = top - 60
        else if (foot + 104 > y + room) y = foot + 104 - room
        flick.contentY = Math.max(0, Math.min(y, most))
    }
    onTypedChanged: reveal()

    function run() {
        const r = now
        if (!r || !stop(at) || (page && page.busy)) return
        switch (r.kind) {
        case "toggle": r.set(!r.on); break
        case "segmented": r.set((r.at + 1) % r.labels.length); break
        case "swatches": r.set((r.at + 1) % r.colors.length); break
        case "choice": case "several": chosen(r); break
        case "text": itemOf(at)?.row.type(); break
        case "order": if (carrying) putDown(true); else r.run(); break
        default: if (r.run) r.run()
        }
    }
    // Typing on a row ended: the keys come back here unless another page
    // or dialog has them.
    function typedOut() {
        let f = Window.activeFocusItem
        const lost = !f || f === Window.contentItem
        for (; f && f !== list; f = f.parent) {}
        if (lost || f) list.forceActiveFocus()
        if (page && page.form && list.activeFocus) move(1)
    }

    Accessible.role: Accessible.ListItem
    Accessible.name: now ? [now.label, now.kind === "toggle" ? (now.on ? qsTr("On") : qsTr("Off")) : now.secret ? "" : now.value || "", now.error || now.sub || ""].filter(s => s).join(", ") : ""

    onActivated: if (!frozen) run()
    keys: (event) => {
        if (frozen) return event.key !== Qt.Key_Back && event.key !== Qt.Key_Escape
        switch (event.key) {
        case Qt.Key_Up: move(-1); return true
        case Qt.Key_Down: move(1); return true
        case Qt.Key_Left:
            if (!carrying && !(page && page.busy) && itemOf(at)?.row.step(-1)) return true
            if (!carrying) wentLeft()
            return true
        case Qt.Key_Right: if (!carrying && !(page && page.busy)) itemOf(at)?.row.step(1); return true
        }
        return false
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: content.height + 56 + (list.typed ? height - 372 : 0)
        interactive: false
        clip: true
        Behavior on contentY { enabled: !list.still; NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        Item {
            id: content
            y: 16
            width: flick.width
            height: column.height + 16

            Column {
                id: column
                width: parent.width
                spacing: 34
                Repeater {
                    id: groupList
                    // Only ever more: a card left over waits, hidden.
                    property int most: 0
                    readonly property int wanted: list.groups.length
                    onWantedChanged: if (wanted > most) most = wanted
                    model: most
                    onItemAdded: Qt.callLater(list.settleSoon)
                    TvGroup {
                        id: group
                        required property int index
                        readonly property var info: list.groups[index] || null
                        readonly property int count: info ? info.rows.length : 0
                        property int most: 0
                        onCountChanged: if (count > most) most = count
                        function rowAt(i) { return rowList.itemAt(i) }
                        visible: count > 0
                        width: column.width
                        label: info ? info.label : ""
                        Repeater {
                            id: rowList
                            model: group.most
                            onItemAdded: Qt.callLater(list.settleSoon)
                            Item {
                                id: slot
                                required property int index
                                readonly property var info: group.info && group.info.rows[index] || null
                                readonly property bool here: list.atGroup === group.index && list.atRow === index
                                readonly property alias row: line
                                readonly property string kind: info ? info.kind : "info"
                                visible: index < group.count
                                width: group.width - 16
                                height: line.implicitHeight
                                // Where a row moved past comes from.
                                property real slipped: 0
                                function slip(from) { slipAnim.stop(); slipped = from; slipAnim.start() }
                                NumberAnimation { id: slipAnim; target: slot; property: "slipped"; to: 0; duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide }
                                transform: Translate { y: slot.slipped }
                                opacity: !info ? 1 : info.off || (list.page && list.page.busy && !info.busy) ? 0.4 : info.dim || (list.carrying && !here) ? 0.55 : 1

                                TvRow {
                                    id: line
                                    anchors.fill: parent
                                    plated: true
                                    activeFocusOnTab: false
                                    still: list.still
                                    lit: slot.here && (list.activeFocus || list.sheetOpen)
                                    held: typing || (slot.here && list.sheetOpen)
                                    kind: ["toggle", "swatches", "segmented", "text", "info", "action"].indexOf(slot.kind) >= 0 ? slot.kind
                                        : slot.kind === "order" ? "action" : "value"
                                    label: slot.info?.label || ""
                                    sub: slot.info?.sub || ""
                                    icon: slot.info?.icon || ""
                                    tint: slot.info?.tint || "#a3a3ab"
                                    value: !slot.info ? "" : slot.kind === "choice" ? (slot.info.options.find(o => o.value === slot.info.at) || {}).label || ""
                                        : slot.kind === "several" ? (slot.info.picked.length + (slot.info.excluded || []).length === 0 ? slot.info.none || qsTr("None")
                                                                     : slot.info.options.filter(o => slot.info.picked.indexOf(o.value) >= 0).map(o => o.label)
                                                                        .concat(slot.info.options.filter(o => (slot.info.excluded || []).indexOf(o.value) >= 0).map(o => "− " + o.label)).join(", "))
                                        : slot.info.value || ""
                                    checked: !!slot.info?.on
                                    choices: slot.info?.labels || []
                                    choice: slot.kind === "segmented" ? slot.info.at : 0
                                    swatches: slot.info?.colors || []
                                    swatch: slot.kind === "swatches" ? slot.info.at : 0
                                    person: slot.info?.person || null
                                    picture: slot.info?.picture || ""
                                    letter: slot.info?.letter || ""
                                    chip: slot.info?.chip || ""
                                    locked: !!slot.info?.locked
                                    danger: !!slot.info?.danger
                                    error: slot.info?.error || ""
                                    busy: !!slot.info?.busy
                                    secret: !!slot.info?.secret
                                    placeholder: slot.info?.placeholder || ""
                                    hints: slot.info?.hints || Qt.ImhNone
                                    maximum: slot.info?.maximum || 400
                                    onStepped: (d) => slot.info.set(slot.info.at + d)
                                    onTyped: (text) => { if (slot.info && text !== (slot.info.value || "")) slot.info.set(text) }
                                    onTypingChanged: if (typing) list.typed = line; else if (list.typed === line) list.typed = null
                                    onTypingDone: { const r = slot.info; if (r && r.ended) r.ended(); list.typedOut() }
                                    onActivated: {
                                        // A pointer: the row is where it was pressed.
                                        const n = list.flat.findIndex(f => f.g === group.index && f.i === slot.index)
                                        if (!list.stop(n) || list.frozen) return
                                        list.go(n)
                                        list.forceActiveFocus()
                                        list.run()
                                    }
                                }
                                // An entry of a list: that it opens, or is moved.
                                Row {
                                    visible: slot.kind === "order" && slot.here && list.activeFocus
                                    anchors.right: parent.right
                                    anchors.rightMargin: 22
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6
                                    Icon { visible: list.carrying; name: "chevron-up"; size: 28; color: Tv.focusInk }
                                    Icon { visible: list.carrying; name: "chevron-down"; size: 28; color: Tv.focusInk }
                                    Icon { visible: !list.carrying; name: "chevron-right"; size: 26; color: Tv.focusInk }
                                }
                            }
                        }
                    }
                }
                Text {
                    visible: list.words.length > 0
                    x: 6
                    width: parent.width - 12
                    text: list.words
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: Tv.textSoft
                    font.family: Tv.sans
                    font.pixelSize: 22
                    lineHeight: 1.35
                }
                Text {
                    visible: list.flat.length === 0 && list.words.length === 0 && !!list.page && !list.page.busy && text.length > 0
                    x: 6
                    text: list.page ? list.page.empty : ""
                    color: Tv.textMuted
                    font.family: Tv.sans
                    font.pixelSize: 26
                }
            }
        }
    }

    // In the card of the row it is on, under the rows' words.
    Rectangle {
        id: plate
        property Item card: null
        property real goal: -1
        property real tall: 88
        property bool slides: false
        // Out while it goes from one card to another.
        property real shine: 0
        property real seen: list.activeFocus || list.sheetOpen || list.typed ? 1 : 0
        Behavior on seen { enabled: !list.still; NumberAnimation { duration: Tv.quick } }
        x: 8
        width: list.width - 16
        height: 88
        radius: 18
        opacity: shine * seen
        visible: opacity > 0
        scale: list.pressedNow ? 0.985 : list.carrying ? 1.015 : 1
        Behavior on scale { NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        color: list.sheetOpen || list.typed ? Tv.surface3 : Tv.focus
        Behavior on color { enabled: !list.still; ColorAnimation { duration: Tv.quick } }
        Behavior on y { enabled: plate.slides; NumberAnimation { duration: Tv.quick; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
    }
    SequentialAnimation {
        id: hop
        NumberAnimation { target: plate; property: "shine"; to: 0; duration: Tv.ms(100) }
        ScriptAction { script: if (plate.card) list.settlePlate(false) }
        NumberAnimation { target: plate; property: "shine"; to: 1; duration: Tv.quick }
    }
}
