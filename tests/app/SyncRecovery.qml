import QtQuick
import Scancore

Item {
    id: probe
    property int stage: 0
    property var task
    function fail(reason) {
        console.warn("SYNC failure", reason)
        Qt.exit(1)
    }
    Timer {
        running: true
        repeat: true
        interval: 150
        onTriggered: {
            if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) return fail("unsafe profile")
            const phase = App.startAction.phase
            if (!stage) {
                stage++
                task = phase === "partial" ? Sync.useFolder(App.startAction.folder) : Sync.sync()
                return
            }
            if (task?.loading || Sync.syncing) return
            if (Sync.kind !== "folder") return fail("no sync folder")
            const row = Library.lastProgress("comic:test:fixture")
            if (phase === "partial") {
                if (!Sync.error || Sync.lastSync) return fail("partial file acknowledged")
                if (row.percent !== 0.8) return fail("healthy peer skipped")
            } else {
                if (Sync.error || !Sync.lastSync) return fail(Sync.error || "no sync")
                if (phase === "repaired") {
                    const choices = Sync.positionChoices()
                    if (row.percent !== 0.2 || choices.length !== 1) return fail("missing progress conflict")
                    if (!Sync.choosePosition(choices[0].token, true)) return fail("restore")
                    if (Sync.choosePosition(choices[0].token, true)) return fail("reused conflict token")
                }
                if (Library.lastProgress("comic:test:fixture").percent !== 0.8) return fail("stale progress won")
            }
            stop()
            console.warn("SYNC passed", phase)
            Qt.quit()
        }
    }
}
