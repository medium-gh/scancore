import QtQuick
import Scancore

// A speech bubble lifted off the page: larger, over the darkened page, until
// a tap. A tap on another bubble lifts that one instead. Works on a picture
// of what is on the screen, so for pages, spreads and the strip alike.
Item {
    id: lift
    // The view it stands on (the strip, or the paged view), and the part of
    // it that is page.
    property Item view: null
    property rect page
    property bool open: false
    // Being looked for.
    readonly property bool busy: grabbing || (task !== null && task.loading)
    property bool grabbing: false
    property var task: null
    property var picture: null
    property var found: ({})
    // The one that comes up when the last has gone back.
    property var next: null
    property var missed: null
    property int asked: 0
    // From where it stands (0) to where it is read (1).
    property real shown: 0
    // The page stays dark from one bubble to the next.
    property real veil: open ? 1 : 0
    Behavior on veil { NumberAnimation { duration: Motion.ms(lift.open ? 280 : 180); easing.type: Easing.OutCubic } }
    readonly property rect from: found.frame ? mapFromItem(view, found.frame) : Qt.rect(0, 0, 1, 1)
    readonly property rect body: found.box ? mapFromItem(view, found.box) : Qt.rect(0, 0, 1, 1)
    readonly property real factor: factorOf(body)
    function factorOf(box) { return Math.min(3.2, width * 0.9 / box.width, height * 0.62 / box.height) }
    // Where the middle of the bubble goes: as near as the screen allows.
    readonly property point goal: Qt.point(
        Math.max(body.width * factor / 2 + 12, Math.min(width - body.width * factor / 2 - 12, body.x + body.width / 2)),
        Math.max(body.height * factor / 2 + 12, Math.min(height - body.height * factor / 2 - 12, body.y + body.height / 2)))

    // The bubble at (x, y) of `item`; `miss` runs when there is none.
    function at(item, x, y, pageRect, miss) {
        const turn = ++asked
        view = item
        page = pageRect
        missed = miss || null
        grabbing = true
        // As sharp as finding needs it, not more.
        const k = Math.max(1, Math.min(Screen.devicePixelRatio, 900 / item.width))
        const going = item.grabToImage((shot) => {
            if (turn !== lift.asked) return
            grabbing = false
            picture = shot
            look(x, y)
        }, Qt.size(Math.round(item.width * k), Math.round(item.height * k)))
        if (!going) { grabbing = false; miss?.() }
    }
    function look(x, y) {
        const strip = page.height > view.height * 2
        task = App.bubbleAt(picture.image, Qt.point(x, y), page, Qt.size(view.width, view.height), strip ? 0.3 : 0.12)
        if (task.done) take(task.result)
    }
    function take(result) {
        const none = !result || !result.box || factorOf(mapFromItem(view, result.box)) < 1.3
        if (none) {
            const miss = missed
            missed = null
            if (open) close()
            else { picture = null; miss?.() }
            return
        }
        missed = null
        if (!open || shown === 0) return begin(result)
        next = result
        rise.stop()
        sink.restart()
    }
    function begin(result) {
        next = null
        found = result
        open = true
        shown = 0
        rise.restart()
    }
    Connections {
        target: lift.task
        function onFinished(result) { if (target === lift.task) lift.take(result) }
        function onFailed() { lift.take(null) }
    }
    function close() {
        if (!open) return
        open = false
        missed = null
        next = null
        rise.stop()
        sink.restart()
    }
    // Not wanted any more (the finger moved on).
    function drop() {
        ++asked
        grabbing = false
        missed = null
        task = null
    }
    NumberAnimation { id: rise; target: lift; property: "shown"; to: 1; duration: Motion.ms(280); easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.standard }
    NumberAnimation {
        id: sink
        target: lift; property: "shown"; to: 0
        duration: Motion.ms(lift.next ? 110 : 180); easing.type: Easing.OutCubic
        onFinished: {
            if (lift.next) lift.begin(lift.next)
            else if (!lift.open) { lift.picture = null; lift.found = ({}) }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: 0.5 * lift.veil
        visible: opacity > 0
    }
    ShaderEffectSource {
        id: cut
        visible: false
        width: 1
        height: 1
        sourceItem: lift.found.frame ? lift.view : null
        sourceRect: lift.found.frame || Qt.rect(0, 0, 1, 1)
        // Drawn at the size it is read in, so the page's own shader enlarges
        // it, and again when a sharper copy of the page is there.
        textureSize: Qt.size(Math.ceil(lift.from.width * lift.factor * Screen.devicePixelRatio), Math.ceil(lift.from.height * lift.factor * Screen.devicePixelRatio))
    }
    Image {
        id: outline
        visible: false
        source: lift.found.mask || ""
        smooth: true
    }
    ShaderEffect {
        readonly property real grown: 1 + (lift.factor - 1) * lift.shown
        readonly property real middleX: lift.body.x + lift.body.width / 2
        readonly property real middleY: lift.body.y + lift.body.height / 2
        visible: lift.found.frame !== undefined && outline.status === Image.Ready
        width: lift.from.width
        height: lift.from.height
        x: middleX + (lift.goal.x - middleX) * lift.shown - width / 2
        y: middleY + (lift.goal.y - middleY) * lift.shown - height / 2
        scale: grown
        property variant source: cut
        property variant mask: outline
        property real shade: 0.55 * lift.shown
        fragmentShader: "qrc:/shaders/lift.frag.qsb"
    }
    // The page gets nothing while one is up.
    MouseArea {
        anchors.fill: parent
        enabled: lift.open
        visible: enabled
        preventStealing: true
        acceptedButtons: Qt.AllButtons
        onWheel: lift.close()
        onClicked: (mouse) => {
            const w = lift.body.width * lift.factor / 2, h = lift.body.height * lift.factor / 2
            // On the one that is up, or beside the page: it goes back.
            if (Math.abs(mouse.x - lift.goal.x) < w && Math.abs(mouse.y - lift.goal.y) < h || !lift.picture) return lift.close()
            const p = mapToItem(lift.view, mouse.x, mouse.y)
            lift.look(p.x, p.y)
        }
    }
}
