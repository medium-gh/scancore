import QtQuick
import Scancore

// A page of rows (TvPage) in a panel at the right, over the screen it is
// about: a source's filters or settings. Back puts it away.
FocusScope {
    id: panel
    anchors.fill: parent
    visible: open || box.x < box.outside
    z: 40

    property bool open: false
    // A line over the title.
    property string kicker
    property TvPage page: null
    property Item returnTo: null
    // Put away, the page still there to read.
    signal closed(var page)

    // Takes the page over: it goes with the panel.
    function show(next) {
        returnTo = Window.activeFocusItem
        if (page) page.destroy()
        page = next
        next.pane = panel
        rows.frozen = false
        rows.show(next)
        away.stop()
        open = true
        arrive.restart()
        next.opened()
        rows.forceActiveFocus()
    }
    // Out of sight at once.
    function reset() { open = false; arrive.stop(); away.stop(); box.x = box.outside }
    function close() {
        if (!open) return
        open = false
        arrive.stop()
        away.restart()
        if (returnTo) returnTo.forceActiveFocus()
        closed(page)
    }
    // (true: it was for something in here.)
    function back() {
        if (!open) return false
        if (sheet.open) sheet.close()
        else if (!rows.back() && !(page && page.stepBack())) close()
        return true
    }
    // What pages ask for.
    readonly property TvRows rows: rows
    function ask(opts) { rows.sheetOpen = true; sheet.show(Object.assign({ kicker: page.title }, opts)) }
    function closePage() { close() }
    function chooseIn(r) {
        ask({ title: r.label, options: r.options, several: r.kind === "several", picked: r.picked || [], excludable: !!r.excludable, excluded: r.excluded || [], selected: r.at,
              onPick: (v, out) => r.set(v, out) })
    }
    function focusIn() { if (sheet.open) sheet.focusRow(); else rows.forceActiveFocus() }

    Rectangle {
        anchors.fill: parent
        color: "#000000"
        opacity: panel.open ? 0.55 : 0
        Behavior on opacity { NumberAnimation { duration: Tv.ms(panel.open ? 360 : 240); easing.type: Easing.BezierSpline; easing.bezierCurve: panel.open ? Tv.arrive : Tv.travel } }
        TapHandler { enabled: panel.open; onTapped: panel.close() }
    }
    Rectangle {
        id: box
        readonly property real place: panel.width - width - 40
        readonly property real outside: panel.width + 8
        x: outside
        y: 40
        width: 820
        height: parent.height - 80
        radius: 30
        color: Tv.bg
        border.width: 1.5
        border.color: Tv.border
        NumberAnimation { id: arrive; target: box; property: "x"; to: box.place; duration: Tv.ms(360); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive }
        NumberAnimation { id: away; target: box; property: "x"; to: box.outside; duration: Tv.ms(240); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.travel }
        TapHandler {}
        Text {
            visible: panel.kicker.length > 0
            x: 44
            y: 32
            width: parent.width - 88
            text: panel.kicker.toUpperCase()
            color: Tv.textMuted
            elide: Text.ElideRight
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
        }
        Text {
            x: 44
            y: panel.kicker.length > 0 ? 58 : 40
            width: parent.width - 88
            text: panel.page ? panel.page.title : ""
            color: Tv.text
            elide: Text.ElideRight
            font.family: Tv.display
            font.pixelSize: 44
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
        }
        TvRows {
            id: rows
            x: 24
            y: panel.kicker.length > 0 ? 128 : 112
            width: parent.width - 48
            height: parent.height - y - 8
            onChosen: (row) => panel.chooseIn(row)
        }
        Spinner { anchors.centerIn: parent; size: 44; visible: panel.open && !!panel.page && panel.page.busy }
    }
    TvSheet { id: sheet; onDismissed: rows.sheetOpen = false }
}
