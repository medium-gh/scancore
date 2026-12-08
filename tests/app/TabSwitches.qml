import QtQuick
import Scancore

Item {
    id: probe
    readonly property var order: ["anime", "comics", "settings", "novels", "home"]
    property int completed: 0
    property string wanted: ""
    property double started: 0
    property var first: []
    property var warm: []
    property var blankSince: 0
    function shown(key) {
        const current = Router.shell.stackFor(key)?.currentItem
        if (!current || current.width < 1 || current.height < 1) return false
        for (let item = current; item; item = item.parent)
            if (!item.visible || item.opacity < 0.02) return false
        return true
    }
    function next() {
        if (completed === 100) {
            warm.sort((a, b) => a - b)
            console.warn("TAB SWITCHES passed", completed, "first visits ms", JSON.stringify(first),
                         "warm median ms", warm[Math.floor(warm.length / 2)],
                         "warm p95 ms", warm[Math.ceil(0.95 * warm.length) - 1])
            Qt.exit(0)
            return
        }
        wanted = order[completed % order.length]
        started = Date.now()
        Router.go(wanted)
        deadline.restart()
    }
    Connections {
        target: probe.Window.window
        function onFrameSwapped() {
            if (!probe.wanted) return
            if (!probe.order.some(key => probe.shown(key))) {
                if (!probe.blankSince) probe.blankSince = Date.now()
                return
            }
            if (probe.blankSince && Date.now() - probe.blankSince > 1000) {
                console.warn("TAB SWITCHES persistent blank", probe.wanted)
                Qt.exit(1)
                return
            }
            probe.blankSince = 0
            if (Router.shell.section !== probe.wanted || !probe.shown(probe.wanted)) return
            const elapsed = Date.now() - probe.started
            if (probe.completed < probe.order.length) probe.first.push(elapsed)
            else probe.warm.push(elapsed)
            probe.completed++
            probe.wanted = ""
            deadline.stop()
            Qt.callLater(probe.next)
        }
    }
    Timer {
        id: deadline
        interval: 15000
        onTriggered: { console.warn("TAB SWITCHES timed out", probe.wanted, probe.completed); Qt.exit(1) }
    }
    Timer { id: begin; interval: 1500; onTriggered: probe.next() }
    Component.onCompleted: {
        App.setSetting("notificationsAsked", true)
        App.setSetting("batteryAsked", true)
        App.setSetting("onboarded", true)
        begin.start()
    }
}
