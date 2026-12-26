pragma Singleton
import QtQuick
QtObject {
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
    function seriesId(id) { return "anime:anilist:" + id }
    function matchOf(id) { return ({}) }
    function sources() { return [] }
    function imageReferer(source) { return "" }
}
