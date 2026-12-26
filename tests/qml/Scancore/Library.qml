pragma Singleton
import QtQuick
QtObject {
    signal changed()
    property int unreadUpdates: 0
    function lastProgress(id) { return ({}) }
    function continueItems(media, limit) { const t = Comics.task(); t.succeed([]); return t }
    function refreshCover(id) {}
    function bookmarks(id) { return ({}) }
    property var moves: []
    function migrate(from, to, options) { const t = Comics.task(); moves = moves.concat([{from, to, options, task:t}]); return t }
    function seriesRow(id) { return { id: id, source: String(id).split(":")[1] } }
    function progressMap(id) { return { one: { completed: true }, two: { completed: true } } }
    function storedUnits(id) { return [{ key: "one", number: "1" }, { key: "two", number: "2" }, { key: "three", number: "3" }] }
}
