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
                batch.push({ id: job.id, key: unit.key, title: unit.title || "" })
        }
        if (!batch.length) return
        seriesId = id
        jobs = batch
        open()
    }

    heading: jobs.length > 1 ? qsTr("Remove %1 downloads?").arg(jobs.length) : qsTr("Remove download?")
    message: jobs.length > 1 ? qsTr("This removes the offline copies from this device. Your progress stays saved.")
        : (jobs.length === 1 && jobs[0].title ? jobs[0].title.slice(0, 100) + "\n\n" : "")
        + qsTr("This removes the offline copy from this device. Your progress stays saved.")
    confirmText: jobs.length > 1 ? qsTr("Remove downloads") : qsTr("Remove download")
    destructive: true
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
