import QtQuick
import Scancore

// Settings → Storage on the TV: the picture cache, downloads and copies of
// the library kept on this device.
TvPage {
    id: page
    property var cache: null
    property var downloads: null
    property var copies: []
    property bool copying: false
    property bool saving: false
    onOpened: { measure(); downloads = Downloads.sizeOnDisk(); copies = App.recoveryFiles(); copying = App.recoveryEnabled() }
    function measure() { cache = App.cacheSize() }
    Timer { id: again; interval: 800; onTriggered: page.measure() }
    function saveCopy() {
        saving = true
        const task = App.saveRecovery()
        task.finished.connect((n) => { page.saving = false; page.copies = App.recoveryFiles(); Router.toast(qsTr("Backed up %1 titles").arg(n), "success") })
        task.failed.connect((e) => { page.saving = false; Router.toast(e, "error") })
    }
    function restore(copy) {
        const look = App.importBackup(copy.file, true)
        look.finished.connect((info) => page.confirm(qsTr("Restore this library?"),
            qsTr("This backup contains %1 library entries and %2 progress records. Restoring replaces all data in this profile, including settings and sign-ins, at the next start.").arg(info.entries).arg(info.progress),
            qsTr("Restore"), () => {
                const task = App.importBackup(copy.file, false, false)
                task.finished.connect((r) => Router.toast(String(r), "success"))
                task.failed.connect((e) => Router.toast(e, "error"))
            }, qsTr("Keep what is here")))
        look.failed.connect((e) => Router.toast(e, "error"))
    }
    groups: [
        { label: qsTr("On this device"), rows: [
            { kind: "info", label: qsTr("Image cache"), icon: "layers", value: page.cache && page.cache.ok ? App.formatBytes(Number(page.cache.result)) : qsTr("Measuring…") },
            page.choice(qsTr("Cache limit"), "hard-drive", "imageCacheMB", [{ value: 256, label: qsTr("256 MB") }, { value: 512, label: qsTr("512 MB") }, { value: 1024, label: qsTr("1 GB") },
                { value: 2048, label: qsTr("2 GB") }, { value: 4096, label: qsTr("4 GB") }], App.settings.imageCacheMB || 512, { set: (v) => { App.setSetting("imageCacheMB", v); again.restart() } }),
            { kind: "action", label: qsTr("Clear image cache"), icon: "trash", run: () => { App.clearCache(); Router.toast(qsTr("Cache cleared")); again.restart() } },
            { kind: "info", label: qsTr("Downloaded chapters"), icon: "download", value: page.downloads && page.downloads.ok ? String(page.downloads.result) : qsTr("Measuring…") }] },
        { label: qsTr("Library copies"), rows: [
            { kind: "toggle", label: qsTr("Daily library copies"), icon: "shield-check", sub: qsTr("Keeps the last three"), on: page.copying,
              set: (v) => { App.configureRecovery("", v); page.copying = v; if (v) page.saveCopy() } },
            { kind: "action", label: qsTr("Save a copy now"), icon: "plus", shown: page.copying, busy: page.saving, run: () => { if (!page.saving) page.saveCopy() } }]
            .concat(page.copies.map(c => ({ kind: "page", label: c.date, icon: "history", value: qsTr("Restore"), run: () => page.restore(c) }))) }
    ]
}
