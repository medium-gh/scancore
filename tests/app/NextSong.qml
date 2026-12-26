import QtQuick
import Scancore

// A song whose address is asked for when its turn comes plays by itself once
// that is here, as MusicQueue.go() asks for it: stop(true), then load(). Only
// Pause pressed until then, or a song that failed while paused, keeps it
// waiting. (Needs mpv; run.cmake lets it play to nowhere.)
Item {
    id: probe
    readonly property string folder: "file:///" + String(App.startAction.fixtures).replace(/^\//, "") + "/music/"
    property int step: -1
    property var steps: [
        // Played to its end: the next one plays.
        {name: "after the end", start: () => { AudioPlayer.load(folder + "one.wav", 2) }, ends: true,
         then: () => { AudioPlayer.stop(true); later(() => AudioPlayer.load(folder + "two.wav")) }, plays: "two.wav"},
        // Another one picked while this one is paused.
        {name: "picked while paused", start: () => AudioPlayer.pause(), when: () => AudioPlayer.paused,
         then: () => { AudioPlayer.stop(true); later(() => AudioPlayer.load(folder + "one.wav")) }, plays: "one.wav"},
        // Pause pressed before the address came.
        {name: "paused before it came", start: () => {},
         then: () => { AudioPlayer.stop(true); AudioPlayer.pause(); later(() => AudioPlayer.load(folder + "two.wav")) }, waits: "two.wav"},
        // It does not play, and what the queue tries next does.
        {name: "after one that failed", start: () => AudioPlayer.load(folder + "none.wav"), fails: true,
         then: () => { AudioPlayer.stop(true); later(() => AudioPlayer.load(folder + "one.wav")) }, plays: "one.wav"}
    ]
    readonly property var now: steps[step] ?? null
    property bool asked: false
    property var due: null
    function later(what) { due = what; answer.restart() }
    function fail(reason) {
        console.warn("Error: NextSong failed,", now ? now.name : "", reason, "source", AudioPlayer.source, "paused", AudioPlayer.paused,
                     "loading", AudioPlayer.loading, "at", AudioPlayer.position)
        Qt.exit(1)
    }
    function next() {
        limit.stop()
        asked = false
        if (++step >= steps.length) { console.warn("SMOKE NextSong fine"); return Qt.exit(0) }
        limit.restart()
        now.start()
        if (!now.ends && !now.fails) (now.when ? waiting.restart() : go())
    }
    function go() { asked = true; now.then() }
    Timer { id: answer; interval: 300; onTriggered: probe.due() }
    Timer { id: waiting; interval: 50; repeat: true; onTriggered: if (probe.now.when()) { stop(); probe.go() } }
    Timer { id: limit; interval: 15000; onTriggered: probe.fail("took too long") }
    // Playing, or waiting, and still so a moment later.
    property int fine: 0
    Timer {
        interval: 100
        repeat: true
        running: probe.asked && !answer.running
        onTriggered: {
            const at = probe.now, there = AudioPlayer.source.endsWith(at.plays || at.waits) && !AudioPlayer.loading
            if (there && AudioPlayer.paused !== !!at.waits) return probe.fail(at.waits ? "it played" : "it waits")
            probe.fine = there && (at.waits || AudioPlayer.position > 0.2) ? probe.fine + 1 : 0
            if (probe.fine > 3) { probe.fine = 0; probe.next() }
        }
    }
    Connections {
        target: AudioPlayer
        function onFinished() { if (probe.now && probe.now.ends && !probe.asked) probe.go() }
        function onFailed() { if (probe.now && probe.now.fails && !probe.asked) probe.go(); else probe.fail("it did not play") }
    }
    // Songs to go on with come as a list from C++, which is no JavaScript
    // array: they go after the one playing, or in place of the rest.
    function goesOn() {
        const song = (id) => ({id: id, title: id, source: "none", audio: folder + "one.wav"})
        App.setSetting("probeSongs", [song("b"), song("a"), song("c")])
        const list = App.settings.probeSongs, ids = () => MusicQueue.songs.map(s => s.id).join("")
        MusicQueue.playList([song("a")], 0)
        MusicQueue.goOnWith(list, MusicQueue.current, false)
        const after = ids()
        MusicQueue.playList([song("a"), song("d")], 0)
        MusicQueue.goOnWith(list, MusicQueue.current, true)
        const instead = ids(), order = MusicQueue.order.join("")
        MusicQueue.clear()
        if (after !== "abc" || instead !== "abc" || order !== "012") {
            console.warn("Error: NextSong failed, the songs to go on with:", after, instead, order)
            Qt.exit(1)
        }
    }
    Component.onCompleted: {
        goesOn()
        if (!AudioPlayer.available) { console.warn("SMOKE NextSong skipped: no player here"); return Qt.exit(0) }
        Qt.callLater(next)
    }
}
