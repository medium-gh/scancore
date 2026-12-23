import QtQuick
import Scancore

// Which of a show's episodes a list has: a season at a time where there are
// several, a part at a time of a long one, and how many at its start are
// done with (those fold into one row). For a show's page and the player.
QtObject {
    id: shelf
    property var episodes: []
    // The one watched now, or next: its place among them.
    property int at: 0
    property var progress: ({})
    property bool descending: false
    property bool onlyUnwatched: false
    property bool noFiller: false
    // Nothing folds (while picking some).
    property bool flat: false
    // In the player all before the one playing fold, watched or not.
    property bool playing: false
    // Another season or part is about to be listed, from its start.
    signal turning()

    // Pictures, or a grid of numbers: one choice for every show.
    readonly property bool boxes: App.settings.episodeLayout === "numbers"
    readonly property string key: (episodes[at] || {}).key || ""
    function watched(ep) { return progress[ep.key]?.completed === true }

    readonly property var seasonNumbers: Array.from(new Set(episodes
        .filter(ep => ep.season !== undefined && ep.season !== null).map(ep => Number(ep.season)))).sort((a, b) => a - b)
    readonly property bool anyFiller: episodes.some(ep => ep.filler)
    // It opens on the season being watched; as numbers, all of them are
    // there, each under its name.
    property int pickedSeason: -1
    property bool seasonPicked: false
    readonly property int season: seasonNumbers.length < 2 ? -1 : seasonPicked ? pickedSeason : boxes && episodes.length <= 300 ? -1
        : Number(episodes[at]?.season ?? seasonNumbers[0])
    readonly property var listed: {
        let list = season < 0 ? episodes : episodes.filter(ep => Number(ep.season) === season)
        if (noFiller) list = list.filter(ep => !ep.filler || ep.key === key)
        if (onlyUnwatched) list = list.filter(ep => !watched(ep))
        return descending ? list.slice().reverse() : list
    }
    // Long ones a part at a time.
    property int range: 0
    readonly property int rangeSize: boxes ? 300 : 100
    readonly property int ranges: Math.ceil(listed.length / rangeSize)
    readonly property var shown: ranges > 1 ? listed.slice(range * rangeSize, (range + 1) * rangeSize) : listed
    // "12", or "S2 E12" in a list of several seasons.
    function numberOf(ep) {
        const n = String(Router.episodeNumber(ep))
        return season < 0 && seasonNumbers.length > 1 && Number(ep.season) > 0 ? "S" + ep.season + " E" + n : n
    }
    function rangeName(i) {
        const part = listed.slice(i * rangeSize, (i + 1) * rangeSize)
        return part.length ? numberOf(part[0]) + "–" + numberOf(part[part.length - 1]) : ""
    }
    // The part with the episode one is at.
    function showNow() {
        const i = key ? listed.findIndex(ep => ep.key === key) : -1
        range = i > 0 ? Math.floor(i / rangeSize) : 0
    }
    onEpisodesChanged: Qt.callLater(showNow)
    onSeasonChanged: Qt.callLater(showNow)
    onDescendingChanged: Qt.callLater(showNow)
    onBoxesChanged: Qt.callLater(showNow)
    onAtChanged: if (playing) Qt.callLater(showNow)
    onRangesChanged: if (range >= ranges) range = Math.max(0, ranges - 1)

    // Each season under its name, when all of them are listed.
    readonly property var groups: {
        if (season >= 0 || seasonNumbers.length < 2) return [{ label: "", episodes: shown }]
        const numbers = descending ? seasonNumbers.slice().reverse() : seasonNumbers
        return numbers.map(n => ({ label: seasonName(n), episodes: shown.filter(ep => Number(ep.season) === n) }))
            .concat([{ label: qsTr("Others"), episodes: shown.filter(ep => ep.season === undefined || ep.season === null) }])
            .filter(g => g.episodes.length > 0)
    }
    function seasonName(n) { return n === 0 ? qsTranslate("ShowsPage", "Specials") : qsTr("Season %1").arg(n) }

    // Those at its start that are done with, in one row; touched: a finger is
    // on it.
    property bool open: false
    property bool touched: false
    readonly property int foldable: {
        if (boxes || flat || descending || onlyUnwatched || groups.length > 1) return 0
        if (playing) {
            const i = shown.findIndex(ep => ep.key === key)
            return i >= 2 ? i : 0
        }
        let n = 0
        while (n < shown.length && watched(shown[n])) n++
        return n >= 3 && n < shown.length ? n : 0
    }
    readonly property int folded: open ? 0 : foldable
    readonly property bool foldDone: !playing || shown.slice(0, foldable).every(watched)
    readonly property string foldName: foldable > 0 ? qsTr("Episodes %1 to %2").arg(numberOf(shown[0])).arg(numberOf(shown[foldable - 1])) : ""

    // Season, and the part of a long list, as a word that opens a menu.
    readonly property bool parts: seasonNumbers.length > 1 || ranges > 1
    readonly property string word: seasonNumbers.length < 2 ? rangeName(range)
        : season < 0 ? qsTr("All") : season === 0 ? qsTranslate("ShowsPage", "Specials") : qsTr("S%1").arg(season)
    function pickSeason(n) {
        turning()
        pickedSeason = n
        seasonPicked = true
    }
    function choices() {
        const items = seasonNumbers.length < 2 ? [] : [{ text: qsTranslate("ShowsPage", "All seasons"), checked: season < 0, run: () => pickSeason(-1) }]
            .concat(seasonNumbers.map(n => ({ text: seasonName(n), checked: season === n, run: () => pickSeason(n) })))
        if (ranges > 1) {
            if (items.length) items.push(null)
            for (let i = 0; i < ranges; ++i) items.push({ text: rangeName(i), checked: i === range, run: () => { turning(); range = i } })
        }
        return items
    }
}
