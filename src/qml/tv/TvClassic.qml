import QtQuick
import Scancore

// A page with no TV design of its own (a source's listing, the music
// pages, a settings pane), shown as on a computer, at the screen's own
// size rather than the TV canvas's, with the remote's ring moving between
// its controls. Pages it opens stack inside it.
FocusScope {
    id: classic
    property string path
    property var props: ({})
    // Room kept at the top (the TV's bar over a section), in canvas pixels.
    property real topInset: 0
    readonly property alias stack: pages

    Rectangle {
        anchors.fill: parent
        anchors.topMargin: classic.topInset
        color: Theme.base
    }
    Item {
        y: classic.topInset
        width: parent.width * Tv.unit
        height: (parent.height - classic.topInset) * Tv.unit
        scale: 1 / Tv.unit
        transformOrigin: Item.TopLeft
        PageStack {
            id: pages
            anchors.fill: parent
            focus: true
            Component.onCompleted: if (classic.path) push(Qt.resolvedUrl("../" + classic.path), classic.props || {}, StackView.Immediate)
        }
    }
    function back() {
        if (pages.depth > 1) { pages.pop(); return true }
        return false
    }
    function focusIn() {
        if (pages.currentItem && Router.shell) Router.shell.focusFirst(pages.currentItem)
    }
}
