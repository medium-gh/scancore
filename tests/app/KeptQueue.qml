import QtQuick
import Scancore

// The queue waits, paused and at the same place, for the next start: kept as
// it changes, asked back once, left alone in incognito, gone when cleared.
Item {
    id: probe
    readonly property string folder: "file:///" + String(App.startAction.fixtures).replace(/^\//, "") + "/music/"
    function song(id) { return {id: id, title: id, artists: ["Someone"], duration: 200, source: "none", audio: folder + "one.wav", stream: "of this run"} }
    readonly property string ids: MusicQueue.songs.map(s => s.id).join("")
    // As when the app starts: nothing plays, and the last queue is asked for.
    function startAgain() {
        MusicQueue.keeping = false
        MusicQueue.songs = []
        MusicQueue.index = -1
        AudioPlayer.stop()
        MusicQueue.askBack()
    }
    property int step: -1
    property var steps: [
        {start: () => { MusicQueue.keeping = true; MusicQueue.playList([song("a"), song("b"), song("c")], 1); MusicQueue.repeat = "all" }, check: () => AudioPlayer.playing && AudioPlayer.position > 0.2},
        {start: () => { AudioPlayer.pause(); MusicQueue.keep(); seen = Math.floor(AudioPlayer.position) }, wait: 700, check: () => true},
        {start: startAgain, check: () => MusicQueue.keeping && ids === "abc" && MusicQueue.index === 1 && MusicQueue.repeat === "all" && !MusicQueue.current.stream
                                         && AudioPlayer.paused && AudioPlayer.source === "" && AudioPlayer.duration === 200 && AudioPlayer.position === seen},
        // Moved along while it waits, then played from there.
        {start: () => AudioPlayer.seek(1), check: () => AudioPlayer.position === 1 && AudioPlayer.source === ""},
        {start: () => AudioPlayer.play(), check: () => AudioPlayer.playing && AudioPlayer.position > 1.1 && AudioPlayer.position < 3},
        // Incognito: what plays is not kept, what was kept stays.
        {start: () => { MusicQueue.keep(); App.setSetting("incognito", true); MusicQueue.playList([song("x"), song("y")], 0); MusicQueue.keep() }, wait: 900, check: () => ids === "xy"},
        {start: () => { MusicQueue.keeping = false; App.setSetting("incognito", false); startAgain() }, check: () => MusicQueue.keeping && ids === "abc"},
        // A song that is gone from the front: found again by its name.
        {start: () => { Music.keepQueuePlace(0, "c", 5) }, check: () => true},
        {start: startAgain, check: () => MusicQueue.keeping && MusicQueue.index === 2 && AudioPlayer.position === 5},
        {start: () => MusicQueue.clear(), wait: 1200, check: () => ids === ""},
        {start: startAgain, wait: 400, check: () => MusicQueue.keeping && ids === "" && !MusicQueue.active}
    ]
    property real seen: 0
    function next() {
        if (++step >= steps.length) { console.warn("SMOKE KeptQueue fine"); return Qt.exit(0) }
        limit.restart()
        steps[step].start()
        look.interval = steps[step].wait || 100
        look.restart()
    }
    Timer { id: look; repeat: true; onTriggered: if (probe.steps[probe.step].check()) { stop(); probe.next() } }
    Timer {
        id: limit
        interval: 10000
        onTriggered: {
            console.warn("Error: KeptQueue failed at step", probe.step, "queue", probe.ids, MusicQueue.index, MusicQueue.repeat, "keeping", MusicQueue.keeping,
                         "source", AudioPlayer.source, "paused", AudioPlayer.paused, "at", AudioPlayer.position, "of", AudioPlayer.duration, "kept at", probe.seen)
            Qt.exit(1)
        }
    }
    Component.onCompleted: {
        if (!AudioPlayer.available) { console.warn("SMOKE KeptQueue skipped: no player here"); return Qt.exit(0) }
        Qt.callLater(next)
    }
}
