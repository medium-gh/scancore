import QtQuick
import Scancore

// Loading placeholder with a light sweep moving across it.
Rectangle {
    id: root
    color: Theme.surface2
    radius: Theme.radiusMd

    // (A shader: a clip is square, and the light showed in the corners.)
    ShaderEffect {
        id: sweep
        anchors.fill: parent
        readonly property real across: width
        readonly property real down: height
        readonly property real radius: Math.min(root.radius, width / 2, height / 2)
        readonly property real wide: Math.max(width * 0.6, 80)
        readonly property color light: Theme.alpha(Theme.text, Theme.dark ? 0.05 : 0.07)
        property real at: -wide
        fragmentShader: "qrc:/shaders/sweep.frag.qsb"
        // (Not a UniformAnimator: the thread that draws would go on writing
        // to a placeholder that is gone, and SCANCORE crashed.)
        NumberAnimation on at {
            from: -sweep.wide
            to: sweep.width + sweep.wide * 1.5
            duration: 1400
            // A site that never answers does not keep its page drawing.
            loops: 9
            running: root.visible && !Motion.reduced
            easing.type: Easing.InOutQuad
        }
    }
}
