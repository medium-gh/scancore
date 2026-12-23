import QtQuick
import QtQuick.Controls.Basic
import Scancore

// An episode as its number in a box: many of them fit on a screen. Watched
// ones are dim with a tick, fillers tinted, and the next one is filled.
AbstractButton {
    id: box
    property var ep: ({})
    property var progress: null
    property var job: null
    property bool current: false
    property bool selecting: false
    property bool picked: false
    property bool dark: false           // in the player, whatever the theme
    property color ink: dark ? PlayerLook.text : Theme.text
    property color ground: dark ? "#1c1c1f" : Theme.surface2
    property color accent: dark ? PlayerLook.text : Theme.accent
    property color accentInk: dark ? "#0b0b0c" : Theme.accentInk
    property color fillerInk: dark ? PlayerLook.warning : Theme.eink ? "#000000" : Theme.warning
    signal menuRequested(real x, real y)
    signal rangeRequested()

    readonly property bool done: !!progress && progress.completed === true
    readonly property real part: !progress || done ? 0 : progress.percent || 0
    readonly property bool filler: !!ep.filler
    readonly property string name: Router.episodeName(ep)
    text: String(Router.episodeNumber(ep)) || (ep.naming ? "" : "?")
    Accessible.name: qsTr("Episode %1").arg(text) + (name ? ", " + name : "") + (filler ? ", " + qsTr("Filler") : "") + (done ? ", " + qsTr("Watched") : "")
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    onPressAndHold: selecting ? rangeRequested() : menuRequested(width / 2, height)
    TapHandler {
        acceptedButtons: Qt.RightButton
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => box.selecting ? box.rangeRequested() : box.menuRequested(point.position.x, point.position.y)
    }
    background: Rectangle {
        radius: Theme.radiusMd
        color: box.picked || box.current ? box.accent
             : box.filler ? Theme.alpha(box.fillerInk, box.done ? 0.1 : 0.2)
             : box.done ? Theme.alpha(box.ink, 0.035) : box.ground
        border.width: box.visualFocus ? 2 : Theme.eink && !box.dark ? 1 : 0
        border.color: box.visualFocus ? box.accent : Theme.borderStrong
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: box.ink
            opacity: box.pressed ? 0.12 : box.hovered ? 0.07 : 0
        }
        // How far into it.
        Rectangle {
            visible: box.part > 0.01
            x: 8
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 5
            width: parent.width - 16
            height: 3
            radius: 1.5
            color: Theme.alpha(number.color, 0.28)
            Rectangle { width: Math.max(3, parent.width * Math.min(1, box.part)); height: 3; radius: 1.5; color: number.color }
        }
    }
    contentItem: Item {
        Text {
            id: number
            anchors.centerIn: parent
            width: Math.min(implicitWidth, parent.width - 6)
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            horizontalAlignment: Text.AlignHCenter
            text: box.text
            color: box.picked || box.current ? box.accentInk : box.filler ? box.fillerInk : box.ink
            opacity: box.done && !box.current && !box.picked ? 0.5 : 1
            font.family: Theme.fontSans
            font.pixelSize: Math.round(15 * Theme.textScale)
            font.weight: Font.DemiBold
            font.features: { "tnum": 1 }
        }
        Icon {
            visible: box.done || box.picked
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 5
            name: "check"
            size: 11
            color: number.color
            opacity: 0.8
        }
        Icon {
            visible: box.job?.status === "done"
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 5
            name: "download"
            size: 11
            color: number.color
            opacity: 0.6
        }
    }
    // Its name, under a pointer that rests on it.
    Loader {
        active: box.hovered && !App.mobile && box.name.length > 0
        sourceComponent: ToolTip { parent: box; visible: true; delay: 450; text: box.name }
    }
}
