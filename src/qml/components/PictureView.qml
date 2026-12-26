import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A picture on the whole screen: two fingers, two taps or the wheel zoom,
// one tap lets it go.
Popup {
    id: view
    parent: Overlay.overlay
    width: parent ? parent.width : 0
    height: parent ? parent.height : 0
    padding: 0
    margins: 0
    modal: true
    focus: true
    property alias source: photo.source
    property real zoom: 1
    property real dx: 0
    property real dy: 0
    function show(url) {
        zoom = 1
        dx = 0
        dy = 0
        source = url
        open()
    }
    function move(x, y) {
        const mx = Math.max(0, (photo.width * zoom - width) / 2), my = Math.max(0, (photo.height * zoom - height) / 2)
        dx = Math.max(-mx, Math.min(mx, x))
        dy = Math.max(-my, Math.min(my, y))
    }
    // The point under the fingers stays under them.
    function zoomAt(x, y, wanted) {
        const next = Math.max(1, Math.min(6, wanted)), k = next / zoom
        const px = x - width / 2, py = y - height / 2
        const nx = px - (px - dx) * k, ny = py - (py - dy) * k
        zoom = next
        move(nx, ny)
    }
    onClosed: source = ""
    Overlay.modal: Rectangle { color: "black" }
    background: null
    enter: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic } }
    exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }

    contentItem: Item {
        objectName: "pictureView"
        clip: true
        Image {
            id: photo
            readonly property real fit: Math.min(view.width / Math.max(1, implicitWidth), view.height / Math.max(1, implicitHeight), 3)
            asynchronous: true
            autoTransform: true
            width: implicitWidth * fit
            height: implicitHeight * fit
            x: (view.width - width) / 2 + view.dx
            y: (view.height - height) / 2 + view.dy
            scale: view.zoom
        }
        DragHandler {
            target: null
            property real sx
            property real sy
            onActiveChanged: if (active) { sx = view.dx; sy = view.dy }
            onActiveTranslationChanged: if (active) view.move(sx + activeTranslation.x, sy + activeTranslation.y)
        }
        FingerZoom {
            onScaleChanged: (delta) => view.zoomAt(centroid.position.x, centroid.position.y, view.zoom * delta)
        }
        WheelHandler { target: null; onWheel: (e) => view.zoomAt(e.x, e.y, view.zoom * Math.pow(1.12, e.angleDelta.y / 120)) }
        TapHandler {
            exclusiveSignals: TapHandler.SingleTap | TapHandler.DoubleTap
            onSingleTapped: if (!App.severalFingers) view.close()
            onDoubleTapped: (point) => { if (!App.severalFingers) view.zoomAt(point.position.x, point.position.y, view.zoom > 1.05 ? 1 : 2.5) }
        }
    }
}
