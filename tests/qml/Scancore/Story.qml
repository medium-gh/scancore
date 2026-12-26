pragma Singleton
import QtQuick
QtObject {
    // The answers are given by the tests, as Anime's are.
    property var places: []
    property var looks: []
    function orderOf(id, series, ask) { const t = Comics.task(); places = places.concat([{ id: id, series: series, ask: ask === true, task: t }]); return t }
    function readOf(ids) { const t = Comics.task(); looks = looks.concat([{ ids: ids, task: t }]); return t }
}
