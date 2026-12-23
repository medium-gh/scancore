import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A page of rows (TvPage) over whatever shows, the player too: a panel at
// the right on the TV's own canvas, in a window of its own.
Popup {
    id: box
    // Makes the page.
    property Component content: null
    property alias kicker: panel.kicker
    readonly property TvPage page: panel.page

    parent: Overlay.overlay
    x: 0
    y: 0
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    padding: 0
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.NoAutoClose
    background: null
    enter: null
    exit: null
    onAboutToShow: panel.reset()
    onOpened: panel.show(content.createObject(box))
    // Back slides it away first; picking something in it does not wait.
    Timer { id: gone; interval: Tv.ms(240); onTriggered: box.close() }

    contentItem: Item {
        Item {
            width: parent.width / Tv.unit
            height: parent.height / Tv.unit
            scale: Tv.unit
            transformOrigin: Item.TopLeft
            focus: true
            Keys.onPressed: (event) => {
                if (event.key !== Qt.Key_Back && event.key !== Qt.Key_Escape) return
                event.accepted = true
                if (!event.isAutoRepeat) panel.back()
            }
            TvPanel { id: panel; onClosed: gone.restart() }
        }
    }
}
