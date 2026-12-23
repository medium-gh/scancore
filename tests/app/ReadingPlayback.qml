import QtQuick
import Scancore

// Simulate player ticks on a disposable profile. No media URL or remote ID.
Item {
    id: probe
    property var errors: []
    function check(ok, label) { if (!ok) errors.push(label) }
    function component(name, args) {
        const source = Qt.createComponent("qrc:/qt/qml/Scancore/qml/" + name + ".qml")
        if (source.status !== Component.Ready) throw new Error(source.errorString())
        return source.createObject(probe, args)
    }
    function findControl(parent, name) {
        if (parent.objectName === name) return parent
        for (const child of parent.children) {
            const match = findControl(child, name)
            if (match) return match
        }
        return null
    }
    function downloadSafety() {
        const jobs = {one: {id: 1, status: "done"}, two: {id: 2, status: "done"}, busy: {id: 3, status: "running"}}
        const removed = []
        const store = {states: () => jobs, remove: id => removed.push(id)}
        const unit = {key: "one", title: "Chapter 1", number: 1}
        const row = component("components/UnitRow", {width: 360, unit: unit, download: jobs.one})
        const button = findControl(row, "chapterDownload")
        let asks = 0, retries = 0
        row.manageDownload.connect(() => ++asks)
        row.requestDownload.connect(() => ++retries)
        button.clicked()
        button.pressAndHold()
        check(asks === 2 && !retries && button.iconName === "circle-check", "manage downloaded chapter")
        row.download = {status: "failed"}
        button.clicked()
        check(retries === 1 && asks === 2, "retry failed chapter")
        const first = component("components/RemoveDownloadsDialog", {service: store})
        first.ask("test", [unit])
        check(first.visible && !removed.length, "tap waits for confirmation")
        first.reject()
        check(!removed.length, "cancel keeps download")
        const batch = component("components/RemoveDownloadsDialog", {service: store})
        batch.ask("test", [unit, {key: "two"}, {key: "busy"}])
        check(batch.jobs.length === 2, "completed downloads only")
        jobs.two = {id: 4, status: "done"}
        batch.confirm()
        check(removed.length === 1 && removed[0] === 1, "replacement survives stale confirmation")
    }
    Timer {
        interval: 500
        running: true
        onTriggered: {
            if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) { Qt.exit(2); return }
            App.setSetting("incognito", true)
            downloadSafety()
            App.setSetting("autoSkip", true)
            const video = component("pages/WatchPage", {
                width: 960, height: 540, asked: true, media: { id: "probe", title: "Sample" },
                episodes: [{ key: "first", number: 1, title: "First" }, { key: "next", number: 2, title: "Second" }]
            })
            video.offline = true
            video.currentUrl = "file:///sample.mp4"
            const markers = {skips: [{ type: "op", start: 5, end: 25 }]}
            video.currentVideo = markers
            video.onPlayerTime(3, 300, "Playing")
            video.onPlayerTime(5, 300, "Playing")
            check(video.showSkip && video.beforeSkip === 5 && video.afterSkip === 25, "undo offered")
            video.onPlayerTime(25, 300, "Playing")
            check(video.showSkip, "offer survived seek")
            video.pressSkip()
            video.onPlayerTime(5, 300, "Playing")
            check(!video.skipsItself(video.activeSkip) && video.showSkip, "no repeated skip")
            video.pressSkip()
            video.load(1)
            check(!video.showSkip && Object.keys(video.consumed).length === 0, "next episode")
            video.offline = true
            video.currentUrl = "file:///sample.mp4"
            video.currentVideo = markers
            video.onPlayerTime(14, 300, "Playing")
            check(video.showSkip && !video.skipsItself(video.activeSkip), "manual seek")
            const player = component("components/NativePlayer", { width: 960, height: 540 })
            player.setOffset(500)
            check(player.subtitleOffset === 500, "later")
            player.setOffset(-100)
            check(player.subtitleOffset === -100, "earlier")
            player.selectLanguage("sub", null)
            check(player.subtitleOffset === 0, "track reset")
            console.warn("SMOKE playback", errors.length ? errors.join(", ") : "passed")
            Qt.exit(errors.length ? 1 : 0)
        }
    }
}
