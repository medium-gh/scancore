import QtQuick
import Scancore

// Tests sources one after another (Extensions.testSource) and keeps what
// came of each.
Item {
    id: tester
    // The one being tested, or "".
    property string testing: ""
    property var queue: []
    property int total: 0
    property int done: 0
    // By key: {ok, step, error}.
    property var results: ({})
    property var task: null
    // The one being repaired (Extensions.repairSource), tested right after.
    property string repairing: ""
    readonly property var steps: task ? Array.from((task.ok ? task.result : task.partial) || []) : []
    visible: false

    function start(keys) {
        stop()
        const kept = Object.assign({}, results)
        for (const key of keys) delete kept[key]
        results = kept
        queue = keys
        total = keys.length
        next()
    }
    function repair(key) {
        if (repairing) return
        stop()
        repairing = key
        const work = Extensions.repairSource(key)
        const then = () => { repairing = ""; start([key]) }
        work.finished.connect(then)
        work.failed.connect(then)
    }
    function stop() {
        const running = task
        task = null
        queue = []
        total = 0
        done = 0
        testing = ""
        if (running && running.loading) running.cancel()
    }
    function next() {
        if (!queue.length) { stop(); return }
        testing = queue[0]
        queue = queue.slice(1)
        task = Extensions.testSource(testing)
    }
    function finish(steps, error) {
        const bad = steps.find(s => s.state === "failed" || s.state === "none")
        results = Object.assign({}, results, { [testing]: { ok: !bad && !error, step: bad ? bad.step : "", error: error || (bad && bad.error) || "" } })
        ++done
        next()
    }
    // One source's test in words: the step it is at, or where it stopped.
    function describe(key) {
        if (repairing === key) return qsTr("Repairing…")
        if (testing === key) {
            const at = steps.find(s => s.state === "busy")
            return at ? Router.testStep(at.step) + "…" : ""
        }
        const r = results[key]
        if (!r) return ""
        return r.ok ? qsTr("Tested: works") : [r.step ? Router.testStep(r.step) : "", r.error || qsTranslate("MusicSearch", "Nothing")].filter(Boolean).join(": ")
    }
    Component.onDestruction: stop()

    Connections {
        target: tester.task
        function onFinished(result) { tester.finish(Array.from(result || []), "") }
        function onFailed(error) { tester.finish([], error) }
    }
}
