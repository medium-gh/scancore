import QtQuick
import Scancore

// An account's round picture (or its first letter) with the frame the owner
// gave it (resources/shaders/frame.frag) drawn round it, past its edges:
// the item keeps the avatar's own size, so the frame never moves anything.
Item {
    id: avatar
    // The picture: an address, or a path on the account's site.
    property string url
    // For the letter shown without a picture.
    property string name
    // aurora, inferno, frost, neon, galaxy, sakura, royal, glitch, void or
    // wraith (lib/cosmetics.ts on the server; the same order as the shader).
    property string frame
    property color tint: Theme.surface3
    property bool animate: true
    property Component customPicture: null

    readonly property var kinds: ["aurora", "inferno", "frost", "neon", "galaxy", "sakura", "royal", "glitch", "void", "wraith"]
    readonly property int kind: kinds.indexOf(frame)
    readonly property string address: !url ? "" : /^https?:/.test(url) ? url : Account.site + url
    // The frame's square, centred on the avatar.
    readonly property real frameScale: 1.6

    implicitWidth: 40
    implicitHeight: 40

    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: avatar.tint
        visible: !picture.item?.ready
        Text {
            anchors.centerIn: parent
            text: String(avatar.name || "?").charAt(0).toUpperCase()
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.max(9, avatar.width * 0.42)
            font.weight: Font.DemiBold
        }
    }
    Loader {
        id: picture
        anchors.fill: parent
        active: !!avatar.address
        sourceComponent: avatar.customPicture || still
        Component {
            id: still
            Cover { source: avatar.address; radius: width / 2; visible: ready; retryOnError: true }
        }
    }

    ShaderEffect {
        id: decoration
        visible: avatar.kind >= 0 && avatar.width > 0
        width: avatar.width * avatar.frameScale
        height: width
        anchors.centerIn: parent
        // The avatar's radius in the square's half-width, a hair inside the
        // picture's edge so the frame covers it.
        property real inner: 1 / avatar.frameScale - 0.008
        property real kind: avatar.kind
        property real pixel: 2 / Math.max(1, width * Screen.devicePixelRatio)
        property real time: 0
        fragmentShader: "qrc:/shaders/frame.frag.qsb"
        NumberAnimation on time {
            from: 0
            to: 3600
            duration: 3600 * 1000
            loops: Animation.Infinite
            running: decoration.visible && avatar.animate && !Motion.reduced && avatar.visible
                     && Qt.application.state === Qt.ApplicationActive
        }
    }
}
