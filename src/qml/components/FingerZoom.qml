import QtQuick
import Scancore

// Two fingers zooming. One that only rests beside another, as the hand around
// a phone does, zooms nothing until it moves away or closer (App.idleFinger).
PinchHandler {
    target: null
    dragThreshold: App.idleFinger ? 30000 : Application.styleHints.startDragDistance
}
