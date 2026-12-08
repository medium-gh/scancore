import QtQuick
import Scancore

// Exercise the actual mpv item across two native windows. The fixture is local
// so codecs, window migration and seek state can be tested without a source.
Item {
    id: test
    width: 640
    height: 360
    property int step: 0
    property int ticks: 0
    property var originalWindow
    property real position
    NativePlayer {
        id: video
        anchors.fill: parent
        url: Qt.resolvedUrl("../fixtures/video/b.mp4")
    }
    function check(value, reason) {
        if (value) return true
        console.warn("WINDOWS PLAYERS failed", reason)
        clock.stop()
        Qt.exit(1)
        return false
    }
    Timer {
        id: clock
        interval: 200
        running: true
        repeat: true
        onTriggered: {
            if (!test.check(++test.ticks < 120, "timeout at step " + test.step + " loaded=" + video.player.loaded
                            + " available=" + video.player.available + " source=" + video.player.source + " error=" + video.player.error)) return
            const p = video.player
            if (!p.loaded) return
            if (test.step === 0) {
                p.paused = true
                video.seek(p.duration * 0.4)
            } else if (test.step === 1) {
                if (p.position < p.duration * 0.15) return
                test.position = p.position
                test.originalWindow = p.Window.window
                video.togglePictureInPicture()
            } else if (test.step === 2) {
                const w = p.Window.window
                if (!test.check(w !== test.originalWindow && video.pictureInPicture && (w.flags & Qt.WindowStaysOnTopHint), "floating window")) return
                w.width = 90
                w.height = 58
            } else if (test.step === 3) {
                const w = p.Window.window
                if (!test.check(w.width <= 90 && w.height <= 58 && p.paused && Math.abs(p.position - test.position) < 0.4, "resize or playback state")) return
                w.close()
            } else {
                if (!test.check(p.Window.window === test.originalWindow && !video.pictureInPicture && p.paused &&
                                Math.abs(p.position - test.position) < 0.4, "return to main window")) return
                console.warn("WINDOWS PLAYERS passed")
                clock.stop()
                Qt.exit(0)
            }
            test.step++
        }
    }
}
