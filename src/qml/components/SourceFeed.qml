import QtQuick
import Scancore

// One source's lists, a page at a time: what is popular or latest, and
// searches with its own filters. The source's page and the TV's draw it.
Item {
    id: feed
    property string sourceKey
    readonly property bool wtr: sourceKey === "wtr-lab"
    readonly property bool novel: wtr || sourceKey.startsWith("lnreader:")
    readonly property bool anime: Router.extensionAnime(sourceKey)
    property var service: anime ? Anime : novel ? Novels : Comics
    readonly property var info: { App.dependOn(App.manifestVersion); App.dependOn(Extensions.revision); return feed.service.sources().find(s => s.key === sourceKey) || ({ label: sourceKey }) }
    // "popular", "latest" or "search"
    property string listing: "popular"
    property string query: ""
    property string mediaKind: ""
    property var filterDefaults: []
    property var filterStates: []
    readonly property int filterCount: filterDefaults.length ? changes(filterStates, filterDefaults) : 0
    // The list starts over from its top.
    signal fresh()

    property var items: []
    readonly property bool cached: pageNumber === 0 && !!task?.partial?.items?.length && !task.ok
    readonly property var visibleItems: cached ? task.partial.items : items
    readonly property bool timedOut: task?.status === 504
    readonly property var alternativeSources: {
        if (!timedOut || !anime) return []
        App.dependOn(Extensions.revision)
        return service.sources().filter(s => s.enabled && !s.disabledReason && s.canBrowse && s.key !== sourceKey)
            .map(s => ({value: s.key, label: s.label}))
    }
    readonly property bool canChooseSection: sourceKey.startsWith("cloudstream:") &&
        filterDefaults.some(f => f?.name === "Section")
    readonly property var shownItems: mediaKind
        ? visibleItems.filter(it => it.mediaKind === mediaKind || (mediaKind === "movie" && it.single === true)) : visibleItems
    readonly property string problem: timedOut && listing !== "search" ? qsTr("%1 timed out. Retry or search.").arg(info.label)
        : task && !task.loading && task.error !== "Cancelled" ? task.error : ""
    property int pageNumber: 0
    property bool hasNext: true
    property var task: null
    property var filtersTask: feed.service.filters(sourceKey)
    // Ignores pages of a listing the user has since left.
    property int generation: 0

    // How many filters differ from the source's defaults.
    function changes(list, base) {
        let n = 0
        for (let i = 0; i < list.length; ++i) {
            const f = list[i], d = base[i] || {}
            if (!f) continue
            if (f.type === "group") n += changes(f.filters || [], d.filters || [])
            else if (JSON.stringify(f.state) !== JSON.stringify(d.state)) ++n
        }
        return n
    }
    function reload() {
        generation += 1
        if (task && task.loading) task.cancel()
        items = []
        pageNumber = 0
        hasNext = true
        task = null
        more()
        fresh()
    }
    // Scrolling asks for the next page; after a failure only "Try again" does.
    function more(retry) {
        if ((task && task.loading) || !hasNext) return
        if (!retry && task && !task.ok) return
        const g = generation
        const next = pageNumber + 1
        task = feed.service.browse(sourceKey, listing, next, query, listing === "search" ? filterStates : [])
        task.finished.connect((r) => {
            if (g !== feed.generation) return
            feed.pageNumber = next
            // Some sources repeat items across pages; one with nothing new
            // ends the list.
            const seen = {}
            for (const it of feed.items) seen[it.id] = true
            const added = r.items.filter(it => !seen[it.id])
            feed.hasNext = r.hasNextPage && added.length > 0
            if (added.length) feed.items = feed.items.concat(added)
        })
    }
    function show(list) {
        query = ""
        listing = list
        reload()
    }
    function search(text) {
        query = text.trim()
        listing = query.length || filterCount ? "search" : "popular"
        reload()
    }
    function setFilters(states) {
        filterStates = states
        listing = "search"
        reload()
    }

    Component.onCompleted: reload()
    Component.onDestruction: {
        generation += 1
        if (task?.loading) task.cancel()
        if (filtersTask?.loading) filtersTask.cancel()
    }
    Connections {
        target: feed.filtersTask
        function onFinished(list) {
            feed.filterDefaults = list
            if (!feed.filterStates.length) feed.filterStates = list
        }
    }
}
