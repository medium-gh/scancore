import QtQuick

// A dialog, sheet or menu made the first time it is needed, then kept with
// its state. Pages used to make all of theirs as they opened, which took
// longer than the page itself. Reach the panel with get():
//   LazyPanel { id: tracking; TrackingDialog { … } }
//   tracking.get().pick(service)
Item {
    id: lazy
    default property Component panel
    property var instance: null
    width: 0
    height: 0
    function get() {
        if (!instance) instance = panel.createObject(lazy)
        return instance
    }
    function open() { get()?.open() }
    function close() { instance?.close() }
}
