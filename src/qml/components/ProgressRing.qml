import QtQuick
import Scancore

// How far along something is, as a ring round its button.
ShaderEffect {
    id: ring
    property real value: 0
    property real thickness: 3
    property color track: Qt.rgba(1, 1, 1, 0.26)
    property color lit: Theme.accent
    readonly property real dpr: Screen.devicePixelRatio
    readonly property real across: width * dpr
    readonly property real line: thickness * dpr
    property real share: Math.max(0, Math.min(1, value))
    Behavior on share { NumberAnimation { duration: Motion.page; easing.type: Easing.OutCubic } }
    implicitWidth: 64
    implicitHeight: width
    fragmentShader: "qrc:/shaders/ring.frag.qsb"
}
