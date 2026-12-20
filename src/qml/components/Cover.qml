import QtQuick
import Scancore

// Rounded cover art. Shows a soft placeholder while loading, then fades and
// settles the image in. The image is drawn by one shader straight from its
// texture (crop, zoom and rounded corners in one pass), so a screen of
// covers costs no offscreen buffers.
Item {
    id: root
    property string source
    property string referer
    property string title
    // The title shown when there is no picture (larger on a TV).
    property real titleSize: 13
    property int titleMargin: 12
    property int radius: Theme.radiusMd
    property real zoom: 1
    property color tint: Theme.surface2
    property bool retryOnError: false
    // Drawn scaled (the TV interface, laid out at 1080p): decoded at the
    // size it shows on the screen, not at its own.
    property real pixelScale: 1
    readonly property bool ready: image.status === Image.Ready
    readonly property bool failed: image.status === Image.Error
    // A cover still loading after a while (a request an extension's site
    // never answered) asks again by itself, as leaving the page and coming
    // back did: three times, waiting longer each time, as sources that
    // limit their requests (two a second) are slow with a full library.
    property int retries: 0
    onSourceChanged: retries = 0
    Timer {
        running: (image.status === Image.Loading || (root.retryOnError && root.failed)) && root.retries < 3
        interval: (root.failed ? 1000 : 20000) * (root.retries + 1)
        onTriggered: root.retries++
    }

    Rectangle {
        id: placeholder
        anchors.fill: parent
        radius: root.radius
        color: root.tint
        visible: !root.ready
        // The title and the sweep are built only while they show: a list
        // makes covers as it scrolls, and most arrive already loaded.
        Loader {
            anchors.fill: parent
            anchors.margins: root.titleMargin
            active: image.status === Image.Error || root.source.length === 0
            sourceComponent: Text {
                text: root.title
                textFormat: Text.PlainText
                color: Theme.textFaint
                font.family: Theme.fontDisplay
                font.pixelSize: root.titleSize
                maximumLineCount: 4
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
        Loader {
            anchors.fill: parent
            active: image.status === Image.Loading
            sourceComponent: Shimmer { radius: root.radius }
        }
    }

    // Only a texture source for the shader.
    Image {
        id: image
        visible: false
        // Nothing loads before the cover has its size, so each image is
        // decoded once, at the size it is shown.
        // A retry is a new request (the image provider ignores the part
        // after a third "~").
        readonly property string address: root.source && root.width > 0 ? App.image(root.source, root.referer) : ""
        source: root.retries > 0 && address.startsWith("image://remote/") ? address + "~" + root.retries : address
        // A little larger where a pointer or remote zooms covers; touch screens
        // show them at their size (a third less memory per cover).
        sourceSize.width: Math.max(1, Math.ceil(root.width * root.pixelScale * Screen.devicePixelRatio * (Theme.touch ? 1 : 1.15)))
        asynchronous: true
        cache: true
        smooth: true
        mipmap: false
    }

    ShaderEffect {
        id: effect
        anchors.fill: parent
        visible: root.ready && width > 0 && height > 0
        readonly property real imageAspect: image.implicitHeight > 0 ? image.implicitWidth / image.implicitHeight : 1
        readonly property real itemAspect: height > 0 ? width / height : 1
        property variant source: image
        property size size: Qt.size(width, height)
        property size crop: imageAspect > itemAspect ? Qt.size(itemAspect / imageAspect, 1) : Qt.size(1, imageAspect / itemAspect)
        property real radius: Math.min(root.radius, width / 2, height / 2)
        property real zoom: root.zoom
        fragmentShader: "qrc:/shaders/cover.frag.qsb"
        opacity: root.ready ? 1 : 0
        scale: root.ready ? 1 : 1.03
        Behavior on opacity { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: Motion.page; easing.type: Easing.OutCubic } }
    }
}
