import QtQuick
import Scancore

// One cover on the welcome: a real one when it has come (`source`), a quiet
// tile of the theme's text colour under it until then, or offline. `plain`
// (the wall behind the welcome) draws nothing until the cover comes: it
// fades in over the dark.
Item {
    id: art
    property int seed: 0
    property bool plain: false
    property string source
    property real corner: Theme.retro ? 0 : Math.max(3, width * 0.05)
    readonly property bool real: image.status === Image.Ready

    Rectangle {
        anchors.fill: parent
        radius: art.corner
        visible: !art.plain && image.opacity < 1
        color: Theme.alpha(Theme.text, 0.07)
    }
    // Through SCANCORE's own image loader, as every cover elsewhere: its
    // disk cache, a browser's user agent and the site's referer (the
    // catalogue's image host turned Qt's own requests away, which left the
    // welcome's panels plain). One that stalls is asked again, twice.
    property int retries: 0
    onSourceChanged: retries = 0
    Timer {
        running: image.status === Image.Loading || (image.status === Image.Error && art.retries < 2)
        interval: image.status === Image.Error ? 4000 : 15000
        repeat: false
        onTriggered: if (art.retries < 2) art.retries++
    }
    Image {
        id: image
        anchors.fill: parent
        readonly property string address: art.source && art.width > 0 ? App.image(art.source, "") : ""
        source: art.retries > 0 && address.startsWith("image://remote/") ? address + "~" + art.retries : address
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        smooth: true
        sourceSize.width: Math.ceil(art.width * (art.plain ? Math.min(Screen.devicePixelRatio, 1.5) : Screen.devicePixelRatio))
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.slow } }
    }
}
