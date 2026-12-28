pragma Singleton
import QtQuick
QtObject {
    property bool looking: false
    property int done: 0
    property int total: 0
    property int open: 0
    // The rows are given by the tests: asks[n].succeed([…]).
    property var asks: []
    property var chosen: []
    property int looks: 0
    signal changed()
    signal found()
    function rows() { const t = Comics.task(); asks = asks.concat([t]); return t }
    function look(again) { looks++ }
    function choose(seriesId, season, match) { chosen = chosen.concat([{ seriesId, season, match }]) }
}
