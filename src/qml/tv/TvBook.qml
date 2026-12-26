import QtQuick
import Scancore

// A comic or a novel on the TV: what it is and Continue at the top, as a
// show's page, with its chapters under it. Down into them, the page rises
// so the list has the screen.
TvStage {
    id: page

    property var tv: null
    property string media: "comic"
    property string url
    property var summary: ({})
    property bool autoResume: false
    // On no source here: what its catalogue knows (SeriesPage).
    readonly property bool sourceless: url.length === 0
    property string note: ""

    // ------------------------------------------------------------ data
    property var task: load()
    function load() { return sourceless ? Comics.about(summary) : media === "novel" ? Novels.book(url, summary) : Comics.series(url, summary) }
    readonly property bool local: String(url).startsWith("file:")
    readonly property bool onlineOnly: series.source === "wtr-lab"
    readonly property var series: {
        const base = Object.assign({ media: media, sourceUrl: url }, summary)
        // Until the site answers, what is known of it already.
        const got = task && task.ok ? task.result : task ? task.partial : null
        return got && got.series ? Object.assign(base, got.series) : base
    }
    readonly property string seriesId: sourceless ? "" : series.id || (media === "novel" ? Novels.seriesId(url) : Comics.seriesId(url))
    // As the library knows it, for a menu or an Undo.
    readonly property var item: Object.assign({}, series, { id: seriesId, media: media, sourceUrl: url })
    readonly property var shown: { App.dependOn(page.libraryRevision); return Library.shown(item) }
    readonly property var stored: Library.storedUnits(seriesId)
    readonly property var chapters: task && task.ok ? task.result.chapters : stored
    readonly property bool loading: !sourceless && !(task && task.done) && !chapters.length

    property int libraryRevision: Library.revision
    Connections { target: Library; function onChanged() { if (page.visible) page.libraryRevision = Library.revision } }
    onVisibleChanged: if (visible) libraryRevision = Library.revision
    readonly property var progress: { App.dependOn(page.libraryRevision); return Library.progressMap(seriesId) }
    readonly property var bookmarks: { App.dependOn(page.libraryRevision); return Library.bookmarks(seriesId) }
    readonly property bool saved: { App.dependOn(page.libraryRevision); return Library.isSaved(seriesId) }
    readonly property var downloads: { App.dependOn(Downloads.revision); return Downloads.states(seriesId) }

    // What readers of this went on to.
    property var relatedTask: null
    function loadRelated() {
        if (relatedTask || local || !(series.title || (series.extra && series.extra.anilist))) return
        relatedTask = Comics.related(series, media === "novel" ? "novel" : "comic")
        relatedTask.finished.connect(() => findOrder())
    }
    Timer { id: relatedWait; interval: 3000; onTriggered: page.loadRelated() }
    // Its family in the order to read it.
    BookOrder {
        id: family
        media: page.media === "novel" ? "novel" : "comic"
        wanted: page.orderSeen
        revision: page.libraryRevision
        asks: page.visible && !(page.task && page.task.loading)
        onWants: (entry) => readFrom.get().start(entry)
    }
    function findOrder() { if (!local) family.find(seriesId, series) }
    property bool orderSeen: false
    onTabChanged: if (tab === "order") {
        orderSeen = true
        if (family.error) family.ask()
    }

    // ------------------------------------------------- order and filters
    // The series' own, as on phones and computers.
    readonly property var kept: { App.dependOn(page.libraryRevision); return Library.seriesSettings(seriesId) }
    function keep(key, value) { Library.setSeriesSetting(seriesId, key, value) }
    readonly property bool descending: kept.sort ? kept.sort !== "asc" : media !== "novel"
    readonly property var hiddenGroups: Array.from(kept.hiddenScanlators || [])
    readonly property var groupNames: {
        const counts = {}
        for (const c of chapters) if (c.scanlator) counts[c.scanlator] = (counts[c.scanlator] || 0) + 1
        return Object.keys(counts).sort((a, b) => counts[b] - counts[a])
    }
    readonly property var parts: chapters.length ? App.chapterParts(chapters.map(c => c.title || "")) : []
    readonly property var partNames: ({ volume: qsTr("Volumes"), chapter: qsTr("Chapters"), extra: qsTr("Extras") })
    readonly property var partOptions: ["volume", "chapter", "extra"].filter(k => parts.indexOf(k) >= 0)
    readonly property string part: {
        if (partOptions.length < 2) return ""
        if (partOptions.indexOf(kept.part) >= 0) return kept.part
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey && parts[resumeInfo.index]) return parts[resumeInfo.index]
        return partOptions.indexOf("chapter") >= 0 ? "chapter" : partOptions[0]
    }
    readonly property int filtersOn: (kept.onlyUnread === true ? 1 : 0) + (kept.onlyDownloaded === true ? 1 : 0) + (kept.onlyBookmarked === true ? 1 : 0) + (kept.scanlator ? 1 : 0)
    readonly property var rows: {
        const out = []
        for (let i = 0; i < chapters.length; ++i) {
            const c = chapters[i]
            if (kept.onlyUnread === true && progress[c.key] && progress[c.key].completed) continue
            if (kept.onlyDownloaded === true && !(downloads[c.key] && downloads[c.key].status === "done")) continue
            if (kept.onlyBookmarked === true && !bookmarks[c.key]) continue
            if (kept.scanlator && c.scanlator !== kept.scanlator) continue
            if (hiddenGroups.indexOf(c.scanlator) >= 0) continue
            if (part && parts[i] !== part) continue
            out.push({ unit: c, index: i })
        }
        return descending ? out.reverse() : out
    }

    readonly property var resumeInfo: {
        App.dependOn(page.libraryRevision)
        if (!chapters.length) return { index: 0, label: qsTr("Start reading"), at: "" }
        const name = (i) => chapters[i].number ? qsTr("Ch. %1").arg(chapters[i].number) : ""
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = chapters.findIndex(c => c.key === last.unitKey)
            if (i >= 0) {
                const order = Router.readingOrder(seriesId, chapters, i)
                const next = order.positions[order.index + 1]
                if (last.completed && next !== undefined) return { index: next, label: qsTr("Continue"), at: name(next) }
                if (last.completed) return { index: i, label: qsTr("Read again"), at: name(i) }
                return { index: i, label: qsTr("Continue"), at: name(i) }
            }
        }
        return { index: 0, label: qsTr("Start reading"), at: "" }
    }

    // ------------------------------------------------------------ reading
    function openAt(index) {
        if (index < 0 || index >= chapters.length) return
        Library.markSeen(seriesId)
        away = true
        if (media === "novel") Router.openNovelReader(shown, chapters, index)
        else Router.openComicReader(shown, chapters, index)
    }
    function openResume() {
        const key = summary.resumeUnit
        const at = key ? chapters.findIndex(c => c.key === key && !c.removed && !progress[c.key]?.completed) : -1
        openAt(at >= 0 ? at : resumeInfo.index)
    }
    // Back from the reader: on the chapter to read next.
    property bool away: false
    onResumeInfoChanged: if (away && visible) { away = false; toResume() }
    function toResume() {
        const at = rows.findIndex(r => r.index === resumeInfo.index)
        const last = Library.lastProgress(seriesId)
        list.jump(last && last.unitKey && at >= 0 ? at : 0)
    }
    property bool placed: false
    onRowsChanged: if (!placed && rows.length) { placed = true; Qt.callLater(toResume) }

    Component.onCompleted: {
        libraryRevision = Library.revision
        if (seriesId) Library.markSeen(seriesId)
        findOrder()
        if (task && task.done) loadRelated(); else relatedWait.start()
        if (sourceless) tab = "more"
        enter(0)
        if (autoResume && stored.length > 0) { autoResume = false; Qt.callLater(openResume) }
    }
    Connections {
        target: page.task
        function onFinished() {
            page.findOrder()
            page.loadRelated()
            if (page.autoResume) { page.autoResume = false; page.openResume() }
        }
    }

    // ------------------------------------------------------------- menus
    function isRead(c) { return !!(progress[c.key] && progress[c.key].completed) }
    function download(units) {
        if (!units.length) return
        Downloads.enqueue(series, units)
        Router.toast(units.length === 1 ? qsTr("Downloading 1 chapter") : qsTr("Downloading %1 chapters").arg(units.length))
    }
    function chapterMenu(row) {
        const c = row.unit, read = isRead(c), marked = !!bookmarks[c.key], job = downloads[c.key]
        const before = chapters.slice(0, row.index)
        tv.ask({ kicker: shown.title || "", title: Router.unitText(c.title) || qsTr("Chapter %1").arg(c.number || ""), options: [
            { value: "read", label: read ? qsTr("Mark unread") : qsTr("Mark read"), icon: read ? "eye-off" : "eye" },
            before.some(b => !isRead(b)) ? { value: "before", label: qsTr("Mark previous as read"), icon: "check-check" } : null,
            { value: "mark", label: marked ? qsTr("Remove bookmark") : qsTr("Bookmark"), icon: marked ? "bookmark-check" : "bookmark-plus" },
            local || onlineOnly ? null : job && job.status === "done" ? { value: "drop", label: qsTr("Remove download"), icon: "trash", danger: true }
                                                                     : { value: "download", label: qsTr("Download"), icon: "download" }
        ].filter(Boolean), onPick: (v) => {
            if (v === "read") Library.markUnits(series, [c], !read)
            else if (v === "before") Router.markUnits(item, before, true)
            else if (v === "mark") Library.setBookmarked(seriesId, [c.key], !marked)
            else if (v === "download") download([c])
            else if (v === "drop") Downloads.removeUnit(seriesId, c.key)
        } })
    }
    function filterMenu() {
        const flag = (key, label) => ({ value: key, label: label, icon: kept[key] === true ? "check" : "circle" })
        tv.ask({ kicker: shown.title || "", title: qsTr("Chapters"), options: [
            { value: "sort", label: qsTr("Order"), icon: "arrow-up-down", detail: descending ? qsTr("Newest first") : qsTr("Oldest first") },
            partOptions.length > 1 ? { value: "part", label: qsTr("Show"), icon: "layers", detail: partNames[part] } : null,
            groupNames.length > 1 ? { value: "group", label: qsTr("Translated by"), icon: "users", detail: kept.scanlator || qsTr("Every group") } : null,
            flag("onlyUnread", qsTr("Unread only")),
            local || onlineOnly ? null : flag("onlyDownloaded", qsTr("Downloaded only")),
            flag("onlyBookmarked", qsTr("Bookmarked only"))
        ].filter(Boolean), onPick: (v) => {
            if (v === "sort") { keep("sort", descending ? "asc" : "desc"); Qt.callLater(toResume) }
            else if (v === "part") tv.ask({ kicker: qsTr("Chapters"), title: qsTr("Show"), selected: part, options: partOptions.map(p => ({ value: p, label: partNames[p] })), onPick: (p) => keep("part", p) })
            else if (v === "group") tv.ask({ kicker: qsTr("Chapters"), title: qsTr("Translated by"), selected: kept.scanlator || "",
                options: [{ value: "", label: qsTr("Every group") }].concat(groupNames.map(g => ({ value: g, label: g }))), onPick: (g) => keep("scanlator", g || null) })
            else keep(v, kept[v] === true ? null : true)
        } })
    }
    function more() {
        if (sourceless) return tv.link(shown.title || "", summary.catalogUrl)
        const unread = chapters.filter(c => !isRead(c))
        const missing = unread.filter(c => !(downloads[c.key] && downloads[c.key].status === "done"))
        tv.ask({ kicker: partNames.chapter, title: shown.title || "", options: [
            media === "novel" && Speech.available && chapters.length && !onlineOnly ? { value: "listen", label: qsTr("Listen"), icon: "volume-2" } : null,
            unread.length ? { value: "all", label: qsTr("Mark all as read"), icon: "check-check" } : null,
            unread.length < chapters.length ? { value: "none", label: qsTr("Mark all as unread"), icon: "undo-2" } : null,
            local || onlineOnly || !missing.length ? null : { value: "download", label: qsTr("Download"), icon: "download", detail: " " }
        ].concat(saved ? tv.libraryOptions(item) : [], [
            local ? null : { value: "web", label: qsTr("Open on the website"), icon: "external-link" },
            { value: "everything", label: qsTr("Everything else"), icon: "sliders-horizontal" }
        ]).filter(Boolean), onPick: (v) => {
            if (v === "listen") listen()
            else if (v === "all" || v === "none") Router.markUnits(item, chapters, v === "all")
            else if (v === "download") {
                const picks = [5, 10, 25].filter(n => n < missing.length).map(n => ({ value: n, label: qsTr("Next %1 unread").arg(n), icon: "download" }))
                tv.ask({ kicker: shown.title || "", title: qsTr("Download"), options: picks.concat([{ value: missing.length, label: qsTr("All %1 unread").arg(missing.length), icon: "download" }]),
                         onPick: (n) => download(missing.slice(0, n)) })
            } else if (v === "web") {
                if (/^https?:/.test(url)) { tv.link(shown.title || "", url); return }
                const found = media === "novel" ? Novels.webUrl(url) : Comics.webUrl(url)
                found.finished.connect((link) => tv.link(shown.title || "", String(link)))
                found.failed.connect((error) => Router.toast(error, "error"))
            } else if (v === "everything") tv.push(media === "novel" ? "pages/NovelDetails.qml" : "pages/ComicDetails.qml", { url: url, summary: summary, everything: true })
            else tv.libraryPick(item, v)
        } })
    }
    function listen() {
        const at = Math.max(0, Math.min(chapters.length - 1, resumeInfo.index))
        const last = Library.lastProgress(seriesId)
        const block = last && last.unitKey === chapters[at].key && last.position ? (last.position.block || -1) : -1
        ReadAloud.start(item, chapters, at, [], block)
    }

    // ------------------------------------------------------------ focus
    // "about", "buttons", "tabs" (with the ranges beside them), "list" or
    // "more" (titles: its reading order, or those like it).
    property string zone: "buttons"
    property string tab: "chapters"
    property int buttonAt: 0
    property int tabAt: 0
    readonly property var buttonItems: [findButton, playButton, saveButton, moreButton, retryButton].filter(b => b.visible)
    readonly property var lists: [sourceless ? "" : "chapters", family.there ? "order" : "", moreCards.length > 0 ? "more" : ""].filter(Boolean)
    onListsChanged: if (lists.length && lists.indexOf(tab) < 0) tab = lists[0]
    function listName(key) { return key === "chapters" ? qsTr("Chapters") : key === "order" ? family.name : qsTr("More like this") }
    // (One alone is only a heading.)
    readonly property var tabs: lists.length > 1 ? lists : []
    // One more of them: the remote stays on the one it was on.
    property var tabsWere: []
    onTabsChanged: {
        if (zone === "tabs") {
            tabAt = tabAt < tabsWere.length ? Math.max(0, tabs.indexOf(tabsWere[tabAt])) : tabAt + tabs.length - tabsWere.length
            Qt.callLater(focusIn)
        }
        tabsWere = tabs
    }
    // Places to jump to in a long list.
    readonly property int rangeSize: [50, 100, 200, 250, 500, 1000, 2000].find(n => rows.length / n <= 8) || 5000
    readonly property var ranges: {
        if (tab !== "chapters" || rows.length <= 60) return []
        const out = [], n = Math.max(1, Math.round(rows.length / rangeSize))
        for (let i = 0; i < n; ++i) {
            const a = rows[i * rangeSize].unit, b = rows[i === n - 1 ? rows.length - 1 : (i + 1) * rangeSize - 1].unit
            out.push({ at: i * rangeSize, label: (a.number || i * rangeSize + 1) + "–" + (b.number || (i + 1) * rangeSize) })
        }
        return out.length > 1 ? out : []
    }
    // Those, or the two ways through its reading order.
    readonly property var chips: tab === "order" ? (family.choice ? family.ways : []) : ranges
    readonly property int chipAt: tab === "order" ? (family.told ? 1 : 0) : Math.min(ranges.length - 1, Math.floor(list.current / rangeSize))
    readonly property int stopCount: tabs.length + chips.length + (tab === "chapters" ? 1 : 0)
    readonly property bool raised: zone === "tabs" || zone === "list" || zone === "more"
    readonly property var cards: tab === "order" ? orderCards : moreCards
    readonly property bool listed: tab === "chapters" ? rows.length > 0 : cards.length > 0

    function tabStop(i) { return i < tabs.length ? tabStops.itemAt(i) : i < tabs.length + chips.length ? rangeStops.itemAt(i - tabs.length) : filterButton }
    function focusIn() {
        if (zone === "list" && rows.length) list.forceActiveFocus()
        else if (zone === "more" && cards.length) moreGrid.forceActiveFocus()
        else if (zone === "tabs") (tabStop(Math.min(tabAt, stopCount - 1)) || filterButton).forceActiveFocus()
        else if (zone === "about" && about.stop) about.forceActiveFocus()
        else { zone = "buttons"; (buttonItems[Math.max(0, Math.min(buttonAt, buttonItems.length - 1))] || playButton).forceActiveFocus() }
    }
    function to(z) { zone = z; focusIn() }
    function toBody() { to(tab === "chapters" ? "list" : "more") }
    function shownAgain() { focusIn() }
    function back() {
        if (raised) { to("buttons"); return true }
        return false
    }
    Keys.onPressed: (event) => {
        const horizontal = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
        if (horizontal && zone === "buttons") { buttonAt = Math.max(0, Math.min(buttonItems.length - 1, buttonAt + horizontal)); focusIn() }
        else if (horizontal && zone === "tabs") { tabAt = Math.max(0, Math.min(stopCount - 1, tabAt + horizontal)); focusIn() }
        else if (event.key === Qt.Key_Up) {
            if (zone === "buttons" && about.stop) to("about")
            else if (zone === "tabs") to("buttons")
        } else if (event.key === Qt.Key_Down) {
            if (zone === "about") to("buttons")
            // Straight into the chapters; the ranges are above them.
            else if (zone === "buttons" && listed) toBody()
            else if (zone === "buttons" && tab === "order" && tabs.length) to("tabs")
            else if (zone === "tabs" && listed) toBody()
        } else if (!horizontal) return
        event.accepted = true
    }

    // ------------------------------------------------------------ looks
    readonly property var extra: series.extra || ({})
    readonly property string poster: shown.cover || series.cover || summary.cover || ""
    readonly property string referer: media === "comic" ? Comics.imageReferer(url) : ""
    readonly property string words: String(shown.description || series.description || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim()
    readonly property var tags: {
        const genres = Array.isArray(series.genres) ? series.genres : series.genres ? String(series.genres).split(",") : []
        return [shown.author || series.author || "", series.status || "", chapters.length === 1 ? qsTr("1 chapter") : chapters.length ? qsTr("%1 chapters").arg(chapters.length) : ""]
            .concat(genres.slice(0, 3).map(g => Router.word(String(g).trim()))).filter(Boolean)
    }
    readonly property var moreCards: relatedTask && relatedTask.ok ? Array.from(relatedTask.result || []).filter(m => m.cover)
        .map(m => ({ key: String(m.id || m.title), title: m.title, poster: m.cover, sub: m.year ? String(m.year) : "", item: m })) : []
    readonly property var orderCards: tab !== "order" ? [] : family.rows.map(r => ({
        key: "o" + r.anilistId, title: r.title, poster: r.coverSmall || r.cover, ep: String(r.place), watched: r.done, here: r.open,
        progress: r.at > 0 && !r.done && r.all > 0 ? r.at / r.all : -1,
        sub: (r.next ? [qsTranslate("NowPlayingPage", "Up next")] : []).concat(family.facts(r)).join(" · "), part: r }))

    TvBackdrop {
        anchors.right: parent.right
        width: 1500
        height: 844
        wide: page.extra.banner || ""
        poster: wide ? "" : page.poster
        referer: page.referer
        settleDelay: 0
        // Steps back as the list takes the screen.
        come: Tv.phase(page.enterT, 0, 1600, [0.2, 0.6, 0.2, 1]) * page.front
    }
    property real front: raised ? 0 : 1
    Behavior on front { NumberAnimation { duration: Tv.ms(300); easing.type: Easing.OutCubic } }

    Item {
        width: parent.width
        height: 2000
        y: page.raised ? -628 : 0
        Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        TvButton {
            x: 96
            y: 64
            kind: "glassy"
            icon: "arrow-left"
            activeFocusOnTab: false
            onActivated: if (page.tv) page.tv.back()
            opacity: page.rise(0) * page.front
        }

        Column {
            x: 120
            y: 188
            width: 1120
            opacity: page.front

            Text {
                text: (page.series.sourceLabel || page.summary.sourceLabel || (page.media === "novel" ? qsTr("Novel") : qsTr("Comic"))).toUpperCase()
                color: Tv.textSoft
                font.family: Tv.sans
                font.pixelSize: 18
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                font.letterSpacing: 18 * 0.14
                opacity: page.rise(0)
                transform: Translate { y: page.lift(0) }
            }
            Item { width: 1; height: 16 }
            Text {
                width: parent.width
                text: page.shown.title || page.series.title || ""
                color: Tv.text
                font.family: Tv.display
                // One line, or two smaller ones for a long name.
                readonly property bool twoLines: text.length > 28
                font.pixelSize: twoLines ? 60 : 84
                wrapMode: twoLines ? Text.Wrap : Text.NoWrap
                maximumLineCount: twoLines ? 2 : 1
                lineHeight: twoLines ? 0.94 : 1
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                font.letterSpacing: -84 * 0.025
                elide: Text.ElideRight
                opacity: page.rise(60)
                transform: Translate { y: page.lift(60) }
            }
            Item { width: 1; height: 24 }
            TvTags {
                width: parent.width
                tags: page.tags
                opacity: page.rise(120)
                transform: Translate { y: page.lift(120) }
            }
            Item { width: 1; height: 26 }
            TvAbout {
                id: about
                width: 860
                text: page.words
                title: page.shown.title || ""
                tv: page.tv
                onActiveFocusChanged: if (activeFocus) page.zone = "about"
                opacity: page.rise(180)
                transform: Translate { y: page.lift(180) }
            }
            Item { width: 1; height: 28 }
            Row {
                spacing: 16
                opacity: page.rise(240)
                transform: Translate { y: page.lift(240) }
                TvButton {
                    id: playButton
                    kind: "primary"
                    icon: "book-open"
                    text: page.resumeInfo.label + (page.resumeInfo.at ? "  " + page.resumeInfo.at : "")
                    enabled: page.chapters.length > 0
                    visible: enabled || page.loading
                    onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(playButton) }
                    onActivated: page.openResume()
                }
                TvButton {
                    id: findButton
                    visible: page.sourceless
                    kind: "primary"
                    icon: "search"
                    text: qsTr("Find a source")
                    onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(findButton) }
                    onActivated: readFrom.get().start(Object.assign({}, page.series, { extra: undefined }), false, true)
                }
                TvButton {
                    id: retryButton
                    visible: !page.sourceless && !!page.task && page.task.done && !page.chapters.length
                    kind: "primary"
                    icon: "refresh-cw"
                    text: qsTr("Try again")
                    onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(retryButton) }
                    // (Then to the button that comes in its place.)
                    onActivated: { page.task = page.load(); page.buttonAt = 0; page.focusIn() }
                }
                TvButton {
                    id: saveButton
                    visible: !page.sourceless
                    kind: "glassy"
                    icon: page.saved ? "bookmark-check" : "bookmark"
                    text: page.saved ? qsTr("In library") : qsTr("Add to library")
                    onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(saveButton) }
                    onActivated: {
                        if (page.saved) Router.unsave(page.item)
                        else Library.save(page.series)
                        page.libraryRevision = Library.revision
                    }
                }
                TvButton {
                    id: moreButton
                    visible: !page.sourceless || !!page.summary.catalogUrl
                    kind: "glassy"
                    icon: page.sourceless ? "external-link" : "ellipsis"
                    onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(moreButton) }
                    onActivated: page.more()
                }
            }
            Item { width: 1; height: 24 }
            Text {
                width: 860
                visible: retryButton.visible || page.note.length > 0
                text: page.note || (page.task && page.task.error ? page.task.error : qsTr("No chapters available"))
                color: Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 24
                wrapMode: Text.Wrap
            }
        }

        // -------------------------------------------------------- lower
        Row {
            id: tabRow
            x: 120
            y: 700
            height: 60
            spacing: 12
            visible: page.listed || page.tab === "order"
            opacity: page.rise(300)
            transform: Translate { y: page.lift(300) }
            Text {
                visible: page.tabs.length === 0
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: 16
                text: page.listName(page.tab)
                color: Tv.text
                font.family: Tv.display
                font.pixelSize: 32
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            Repeater {
                id: tabStops
                model: page.tabs
                TvPill {
                    required property string modelData
                    required property int index
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.listName(modelData)
                    on: page.tab === modelData
                    onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = index }
                    onActivated: page.tab = modelData
                }
            }
            Rectangle {
                visible: page.tabs.length > 0 && page.chips.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: 1.5
                height: 32
                color: Tv.borderStrong
            }
            Repeater {
                id: rangeStops
                model: page.chips
                TvPill {
                    required property var modelData
                    required property int index
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.label
                    on: page.chipAt === index
                    onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.tabs.length + index }
                    onActivated: {
                        if (page.tab === "order") { family.choose(modelData.value); return }
                        list.jump(modelData.at)
                        page.to("list")
                    }
                }
            }
        }
        TvButton {
            id: filterButton
            visible: page.listed && page.tab === "chapters"
            x: Math.min(parent.width - 120 - width, tabRow.x + tabRow.width + 12)
            y: 702
            size: 56
            iconSize: 26
            kind: "plain"
            on: page.filtersOn > 0
            icon: "sliders-horizontal"
            Accessible.name: qsTr("Chapters")
            onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.stopCount - 1 }
            onActivated: page.filterMenu()
            opacity: page.rise(300)
        }

        TvChapters {
            id: list
            x: 120
            y: 786
            width: parent.width - 240
            height: 1080 + 628 - 786
            visible: page.tab === "chapters"
            rows: page.rows
            progress: page.progress
            bookmarks: page.bookmarks
            downloads: page.downloads
            onActiveFocusChanged: if (activeFocus) page.zone = "list"
            onOpened: (row) => page.openAt(row.index)
            onMenu: (row) => page.chapterMenu(row)
            onLeaving: page.to("tabs")
            opacity: page.rise(340)
            transform: Translate { y: page.lift(340) }
        }
        Text {
            x: 120
            y: 800
            visible: page.tab === "chapters" && page.chapters.length > 0 && page.rows.length === 0
            text: qsTr("No chapters match")
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 26
        }
        Text {
            x: 120
            y: 800
            width: parent.width - 240
            visible: page.tab === "order" && family.error.length > 0
            text: family.error
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
            wrapMode: Text.Wrap
        }
        Spinner {
            x: 120
            y: 800
            visible: page.tab === "order" && !page.orderCards.length && !family.error
            size: 44
        }
        Item {
            // (Room for the frame around the one in focus.)
            x: 120 - 20
            y: 786 - 20
            width: parent.width - 240 + 40
            height: 1080 + 628 - 786 + 20
            clip: true
            visible: page.tab !== "chapters"
            TvGrid {
                id: moreGrid
                x: 20
                y: 20 - currentRow * rowPitch
                cardWidth: 216
                columnGap: 28
                columns: Math.max(4, Math.floor((parent.width - 40 + 28) / (216 + 28)))
                items: page.cards
                // The order opens on the title whose page this is.
                readonly property string listed: page.tab + (page.tab === "order" ? items.length > 0 : "")
                onListedChanged: current = Math.max(0, page.tab === "order" ? items.findIndex(c => c.here) : 0)
                Behavior on y { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                onActiveFocusChanged: if (activeFocus) page.zone = "more"
                onLeaving: (d) => { if (d === "up") page.to(page.stopCount ? "tabs" : "buttons") }
                onOpened: (card) => {
                    if (!card.part) readFrom.get().start(card.item)
                    else if (!card.part.open) family.open(card.part, null)
                }
            }
        }
        Spinner {
            x: 120
            y: 720
            visible: page.loading
            size: 44
        }
    }
    LazyPanel { id: readFrom; ReadFromDialog {} }
}
