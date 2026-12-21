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
    readonly property string requestKey: active && scope ? JSON.stringify([media, scope, Extensions.revision,
        App.settings.showNsfwSources === true, comic ? App.settings.sourceLanguages || "" : ""]) : ""
    readonly property bool hasContent: !!requestKey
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
        function reset() {
            previous = []
            limit = 36
            request(false)
        }
        Component.onDestruction: if (task?.loading) task.cancel()
        items: task?.ok || (result?.items?.length || 0) > previous.length ? result.items : previous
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

    // Changes to the selection and mode can arrive in the same event.
    Timer {
        id: reload
        interval: 0
        onTriggered: { popular.reset(); latest.reset() }
    }
    onRequestKeyChanged: {
        if (popular.task?.loading) popular.task.cancel()
        if (latest.task?.loading) latest.task.cancel()
        popular.previous = []
        latest.previous = []
        popular.task = null
        latest.task = null
        reload.restart()
    }
    Component.onCompleted: reload.restart()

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
