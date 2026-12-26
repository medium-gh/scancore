pragma Singleton
import QtQuick
QtObject {
    // The answers are given by the tests: asked[n].task.succeed(…).
    property var asked: []
    function ask(what, of) { const t = Comics.task(); asked = asked.concat([{ what: what, of: of, task: t }]); return t }
    function sources() { return [] }
    function searchSource(key, query) { return ask("search", key + " " + query) }
    function localSongs() { return ask("files", "") }
    function streamOf(song, again) { return ask("stream", song) }
    function appRadio(song) { return ask("radio", song) }
    function ytmRadio(from) { return ask("radio", from) }
    function ytmSearch(query) { return ask("search", query) }
    property var plays: []
    function played(song) { plays = plays.concat([song]) }
    function notePick(song) {}
    property var kept: ({})
    function keepQueue(what) { kept = what }
    function keepQueuePlace(index, id, seconds) {}
    function keptQueue() { const t = Comics.task(); t.succeed(kept); return t }
}
