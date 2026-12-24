import QtQuick
import Scancore

// SCANCORE itself in small, as it looks right now: the window behind the
// welcome (its ground and its pages), so every choice of look shows on the
// real thing at once.
Item {
    id: app
    // The window's background and what stands on it.
    property Item ground
    property Item pages
    // The pages are there to be shown.
    property bool ready: false
    property real corner: Theme.retro ? 0 : 20
    readonly property size window: Qt.size(Math.max(1, Window.width), Math.max(1, Window.height))
    readonly property real shape: window.width / window.height

    component Sheet: ShaderEffectSource {
        visible: false
        live: app.visible
        smooth: true
        textureSize: Qt.size(Math.max(1, Math.ceil(app.width * Screen.devicePixelRatio)), Math.max(1, Math.ceil(app.height * Screen.devicePixelRatio)))
    }
    component Cut: ShaderEffect {
        property var source
        property vector2d size: Qt.vector2d(app.width, app.height)
        property vector2d crop: Qt.vector2d(1, 1)
        property real radius: app.corner
        property real zoom: 1
        property vector4d square: Qt.vector4d(0, 0, 0, 0)
        property real eye: 0.5
        property real melt: 0
        anchors.fill: parent
        fragmentShader: "qrc:/shaders/cover.frag.qsb"
    }
    Sheet {
        id: groundSheet
        sourceItem: app.visible ? app.ground : null
    }
    Sheet {
        id: pagesSheet
        sourceItem: app.visible && app.ready ? app.pages : null
        sourceRect: app.pages ? Qt.rect(-app.pages.x, -app.pages.y, app.window.width, app.window.height) : Qt.rect(0, 0, 0, 0)
    }
    Rectangle { anchors.fill: parent; radius: app.corner; color: Theme.base }
    Cut { source: groundSheet; visible: app.ground !== null }
    Cut {
        source: pagesSheet
        opacity: app.ready ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }
    }
    Spinner { anchors.centerIn: parent; size: 24; visible: !app.ready }
    Rectangle {
        anchors.fill: parent
        anchors.margins: -1
        radius: app.corner + 1
        color: "transparent"
        border.width: 1
        border.color: Theme.borderStrong
    }
    Accessible.role: Accessible.Graphic
    Accessible.name: qsTr("Preview of the look you picked")
}
