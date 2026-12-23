import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Details page shared by comics and novels: header, actions and a fast
// chapter list with read state, downloads and multi-select.
Item {
    id: page
    property string media: "comic"
    property string url
    property var summary: ({})
    property bool autoResume: false
    // With autoResume: this chapter, not where the reader left off.
    property string startKey: ""
    function begin() {
        const at = startKey ? chapters.findIndex(c => c.key === startKey) : -1
        if (at >= 0) openAt(at)
        else openResume()
    }
    readonly property Flickable scroller: list

    property var task: load()
    property string filter: ""
    property bool selecting: false
    // Chapters, Reviews or Discussion.
    property string tab: "chapters"
    // Chapters are one list that fills in as it scrolls, or (a setting)
    // ten at a time (issue #17).
    readonly property bool paged: App.settings.chapterList === "pages"
    readonly property int perPage: 10
    property int pageIndex: 0
    // A comic or book file on this device: nothing to download or open online.
    readonly property bool local: String(url).startsWith("file:")
    readonly property bool onlineOnly: series.source === "wtr-lab"
    property var selection: ({})

    function openResume() {
        const key = summary.resumeUnit
        const target = key ? chapters.findIndex(c => c.key === key && !c.removed && !progress[c.key]?.completed) : -1
        openAt(target >= 0 ? target : resumeInfo.index)
    }

    function load() {
        return media === "novel" ? Novels.book(url, summary) : Comics.series(url, summary)
    }

    readonly property var series: {
        const base = Object.assign({ media: media, sourceUrl: url }, summary)
        if (task && task.ok) return Object.assign(base, task.result.series)
        return base
    }
    readonly property string seriesId: series.id || (media === "novel" ? Novels.seriesId(url) : Comics.seriesId(url))
    // With the reader's own title, cover and details over the source's.
    readonly property var shown: { App.dependOn(page.libraryRevision); return Library.shown(Object.assign({}, series, { id: seriesId })) }
    // Until the site answers, the chapter list saved last time (if any).
    readonly property var storedChapters: Library.storedUnits(seriesId)
    readonly property var chapters: task && task.ok ? task.result.chapters : storedChapters
    // The library as of when this page was last in sight: while a reader or
    // the player sits on top, progress saves every few seconds and would
    // re-query and re-sort this page each time, out of sight.
    property int libraryRevision: Library.revision
    Connections {
        target: Library
        function onChanged() { if (page.visible) page.libraryRevision = Library.revision }
    }
    onVisibleChanged: if (visible) libraryRevision = Library.revision
    readonly property var progress: { App.dependOn(page.libraryRevision); return Library.progressMap(seriesId) }
    // Time spent in this series on every device, and what a chapter usually
    // takes (Activity.seriesTime): read again whenever the page shows.
    property var timeSpent: null
    // What readers of this went on to (AniList's recommendations), asked
    // once the series is known; read through "Read from" like the catalogue.
    property var relatedTask: null
    function loadRelated() {
        if (relatedTask || local || !(series.title || (series.extra && series.extra.anilist))) return
        relatedTask = Comics.related(series, media === "novel" ? "novel" : "comic")
    }
    readonly property var related: relatedTask && relatedTask.ok ? relatedTask.result : []
    // Once the series is fetched (or could not be), which can bring its AniList id.
    readonly property bool fetched: !task || !task.loading
    onFetchedChanged: if (fetched) loadRelated()
    // A slow source is not waited for long: the name is enough to go on.
    Timer { id: relatedWait; interval: 3000; onTriggered: page.loadRelated() }
    onLibraryRevisionChanged: loadTime()
    function loadTime() {
        if (!seriesId) return
        const task = Activity.seriesTime(seriesId)
        task.finished.connect((result) => page.timeSpent = result)
    }
    function durationText(seconds) {
        const h = Math.floor(seconds / 3600), m = Math.floor((seconds % 3600) / 60)
        return h >= 10 ? qsTr("%1 h").arg(h) : h > 0 ? qsTr("%1 h %2 min").arg(h).arg(m) : qsTr("%1 min").arg(Math.max(1, m))
    }
    readonly property string timeDetail: {
        const t = timeSpent
        if (!t || t.seconds < 60) return ""
        const parts = [qsTr("Read for %1").arg(durationText(t.seconds))]
        if (t.perUnit > 0) {
            parts.push(qsTr("about %1 a chapter").arg(durationText(t.perUnit)))
            const left = chapters.filter(c => !isRead(c)).length
            if (left > 1) parts.push(qsTr("%1 to catch up").arg(durationText(t.perUnit * left)))
        }
        return parts.join(" · ")
    }
    // Export as EPUB, while it runs and once it is saved.
    property var epubTask: null
    Connections {
        target: page.epubTask
        function onFinished(result) {
            if (result.shared) return
            Router.toast(qsTr("Saved %1 chapters as %2").arg(result.chapters).arg(String(result.path).replace(/^.*[\\/]/, "")), "success",
                         { label: qsTr("Show"), run: () => App.openFolder(String(result.path).replace(/[\\/][^\\/]*$/, "")) })
        }
        function onFailed(error) { Router.toast(error, "error") }
    }
    readonly property var downloads: { App.dependOn(Downloads.revision); return Downloads.states(seriesId) }
    // Save as EPUB: the chapters already downloaded, or all of them (the
    // missing ones download first, then the book is made).
    property bool epubPending: false
    readonly property int downloadedCount: chapters.filter(c => downloads[c.key] && downloads[c.key].status === "done").length
    function epubMenu(anchor) {
        const missing = chapters.filter(c => !(downloads[c.key] && downloads[c.key].status === "done"))
        const items = []
        if (downloadedCount > 0)
            items.push({ text: qsTr("Save the %1 downloaded chapters").arg(downloadedCount), icon: "file-text",
                         run: () => page.epubTask = Downloads.exportEpub(page.seriesId) })
        if (missing.length > 0)
            items.push({ text: qsTr("Download all %1 chapters, then save").arg(chapters.length), icon: "download", run: () => {
                download(missing)
                epubPending = true
            } })
        if (epubPending)
            items.push({ text: qsTr("Stop waiting for the downloads"), icon: "x", run: () => epubPending = false })
        if (items.length === 1 && !epubPending && downloadedCount === chapters.length) return items[0].run()
        chapterMenu.openAt(anchor, 0, anchor.height, items)
    }
    // What the header offers besides reading and the library.
    readonly property var headerActions: {
        const novel = media === "novel"
        const pinned = Theme.retro && Retro.isPinned(seriesId)
        const builtIn = !!series.source && !(novel ? Novels.isExtension(series.source) : Comics.isExtension(series.source))
        App.dependOn(page.libraryRevision)
        const item = () => ({ id: seriesId, media: media, title: series.title || "", cover: series.cover || "", source: series.source || "",
                              sourceLabel: series.sourceLabel || "", sourceUrl: url, extra: series.extra || {} })
        return [
            // Novels: listen without the reader (it goes on with the screen
            // off, and the mini player has it).
            { visible: !onlineOnly && novel && Speech.available && chapters.length > 0, quick: true, icon: "volume-2", text: qsTr("Listen"), run: () => listen() },
            { visible: !local && Trackers.anyConnected, quick: true, icon: "link", text: qsTr("Tracking"), run: () => tracking.open() },
            local ? { quick: true, icon: "folder-open", text: qsTr("Show in its folder"), run: () => App.openFolder(App.localPath(String(url).replace(/\/[^\/]*$/, ""))) }
                  : { quick: true, icon: "external-link", text: qsTr("Open on the website"), run: () => openWebsite() },
            // Found on a built-in source: read it from an installed extension.
            { visible: !local && builtIn && (novel ? Novels.hasExtensions() : Comics.hasExtensions()), icon: "puzzle", text: qsTr("Find it on my extensions"),
              run: () => readFrom.get().start(migrate.get().itemFor(item()), true) },
            { visible: !local, icon: "arrow-right-left", text: qsTr("Move to another source"), run: () => migrate.get().start([item()]) },
            // The book for e-readers, from the chapters downloaded, or after
            // downloading the rest.
            { visible: !onlineOnly && novel && chapters.length > 0, icon: "file-text", text: epubPending ? qsTr("Downloading for the EPUB…") : qsTr("Save as EPUB"),
              run: (anchor) => epubMenu(anchor) },
            saved && !local ? Router.muteEntry(seriesId) : { visible: false },
            { icon: "pencil", text: qsTr("Edit details"), run: () => editDetails.get().start(shown, seriesId, coverReferer) },
            // Retro: a tile for it on the hub.
            { visible: Theme.retro, icon: pinned ? "pin-off" : "pin", text: pinned ? qsTr("Unpin from the hub") : qsTr("Pin to the hub"),
              run: () => pinned ? Retro.unpin(seriesId)
                                : Retro.pin(Object.assign({}, series, { id: seriesId, media: media, sourceUrl: url, referer: coverReferer }), "medium") },
            { icon: "refresh-cw", text: qsTr("Refresh"), run: () => { task = load() } }
        ]
    }
    function openWebsite() {
        if (/^https?:/.test(url)) return App.openUrl(url)
        // Extensions' and plugins' links are their own paths.
        const found = media === "novel" ? Novels.webUrl(url) : Comics.webUrl(url)
        found.finished.connect((link) => App.openUrl(link))
        found.failed.connect((error) => Router.toast(error, "error"))
    }
    function listen() {
        const at = Math.max(0, Math.min(chapters.length - 1, resumeInfo.index))
        const last = Library.lastProgress(seriesId)
        const block = last && last.unitKey === chapters[at].key && last.position ? (last.position.block || -1) : -1
        ReadAloud.start(Object.assign({}, series, { id: seriesId, media: "novel", sourceUrl: url }), chapters, at, [], block)
    }
    // Once every chapter has finished (or failed): the book.
    onDownloadsChanged: {
        if (!epubPending) return
        const busy = chapters.some(c => !downloads[c.key] || (downloads[c.key].status !== "done" && downloads[c.key].status !== "failed"))
        if (busy) return
        epubPending = false
        if (downloadedCount > 0) epubTask = Downloads.exportEpub(seriesId)
        else Router.toast(qsTr("No chapter downloaded, so there is no EPUB to save."), "error")
    }
    readonly property bool saved: { App.dependOn(page.libraryRevision); return Library.isSaved(seriesId) }
    readonly property var bookmarks: { App.dependOn(page.libraryRevision); return Library.bookmarks(seriesId) }
    // This series' own chapter list settings: sort and filters.
    readonly property var chapterSettings: { App.dependOn(page.libraryRevision); return Library.seriesSettings(seriesId) }
    readonly property bool descending: chapterSettings.sort !== "asc"
    readonly property bool onlyUnread: chapterSettings.onlyUnread === true
    readonly property bool onlyDownloaded: chapterSettings.onlyDownloaded === true
    readonly property bool onlyBookmarked: chapterSettings.onlyBookmarked === true
    readonly property string scanlator: chapterSettings.scanlator || ""
    // Groups whose chapters are hidden (from Mihon's excluded scanlators).
    readonly property var hiddenScanlators: chapterSettings.hiddenScanlators ? Array.from(chapterSettings.hiddenScanlators) : []
    readonly property int filtersOn: (onlyUnread ? 1 : 0) + (onlyDownloaded ? 1 : 0) + (onlyBookmarked ? 1 : 0) + (scanlator ? 1 : 0)
                                     + (hiddenScanlators.length > 0 ? 1 : 0)
    // The groups that translated chapters here, most chapters first.
    readonly property var scanlators: {
        const counts = {}
        for (const c of chapters) if (c.scanlator) counts[c.scanlator] = (counts[c.scanlator] || 0) + 1
        return Object.keys(counts).sort((a, b) => counts[b] - counts[a])
    }
    function setChapterSetting(key, value) { Library.setSeriesSetting(seriesId, key, value) }
    // The groups in the reader's preferred order (Router.readingOrder):
    // those put in order first, then the rest, most chapters first.
    readonly property var groupOrder: {
        const own = (chapterSettings.groupOrder || []).filter(s => scanlators.indexOf(s) >= 0)
        return own.concat(scanlators.filter(s => own.indexOf(s) < 0))
    }
    function moveGroup(at, by) {
        const next = groupOrder.slice()
        const to = at + by
        if (to < 0 || to >= next.length) return
        next.splice(to, 0, next.splice(at, 1)[0])
        setChapterSetting("groupOrder", next.slice(0, Math.max(to, at) + 1))
    }
    // Volumes, chapters and extras, told apart by their titles: tabs above
    // the list when there is more than one kind.
    readonly property var unitParts: chapters.length ? App.chapterParts(chapters.map(c => c.title || "")) : []
    readonly property var sourceGaps: media === "comic" && !local ? ReadingTools.sourceGaps(chapters, unitParts) : ({})
    readonly property var partOptions: {
        const counts = { volume: 0, chapter: 0, extra: 0 }
        for (const p of unitParts) counts[p]++
        const labels = { volume: qsTr("Volumes"), chapter: qsTr("Chapters"), extra: qsTr("Extras") }
        return ["volume", "chapter", "extra"].filter(k => counts[k] > 0).map(k => ({ value: k, label: labels[k] + " " + counts[k] }))
    }
    // The one chosen for this series, else the one you are reading in,
    // else Chapters.
    readonly property string part: {
        if (partOptions.length < 2) return ""
        const chosen = chapterSettings.part || ""
        if (partOptions.some(o => o.value === chosen)) return chosen
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey && unitParts[resumeInfo.index]) return unitParts[resumeInfo.index]
        return partOptions.some(o => o.value === "chapter") ? "chapter" : partOptions[0].value
    }
    // Rows, or a grid: two or more chapters to a line.
    readonly property bool grid: (chapterSettings.layout || App.settings.chapterLayout || "list") === "grid"
    readonly property int columns: grid ? Math.max(2, Math.floor((list.width - 2 * Theme.gutter) / 240)) : 1
    readonly property string coverReferer: media === "comic" ? Comics.imageReferer(url) : ""
    // Comick's catalogue id: the comic's own when opened from the catalogue,
    // else its title matched there. It ties the series to its comments and
    // reviews, shared by every source of it.
    readonly property string ownCatalogId: (series.extra && series.extra.hid) || summary.hid || ""
    readonly property var comickTask: media === "comic" && !ownCatalogId && seriesId
        ? Trackers.comickFor(seriesId, series.title || "") : null
    readonly property string catalogId: ownCatalogId || (comickTask && comickTask.ok ? comickTask.result : "")

    readonly property var resumeInfo: {
        App.dependOn(page.libraryRevision)
        if (chapters.length === 0) return { index: 0, label: page.media === "novel" ? qsTr("Start reading") : qsTr("Start reading"), detail: "" }
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = chapters.findIndex(c => c.key === last.unitKey)
            if (i >= 0) {
                // The next one as the reader goes (group filters, one copy
                // of each chapter).
                const order = Router.readingOrder(seriesId, chapters, i)
                const next = order.positions[order.index + 1]
                if (last.completed && next !== undefined)
                    return { index: next, label: qsTr("Continue"), detail: qsTr("Next: ") + chapters[next].title }
                if (last.completed)
                    return { index: i, label: qsTr("Read again"), detail: qsTr("You finished ") + chapters[i].title }
                return { index: i, label: qsTr("Continue"), detail: chapters[i].title + (last.percent > 0.02 ? " · " + Math.round(last.percent * 100) + "%" : "") }
            }
        }
        return { index: 0, label: qsTr("Start reading"), detail: chapters[0].title }
    }

    readonly property var rows: {
        const out = []
        const f = filter.trim().toLowerCase()
        const hidden = {}
        for (const name of hiddenScanlators) hidden[name] = true
        for (let i = 0; i < chapters.length; ++i) {
            const c = chapters[i]
            if (f && !(c.title || "").toLowerCase().includes(f) && String(c.number) !== f) continue
            if (onlyUnread && progress[c.key] && progress[c.key].completed) continue
            if (onlyDownloaded && !(downloads[c.key] && downloads[c.key].status === "done")) continue
            if (onlyBookmarked && !bookmarks[c.key]) continue
            if (scanlator && c.scanlator !== scanlator) continue
            if (hidden[c.scanlator]) continue
            if (part && unitParts[i] !== part) continue
            out.push({ unit: c, index: i })
        }
        return descending ? out.reverse() : out
    }
    readonly property int pageCount: paged ? Math.max(1, Math.ceil(rows.length / perPage)) : 1
    readonly property var pageRows: paged ? rows.slice(pageIndex * perPage, (pageIndex + 1) * perPage) : rows
    readonly property var shownRows: tab === "chapters" ? pageRows : []
    // What the list shows: one row each, or lines of `columns` cells.
    // Other tabs keep one empty line: a ListView without rows goes back to
    // its top whenever its header changes height (the tab's own content
    // loading), which threw the reader up to the details.
    readonly property var shownLines: {
        if (tab !== "chapters") return [{ cells: [], spacer: true }]
        if (columns < 2) return shownRows
        const out = []
        for (let i = 0; i < shownRows.length; i += columns) out.push({ cells: shownRows.slice(i, i + columns) })
        return out
    }
    onShownLinesChanged: list.show(shownLines)
    // Opens on the page of the chapter you are on.
    function showCurrentPage() {
        if (!rows || !resumeInfo) return
        // Nothing read yet: the first page.
        const last = Library.lastProgress(seriesId)
        const at = last && last.unitKey ? rows.findIndex(r => r.index === resumeInfo.index) : -1
        pageIndex = !paged || filter.trim() || at < 0 ? 0 : Math.floor(at / perPage)
    }
    onFilterChanged: showCurrentPage()
    onFiltersOnChanged: showCurrentPage()
    onScanlatorChanged: showCurrentPage()
    onPartChanged: showCurrentPage()
    onPageCountChanged: if (pageIndex >= pageCount) pageIndex = pageCount - 1
    onDescendingChanged: showCurrentPage()
    onChaptersChanged: showCurrentPage()
    onPagedChanged: showCurrentPage()
    // Another page: its first chapter at the top, if the list was scrolled
    // past it (positionViewAtBeginning would go above the details).
    onPageIndexChanged: Qt.callLater(() => {
        if (list.contentY - list.originY > (list.headerItem ? list.headerItem.height : 0)) list.positionViewAtIndex(0, ListView.Beginning)
    })

    function openAt(index) {
        if (index < 0 || index >= chapters.length) return
        Library.markSeen(seriesId)
        if (media === "novel") Router.openNovelReader(shown, chapters, index)
        else Router.openComicReader(shown, chapters, index)
    }

    function toggleSave() {
        if (saved) {
            Router.unsave(Object.assign({}, series, { id: seriesId }))
        } else {
            Library.save(series)
            Router.toast(qsTr("Added to your library"), "success", { label: qsTr("View"), run: () => Router.go("library") })
        }
    }

    function selectedUnits() { return chapters.filter(c => selection[c.key]) }
    function endSelection() { selecting = false; selection = ({}); lastPicked = -1 }
    // Picking: a tap picks one, a long press everything between the last
    // one picked and it (as listed, filters included).
    property int lastPicked: -1
    function pick(index, on) {
        const s = Object.assign({}, selection)
        const key = chapters[index].key
        if (on === undefined ? s[key] : !on) delete s[key]
        else s[key] = true
        selection = s
        lastPicked = index
    }
    function pickRange(index) {
        if (lastPicked < 0) return pick(index, true)
        const lo = Math.min(lastPicked, index), hi = Math.max(lastPicked, index)
        const s = Object.assign({}, selection)
        for (const r of rows)
            if (r.index >= lo && r.index <= hi) s[r.unit.key] = true
        selection = s
        lastPicked = index
    }
    function startPicking(index) {
        selecting = true
        selection = ({})
        lastPicked = -1
        if (index !== undefined && index >= 0) pick(index, true)
    }
    function isDownloaded(c) { return !!(downloads[c.key] && downloads[c.key].status === "done") }
    function isRead(c) { return !!(progress[c.key] && progress[c.key].completed) }
    // The download button's quick picks, in reading order.
    function eligibleChapters(units) {
        return units.filter(u => (!scanlator || u.scanlator === scanlator)
                            && !hiddenScanlators.includes(u.scanlator))
    }
    function downloadMenu(anchor) {
        const eligible = eligibleChapters(chapters)
        const batch = ReadingTools.batch(eligible, downloads, progress)
        const unread = batch.unread, missing = batch.missing
        const limit = Downloads.aheadLimit(seriesId)
        quickDownloads.openAt(anchor, 0, anchor.height, ReadingTools.retryItems(batch).concat([
            { text: qsTr("Next %1 unread").arg(Math.min(5, unread.length)), icon: "download", enabled: unread.length > 0, run: () => download(unread.slice(0, 5)) },
            { text: qsTr("Next %1 unread").arg(Math.min(10, unread.length)), icon: "download", enabled: unread.length > 5, run: () => download(unread.slice(0, 10)) },
            { text: qsTr("All %1 unread").arg(unread.length), icon: "download", enabled: unread.length > 0, run: () => download(unread) },
            { text: qsTr("Everything not downloaded (%1)").arg(missing.length), icon: "download", enabled: missing.length > 0, run: () => download(missing) },
            null,
            { text: qsTr("Choose chapters…"), icon: "list-checks", run: () => startPicking() },
            { text: limit ? qsTr("Download ahead · %1 max").arg(limit) : qsTr("Download ahead · Off"),
              icon: "download", run: () => aheadMenu.openAt(anchor, 0, anchor.height, [0, 10, 25].map(n => ({
                  text: n ? qsTr("Next 2 on Wi-Fi · %1 max").arg(n) : qsTr("Off"),
                  checked: n === limit, run: () => Downloads.setAheadLimit(seriesId, n)
              }))) }
        ]))
    }
    ActionMenu { id: quickDownloads }
    ActionMenu { id: aheadMenu }
    // Everything before a chapter, in reading order.
    function before(index) { return chapters.slice(0, index) }
    function showMenu(row, x, y, unit, index) {
        const read = progress[unit.key] && progress[unit.key].completed
        const marked = !!bookmarks[unit.key]
        const dl = downloads[unit.key]
        const items = [
            { text: qsTr("Pick from here"), icon: "list-checks", run: () => startPicking(index) },
            null,
            { text: marked ? qsTr("Remove bookmark") : qsTr("Bookmark"), icon: marked ? "bookmark-check" : "bookmark-plus",
              run: () => Library.setBookmarked(seriesId, [unit.key], !marked) },
            { text: read ? qsTr("Mark unread") : qsTr("Mark read"), icon: read ? "eye-off" : "eye",
              run: () => Library.markUnits(series, [unit], !read) },
            { text: qsTr("Mark previous as read"), icon: "check-check", enabled: index > 0,
              run: () => Router.markUnits(Object.assign({}, series, { id: seriesId }), before(index), true) },
            { text: qsTr("Mark previous as unread"), icon: "undo-2", enabled: index > 0,
              run: () => Router.markUnits(Object.assign({}, series, { id: seriesId }), before(index), false) }
        ]
        // Computers: this chapter in a window of its own.
        if (Router.windows && !onlineOnly)
            items.unshift({ text: qsTr("Read in a new window"), icon: "external-link",
                            run: () => { Library.markSeen(seriesId); const order = Router.readingOrder(seriesId, chapters, index)
                                         Router.openWindow(media === "novel" ? "pages/NovelReader.qml" : "pages/ComicReader.qml",
                                                           { series: series, chapters: order.chapters, index: order.index }) } }, null)
        if (!local && !onlineOnly) {
            items.push(null)
            items.push(dl && dl.status === "done"
                ? { text: qsTr("Remove download"), icon: "trash", danger: true, run: () => removal.get().ask(page.seriesId, [unit]) }
                : { text: qsTr("Download"), icon: "download", run: () => download([unit]) })
            items.push({ text: qsTr("Download from here on"), icon: "download",
                         run: () => download(ReadingTools.batch(eligibleChapters(chapters.slice(index)), downloads, progress).missing) })
        }
        if (page.saved) items.push({ text: qsTr("Other editions"), icon: "book-open",
            run: () => Router.shell.push("pages/ReadingIndex.qml", { origin: Object.assign({}, page.shown, { id: page.seriesId, media: page.media }), target: unit }) })
        chapterMenu.openAt(row, x, y, items)
    }

    function download(units) {
        if (onlineOnly || units.length === 0) return
        Downloads.enqueue(series, units)
        Router.toast(qsTr("Downloading ") + units.length + (units.length === 1 ? qsTr(" chapter") : qsTr(" chapters")))
    }

    // Continue straight from the saved chapter list; the fresh one replaces
    // it on this page when it arrives.
    Component.onCompleted: {
        // A value from here on, not a binding that follows every change.
        libraryRevision = Library.revision
        loadTime()
        if (fetched) Qt.callLater(loadRelated)
        else relatedWait.start()
        // Opening a series sees its new chapters (the badges go) without
        // marking any read.
        if (seriesId) Library.markSeen(seriesId)
        if (autoResume && storedChapters.length > 0) {
            autoResume = false
            Qt.callLater(page.begin)
        }
    }

    Connections {
        target: page.task
        function onFinished() {
            // The header grows once details arrive; keep the page at its top
            // unless the reader has already scrolled.
            if (!list.moving && list.contentY - list.originY < 40)
                Qt.callLater(() => list.positionViewAtBeginning())
            if (page.autoResume) {
                page.autoResume = false
                page.begin()
            }
        }
    }

    LazyPanel { id: removal; RemoveDownloadsDialog { onRemoved: if (page.selecting) page.endSelection() } }
    ActionMenu { id: chapterMenu }

    // The chapter list's filters, saved with the series.
    LazyPanel {
        id: chapterFilters
        Popup {
            enter: Motion.popIn
            exit: Motion.popOut
            parent: Overlay.overlay
            x: Math.max(8, Math.min(filterAnchor.x, (parent ? parent.width : 400) - width - 8))
            // (Many groups made it taller than the window.)
            readonly property real top: 8 + (parent ? parent.SafeArea.margins.top : 0)
            readonly property real room: (parent ? parent.height - parent.SafeArea.margins.bottom : 600) - top - 8
            height: Math.min(implicitHeight, room)
            y: Math.max(top, Math.min(filterAnchor.y, top + room - height))
            property point filterAnchor: Qt.point(0, 0)
            width: 300
            padding: 14
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            background: SurfacePanel {
                radius: Theme.radiusLg
                fill: Theme.surface
                border.width: 1
                border.color: Theme.borderStrong
            }
            contentItem: Flickable {
                id: filterFlick
                implicitHeight: filterColumn.implicitHeight
                contentHeight: filterColumn.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: contentHeight > height
                interactive: contentHeight > height
                ScrollBar.vertical: ScScrollBar {}
                Column {
                    id: filterColumn
                    width: filterFlick.width
                    spacing: 4
                    Repeater {
                        model: [{ key: "onlyUnread", label: qsTr("Unread only") },
                                { key: "onlyDownloaded", label: qsTr("Downloaded only"), hidden: page.local || page.onlineOnly },
                                { key: "onlyBookmarked", label: qsTr("Bookmarked only") }]
                        Item {
                            required property var modelData
                            visible: !modelData.hidden
                            width: parent.width
                            height: visible ? 40 : 0
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.modelData.label
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                            Toggle {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                checked: page.chapterSettings[parent.modelData.key] === true
                                onToggled: page.setChapterSetting(parent.modelData.key, checked ? true : null)
                            }
                        }
                    }
                    Text {
                        visible: page.scanlators.length > 1
                        topPadding: 8
                        text: qsTr("Translated by")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                    }
                    Select {
                        visible: page.scanlators.length > 1
                        width: parent.width
                        model: [{ value: "", label: qsTr("Every group") }].concat(page.scanlators.map(s => ({ value: s, label: s })))
                        value: page.scanlator
                        onPicked: (v) => page.setChapterSetting("scanlator", v || null)
                    }
                    SettingRow {
                        visible: page.media === "comic" && !page.local
                        width: parent.width
                        title: qsTr("Unified chapters")
                        description: !page.chapterSettings.unifiedChapters
                            ? qsTr("Missing chapters from your other sources.")
                            : page.task?.loading ? qsTr("Checking other sources…")
                            : page.task?.result?.offline ? qsTr("Showing saved chapters offline.")
                            : page.task?.result?.matchedSources ? qsTr("Matched sources: %1").arg(page.task.result.matchedSources)
                            : qsTr("No matching sources found. Showing the original chapters.")
                        Toggle {
                            checked: page.chapterSettings.unifiedChapters === true
                            enabled: !page.task?.loading
                            onToggled: {
                                page.setChapterSetting("unifiedChapters", checked ? true : null)
                                page.task = page.load()
                            }
                        }
                    }
                    SettingRow {
                        visible: page.scanlators.length > 1 || page.chapterSettings.completeOtherGroups === true
                        width: parent.width
                        title: qsTr("Mark other translations read")
                        Toggle {
                            checked: page.chapterSettings.completeOtherGroups === true
                            onToggled: page.setChapterSetting("completeOtherGroups", checked)
                        }
                    }
                    Text {
                        visible: page.scanlators.length > 1 || page.hiddenScanlators.length > 0
                        topPadding: 8
                        text: qsTr("Hide groups")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                    }
                    Flow {
                        visible: page.scanlators.length > 1 || page.hiddenScanlators.length > 0
                        width: parent.width
                        spacing: 6
                        Repeater {
                            // The groups here (most chapters first) and any hidden
                            // that have none here now; a long tail stays out.
                            model: page.scanlators.slice(0, 30).concat(page.hiddenScanlators.filter(s => page.scanlators.indexOf(s) < 0))
                            delegate: Chip {
                                required property string modelData
                                text: modelData
                                checkable: true
                                checked: page.hiddenScanlators.indexOf(modelData) >= 0
                                onClicked: {
                                    const next = page.hiddenScanlators.filter(s => s !== modelData)
                                    if (checked) next.push(modelData)
                                    page.setChapterSetting("hiddenScanlators", next.length ? next : null)
                                }
                            }
                        }
                    }
                    // Which group's copy the reader goes on with when a chapter is
                    // out by more than one.
                    Text {
                        visible: page.scanlators.length > 1
                        topPadding: 8
                        width: parent.width
                        text: qsTr("Preferred groups")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                    }
                    Text {
                        visible: page.scanlators.length > 1
                        width: parent.width
                        text: qsTr("Highest first")
                        color: Theme.textFaint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        wrapMode: Text.Wrap
                    }
                    Column {
                        visible: page.scanlators.length > 1
                        width: parent.width
                        Repeater {
                            model: page.groupOrder.slice(0, 12)
                            delegate: Item {
                                required property string modelData
                                required property int index
                                width: parent.width
                                height: 36
                                Text {
                                    anchors.left: parent.left
                                    anchors.right: moveButtons.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: (parent.index + 1) + ".  " + parent.modelData
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textSm
                                    elide: Text.ElideRight
                                }
                                Row {
                                    id: moveButtons
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    IconButton {
                                        diameter: 30
                                        iconName: "chevron-up"
                                        enabled: parent.parent.index > 0
                                        opacity: enabled ? 1 : 0.35
                                        tip: qsTr("Higher")
                                        onClicked: page.moveGroup(parent.parent.index, -1)
                                    }
                                    IconButton {
                                        diameter: 30
                                        iconName: "chevron-down"
                                        enabled: parent.parent.index < Math.min(12, page.groupOrder.length) - 1
                                        opacity: enabled ? 1 : 0.35
                                        tip: qsTr("Lower")
                                        onClicked: page.moveGroup(parent.parent.index, 1)
                                    }
                                }
                            }
                        }
                    }
                    ScButton {
                        visible: page.filtersOn > 0
                        topPadding: 8
                        compact: true
                        variant: "ghost"
                        iconName: "funnel-x"
                        text: qsTr("Clear filters")
                        onClicked: {
                            for (const k of ["onlyUnread", "onlyDownloaded", "onlyBookmarked", "scanlator", "hiddenScanlators"]) page.setChapterSetting(k, null)
                        }
                    }
                }
            }
        }
    }

    LazyPanel {
        id: tracking
        TrackingDialog {
            seriesId: page.seriesId
            media: page.media
            seriesTitle: page.series.title || ""
        }
    }

    LazyPanel { id: readFrom; ReadFromDialog {} }
    LazyPanel { id: editDetails; EditDetailsDialog {} }

    LazyPanel {
        id: migrate
        MigrateDialog {
            onMigrated: (result) => {
                // The series lives on the new source now: its page replaces this one.
                Router.back()
                Router.openSeries(result.series, null)
            }
        }
    }

    ListView {
        flickDeceleration: Motion.flickDeceleration
        WheelScroll {}
        id: list
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        cacheBuffer: 1200
        reuseItems: true
        ScrollBar.vertical: ScScrollBar {}
        // Once the tabs have been switched, room below them for a whole
        // screen, so a short tab (Reviews loading) keeps them in place.
        property bool keepTabs: false
        property real tabsAt: 0   // the tab row's top, from the list's top
        bottomMargin: (keepTabs ? Math.max(40, height - contentHeight + tabsAt) : 40) + GlassScene.clearance

        Component.onCompleted: {
            GlassScene.track(list)
            show(page.shownLines)
            Qt.callLater(() => { if (headerItem) Router.shell.land(headerItem.details.coverItem) })
        }

        // A new model array puts a ListView back at its very top, above the
        // details, so reversing the order or a fresh chapter list jumped
        // there (issue #18): keep where the reader was.
        // The header grows as details and pictures arrive; until the
        // reader scrolls, the page stays at its top.
        property bool touched: false
        onMovementStarted: {
            touched = true
            holdTabs = false
        }
        property bool shown: false
        // Another tab: the tab row stays where it was on screen, at the top
        // if the reader had scrolled past it, instead of the page jumping
        // back up to the details as the rows change.
        function switchTab(value) {
            if (value === page.tab || !headerItem) return
            const top = headerItem.tabs.mapToItem(contentItem, 0, 0).y
            tabsOnScreen = Math.max(0, top - contentY)
            touched = true
            tabsAt = top - originY
            keepTabs = true
            holdTabs = true
            page.tab = value
            placeTabs()
            Qt.callLater(placeTabs)
        }
        // Where the tab row stays until the reader scrolls: the tab's content
        // arriving changes the header's height and moves it.
        property bool holdTabs: false
        property real tabsOnScreen: 0
        function placeTabs() {
            if (!headerItem || !holdTabs) return
            const top = headerItem.tabs.mapToItem(contentItem, 0, 0).y
            tabsAt = top - originY
            contentY = top - tabsOnScreen
        }
        function show(rows) {
            const y = contentY
            const atTop = !shown || y <= originY + 1
            model = rows
            shown = true
            if (atTop) positionViewAtBeginning()
            else contentY = Math.max(originY, Math.min(y, originY + contentHeight + bottomMargin - height))
        }

        header: Column {
            readonly property alias details: details
            readonly property alias tabs: tabRow
            width: list.width
            spacing: 0
            onHeightChanged: {
                if (!list.touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
                else if (list.holdTabs) Qt.callLater(list.placeTabs)
            }

            DetailsHeader {
                id: details
                series: page.shown
                coverReferer: page.coverReferer
                kicker: (page.series.sourceLabel || page.series.source || "") + (page.media === "novel" ? qsTr(" · Novel") : qsTr(" · Comic"))
                meta: [
                    page.shown.status,
                    page.chapters.length === 1 ? qsTr("1 chapter") : page.chapters.length ? qsTr("%1 chapters").arg(page.chapters.length) : "",
                    page.series.type,
                    page.series.rating ? "★ " + page.series.rating : "",
                    page.task && page.task.ok && page.task.result.offline ? qsTr("Offline copy") : ""
                ]
                primaryText: page.resumeInfo.label
                primaryDetail: page.resumeInfo.detail
                timeDetail: page.timeDetail
                busy: page.task ? page.task.loading && page.chapters.length === 0 : false
                saved: page.saved
                onPrimary: page.openAt(page.resumeInfo.index)
                onToggleSaved: page.toggleSave()

                actions: page.headerActions
            }

            // A connected tracker that could not find this series by its
            // titles: one tap to pick the entry.
            Rectangle {
                id: missNotice
                readonly property var misses: { App.dependOn(Trackers.services, page.libraryRevision); return page.local ? [] : Trackers.misses(page.seriesId) }
                readonly property var names: misses.map(k => k === "comick" ? qsTr("Comick") : (Trackers.services.find(s => s.key === k) || { label: k }).label)
                visible: misses.length > 0
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                height: visible ? missRow.implicitHeight + 24 : 0
                radius: Theme.radiusLg
                color: Theme.surface
                border.width: 1
                border.color: Theme.border
                Row {
                    id: missRow
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 28
                    spacing: 12
                    Icon { anchors.verticalCenter: parent.verticalCenter; name: "link-2"; color: Theme.warning; size: 18 }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 30 - pickButton.width - 24
                        text: qsTr("%1 could not find this by its title, so progress is not sent there.").arg(missNotice.names.join(", "))
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                    }
                    ScButton {
                        id: pickButton
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        text: qsTr("Pick the entry")
                        onClicked: tracking.get().pick(missNotice.misses[0])
                    }
                }
            }

            // The same story as an anime or a novel, and where each season
            // leaves off here.
            StoryPanel {
                visible: !page.local && forms.length > 0
                width: list.width
                bottomPadding: visible ? 8 : 0
                seriesId: page.local ? "" : page.seriesId
                media: page.media
                title: page.series.title || ""
                onOpenChapter: (number) => {
                    const index = page.chapters.findIndex(c => Number(c.number) === number)
                    if (index >= 0) page.openAt(index)
                    else Router.toast(qsTr("Chapter %1 is not on this source yet").arg(number))
                }
            }

            Shelf {
                visible: page.related.length > 0
                width: list.width
                title: qsTr("You might also like")
                items: page.related
                subtitleFor: (it) => [it.type, it.year || ""].filter(s => s).join(" · ")
                onOpened: (it, cover) => readFrom.get().start(it)
            }

            Item {
                id: tabRow
                width: list.width
                height: Theme.compact ? 52 : 60
                Segmented {
                    fill: !page.local && tabRow.width < 410
                    width: fill ? Math.max(1, tabRow.width - 2 * Theme.gutter) : implicitWidth
                    x: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    options: page.local
                        ? [{ value: "chapters", label: qsTr("Chapters") }, { value: "notes", label: qsTr("Notes") }]
                        : [{ value: "chapters", label: qsTr("Chapters") },
                           { value: "reviews", label: qsTr("Reviews") },
                           { value: "discussion", label: qsTr("Discussion") },
                           { value: "notes", label: qsTr("Notes") }]
                    value: page.tab
                    onPicked: (v) => list.switchTab(v)
                }
            }

            Loader {
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                active: page.tab === "reviews"
                visible: active
                sourceComponent: Reviews {
                    media: page.media
                    title: page.series.title || ""
                    comickHid: page.catalogId
                    url: page.url
                }
            }
            Loader {
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                active: page.tab === "discussion"
                visible: active
                sourceComponent: Discussion {
                    media: page.media
                    title: page.series.title || ""
                    comickHid: page.catalogId
                    url: page.url
                }
            }
            Loader {
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                active: page.tab === "notes"
                visible: active
                sourceComponent: SeriesNotes {
                    seriesId: page.seriesId
                    media: page.media
                    series: Object.assign({}, page.shown, { id: page.seriesId, media: page.media, sourceUrl: page.url })
                    chapters: page.chapters
                }
            }

            ScButton {
                visible: page.tab === "notes" && page.saved
                x: Theme.gutter
                text: qsTr("Other editions")
                variant: "ghost"
                onClicked: Router.shell.push("pages/ReadingIndex.qml", { origin: Object.assign({}, page.shown, { id: page.seriesId, media: page.media }) })
            }
            Text {
                x: Theme.gutter
                width: list.width - 2 * x
                readonly property var gap: page.media !== "comic" && page.tab === "chapters"
                    ? ReadingTools.firstGap(page.chapters, page.scanlator, page.hiddenScanlators) : null
                visible: !!gap
                text: gap ? qsTr("Possible gap between chapters %1 and %2").arg(gap.from).arg(gap.to) : ""
                color: Theme.textMuted
                wrapMode: Text.Wrap
            }
            // Toolbar
            Item {
                width: list.width
                height: 56
                visible: page.tab === "chapters" && (page.chapters.length > 0 || (page.task && page.task.loading))
                Rectangle {
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    height: 1
                    color: Theme.border
                }
                Row {
                    x: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.chapters.length === 1 ? qsTr("1 chapter") : qsTr("%1 chapters").arg(page.chapters.length)
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textLg
                        font.weight: Font.DemiBold
                    }
                    OutsideList {
                        view: list
                        outside: page
                        visible: !Theme.compact
                        width: 200
                        height: 34
                        anchors.verticalCenter: parent.verticalCenter
                        SearchField {
                            width: parent.width
                            implicitHeight: 34
                            placeholderText: qsTr("Find chapter")
                            onTextChanged: page.filter = text
                        }
                    }
                }
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gutter - 6
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    IconButton {
                        iconName: "arrow-down-wide-narrow"
                        rotation: page.descending ? 0 : 180
                        tip: page.descending ? qsTr("Newest first") : qsTr("Oldest first")
                        Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                        onClicked: page.setChapterSetting("sort", page.descending ? "asc" : null)
                    }
                    IconButton {
                        id: filterButton
                        iconName: "funnel"
                        active: page.filtersOn > 0
                        tip: page.filtersOn > 0 ? qsTr("Filters (%1 on)").arg(page.filtersOn) : qsTr("Filter chapters")
                        onClicked: {
                            const p = filterButton.mapToItem(Overlay.overlay, filterButton.width - chapterFilters.get().width, filterButton.height + 6)
                            chapterFilters.get().filterAnchor = p
                            chapterFilters.open()
                        }
                    }
                    IconButton {
                        id: downloadsButton
                        visible: !page.local && !page.onlineOnly && page.chapters.length > 0
                        iconName: "download"
                        tip: qsTr("Download chapters")
                        onClicked: page.downloadMenu(downloadsButton)
                    }
                    // Picking chapters is left the way it was entered: by its X.
                    IconButton {
                        visible: page.selecting
                        iconName: "x"
                        active: true
                        tip: qsTr("Cancel")
                        onClicked: page.endSelection()
                    }
                    IconButton {
                        id: chaptersMore
                        visible: !page.selecting
                        iconName: "ellipsis"
                        tip: qsTr("More")
                        togglesPopup: chapterMenu
                        onClicked: if (!popupWasUp) chapterMenu.openAt(chaptersMore, 0, height + 6, [
                            { text: qsTr("Select chapters"), icon: "list-checks", run: () => page.startPicking() },
                            { text: qsTr("Mark all as read"), icon: "check", run: () => Router.markUnits(Object.assign({}, page.series, { id: page.seriesId }), page.chapters, true) },
                            { text: page.grid ? qsTr("Show as rows") : qsTr("Show as a grid"), icon: page.grid ? "rows-3" : "layout-grid",
                              run: () => page.setChapterSetting("layout", page.grid ? "list" : "grid") }])
                    }
                }
            }

            // Volumes / Chapters / Extras.
            Item {
                visible: page.tab === "chapters" && page.partOptions.length > 1
                width: list.width
                height: visible ? 48 : 0
                Segmented {
                    x: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    options: page.partOptions
                    value: page.part
                    onPicked: (v) => page.setChapterSetting("part", v)
                }
            }

            // What to do with the chapters picked.
            Flow {
                visible: page.selecting && page.tab === "chapters"
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                height: visible ? implicitHeight + 10 : 0
                spacing: 6
                readonly property int count: Object.keys(page.selection).length
                Text {
                    height: 32
                    verticalAlignment: Text.AlignVCenter
                    rightPadding: 6
                    text: parent.count === 0 ? qsTr("Tap to pick · hold for a range") : qsTr("%1 picked").arg(parent.count)
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
                ScButton {
                    compact: true
                    text: qsTr("All")
                    onClicked: {
                        const s = {}
                        for (const r of page.rows) s[r.unit.key] = true
                        page.selection = s
                    }
                }
                ScButton {
                    compact: true
                    text: qsTr("Unread")
                    onClicked: {
                        const s = {}
                        for (const r of page.rows)
                            if (!(page.progress[r.unit.key] && page.progress[r.unit.key].completed)) s[r.unit.key] = true
                        page.selection = s
                    }
                }
                ScButton {
                    visible: !page.local && !page.onlineOnly
                    compact: true
                    text: qsTr("Not downloaded")
                    onClicked: {
                        const s = {}
                        for (const r of page.rows)
                            if (!page.isDownloaded(r.unit)) s[r.unit.key] = true
                        page.selection = s
                    }
                }
                ScButton {
                    compact: true
                    text: qsTr("None")
                    visible: parent.count > 0
                    onClicked: { page.selection = ({}); page.lastPicked = -1 }
                }
                ScButton {
                    visible: !page.local && !page.onlineOnly
                    compact: true
                    variant: "primary"
                    iconName: "download"
                    text: qsTr("Download")
                    enabled: parent.count > 0
                    onClicked: { page.download(page.selectedUnits()); page.endSelection() }
                }
                ScButton {
                    compact: true
                    iconName: "eye"
                    text: qsTr("Mark read")
                    enabled: parent.count > 0
                    onClicked: { Router.markUnits(Object.assign({}, page.series, { id: page.seriesId }), page.selectedUnits(), true); page.endSelection() }
                }
                ScButton {
                    compact: true
                    iconName: "eye-off"
                    text: qsTr("Mark unread")
                    enabled: parent.count > 0
                    onClicked: { Router.markUnits(Object.assign({}, page.series, { id: page.seriesId }), page.selectedUnits(), false); page.endSelection() }
                }
                ScButton {
                    compact: true
                    iconName: "bookmark-plus"
                    text: qsTr("Bookmark")
                    enabled: parent.count > 0
                    onClicked: {
                        const keys = page.selectedUnits().map(c => c.key)
                        // All bookmarked already: the button takes them off.
                        Library.setBookmarked(page.seriesId, keys, !keys.every(k => page.bookmarks[k]))
                        page.endSelection()
                    }
                }
                ScButton {
                    visible: !page.local && !page.onlineOnly
                    compact: true
                    iconName: "trash"
                    text: qsTr("Remove downloads")
                    enabled: page.selectedUnits().some(c => page.downloads[c.key] && page.downloads[c.key].status === "done")
                    onClicked: removal.get().ask(page.seriesId, page.selectedUnits())
                }
            }

            // On phones the chapter search gets its own row.
            Item {
                visible: Theme.compact && page.tab === "chapters" && page.chapters.length > 10
                width: list.width
                height: visible ? 50 : 0
                OutsideList {
                    view: list
                    outside: page
                    x: Theme.gutter
                    width: parent.width - 2 * Theme.gutter
                    height: 40
                    visible: parent.visible
                    SearchField {
                        width: parent.width
                        implicitHeight: 40
                        placeholderText: qsTr("Find chapter")
                        onTextChanged: page.filter = text
                    }
                }
            }

            Flow {
                visible: page.tab === "chapters" && !page.local && !!page.task && page.task.done && !page.task.ok
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                spacing: 8
                ScButton {
                    text: qsTr("Extensions")
                    onClicked: Router.openExtensions()
                }
                ScButton {
                    visible: !!page.summary.id && !!page.summary.title
                    text: qsTr("Move to another source")
                    onClicked: migrate.get().start([Object.assign({}, page.series, { id: page.seriesId, media: page.media, sourceUrl: page.url })])
                }
            }
            StateView {
                width: list.width
                height: visible ? 220 : 0
                // Only on the chapters tab (StateView shows itself when needed).
                task: page.tab === "chapters" ? page.task : null
                empty: page.tab === "chapters" && page.task && page.task.ok && (page.chapters.length === 0 || page.rows.length === 0)
                emptyTitle: page.chapters.length > 0 ? qsTr("No chapters match") : qsTr("No chapters available")
                emptyText: page.chapters.length > 0 ? (page.filtersOn > 0 ? qsTr("Your filters hide every chapter. Clear them with the funnel above.") : qsTr("Nothing matches that search."))
                                                    : qsTr("This source has not published readable chapters for this title.")
                onRetry: page.task = page.load()
            }
            Text {
                visible: page.task && page.task.ok && page.task.result.offline === true
                x: Theme.gutter
                width: list.width - 2 * Theme.gutter
                bottomPadding: 10
                text: qsTr("Showing the saved chapter list. ") + (page.task && page.task.ok ? (page.task.result.error || "") : "")
                color: Theme.warning
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
        }

        delegate: Item {
            id: line
            required property var modelData
            // A row, or a line of grid cells.
            readonly property var cells: modelData.cells || [modelData]
            width: list.width
            height: modelData.spacer ? 0 : lineHeight
            // As tall as its tallest cell (titles take one or two lines).
            property real lineHeight: 54
            function measure() {
                let h = 0
                for (let i = 0; i < cellRepeater.count; ++i) {
                    const cell = cellRepeater.itemAt(i)
                    if (cell) h = Math.max(h, cell.implicitHeight)
                }
                if (h > 0) lineHeight = h
            }
            Row {
                id: cellRow
                x: line.modelData.cells ? Theme.gutter - 3 : 0
                height: line.lineHeight
                // By count, not the cells themselves: a line the list reuses
                // for another row keeps its UnitRows and only rebinds them,
                // where a new array made the Repeater build them again, a
                // row created per chapter scrolled in (the lag in #9).
                Repeater {
                    id: cellRepeater
                    onItemAdded: line.measure()
                    model: line.cells.length
                    delegate: UnitRow {
                        id: unitRow
                        required property int index
                        readonly property var modelData: line.cells[index] || line.cells[0]
                        cell: !!line.modelData.cells
                        width: cell ? (list.width - 2 * Theme.gutter + 6) / page.columns : list.width
                        height: line.lineHeight
                        onImplicitHeightChanged: line.measure()
                        unit: modelData.unit
                        sourceGap: page.sourceGaps[modelData.index] || null
                        thumbnail: page.media === "comic" && App.settings.chapterThumbnails && unit.thumbnail
                                   ? App.image(unit.thumbnail, page.coverReferer) : ""
                        progress: page.progress[modelData.unit.key] || null
                        download: page.downloads[modelData.unit.key] || null
                        canDownload: !page.local && !page.onlineOnly
                        current: page.resumeInfo.index === modelData.index
                        selecting: page.selecting
                        selected: page.selection[modelData.unit.key] === true
                        bookmarked: page.bookmarks[modelData.unit.key] === true
                        onMenuRequested: (x, y) => page.showMenu(unitRow, x, y, unitRow.modelData.unit, unitRow.modelData.index)
                        onRangeRequested: page.pickRange(modelData.index)
                        onClicked: {
                            if (page.selecting) {
                                page.pick(modelData.index)
                            } else {
                                page.openAt(modelData.index)
                            }
                        }
                        onToggleRead: Library.markUnits(page.series, [modelData.unit], !(progress && progress.completed))
                        onSwipedRead: Router.markUnits(page.series, [modelData.unit], !(progress && progress.completed))
                        onBookmarkRequested: Library.setBookmarked(page.seriesId, [modelData.unit.key], !bookmarked)
                        onRequestDownload: page.download([modelData.unit])
                        onManageDownload: removal.get().ask(page.seriesId, [modelData.unit])
                    }
                }
            }
        }

        footer: Item {
            width: list.width
            height: pager.visible ? 64 : 0
            Row {
                id: pager
                visible: page.tab === "chapters" && page.paged && page.pageCount > 1
                anchors.centerIn: parent
                spacing: 4
                IconButton {
                    iconName: "chevron-left"
                    enabled: page.pageIndex > 0
                    opacity: enabled ? 1 : 0.35
                    tip: qsTr("Previous page")
                    onClicked: page.pageIndex--
                }
                Repeater {
                    // The first and last pages and those around the current one.
                    model: {
                        const n = page.pageCount, p = page.pageIndex
                        const set = new Set([0, n - 1, p - 1, p, p + 1])
                        if (!Theme.compact) { set.add(p - 2); set.add(p + 2) }
                        const pages = [...set].filter(i => i >= 0 && i < n).sort((a, b) => a - b)
                        const out = []
                        for (let i = 0; i < pages.length; ++i) {
                            if (i > 0 && pages[i] - pages[i - 1] > 1) out.push(-1)
                            out.push(pages[i])
                        }
                        return out
                    }
                    Rectangle {
                        required property int modelData
                        width: modelData < 0 ? 20 : Math.max(34, label.implicitWidth + 16)
                        height: 34
                        radius: 17
                        anchors.verticalCenter: parent.verticalCenter
                        color: modelData === page.pageIndex ? Theme.accent : pageHover.hovered ? Theme.surface2 : "transparent"
                        Text {
                            id: label
                            anchors.centerIn: parent
                            text: parent.modelData < 0 ? "…" : parent.modelData + 1
                            color: parent.modelData === page.pageIndex ? Theme.accentInk : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.features: { "tnum": 1 }
                        }
                        HoverHandler { id: pageHover; enabled: parent.modelData >= 0 }
                        TapHandler {
                            enabled: parent.modelData >= 0
                            onTapped: page.pageIndex = parent.modelData
                        }
                    }
                }
                IconButton {
                    iconName: "chevron-right"
                    enabled: page.pageIndex < page.pageCount - 1
                    opacity: enabled ? 1 : 0.35
                    tip: qsTr("Next page")
                    onClicked: page.pageIndex++
                }
            }
        }

        add: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal }
        }
    }

    BackToTop { flick: list }
}
