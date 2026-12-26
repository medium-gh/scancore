import QtQuick
import Scancore

// Audiobooks in the real app: what is a book and what a song, and a book's
// place kept through chapters, files, pauses, the sleep timer, a song, a
// damaged file, incognito, and being split and joined.
Item {
    id: probe
    readonly property string root: String(App.startAction.fixtures) + "/audiobooks/"
    readonly property string titles: Array.from(Audiobooks.books).map(b => b.title).sort().join(", ")
    function book(title) { return Array.from(Audiobooks.books).find(b => b.title === title) || ({}) }
    function open(title) { Audiobooks.open(book(title).id || "") }
    function near(a, b, by) { return Math.abs(a - b) <= by }
    property var songs: null
    property real seen: 0
    property int stopped: 0
    Connections { target: Audiobooks; function onSlept() { probe.stopped++ } }

    property int step: -1
    property var steps: [
        // Nothing chosen: nothing there.
        {name: "nothing", start: () => { App.setSetting("audiobookFolders", []); App.setSetting("musicFolders", []); Audiobooks.refresh() }, check: () => Audiobooks.available && !Audiobooks.looking && titles === ""},
        {name: "books", start: () => { App.setSetting("audiobookFolders", [root + "books"]); App.setSetting("musicFolders", [root + "songs"]); Audiobooks.refresh() },
         check: () => !Audiobooks.looking && titles === "A Long Walk, A Tale, Cut Short, Noise, The Harbour, Two Discs"},
        // (A profile that was used before.)
        {name: "about them", start: () => { for (const b of Audiobooks.books) Audiobooks.mark(b.id, "") }, check: () => book("The Harbour").author === "Ada Example" && book("The Harbour").cover !== "" && book("A Long Walk").cover !== ""
            && near(book("A Long Walk").seconds, 36, 1) && book("A Long Walk").canSplit && !book("The Harbour").canSplit},
        // A book among the songs is none of them.
        {name: "songs", start: () => { songs = Music.localSongs() }, check: () => songs.ok && Array.from(songs.result).map(s => s.title).join() === "A Song"},

        // One file with chapters.
        {name: "play", start: () => open("The Harbour"), check: () => Audiobooks.playing && Audiobooks.chapterAt > 0.3 && Audiobooks.chapters.length === 3},
        {name: "chapters", start: () => {}, check: () => Array.from(Audiobooks.chapters).map(c => c.title).join() === "Low Tide,The Boats,Storm" && near(Audiobooks.chapterLength, 20, 0.1)
            && MusicQueue.songs.length === 0 && AudioPlayer.paused && book("The Harbour").state === "current"},
        {name: "chapter", start: () => Audiobooks.goToChapter(1), check: () => Audiobooks.chapterTitle === "The Boats" && Audiobooks.chapterAt > 0.3 && Audiobooks.chapterAt < 3},
        {name: "on", start: () => Audiobooks.jump(20), check: () => Audiobooks.chapterTitle === "Storm" && Audiobooks.playing},
        {name: "back", start: () => Audiobooks.jump(-20), check: () => Audiobooks.chapterTitle === "The Boats"},
        {name: "seek", start: () => Audiobooks.seekInChapter(10), wait: 700, check: () => near(Audiobooks.chapterAt, 10.7, 1.2)},
        // A pause goes two seconds back.
        {name: "pause", start: () => { seen = Audiobooks.chapterAt; Audiobooks.pause() }, wait: 400, check: () => !Audiobooks.playing && near(Audiobooks.chapterAt, seen - 2, 0.6)},
        {name: "speed", start: () => { Audiobooks.speed = 1.23; seen = Audiobooks.chapterAt }, check: () => near(Audiobooks.speed, 1.25, 0.001) && near(Audiobooks.chapterLeft, (20 - Audiobooks.chapterAt) / 1.25, 0.1)},
        // Put away and opened again: its place and its speed.
        {name: "away", start: () => { Audiobooks.close() }, check: () => !Audiobooks.active && near(book("The Harbour").part, (20 + seen) / 60, 0.02)},
        {name: "again", start: () => open("The Harbour"), check: () => Audiobooks.playing && Audiobooks.chapterTitle === "The Boats" && Audiobooks.chapterAt > seen + 0.1
            && Audiobooks.chapterAt < seen + 3 && near(Audiobooks.speed, 1.25, 0.001)},
        // The timer stops at the chapter's end, and goes back over the fade.
        {name: "timer", start: () => { Audiobooks.speed = 3; Audiobooks.seekInChapter(15); Audiobooks.setSleep(-1) }, check: () => stopped === 1 && !Audiobooks.playing && Audiobooks.sleepMode === "off"
            && Audiobooks.chapterTitle !== "Storm"},
        // To the end: finished, and from its start the next time.
        {name: "end", start: () => { Audiobooks.goToChapter(2); Audiobooks.seekInChapter(18) }, check: () => !Audiobooks.playing && book("The Harbour").state === "finished" && Audiobooks.part === 1},
        {name: "from the start", start: () => Audiobooks.play(), check: () => Audiobooks.playing && Audiobooks.chapter === 0 && Audiobooks.chapterAt > 0.2 && Audiobooks.chapterAt < 8},

        // A folder of files, in their order and not by their track numbers.
        {name: "files", start: () => open("A Long Walk"), check: () => Audiobooks.playing && Array.from(Audiobooks.chapters).map(c => c.title).join() === "Walk 1,Walk 2,Walk 10" && near(Audiobooks.speed, 3, 0.001)},
        {name: "next file", start: () => Audiobooks.seekInChapter(10), check: () => Audiobooks.playing && Audiobooks.chapterTitle === "Walk 2" && Audiobooks.chapterAt > 0.3},
        {name: "into the one before", start: () => { Audiobooks.speed = 1; Audiobooks.goToChapter(1); Audiobooks.jump(-4) }, check: () => Audiobooks.playing && Audiobooks.chapterTitle === "Walk 1" && Audiobooks.chapterAt > 7},

        // A song: the book is put away, and comes back when it is opened.
        {name: "a song", start: () => { const s = Array.from(songs.result)[0]; MusicQueue.playList([s], 0) }, check: () => AudioPlayer.playing && AudioPlayer.position > 0.2 && !Audiobooks.active && MusicQueue.active},
        {name: "the book", start: () => open("A Long Walk"), check: () => Audiobooks.playing && Audiobooks.chapterTitle === "Walk 1" && AudioPlayer.paused && MusicQueue.active},

        // One that does not play says so and is not finished; one cut short neither.
        {name: "noise", start: () => open("Noise"), check: () => Audiobooks.error !== "" && !Audiobooks.playing && book("Noise").state === ""},
        {name: "cut short", start: () => { open("Cut Short"); Audiobooks.speed = 3 }, check: () => Audiobooks.error !== "" && !Audiobooks.playing && book("Cut Short").state === "current" && book("Cut Short").part < 0.5},

        // Incognito keeps nothing.
        {name: "incognito", start: () => { Audiobooks.close(); App.setSetting("incognito", true); open("Two Discs") }, check: () => Audiobooks.playing && Audiobooks.chapterAt > 0.3},
        {name: "nothing kept", start: () => { Audiobooks.goToChapter(2); Audiobooks.close(); App.setSetting("incognito", false) }, check: () => book("Two Discs").state === ""},

        // Split, its place goes to the file it was in; joined, back to all.
        {name: "place", start: () => { Audiobooks.setSleep(0); open("A Long Walk"); Audiobooks.speed = 1; Audiobooks.goToChapter(1); Audiobooks.seekInChapter(6) }, wait: 500, check: () => Audiobooks.chapterAt > 6},
        {name: "split", start: () => Audiobooks.split(Audiobooks.bookId), check: () => !Audiobooks.looking && !book("A Long Walk").id && book("Walk 2").state === "current" && book("Walk 2").part > 0.4
            && book("Walk 1").state === "" && book("Walk 1").canJoin},
        {name: "join", start: () => Audiobooks.join(book("Walk 1").id), check: () => !Audiobooks.looking && !book("Walk 2").id && book("A Long Walk").state === "current" && near(book("A Long Walk").part, 0.5, 0.1)},
        {name: "mark", start: () => Audiobooks.mark(book("A Long Walk").id, "finished"), check: () => book("A Long Walk").state === "finished"},
        {name: "unmark", start: () => Audiobooks.mark(book("A Long Walk").id, ""), check: () => book("A Long Walk").state === ""},
        // The folder taken off again: its books go, their places stay.
        {name: "folder off", start: () => App.setSetting("audiobookFolders", []), check: () => !Audiobooks.looking && titles === "A Tale"},
        {name: "folder on", start: () => App.setSetting("audiobookFolders", [root + "books"]), check: () => !Audiobooks.looking && book("The Harbour").state === "current"}
    ]
    function next() {
        if (++step >= steps.length) { console.warn("SMOKE Audiobooks fine"); return Qt.exit(0) }
        limit.restart()
        steps[step].start()
        look.interval = steps[step].wait || 100
        look.restart()
    }
    Timer { id: look; repeat: true; onTriggered: if (probe.steps[probe.step].check()) { stop(); probe.next() } }
    Timer {
        id: limit
        interval: 9000
        onTriggered: {
            console.warn("Error: Audiobooks failed at", probe.steps[probe.step].name, "|", probe.titles, "| open", Audiobooks.title, "playing", Audiobooks.playing, "loading", Audiobooks.loading,
                         "error", Audiobooks.error, "chapter", Audiobooks.chapterTitle, Audiobooks.chapterAt, "of", Audiobooks.chapterLength, "part", Audiobooks.part, "speed", Audiobooks.speed,
                         "timer", Audiobooks.sleepMode, probe.stopped, "seen", probe.seen, "chapters", JSON.stringify(Audiobooks.chapters), "|", JSON.stringify(Audiobooks.books))
            Qt.exit(1)
        }
    }
    Component.onCompleted: {
        if (!AudioPlayer.available) { console.warn("SMOKE Audiobooks skipped: no player here"); return Qt.exit(0) }
        Qt.callLater(next)
    }
}
