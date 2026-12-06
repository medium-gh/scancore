import QtQuick
import QtQuick.Controls.Basic
import Scancore

Column {
    id: crop
    required property url file
    required property bool banner
    readonly property bool ready: photo.status === Image.Ready
    property real zoom: 1
    property real dx: 0
    property real dy: 0
    spacing: 16
    function result() {
        return {image: String(file), left: -photo.x / photo.width, top: -photo.y / photo.height, fraction: viewport.width / photo.width}
    }
    function move(x, y) {
        dx = Math.max(-viewport.mx, Math.min(viewport.mx, x))
        dy = Math.max(-viewport.my, Math.min(viewport.my, y))
    }
    function scaleBy(f) {
        const old = zoom
        zoom = Math.max(1, Math.min(5, zoom * f))
        move(dx * zoom / old, dy * zoom / old)
    }
    Item {
        id: viewport
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, crop.banner ? 540 : 340)
        height: width / (crop.banner ? 3 : 1)
        clip: true
        readonly property real mx: Math.max(0, (photo.width - width) / 2)
        readonly property real my: Math.max(0, (photo.height - height) / 2)
        Image {
            id: photo
            source: crop.file
            autoTransform: true
            asynchronous: true
            readonly property real factor: Math.max(parent.width / Math.max(1, implicitWidth), parent.height / Math.max(1, implicitHeight)) * crop.zoom
            width: implicitWidth * factor
            height: implicitHeight * factor
            x: -viewport.mx + Math.min(viewport.mx, Math.max(-viewport.mx, crop.dx))
            y: -viewport.my + Math.min(viewport.my, Math.max(-viewport.my, crop.dy))
        }
        Loader {
            anchors.centerIn: parent
            active: !crop.banner
            sourceComponent: Rectangle {
                width: viewport.width + 2 * border.width
                height: width
                radius: width / 2
                color: "transparent"
                border.width: Math.round(viewport.width * 0.24)
                border.color: Theme.alpha(Theme.surface, 0.8)
            }
        }
        Rectangle { anchors.fill: parent; radius: crop.banner ? 0 : width / 2; color: "transparent"; border.color: Theme.accent; border.width: 2 }
        DragHandler {
            target: null
            property real sx
            property real sy
            onActiveChanged: if (active) { sx = crop.dx; sy = crop.dy }
            onActiveTranslationChanged: crop.move(sx + activeTranslation.x, sy + activeTranslation.y)
        }
        PinchHandler { target: null; onScaleChanged: delta => crop.scaleBy(delta) }
        WheelHandler { target: null; onWheel: e => crop.scaleBy(Math.pow(1.12, e.angleDelta.y / 120)) }
    }
    Slider {
        width: parent.width
        from: 1
        to: 5
        value: crop.zoom
        Accessible.name: qsTr("Zoom")
        onMoved: crop.scaleBy(value / crop.zoom)
    }
    Loader {
        active: photo.status === Image.Error
        sourceComponent: Text { text: qsTr("Could not crop image."); color: Theme.danger; font.family: Theme.fontSans }
    }
}
