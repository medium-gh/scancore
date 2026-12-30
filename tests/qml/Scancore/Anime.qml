pragma Singleton
import QtQuick
QtObject {
    function pairTorBox() { return Comics.task() }
    // The answers are given by the tests: orders[n].succeed(…).
    property var orders: []
    property var looks: []
    function watchOrder(id, media) { const t = Comics.task(); orders = orders.concat([{ id: id, media: media, task: t }]); return t }
    function watchedOf(ids) { const t = Comics.task(); looks = looks.concat([{ ids: ids, task: t }]); return t }
    // A video's small pictures: lists[n].task, tiles[n].task.
    property var lists: []
    property var tiles: []
    function videoThumbnails(key, id) { const t = Comics.task(); lists = lists.concat([{ key: key, id: id, task: t }]); return t }
    function previewTile(key, tile) { const t = Comics.task(); tiles = tiles.concat([{ key: key, tile: tile, task: t }]); return t }
    // Subtitles looked for by hand.
    property var subtitleAsks: []
    property var subtitleTask: null
    property var subtitleKept: null
    property var keepTask: null
    function findSubtitles(what) { subtitleAsks = subtitleAsks.concat([what]); return subtitleTask = Comics.task() }
    function keepSubtitle(track, name) { subtitleKept = { track: track, name: name }; return keepTask = Comics.task() }
    function seriesId(id) { return "anime:anilist:" + id }
    function matchOf(id) { return ({}) }
    function sources() { return [] }
    // (The app's own is tested in tst_extensions.cpp.)
    function audioFit(text, audio, from) {
        const dub = /\bdub/i.test(text), sub = /\bsub/i.test(text)
        return audio === "sub" || audio === "ja" ? (sub ? 1 : dub ? -1 : 0) : (dub ? 1 : sub ? -1 : 0)
    }
    function imageReferer(source) { return "" }
}
