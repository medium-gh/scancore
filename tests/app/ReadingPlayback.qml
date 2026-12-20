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
    Timer {
        interval: 500
        running: true
        onTriggered: {
            if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) { Qt.exit(2); return }
            App.setSetting("incognito", true)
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
