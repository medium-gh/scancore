import QtQuick
import Scancore

// Run with SCANCORE_START.clips containing absolute file URLs and
// SCANCORE_START.frames set to an existing, writable test directory.
// Inspect both rendered frames per clip in addition to the transport state.
Item {
    anchors.fill: parent
    z: 500
    id: test
    readonly property var clips: App.startAction.clips || []
    property int current: -1
    property int phase: 0
    property int errors: 0
    property real started
    Component.onCompleted: {
        // Avoid stealing focus when exercising the desktop renderer.
        if (Qt.platform.os === "windows") {
            const win = test.Window.window
            win.opacity = 0
            win.hide()
            win.flags |= Qt.WindowDoesNotAcceptFocus | Qt.Tool
            win.x = -2500
            win.showNormal()
        }
    }
    function next(error) {
        if (error) {
            ++errors
            console.warn("MATRIX failed", current, error)
        }
        player.source = ""
        phase = 0
        if (++current >= clips.length) {
            console.warn("MATRIX complete", clips.length, errors)
            Qt.exit(errors || !clips.length ? 1 : 0)
            return
        }
        started = Date.now()
        player.source = clips[current]
    }
    function capture(slot) {
        const index = current
        phase = -1
        if (!player.grabToImage(frame => {
            if (index !== current) return
            if (!frame.saveToFile(App.startAction.frames + "/" + index + "-" + slot + ".png"))
                return next("frame capture")
            if (slot === 1) {
                player.seek(3.5)
                phase = 1
            } else {
                console.warn("MATRIX pass", index, player.hwdec, player.position)
                next("")
            }
        }, Qt.size(320, 180))) next("no surface")
    }
    MpvPlayer { id: player; anchors.fill: parent; muted: true }
    Timer {
        running: true
        repeat: true
        interval: 200
        onTriggered: {
            if (current < 0) {
                App.setSetting("onboarded", true)
                return next("")
            }
            if (current >= clips.length) return
            if (Date.now() - started > 18000) return next(player.error || "timeout")
            if (!player.loaded || !player.tracks.some(t => t.type === "video") || !player.tracks.some(t => t.type === "audio")) return
            if (phase === 0 && player.position >= 0.6) capture(1)
            else if (phase === 1 && player.position >= 3.9) capture(2)
        }
    }
}
