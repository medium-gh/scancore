import QtQuick
import Scancore

// Titles to start a library with: what is most followed of each medium
// picked, in turn, or what a search finds. Each is {key, kind, title,
// cover, item}; the covers come from the welcome's own lists where it has
// them already.
Item {
    id: titles
    property WelcomeCoverSource covers
    property var kinds: []
    property bool active: false
    property string query: ""

    readonly property bool novels: active && kinds.indexOf("novel") >= 0
    property var novelTask: null
    onNovelsChanged: if (novels && !novelTask) novelTask = Novels.catalogFeeds(false)
    Component.onCompleted: if (novels && !novelTask) novelTask = Novels.catalogFeeds(false)

    property var searches: ({})
    onQueryChanged: later.restart()
    onKindsChanged: if (query) later.restart()
    Timer {
        id: later
        interval: 400
        onTriggered: {
            for (const kind in titles.searches) if (titles.searches[kind].loading) titles.searches[kind].cancel()
            const q = titles.query.trim(), next = {}
            if (q) {
                if (titles.kinds.indexOf("comic") >= 0) next.comic = Comics.catalog(q)
                if (titles.kinds.indexOf("novel") >= 0) next.novel = Novels.catalog(q)
                if (titles.kinds.indexOf("anime") >= 0) next.anime = Anime.search({ q: q })
            }
            titles.searches = next
        }
    }
    readonly property bool searching: query.trim().length > 0
    readonly property bool loading: searching
        ? later.running || Object.values(searches).some(t => t.loading)
        : (covers !== null && ((covers.comicTask && covers.comicTask.loading) || (covers.animeTask && covers.animeTask.loading))) || (novelTask !== null && novelTask.loading)

    function result(task) { return task && task.ok ? task.result : null }
    function mapped(list, kind) {
        return Array.from(list || []).filter(it => it && it.cover && it.title && !it.adult && !it.isAdult).map(it => ({
            key: kind + ":" + String(it.title).toLowerCase(), kind: kind, title: it.title, cover: it.coverSmall || it.cover, item: it }))
    }
    function joined(result) {
        const out = []
        for (const shelf of result?.shelves || []) for (const it of shelf.items || []) out.push(it)
        return out
    }
    readonly property var lists: {
        if (searching) {
            const comic = result(searches.comic), novel = result(searches.novel), anime = result(searches.anime)
            return [mapped(comic?.comics, "comic"), mapped(novel?.books, "novel"), mapped(anime?.results, "anime")]
        }
        const shows = result(covers?.animeTask)
        return [kinds.indexOf("comic") >= 0 ? mapped(result(covers?.comicTask)?.comics, "comic") : [],
                kinds.indexOf("novel") >= 0 ? mapped(joined(result(novelTask)), "novel") : [],
                kinds.indexOf("anime") >= 0 ? mapped([].concat(Array.from(shows?.trending || []), Array.from(shows?.popular || []), Array.from(shows?.top || [])), "anime") : []]
    }
    // The three in turn, each title once.
    readonly property var found: {
        const out = [], seen = new Set(), most = Math.max(0, ...lists.map(l => l.length))
        for (let i = 0; i < most && out.length < 72; ++i)
            for (const list of lists) {
                const it = list[i]
                if (it && !seen.has(it.key)) { seen.add(it.key); out.push(it) }
            }
        return out
    }
}
