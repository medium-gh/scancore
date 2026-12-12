import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The newest from each installed extension, one row per source: its latest
// list (popular for sources without one). Rows load as they scroll near,
// three sources at a time, so a long list of extensions is not asked all at
// once; what came back is kept until Refresh or the next visit an hour on.
Item {
    id: page
    property string media: App.settings.feedMedia || "all"

    // These sources currently require a browser check or return unusable media.
    // Keep them available through their individual source pages.
    readonly property var excludedSources: [
        "aniyomi:9163675745699695675",    // AnimePahe
        "lnreader:royalroad",             // Royal Road
        "mihon:2385956107618754468",      // XOXO Comics
        "cloudstream:3019381625060750725" // ShowBox
    ]
    readonly property var sources: {
        App.dependOn(Extensions.revision)
        App.dependOn(App.manifestVersion)
        const nsfw = App.settings.showNsfwSources === true
        const pick = (list, kind) => list
            .filter(s => !excludedSources.includes(s.key) && s.enabled && s.extension && s.canBrowse !== false && (!s.nsfw || nsfw))
            .map(s => ({ key: s.key, label: s.label, languageName: s.languageName || "", media: kind,
                         listing: s.browseLatest ? "latest" : "popular" }))
        let out = []
        if (Router.sectionShown("comics")) out = out.concat(pick(Comics.sources(), "comic"))
        if (Router.sectionShown("anime")) out = out.concat(pick(Anime.sources(), "anime"))
        if (Router.sectionShown("novels")) out = out.concat(pick(Novels.sources(), "novel"))
        return out
    }
    readonly property var kinds: ["comic", "anime", "novel"].filter(k => sources.some(s => s.media === k))
    readonly property string shownMedia: media !== "all" && kinds.indexOf(media) < 0 ? "all" : media
    readonly property var shown: shownMedia === "all" ? sources : sources.filter(s => s.media === shownMedia)

    // key -> { items, error, verifyUrl, loading, task }; `revision` tells the rows.
    property var results: ({})
    property int revision: 0
    property var queue: []
    property int running: 0
    property int generation: 0
    property double loadedAt: 0

    function serviceFor(kind) { return kind === "anime" ? Anime : kind === "novel" ? Novels : Comics }
    function want(source) {
        if (results[source.key]) return
        results[source.key] = { loading: true, items: [], error: "" }
        queue.push(source)
        revision += 1
        if (!loadedAt) loadedAt = Date.now()
        pump()
    }
    function pump() {
        while (running < 3 && queue.length) {
            const source = queue.shift()
            const g = generation
            const task = serviceFor(source.media).browse(source.key, source.listing, 1, "", [])
            running += 1
            results[source.key].task = task
            task.finished.connect((r) => {
                if (g !== page.generation) return
                page.results[source.key] = { loading: false, items: (r.items || []).slice(0, 24), error: "" }
                page.settle()
            })
            task.failed.connect((message) => {
                if (g !== page.generation) return
                page.results[source.key] = { loading: false, items: [], error: message || qsTr("It didn't answer."),
                                             verifyUrl: task.verifyUrl }
                page.settle()
            })
        }
    }
    function settle() {
        running = Math.max(0, running - 1)
        revision += 1
        pump()
    }
    function retry(source) {
        delete results[source.key]
        want(source)
    }
    function refresh() {
        generation += 1
        results = {}
        queue = []
        running = 0
        loadedAt = 0
        revision += 1
        flick.scrollTo(0)
    }
    // Asks for the rows within a screen of view, after layout and as the
    // page scrolls (a row made is not yet placed, so not on creation).
    function scan() {
        if (!visible) return
        const bottom = flick.contentY + flick.height * 2
        for (let i = 0; i < rows.count; ++i) {
            const row = rows.itemAt(i)
            if (row && row.y < bottom) want(row.modelData)
        }
    }
    Timer { id: scanTimer; interval: 60; onTriggered: page.scan() }
    onVisibleChanged: {
        if (visible && loadedAt && Date.now() - loadedAt > 3600000) refresh()
        scanTimer.restart()
    }
    onShownChanged: scanTimer.restart()
    onRevisionChanged: scanTimer.restart()

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60
        onContentYChanged: scanTimer.restart()
        onHeightChanged: scanTimer.restart()

        Column {
            id: column
            width: parent.width
            spacing: 22

            PageHeader {
                title: qsTr("Feed")
                subtitle: page.sources.length
                    ? qsTr("The newest from each of your extensions")
                    : qsTr("New releases from your extensions, in one place")
                IconButton {
                    visible: page.sources.length > 0
                    iconName: "refresh-cw"
                    tip: qsTr("Refresh")
                    onClicked: page.refresh()
                }
            }

            Segmented {
                x: Theme.gutter
                visible: page.kinds.length > 1
                options: [{ value: "all", label: qsTr("All") }].concat(page.kinds.map(k => ({
                    value: k, label: k === "comic" ? qsTr("Comics") : k === "anime" ? qsTranslate("ShowsPage", "Shows") : qsTr("Novels") })))
                value: page.shownMedia
                onPicked: (v) => { page.media = v; App.setSetting("feedMedia", v) }
            }

            Repeater {
                id: rows
                model: page.shown
                delegate: Shelf {
                    id: row
                    required property var modelData
                    width: column.width
                    readonly property var result: { page.revision; return page.results[modelData.key] || { loading: true, items: [], error: "" } }

                    title: modelData.label
                    subtitle: [page.shownMedia === "all" && page.kinds.length > 1 ? (modelData.media === "comic" ? qsTr("Comics") : modelData.media === "anime" ? qsTranslate("ShowsPage", "Shows") : qsTr("Novels")) : "",
                               modelData.languageName,
                               modelData.listing === "popular" ? qsTr("Popular") : ""].filter(s => s).join(" · ")
                    items: result.items
                    loading: result.loading === true
                    error: result.error || ""
                    verifyUrl: result.verifyUrl || ""
                    actionText: qsTr("See all")
                    onAction: Router.openSource(modelData.key, modelData.listing)
                    onRetry: page.retry(modelData)
                    onOpened: (it, cover) => Router.openSeries(it, cover)
                }
            }

            StateView {
                width: parent.width
                visible: page.sources.length === 0
                empty: true
                emptyIcon: "rss"
                emptyTitle: qsTr("Your feed is empty")
                emptyText: qsTr("Install an extension and its newest releases show here, one row for each source.")
            }
            ScButton {
                visible: page.sources.length === 0
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Open Extensions")
                iconName: "puzzle"
                onClicked: Router.openExtensions()
            }
        }
    }

    BackToTop { flick: flick }
}
