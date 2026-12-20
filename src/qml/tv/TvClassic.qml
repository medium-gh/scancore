import QtQuick
import QtQuick.Controls
import Scancore

// A page with no TV design of its own (a source's listing, the music
// pages, a settings pane), shown as on a computer, at the screen's own
// size rather than the TV canvas's, with the remote's ring moving between
// its controls. Pages it opens stack inside it.
FocusScope {
    id: classic
    property string path
    property var props: ({})
    // The shell (TvShell hands it to every page).
    property var tv: null
    // Room kept at the top (the TV's bar over a section), in canvas pixels.
    property real topInset: 0
    readonly property alias stack: pages
    readonly property Item remoteBoundary: pages.currentItem
    Keys.onPressed: event => {
        const dirs = { [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down" }
        const dir = dirs[event.key]
        if (!dir || !Router.shell || !pages.currentItem) return
        if (!Router.shell.moveFocus(dir, pages.currentItem) && dir === "up" && topInset && tv) tv.toBar()
        event.accepted = true
    }

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: classic.topInset
        color: Theme.base
    }
    // A page of its own keeps clear of the screen's edges (a TV may
    // crop them); a section's sits under the bar, its own margins enough.
    readonly property real edge: topInset > 0 ? 0 : 56
    Item {
        x: classic.edge
        y: classic.topInset + classic.edge * 0.6
        width: (parent.width - classic.edge * 2) * Tv.unit
        height: (parent.height - classic.topInset - classic.edge * 1.2) * Tv.unit
        scale: 1 / Tv.unit
        transformOrigin: Item.TopLeft
        PageStack {
            id: pages
            anchors.fill: parent
            focus: true
        }
    }
    // The page, once its path is known (a section sets it after loading).
    function load() {
        if (path && pages.depth === 0) pages.push(Qt.resolvedUrl("../" + path), props || {}, StackView.Immediate)
    }
    onPathChanged: Qt.callLater(load)
    Component.onCompleted: load()
    function back() {
        if (pages.depth > 1) { pages.pop(); return true }
        return false
    }
    function focusIn() {
        if (pages.currentItem && Router.shell) Router.shell.focusFirst(pages.currentItem)
    }
}
