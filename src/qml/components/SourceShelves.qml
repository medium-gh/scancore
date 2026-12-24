import QtQuick
import Scancore

// Source mode uses the same popular/latest lists as a source's own page.
// Keep the two requests independent so a failing provider can't hide both.
Column {
    id: group
    required property string media
    required property string scope
    property bool active: true
    readonly property bool comic: media === "comic"
    property var service: comic ? Comics : Novels
    readonly property string wantedKey: active && scope ? JSON.stringify([media, scope, Extensions.revision,
        App.settings.showNsfwSources === true, comic ? App.settings.sourceLanguages || "" : ""]) : ""
    readonly property bool hasContent: !!wantedKey
    // What is loaded. It stays for a while when the page looks somewhere
    // else, and each choice's lists do too (Global, Selected), so going back
    // and forth between them takes no time.
    property string requestKey: ""
    property var kept: ({})
    // Changes to the selection and the mode can arrive in the same event.
    onWantedKeyChanged: settle.restart()
    Timer {
        id: settle
        interval: 0
        onTriggered: group.load()
    }
    function load() {
        if (!wantedKey) {
            // Sources answer few requests at once: a search comes first.
            if (popular.task?.loading) popular.task.cancel()
            if (latest.task?.loading) latest.task.cancel()
            rest.restart()
            return
        }
        rest.stop()
        if (requestKey !== wantedKey) { requestKey = wantedKey; return }
        for (const row of [popular, latest])
            if (row.task && !row.task.ok) row.request(false)
    }
    readonly property bool loading: !!popular.task?.loading || !!latest.task?.loading
    function again() { for (const row of [popular, latest]) if (row.task) row.request(true) }
    Timer {
        id: rest
        interval: 120000
        onTriggered: { group.kept = {}; group.requestKey = "" }
    }
    width: parent ? parent.width : 800
    spacing: Theme.sectionGap

    component Listing: Shelf {
        id: shelf
        required property string listing
        property int limit: 36
        property var task: null
        property var previous: []
        readonly property var result: task && task.ok ? task.result : task && task.loading ? task.partial : null
        readonly property bool empty: !!task && task.ok && !items.length
        function request(refresh) {
            previous = items
            if (task?.loading) task.cancel()
            task = !group.requestKey ? null : group.comic
                ? group.service.latest(limit, refresh, group.scope, listing)
                : group.service.discover(refresh, group.scope, listing, limit)
        }
        property string key: ""
        function reset() {
            key = group.requestKey
            previous = []
            const had = group.kept[key + listing]
            limit = had ? had.limit : 36
            if (had) task = had.task
            else request(false)
        }
        function keep() {
            if (key && group.requestKey && task?.ok) group.kept[key + listing] = { task: task, limit: limit }
        }
        Component.onDestruction: if (task?.loading) task.cancel()
        items: result?.items && (task.ok || result.items.length > previous.length) ? result.items : previous
        loading: !!task && task.loading && !items.length
        refreshing: !!task && task.loading
        refreshable: items.length > 0
        error: task && !task.loading && !task.ok && task.status !== 499 ? task.error : ""
        subtitleFor: it => it.sourceLabel || it.source || ""
        actionText: !refreshing && result?.more ? qsTr("Show more") : ""
        moreTile: actionText.length > 0
        onAction: {
            if (!result?.more || refreshing) return
            limit += 36
            request(false)
        }
        onRetry: request(true)
        onOpened: (it, cover) => Router.openSeries(it, cover)
    }

    onRequestKeyChanged: {
        popular.keep()
        latest.keep()
        if (popular.task?.loading) popular.task.cancel()
        if (latest.task?.loading) latest.task.cancel()
        popular.previous = []
        latest.previous = []
        popular.task = null
        latest.task = null
        popular.reset()
        latest.reset()
    }

    Listing {
        id: popular
        objectName: "popularSources"
        title: qsTr("Popular")
        listing: "popular"
    }
    Listing {
        id: latest
        objectName: "latestSources"
        title: group.comic ? qsTr("Latest chapters") : qsTr("Recently updated")
        listing: "latest"
        // Some extensions respond to both methods with the same popular list.
        visible: hasContent && !(items.length && items.length === popular.items.length &&
                                 items.every((it, i) => it.id === popular.items[i].id))
    }
    StateView {
        width: parent.width
        compact: true
        empty: popular.empty && latest.empty
        emptyTitle: qsTr("No source listings available")
        emptyText: group.scope === "all" ? qsTr("Try a search or enable more sources.") : qsTr("Try a search or select other sources.")
    }
    ScButton {
        visible: popular.empty && latest.empty
        x: (parent.width - width) / 2
        text: popular.result?.more || latest.result?.more ? qsTr("More sources") : qsTr("Refresh")
        onClicked: {
            if (popular.result?.more || latest.result?.more) { popular.action(); latest.action() }
            else { popular.retry(); latest.retry() }
        }
    }
}
