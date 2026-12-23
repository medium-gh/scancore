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
    // Corners left square (1): top left, top right, bottom right, bottom left.
    property vector4d square: Qt.vector4d(0, 0, 0, 0)
    property real zoom: 1
    // Which part stays when it is cut to its place's shape: 0 its top, 1 its
    // foot.
    property real eye: 0.5
    // It comes out of what is behind it from the left: all there after this
    // share of its width.
    property real melt: 0
    property color tint: Theme.surface2
    property bool retryOnError: false
    // A backdrop: the picture blurred (App.softImage), nothing in its place
    // while it loads.
    property bool soft: false
    // Drawn scaled (the TV interface, laid out at 1080p): decoded at the
    // size it shows on the screen, not at its own.
    property real pixelScale: 1
    property real decodeWidth: soft ? 96 : width
    // The width it is decoded at. A cover growing or shrinking (a sidebar
    // folding, a card in motion) is decoded again once it rests, and shows
    // the picture it has until then.
    property real restWidth: 0
    property bool resizing: false
    onDecodeWidthChanged: {
        if (restWidth <= 0 || image.status === Image.Null) restWidth = decodeWidth
        else if (Math.abs(decodeWidth - restWidth) > 0.5) rest.restart()
    }
    Timer {
        id: rest
        interval: 200
        onTriggered: {
            if (image.status === Image.Ready) root.resizing = true
            root.restWidth = root.decodeWidth
            if (image.status !== Image.Loading) root.resizing = false
        }
    }
    // Another picture of the same thing (a title's own cover after its
    // listing's): the first stays until the second is ready.
    property bool keepWhileLoading: false
    property bool held: false
    // A flying cover can sample the card's existing texture throughout the
    // flight. Resizing the proxy must never start a decode on every frame.
    readonly property alias textureImage: image
    property Image borrowedImage: null
    readonly property bool borrowed: borrowedImage?.status === Image.Ready
    readonly property bool ready: borrowed || image.status === Image.Ready
        || (image.status === Image.Loading && held && (resizing || keepWhileLoading))
    readonly property bool painted: ready && effect.opacity >= 0.999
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
        topLeftRadius: root.radius * (1 - root.square.x)
        topRightRadius: root.radius * (1 - root.square.y)
        bottomRightRadius: root.radius * (1 - root.square.z)
        bottomLeftRadius: root.radius * (1 - root.square.w)
        color: root.tint
        visible: !root.ready && !root.soft
        // The title and the sweep are built only while they show: a list
        // makes covers as it scrolls, and most arrive already loaded.
        Loader {
            anchors.fill: parent
            anchors.margins: root.titleMargin
            active: !root.soft && (image.status === Image.Error || root.source.length === 0)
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
            active: image.status === Image.Loading && !root.ready && !root.soft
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
        readonly property string address: !root.borrowed && root.source && root.width > 0
            ? (root.soft ? App.softImage(root.source, root.referer) : App.image(root.source, root.referer)) : ""
        source: root.retries > 0 && address.startsWith("image://remote/") ? address + "~" + root.retries : address
        // A little larger where a pointer or remote zooms covers; touch screens
        // show them at their size (a third less memory per cover).
        sourceSize.width: Math.max(1, Math.ceil(root.restWidth * root.pixelScale * Screen.devicePixelRatio * (Theme.touch ? 1 : 1.15)))
        asynchronous: true
        cache: true
        retainWhileLoading: root.resizing || root.keepWhileLoading
        onStatusChanged: {
            if (status === Image.Loading) return
            root.held = status === Image.Ready
            root.resizing = false
        }
        smooth: true
        mipmap: false
    }

    ShaderEffect {
        id: effect
        anchors.fill: parent
        visible: root.ready && width > 0 && height > 0
        readonly property real imageAspect: source && source.implicitHeight > 0 ? source.implicitWidth / source.implicitHeight : 1
        readonly property real itemAspect: height > 0 ? width / height : 1
        property variant source: root.borrowed ? root.borrowedImage : image
        property size size: Qt.size(width, height)
        property size crop: imageAspect > itemAspect ? Qt.size(itemAspect / imageAspect, 1) : Qt.size(1, imageAspect / itemAspect)
        property real radius: Math.min(root.radius, width / 2, height / 2)
        property real zoom: root.zoom
        property vector4d square: root.square
        property real eye: root.eye
        property real melt: root.melt
        fragmentShader: "qrc:/shaders/cover.frag.qsb"
        opacity: root.ready ? 1 : 0
        scale: root.ready ? 1 : 1.03
        Behavior on opacity { enabled: !root.borrowed; NumberAnimation { duration: Motion.fast; easing.type: Easing.OutCubic } }
        Behavior on scale { enabled: !root.borrowed; NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
    }
}
