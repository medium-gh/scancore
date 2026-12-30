import QtQuick
import Scancore

// Snapshot the IDs at the time of the request. A recycled row or a new
// download of the same chapter must never inherit an earlier confirmation.
ConfirmDialog {
    id: dialog
    property var jobs: []
    property string seriesId
    property var service: Downloads
    signal removed()

    function ask(id, units) {
        if (!id || visible) return
        const states = service.states(id)
        const batch = []
        for (const unit of units) {
            const job = states[unit.key]
            if (job?.status === "done")
                batch.push({ id: job.id, key: unit.key, title: unit.title || "", linked: !!job.linked })
        }
        if (!batch.length) return
        seriesId = id
        jobs = batch
        open()
    }

    readonly property bool linksOnly: jobs.length > 0 && jobs.every(job => job.linked)
    heading: linksOnly ? qsTr("Unlink downloads?") : jobs.length > 1 ? qsTr("Remove %1 downloads?").arg(jobs.length) : qsTr("Remove download?")
    message: linksOnly ? qsTr("Original files and reading progress stay on this device.")
        : jobs.some(job => job.linked) ? qsTr("Downloaded copies will be deleted. Linked files and reading progress will stay.")
        : jobs.length > 1 ? qsTr("This removes the offline copies from this device. Your progress stays saved.")
        : (jobs.length === 1 && jobs[0].title ? jobs[0].title.slice(0, 100) + "\n\n" : "")
        + qsTr("This removes the offline copy from this device. Your progress stays saved.")
    confirmText: linksOnly ? qsTr("Unlink") : jobs.length > 1 ? qsTr("Remove downloads") : qsTr("Remove download")
    destructive: !linksOnly
    onConfirmed: {
        const states = service.states(seriesId)
        for (const job of jobs) {
            const current = states[job.key]
            if (current?.status === "done" && current.id === job.id)
                service.remove(job.id)
        }
        removed()
    }
}
