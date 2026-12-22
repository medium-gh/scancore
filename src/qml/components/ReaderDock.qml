import QtQuick
import Scancore

// A reader's main buttons on a card along the bottom, by the thumb, up with
// its other controls. Glass over what is behind it, or a plain card.
Item {
    id: dock
    property bool shown: false
    // Glass: what the card is over.
    property Item backdrop: null
    property color tintColor: "white"
    property real tint: 0.12
    property color card: Qt.rgba(0.07, 0.07, 0.08, 0.97)
    property color line: Qt.rgba(1, 1, 1, 0.1)
    property real insetBottom: 0
    property real gap: Theme.glass ? 24 : 12
    // Room over the buttons, for `over`.
    property real above: 0
    readonly property int button: Theme.touch && !App.tv ? 44 : 34
    readonly property bool hovered: hover.hovered
    default property alias buttons: row.data
    property alias over: overlay.data
    signal touched()

    width: Math.min(parent.width - (Theme.glass ? 52 : 32), Theme.glass ? 560 : 440)
    height: (Theme.glass ? 36 : 12) + button + above
    x: (parent.width - width) / 2
    y: shown ? parent.height - insetBottom - gap - height : parent.height + 20
    opacity: shown ? 1 : 0
    visible: opacity > 0
    Behavior on height { enabled: dock.visible; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
    Behavior on opacity { NumberAnimation { duration: Motion.normal } }
    HoverHandler { id: hover; enabled: !App.mobile }
    // Taps on the card stay on it (they do not turn pages).
    MouseArea { anchors.fill: parent; onPressed: (mouse) => { dock.touched(); mouse.accepted = true } }

    GlassSurface {
        visible: Theme.glass && !!dock.backdrop
        x: -10; y: -10
        width: parent.width + 20
        height: parent.height + 20
        backdrop: dock.backdrop
        tintColor: dock.tintColor
        tint: dock.tint
        shapes: [{ x: 10, y: 10, w: dock.width, h: dock.height, r: 32 }]
    }
    Rectangle {
        visible: !Theme.glass
        anchors.fill: parent
        radius: Theme.retro ? 0 : height / 2
        color: dock.card
        border.width: 1
        border.color: dock.line
    }
    GlassInk {
        anchors.fill: parent
        backdrop: dock.backdrop
        Row {
            id: row
            readonly property real side: Theme.glass ? 18 : 10
            x: side
            y: parent.height - height - (Theme.glass ? 18 : 6)
            width: parent.width - side * 2
            spacing: (width - visibleChildren.length * dock.button) / Math.max(1, visibleChildren.length - 1)
        }
    }
    // (Outside the ink: it keeps the colours chosen for it.)
    Item { id: overlay; anchors.fill: parent }
}
