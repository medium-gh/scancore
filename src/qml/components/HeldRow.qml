import QtQuick

// For a row of a ListView whose height is a guess until it has loaded (the
// comic strip's pages): when a row above what is being read turns out taller
// or shorter, everything on screen stays where it is.
//
// The rows move, never the scroll position. Moving contentY under a finger
// read as a very fast swipe, which flung the list ahead when it lifted (or
// jumped back at its next move), and during a glide it stopped it dead (#68).
Connections {
    id: held
    required property ListView list
    required property int index
    // The row's height and its lower edge as last laid out.
    property real was: 0
    property real edge: 0

    Component.onCompleted: {
        was = target.height
        edge = target.y + was
    }
    // (Functions of this file's own: see SnapRow.)
    function onYChanged() { heldMoved() }
    function onHeightChanged() { heldResized() }
    function heldMoved() { if (target.height === was) edge = target.y + was }
    function heldResized() {
        const before = was, end = edge
        was = target.height
        // How far the lower edge would go. The list keeps the one of the first
        // row it has by itself, once that is above the screen, but moves it
        // twice as far when that row is also its current one.
        const off = target.y + was - end
        edge = end
        if (before <= 0 || Math.abs(off) < 0.5 || !list.visible || end - before >= list.contentY || end > list.contentY + list.height * 0.5) {
            edge = target.y + was
            return
        }
        // The others are laid out from the first one, at once: the list can
        // let go of a first row moved out of its reach before it does.
        let i = index
        while (i > 0 && list.itemAtIndex(i - 1)) --i
        const first = list.itemAtIndex(i)
        if (!first) return
        first.y -= off
        list.forceLayout()
    }
}
