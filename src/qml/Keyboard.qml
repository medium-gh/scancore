pragma Singleton
import QtQuick
import Scancore

// The on-screen keyboard, for what has to keep clear of it. On Android the
// window does not pan for it (adjustNothing): dialogs place themselves
// with dialogY, components that lift themselves set keyboardAware: true on
// an item above their field, and Main lifts anything else it would cover,
// only as far as needed.
QtObject {
    readonly property bool up: Theme.touch && App.keyboardVisible && App.keyboardRect.height > 0
    readonly property real ratio: Qt.application.screens.length > 0 ? Qt.application.screens[0].devicePixelRatio : 1
    // The keyboard's top edge in the window (logical pixels).
    readonly property real top: up ? App.keyboardRect.y / ratio : Infinity

    // A dialog in `container` (Overlay.overlay), `height` tall: centred, or
    // with the keyboard up only as much higher as keeps it above the
    // keyboard, and never above the status bar.
    function dialogY(container, height) {
        if (!container) return 0
        const centred = (container.height - height) / 2
        if (!up) return Math.round(centred)
        const highest = 24 + container.SafeArea.margins.top
        return Math.round(Math.min(centred, Math.max(highest, top - height - 16)))
    }
}
