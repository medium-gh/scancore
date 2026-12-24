import QtQuick
import Scancore

// Pull a page down to load it again: a line along its top edge grows from
// the middle with the pull, takes the accent once letting go will do it,
// and has a block running along it while the page loads.
Item {
    id: line
    property Flickable flick
    property bool on: true
    // The page is loading what was asked for.
    property bool busy: false
    // Shown whenever it is, also when a button asked.
    property bool any: false
    signal pulled()

    readonly property real far: 72
    readonly property real pull: !on || !flick || running ? 0 : Math.max(0, Math.min(1, -flick.verticalOvershoot / far))
    // Let go now and it loads.
    property bool ready: false
    property bool running: false
    readonly property bool usable: on && Theme.touch && !App.tv

    anchors { left: parent.left; right: parent.right; top: parent.top }
    height: 3
    z: 50
    visible: running || (usable && flick !== null && flick.dragging && pull > 0.02)

    function letGo() {
        const go = ready
        ready = false
        if (!go || running) return
        run()
        pulled()
    }
    function run() {
        fade.stop()
        opacity = 1
        running = true
        least.restart()
    }
    function settle() { if (running && !busy && !least.running) fade.restart() }
    onBusyChanged: if (busy && any && !running) run(); else settle()
    // Long enough to be seen, and never for ever.
    Timer { id: least; interval: 900; onTriggered: line.settle() }
    Timer { interval: line.any ? 600000 : 20000; running: line.running; onTriggered: fade.restart() }

    Binding {
        target: line.flick
        property: "boundsBehavior"
        value: Flickable.DragOverBounds
        when: line.usable
    }
    Connections {
        target: line.flick
        enabled: line.usable
        function onVerticalOvershootChanged() { line.follow() }
        function onDragEnded() { line.letGo() }
    }
    function follow() { if (flick.dragging) ready = pull >= 1 }

    Rectangle {
        anchors.fill: parent
        visible: line.running
        color: Theme.alpha(Theme.text, 0.14)
        clip: true
        Rectangle {
            id: block
            width: parent.width * 0.3
            height: parent.height
            color: Theme.retro ? Theme.tile : Theme.accent
            // On the render thread: steady however busy the page is.
            XAnimator on x {
                running: line.running && !Motion.reduced
                loops: Animation.Infinite
                from: -block.width
                to: line.width
                duration: 1100
                easing.type: Easing.InOutSine
            }
        }
    }
    Rectangle {
        visible: !line.running
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width * line.pull
        height: parent.height
        color: line.ready ? (Theme.retro ? Theme.tile : Theme.accent) : Theme.textFaint
    }
    SequentialAnimation {
        id: fade
        NumberAnimation { target: line; property: "opacity"; to: 0; duration: Motion.normal }
        ScriptAction { script: { line.running = false; line.opacity = 1 } }
    }
}
