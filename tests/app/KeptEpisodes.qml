import QtQuick
import Scancore

// A show whose next episodes stay downloaded: the right ones are queued, a
// watched one makes room for the next, one deleted by hand stays deleted,
// and what was downloaded by hand is left alone.
Item {
    id: probe
    property var errors: []
    function check(ok, label) { if (!ok) errors.push(label) }
    readonly property var show: ({ id: "anime:kept:1", title: "Kept", source: "aniyomi:none", media: "anime", sourceUrl: "https://example.invalid/kept" })
    readonly property var episodes: [1, 2, 3, 4, 5, 6, 7].map(n => ({ key: "e" + n, url: "https://example.invalid/kept/" + n, title: "Episode " + n, number: String(n) }))
    function rows() { return Object.keys(Downloads.states(show.id)).sort().join(" ") }
    function rowOf(key) { return (Downloads.states(show.id)[key] || {}).id || 0 }

    property int step: 0
    readonly property var steps: [
        // Nothing seen yet: the first three, beside one asked for by hand.
        () => {
            Downloads.paused = true
            Library.save(show)
            Downloads.enqueue(show, [Object.assign({ download: { source: show.source, episodeUrl: episodes[5].url } }, episodes[5])])
            Downloads.keep(show, 3, { source: show.source }, episodes)
        },
        () => {
            check(Downloads.keeping(show.id) === 3, "kept")
            check(rows() === "e1 e2 e3 e6", "the first three: " + rows())
            // Still open in the player: it stays until another is finished.
            Library.recordProgress(show, episodes[0], { type: "video", seconds: 1200 }, 1, true)
        },
        () => {
            check(rows() === "e1 e2 e3 e4 e6", "one more, the open one stays: " + rows())
            Downloads.tend(show.id)
        },
        () => {
            check(rows() === "e2 e3 e4 e6", "the watched one goes: " + rows())
            Downloads.remove(rowOf("e3"))
        },
        () => { Downloads.tend(show.id) },
        () => {
            check(rows() === "e2 e4 e6", "deleted by hand stays deleted: " + rows())
            // The one asked for by hand is watched: not SCANCORE's to delete.
            Library.markUnits(show, episodes.slice(1, 6), true)
        },
        () => {
            check(rows() === "e6 e7", "its own go, the reader's stays: " + rows())
            Downloads.keep(show, 0, {}, [])
        },
        () => {
            check(rows() === "e6", "off: those not begun go: " + rows())
            check(Downloads.keeping(show.id) === 0, "off")
            console.warn("KEPT", errors.length ? errors.join("; ") : "passed")
            Qt.exit(errors.length ? 1 : 0)
        }
    ]
    Timer {
        id: next
        interval: 700
        repeat: true
        onTriggered: probe.steps[probe.step++]()
    }
    Component.onCompleted: {
        if (!/SCANCORE [0-9a-f]{32}$/i.test(App.dataFolder)) { console.error("Requires a disposable UUID test profile"); Qt.exit(2); return }
        App.setSetting("onboarded", true)
        next.start()
    }
}
