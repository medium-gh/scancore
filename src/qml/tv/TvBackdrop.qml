import QtQuick
import Scancore

// The picture behind a TV screen: the focused title's wide art, faded into
// the background at the left and the bottom so the text over it reads.
// A new picture settles in over the old one (a fade and a slow ease from a
// little larger); quick moves along a row wait for the remote to rest
// before it changes. A title with only a poster shows it at the right.
Item {
    id: backdrop
    // A wide picture (16:9), or else a poster.
    property string wide
    property string poster
    // Its cover is square (an audiobook's).
    property bool square: false
    property string referer
    // ms the remote has to rest on a title before its picture comes.
    property int settleDelay: 260
    // Darker at the left (text over it), and at the bottom.
    property real leftShade: 1
    // A poster ends above this (the row in view under it on Home).
    property real posterBottom: height
    // …and starts under this (the bar, on Home).
    property real posterTop: 32
    // How far the picture has come in (the shades are always there: faded
    // with it, its edges showed).
    property real come: 1
    // The picture the last screen had: there at once.
    property bool same: false
    readonly property bool ready: shownWide ? layerA.status === Image.Ready || layerB.status === Image.Ready : true

    clip: true

    property string shownWide: ""
    property string shownPoster: ""
    property bool shownSquare: false
    onWideChanged: settle.restart()
    onPosterChanged: settle.restart()
    Timer {
        id: settle
        interval: backdrop.settleDelay
        onTriggered: {
            backdrop.shownWide = backdrop.wide
            backdrop.shownPoster = backdrop.wide ? "" : backdrop.poster
            backdrop.shownSquare = backdrop.square
        }
    }
    Component.onCompleted: { shownWide = wide; shownPoster = wide ? "" : poster; shownSquare = square }

    // Two layers taking turns: the new one comes in over the last.
    property int front: 0
    onShownWideChanged: swap()
    function swap() {
        if (!shownWide) { layerA.hide(); layerB.hide(); return }
        const next = front === 0 ? layerB : layerA
        next.source = shownWide ? App.image(shownWide, referer) : ""
        next.z = 2;
        (front === 0 ? layerA : layerB).z = 1
        front = front === 0 ? 1 : 0
        next.shownAt = Date.now()
        next.reveal()
    }

    component Layer: Image {
        id: layer
        property real shownAt: 0
        property real p: 0
        anchors.fill: parent
        fillMode: Image.PreserveAspectCrop
        verticalAlignment: Image.AlignTop
        asynchronous: true
        cache: true
        // The whole screen's width: the backdrop narrows over the rows, and
        // following it decoded the picture again on every frame.
        sourceSize.width: Math.ceil(1920 * Tv.unit * Screen.devicePixelRatio)
        opacity: status === Image.Ready ? p * backdrop.come : 0
        scale: 1.045 - 0.045 * p
        function reveal() { fade.stop(); p = 0; if (status === Image.Ready) come() }
        function come() { if (backdrop.same) { anim.stop(); p = 1 } else anim.restart() }
        function hide() { anim.stop(); fade.restart() }
        NumberAnimation { id: fade; target: layer; property: "p"; to: 0; duration: Tv.ms(400); easing.type: Easing.OutCubic }
        onStatusChanged: if (status === Image.Ready && z === 2) come()
        NumberAnimation {
            id: anim
            target: layer
            property: "p"
            from: 0
            to: 1
            duration: Tv.ms(1200)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.2, 0.6, 0.2, 1, 1, 1]
        }
    }
    Layer { id: layerA }
    Layer { id: layerB }

    // A poster only: shown whole at the right.
    Cover {
        id: tall
        z: 3
        visible: !!backdrop.shownPoster
        height: Math.round(Math.min(backdrop.height * 0.93, backdrop.posterBottom - backdrop.posterTop - 32))
        width: Math.round(height / (backdrop.shownSquare ? 1 : 1.5))
        anchors.right: parent.right
        anchors.rightMargin: 120
        y: Math.max(backdrop.posterTop, Math.round((Math.min(backdrop.height, backdrop.posterBottom) - height) / 2))
        Behavior on height { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        radius: 20
        source: backdrop.shownPoster
        referer: backdrop.referer
        pixelScale: Tv.unit
        tint: Tv.surface
        opacity: here * backdrop.come
        property real here: visible ? 1 : 0
        Behavior on here { enabled: !backdrop.same; NumberAnimation { duration: Tv.settle } }
    }

    // Shades: from the left, and up from the bottom.
    Rectangle {
        z: 4
        anchors.fill: parent
        opacity: backdrop.leftShade
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Tv.bg }
            GradientStop { position: 0.24; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.86) }
            GradientStop { position: 0.52; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.35) }
            GradientStop { position: 0.72; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0) }
        }
    }
    Rectangle {
        z: 4
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0.55) }
            GradientStop { position: 0.22; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0) }
            GradientStop { position: 0.52; color: Qt.rgba(12 / 255, 12 / 255, 13 / 255, 0) }
            GradientStop { position: 1; color: Tv.bg }
        }
    }
}
