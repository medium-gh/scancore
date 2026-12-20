import QtQuick
import QtTest
import Scancore

Item {
    width: 400
    height: 300
    ReaderProgress {
        id: rail
        anchors.fill: parent
        count: 10
        current: 2
        edge: "bottom"
    }
    SignalSpy { id: jumps; target: rail; signalName: "picked" }
    TestCase {
        name: "ReadingAndPlayback"
        when: windowShown
        function test_scrub() {
            jumps.clear()
            mousePress(rail, 80, 298)
            mouseMove(rail, 399, 298)
            compare(rail.preview, 9)
            compare(jumps.count, 0)
            mouseRelease(rail, 140, 298)
            compare(jumps.count, 1)
            compare(jumps.signalArguments[0][0], 3)
            compare(rail.preview, -1)
            rail.reversed = true
            mousePress(rail, 10, 298)
            compare(rail.preview, 9)
            rail.interactive = false
            mouseRelease(rail, 20, 298)
            compare(jumps.count, 1)
            compare(rail.preview, -1)
            rail.interactive = true
            rail.reversed = false
        }
        function test_quality() {
            const state = { hosters: [{ state: "ready", name: "[Sub]", videos: [
                { id: "a", title: "720p (1280x720)", url: "720" },
                { id: "b", title: "1080p (1920x1080) - 1.85 Mbps", url: "1080" },
                { id: "c", title: "4K", localServer: true }
            ] }] }
            compare(VideoPrefs.rankVideos(state, {}, null).url, "1080")
            compare(VideoPrefs.rankVideos(state, {b:true}, null).url, "720")
            compare(VideoPrefs.rankVideos(state, {a:true,b:true}, null), null)
            App.setSetting("animeQuality", 720)
            compare(VideoPrefs.rankVideos(state, {}, null).url, "720")
            App.setSetting("animeQuality", 0)
        }
        function test_resume() {
            verify(!VideoPrefs.confirmedSample(false, "Playing", 500, 0, false))
            verify(!VideoPrefs.confirmedSample(true, "Playing", 500, 1, false))
            verify(!VideoPrefs.confirmedSample(true, "Ended", 500, 1200, false))
            verify(VideoPrefs.confirmedSample(true, "Playing", 500, 501, false))
            verify(VideoPrefs.confirmedSample(false, "Paused", 500, 0, true))
        }
    }
}
