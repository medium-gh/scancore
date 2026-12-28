import QtQuick
import Scancore

// Shared-element transition: a cover flies from the card that was clicked
// to its place on the details page. The page calls Router.shell.land(item)
// once its cover is laid out; if it never does, the proxy fades away.
Item {
    id: layer
    property rect from: Qt.rect(0, 0, 0, 0)
    property Item target: null
    property Item origin: null
    readonly property bool landed: active && progress >= 1
    // Restore the original bindings even if navigation interrupts the flight.
    Binding {
        target: layer.origin
        property: "opacity"
        when: !!layer.origin && proxy.borrowed
        value: 0
    }
    Binding {
        target: layer.target
        property: "opacity"
        when: !!layer.target && layer.active && !fade.running
        value: 0
    }
    // Back: from the details' cover to the card it came from, when both are on
    // screen. Each page remembers its two covers (Main's push and land).
    function goingTo(item) { return item && item.visible && item.width > 0 && inView(item) ? item : null }
    function inView(item) {
        const r = item.mapToItem(layer, 0, 0, item.width, item.height)
        return r.width > 0 && r.y > -r.height * 0.6 && r.y < layer.height - r.height * 0.3 && r.x > -r.width * 0.6 && r.x < layer.width - r.width * 0.4
    }
    function finish() {
        fly.stop()
        fade.stop()
        giveUp.stop()
        active = false
        backwards = false
        target = null
        origin = null
        proxy.source = ""
        proxy.borrowedImage = null
    }
    property real progress: 0
    property bool active: false
    property bool backwards: false
    enabled: false

    function launch(fromItem, source) {
        finish()
        if (Motion.reduced || !fromItem) return
        const r = fromItem.mapToItem(layer, 0, 0, fromItem.width, fromItem.height)
        from = Qt.rect(r.x, r.y, r.width, r.height)
        origin = fromItem
        proxy.borrowedImage = fromItem.textureImage ?? null
        fromRadius = fromItem.radius ?? Theme.radiusMd
        fromSquare = fromItem.square ?? Qt.vector4d(0, 0, 0, 0)
        fromEye = fromItem.eye ?? 0.5
        proxy.referer = fromItem.referer || ""
        proxy.source = source
        target = null
        progress = 0
        proxy.opacity = 1
        active = true
        giveUp.restart()
    }

    function land(item) {
        if (!active || target || !item || fade.running) return
        giveUp.stop()
        target = item
        fly.restart()
    }

    // A slow destination can still be decoding as the animation ends.
    // Hand off on its first fully painted frame, with a bounded fallback.
    readonly property bool canHandOff: landed && !!target && (target.painted ?? true)
    onCanHandOffChanged: if (canHandOff) Qt.callLater(completeFlight)
    function completeFlight() {
        if (!landed) return
        // (Under a shade the page has more to show: it comes through.)
        if (canHandOff && shade && !backwards) fade.restart()
        else if (canHandOff || !target) finish()
        else if (!giveUp.running && !fade.running) giveUp.start()
    }

    function lerp(a, b, t) { return a + (b - a) * t }
    property real fromRadius: Theme.radiusMd
    property vector4d fromSquare: Qt.vector4d(0, 0, 0, 0)
    property real fromEye: 0.5
    readonly property real toRadius: target ? target.radius ?? Theme.radiusLg : fromRadius
    readonly property vector4d toSquare: target ? target.square ?? Qt.vector4d(0, 0, 0, 0) : fromSquare
    // A page may lay a shade over its picture: the cover takes it on as it
    // comes there, and off again as it leaves.
    readonly property Component shade: (backwards ? origin?.shade : target?.shade) ?? null

    readonly property rect to: {
        // Re-evaluated every frame while progress animates, so the target
        // is tracked even while the page itself is still sliding in.
        progress
        if (!target) return from
        const r = target.mapToItem(layer, 0, 0, target.width, target.height)
        return Qt.rect(r.x, r.y, r.width, r.height)
    }

    Cover {
        id: proxy
        decodeWidth: layer.from.width
        visible: layer.active
        x: layer.lerp(layer.from.x, layer.to.x, layer.progress)
        y: layer.lerp(layer.from.y, layer.to.y, layer.progress)
        width: layer.lerp(layer.from.width, layer.to.width, layer.progress)
        height: layer.lerp(layer.from.height, layer.to.height, layer.progress)
        radius: layer.lerp(layer.fromRadius, layer.toRadius, layer.progress)
        eye: layer.lerp(layer.fromEye, layer.target?.eye ?? layer.fromEye, layer.progress)
        square: Qt.vector4d(layer.lerp(layer.fromSquare.x, layer.toSquare.x, layer.progress), layer.lerp(layer.fromSquare.y, layer.toSquare.y, layer.progress),
                            layer.lerp(layer.fromSquare.z, layer.toSquare.z, layer.progress), layer.lerp(layer.fromSquare.w, layer.toSquare.w, layer.progress))
        Loader {
            anchors.fill: parent
            active: layer.active && layer.shade !== null
            opacity: layer.backwards ? 1 - layer.progress : layer.progress
            sourceComponent: layer.shade
        }
    }

    SequentialAnimation {
        id: fly
        NumberAnimation {
            target: layer
            property: "progress"
            from: 0
            to: 1
            duration: layer.backwards ? Motion.page : Motion.hero
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.emphasized
        }
        ScriptAction { script: layer.completeFlight() }
    }

    Timer {
        id: giveUp
        interval: 700
        onTriggered: fade.restart()
    }
    SequentialAnimation {
        id: fade
        NumberAnimation { target: proxy; property: "opacity"; to: 0; duration: Motion.normal }
        ScriptAction { script: layer.finish() }
    }
}
