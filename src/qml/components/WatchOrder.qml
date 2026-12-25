import QtQuick
import Scancore

// The order to watch a show's family in (Anime.watchOrder): its seasons,
// films and specials, how far each is watched and which comes next. A page
// asks for it here and shows it its own way (WatchOrderList, TvDetails).
Item {
    id: order
    visible: false
    // The title it is asked for with, and the one whose page it is on (0: a
    // page of several).
    property int anilistId: 0
    property int openId: anilistId
    // Whether there is one, by what the page knows before it is asked for.
    property bool likely: false
    // From when on it is needed: its tab was opened.
    property bool wanted: false
    // How many episodes the page itself has as watched: {anilistId: count}.
    property var own: ({})
    // The library's, as long as the page is in sight.
    property int revision: 0

    readonly property string name: qsTr("Watch Order")
    readonly property bool there: anilistId > 0 && (answer ? answer.rows.length > 1 : likely)
    // Both ways to go through it, where they are not the same.
    readonly property bool choice: !!answer && answer.story.length > 0
    readonly property bool told: choice && App.settings.watchOrder === "story"
    readonly property var ways: [{ value: "release", label: qsTr("Release order") }, { value: "story", label: qsTr("Story order") }]
    function choose(way) { App.setSetting("watchOrder", way) }

    property var task: null
    property var answer: null
    function ask() { task = wanted && anilistId > 0 ? Anime.watchOrder(anilistId) : null }
    // Why there is nothing to show.
    readonly property string error: !answer && task && task.done ? task.error : ""
    onWantedChanged: ask()
    onAnilistIdChanged: { answer = null; again = 0; ask() }
    function take(result) {
        if (!result || !result.rows || (answer && JSON.stringify(answer) === JSON.stringify(result))) return
        answer = result
    }
    Connections {
        target: order.task
        function onProgressed(partial) { order.take(partial) }
        function onFinished(result) { order.take(result) }
    }
    // Cut short (AniList answers only so often): it goes on by itself.
    property int again: 0
    Timer {
        interval: 45000
        running: order.wanted && !!order.answer && !order.answer.whole && !!order.task && order.task.done && order.again < 4
        onTriggered: { ++order.again; order.ask() }
    }

    // What the library has of them. (Nothing shows before that is known: a
    // tick does not come a moment later.)
    property var seen: null
    property var seenTask: null
    readonly property string ids: answer ? answer.rows.map(r => r.anilistId).join() : ""
    function look() { if (ids) seenTask = Anime.watchedOf(ids.split(",").map(Number)) }
    onIdsChanged: look()
    onRevisionChanged: look()
    Connections {
        target: order.seenTask
        function onFinished(result) { order.seen = result }
        function onFailed() { if (!order.seen) order.seen = ({}) }
    }

    readonly property var rows: {
        if (!answer || !seen) return []
        const by = {}
        for (const r of answer.rows) by[r.anilistId] = r
        const list = told ? answer.story.map(id => by[id]).filter(Boolean) : Array.from(answer.rows)
        const out = list.map((r, i) => {
            const mine = seen[r.anilistId] || {}
            const all = r.episodes || 0, at = Math.max(mine.done || 0, own[r.anilistId] || 0)
            // How many there are to watch by now.
            const now = r.rawStatus === "NOT_YET_RELEASED" ? 0 : r.nextEpisode > 0 ? r.nextEpisode - 1 : all
            const done = mine.category === "completed" || (all > 0 && at >= all)
            return Object.assign({}, r, { place: i + 1, open: r.anilistId === openId, done: done, at: done ? all : at, all: all,
                                          waiting: r.rawStatus === "NOT_YET_RELEASED", left: !done && now > at, next: false, copy: mine.saved ? mine : null })
        })
        const next = following(out)
        if (next) next.next = true
        return out
    }
    // The one to watch now: the last one begun, else the first after the last
    // one watched, of the story itself.
    function following(list) {
        const story = list.filter(r => !r.kind)
        let last = -1
        for (let i = 0; i < story.length; ++i) if (story[i].at > 0 || story[i].done) last = i
        if (last >= 0 && story[last].left) return story[last]
        return story.slice(last + 1).find(r => r.left) || story.find(r => r.left) || null
    }

    // What can be left out, in a word.
    function aside(kind) {
        if (!kind) return ""
        if (kind === "summary" || kind === "compilation") return qsTranslate("EpisodeTile", "Recap")
        const word = Router.word(kind === "contains" ? "side story" : kind)
        return word.charAt(0).toUpperCase() + word.slice(1)
    }
    function facts(r) {
        return [Router.word(r.format), r.waiting ? Router.word("Upcoming") : "", r.year ? String(r.year) : "",
                r.at > 0 && !r.done ? (r.all > 0 ? qsTranslate("Seasons", "%1 of %2").arg(r.at).arg(r.all) : "")
                    : r.all > 1 ? qsTranslate("TvDetails", "%1 episodes").arg(r.all) : "",
                aside(r.kind)].filter(Boolean).join(" · ")
    }
    // As the library has it, from the source it is watched on; else AniList's.
    function open(r, cover) {
        const copy = r.copy
        if (copy && Router.extensionAnime(copy.source))
            Router.openSeries({ media: "anime", id: copy.id, source: copy.source, sourceUrl: copy.sourceUrl, title: copy.title, cover: copy.cover || r.cover }, cover)
        else Router.openSeries({ media: "anime", id: r.id, anilistId: r.anilistId, title: r.title, cover: r.cover, banner: r.banner }, cover)
    }
}
