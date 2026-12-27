import QtQuick
import Scancore

// What a title's page on the TV stands on: its own wide picture over the
// whole screen, sharp. One without has its cover instead, blurred until only
// the colours are left, and its banner, if it has one, along the top.
Item {
    id: scene
    // A picture as wide as a screen (16:9).
    property string wide
    // One of any shape: a low one is a strip along the top, as sharp as it
    // is; any other stands for the wide one.
    property string banner
    property string cover
    // (Of the source's own pictures.)
    property string referer
    // How far it has come in, and how far a list has the screen (0 to 1).
    property real come: 1
    property real down: 0
    // Darker under the words at the left, and under the row at the foot.
    property real sideShade: 1
    property real footShade: 1

    readonly property bool strip: !wide && flat.status === Image.Ready && flat.shape > 2.4
    readonly property bool sharp: art.p > 0
    // Nothing of it is still being read.
    readonly property bool ready: art.status !== Image.Loading && flat.status !== Image.Loading

    // TMDB's own size of it: the smaller ones are for lists.
    function large(url) { return url.replace(/(image\.tmdb\.org\/t\/p\/)w\d+\//, "$1original/") }
    function from(url) { return url ? App.image(url, VideoPrefs.refererOf(url, referer)) : "" }

    Rectangle { anchors.fill: parent; color: Tv.bg }
    Cover {
        anchors.fill: parent
        soft: true
        radius: 0
        visible: art.p < 1
        source: scene.cover
        referer: VideoPrefs.refererOf(scene.cover, scene.referer)
        opacity: 0.42 * scene.come
    }

    Image {
        id: flat
        readonly property real shape: implicitHeight > 0 ? implicitWidth / implicitHeight : 0
        visible: false
        asynchronous: true
        source: scene.wide ? "" : scene.from(scene.banner)
        sourceSize.width: art.sourceSize.width
    }
    ShaderEffect {
        width: parent.width
        height: flat.shape > 0 ? Math.round(width / flat.shape) : 0
        visible: opacity > 0
        opacity: scene.strip ? 0.8 * scene.come * (1 - scene.down * 0.6) : 0
        property variant source: flat
        property size size: Qt.size(width, height)
        property size crop: Qt.size(1, 1)
        property real radius: 0
        property real zoom: 1
        property vector4d square: Qt.vector4d(1, 1, 1, 1)
        property real eye: 0.5
        // Into what is behind it, down to its foot.
        property real melt: -0.85
        fragmentShader: "qrc:/shaders/cover.frag.qsb"
    }

    Image {
        id: art
        // Comes in over the colours, easing down from a little larger.
        property real p: 0
        width: parent.width
        height: parent.height
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        source: scene.wide ? scene.from(scene.large(scene.wide)) : flat.status === Image.Ready && !scene.strip ? flat.source : ""
        sourceSize.width: Math.ceil(1920 * Tv.unit * Screen.devicePixelRatio)
        opacity: p * scene.come
        scale: 1.05 - 0.05 * p
        visible: p > 0
        onStatusChanged: if (status === Image.Ready) arrive.restart(); else if (status === Image.Null) { arrive.stop(); p = 0 }
        NumberAnimation { id: arrive; target: art; property: "p"; from: 0; to: 1; duration: Tv.ms(1100); easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.6, 0.2, 1, 1, 1] }
    }

    // A list has the screen: what is behind it steps back.
    Rectangle { anchors.fill: parent; color: Tv.bg; opacity: 0.5 * scene.down; visible: opacity > 0 }
    Rectangle {
        width: parent.width * 0.74
        height: parent.height
        opacity: scene.sideShade
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.9) }
            GradientStop { position: 0.3; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.74) }
            GradientStop { position: 0.62; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.34) }
            GradientStop { position: 1; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0) }
        }
    }
    Rectangle {
        width: parent.width
        height: parent.height
        opacity: scene.footShade
        gradient: Gradient {
            GradientStop { position: 0.28; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0) }
            GradientStop { position: 0.6; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.62) }
            GradientStop { position: 0.8; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.94) }
            GradientStop { position: 1; color: Tv.bg }
        }
    }
}
