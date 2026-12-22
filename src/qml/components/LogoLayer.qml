import QtQuick
import Scancore

// A title's logo going from one screen to the next (Home, the title's page,
// the player loading it, the player's corner): the last one shown is picked
// up as its screen goes, and set down where the next has the same one.
Item {
    id: layer
    // A page is being swiped away: nothing moves by itself.
    property bool still: false
    // How many pixels wide logos are read (LogoArt).
    readonly property int pixels: Math.ceil(Screen.devicePixelRatio * (App.tv ? 640 * Tv.unit : 420))

    // The last logo shown, where it was, and when its screen went.
    property Item last: null
    property string lastUrl: ""
    property rect lastAt
    property real leftAt: 0

    function placeOf(logo) { return logo.mapToItem(layer, 0, 0, logo.width, logo.height) }
    function leave(logo) {
        if (logo !== last || leftAt) return
        lastAt = flying && target === logo ? Qt.rect(art.x, art.y, art.width, art.height) : placeOf(logo)
        leftAt = Date.now()
    }
    function gone(logo) {
        leave(logo)
        if (last === logo) last = null
        if (target === logo) land()
    }
    function arrive(logo) {
        if (logo === last && !leftAt) return
        const recent = logo !== last && lastUrl === logo.url && (!leftAt || Date.now() - leftAt < 900)
        const from = !recent ? null : leftAt || !last ? lastAt : placeOf(last)
        if (last && last !== logo) last.travelling = false
        last = logo
        lastUrl = logo.url
        leftAt = 0
        const seen = from && from.width > 0 && from.x < width && from.y < height && from.x + from.width > 0 && from.y + from.height > 0
        if (seen && !still && !Motion.reduced) fly(logo, from)
    }

    property Item target: null
    readonly property bool flying: target !== null
    property rect from
    property rect to
    property real p: 0
    function fly(logo, start) {
        if (target) target.travelling = false
        art.found = logo.found
        from = start
        to = placeOf(logo)
        target = logo
        logo.travelling = true
        // The screen it goes to may still be settling into place.
        move.restart()
    }
    function land() {
        move.stop()
        if (target) target.travelling = false
        target = null
    }
    onPChanged: if (target) to = placeOf(target)
    NumberAnimation {
        id: move
        target: layer
        property: "p"
        from: 0
        to: 1
        duration: Motion.ms(620)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.3, 0, 0.1, 1, 1, 1]
        onFinished: layer.land()
    }
    Item {
        id: art
        property var found: ({})
        visible: layer.flying
        x: layer.from.x + (layer.to.x - layer.from.x) * layer.p
        y: layer.from.y + (layer.to.y - layer.from.y) * layer.p
        width: layer.from.width + (layer.to.width - layer.from.width) * layer.p
        height: layer.from.height + (layer.to.height - layer.from.height) * layer.p
        LogoArt { found: art.found; across: art.width }
    }
}
