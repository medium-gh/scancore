import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A comic's or a novel's page: its cover in the corner with its name beside
// it (wide windows: a column of its own), and under one row of tabs its
// chapters, what is known of it and what is said of it. A catalogue's title
// that no source has is without the chapters (`url` empty, `summary` its
// entry).
Item {
    id: page
    property string media: "comic"
    property string url
    property var summary: ({})
    readonly property bool sourceless: url.length === 0
    // Why there are no chapters.
    property string note: ""
    function findSource() { readFrom.get().start(Object.assign({}, series, { extra: undefined }), false, true) }
    property bool autoResume: false
    // With autoResume: this chapter, not where the reader left off.
    property string startKey: ""
    function begin() {
        const at = startKey ? chapters.findIndex(c => c.key === startKey) : -1
        if (at >= 0) openAt(at)
        else openResume()
    }
    readonly property Flickable scroller: list
    // Its cover goes up under a phone's status bar (PageStack.reaching).
    readonly property bool overTop: true
    readonly property real inset: Router.shell?.topInset ?? 0
    // Wide windows: what is known of it in a column of its own.
    readonly property bool wide: !Theme.compact && width >= 860
    // How its top looks (BookHead): the reader's choice. The two with the
    // cover in front have a head of their own across a wide page.
    readonly property string look: ["depth", "middle", "cover"].indexOf(App.settings.detailsLook) >= 0 ? App.settings.detailsLook : "corner"
    readonly property bool banner: wide && (look === "middle" || look === "cover")
    readonly property bool side: wide && !banner
    readonly property real sideWidth: side ? Math.round(Math.max(260, Math.min(340, width * 0.3))) : 0
    // The bar at the bottom goes on reading (TabBar); elsewhere the page has
    // the button.
    readonly property bool carried: Router.shell?.barCarries ?? false
    // Picking chapters has the bar's place; Back leaves it, or the search, first.
    readonly property bool takesBar: selecting
    readonly property bool holdsBack: selecting || finding
    function stepBack() {
        if (selecting) { endSelection(); return true }
        if (finding) { finding = false; return true }
        return false
    }
    readonly property var carriesOn: sourceless ? ({
        icon: "search", title: qsTr("Find a source"), short: qsTr("Find a source"), detail: "", share: -1, busy: false, run: () => page.findSource()
    }) : ({
        icon: media === "novel" ? "book-text" : "book-open", title: resumeInfo.label, short: resumeInfo.brief, detail: resumeInfo.detail,
        share: resumeInfo.share, busy: busy, run: () => page.openAt(page.resumeInfo.index)
    })
    // Its source is not on this device (a title from a backup, mostly): what
    // is stored of it shows all the same.
    readonly property bool missing: !!task && task.done && !task.ok && task.status === 424
    readonly property string sourceName: local || !series.source || series.source === "anilist" ? "" : series.sourceLabel || Comics.sourceLabel(series.source)
    readonly property bool busy: !sourceless && !!task && task.loading && chapters.length === 0

    property var task: load()
    property string filter: ""
    property bool selecting: false
    // "chapters", "order", "about" or "talk".
    property string tab: "chapters"
    property bool orderSeen: false
    property bool aboutSeen: false
    property bool talkSeen: false
    onTabChanged: {
        if (tab === "about") { aboutSeen = true; loadRelated() }
        else if (tab === "order") orderSeen = true
        else if (tab === "talk") talkSeen = true
        if (tab !== "chapters") { finding = false; if (selecting) endSelection() }
    }
    readonly property var tabs: {
        const kind = partOptions.length > 1 ? partOptions.find(o => o.value === part) : null
        const out = [{ key: "chapters", label: kind ? kind.name : qsTr("Chapters"), count: kind ? kind.count : chapters.length, choice: !!kind },
                     { key: "about", label: qsTr("About") }]
        if (sourceless) out.shift()
        if (family.there) out.splice(1, 0, { key: "order", label: family.name })
        if (!local) out.push({ key: "talk", label: qsTr("Discussion"), count: talkCount })
        return out
    }
    property int talkCount: 0
    // Its family in the order to read it.
    BookOrder {
        id: family
        media: page.media === "novel" ? "novel" : "comic"
        wanted: page.orderSeen
        revision: page.libraryRevision
        asks: page.visible && !(page.task && page.task.loading)
        onThereChanged: if (!there && page.tab === "order") page.tab = page.tabs[0].key
        onWants: (entry) => readFrom.get().start(entry)
    }
    // (Again when an answer may have brought it.)
    function findOrder() { if (!local) family.find(seriesId, series) }
    // Finding a chapter: the field is over the tabs.
    property bool finding: false
    // Something new here: what it is about is said at the top. Settled when
    // the page opens, so that nothing moves when it is added or begun.
    property bool fresh: false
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
        if (sourceless) return Comics.about(summary)
        return media === "novel" ? Novels.book(url, summary) : Comics.series(url, summary)
    }

    readonly property var series: {
        const base = Object.assign({ media: media, sourceUrl: url }, summary)
        // Until the site answers, what is known of it already.
        const got = task && task.ok ? task.result : task ? task.partial : null
        return got && got.series ? Object.assign(base, got.series) : base
    }
    readonly property string seriesId: sourceless ? "" : series.id || (media === "novel" ? Novels.seriesId(url) : Comics.seriesId(url))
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
    // once About is opened; read through "Read from" like the catalogue.
    property var relatedTask: null
    function loadRelated() {
        if (relatedTask || local || !(series.title || (series.extra && series.extra.anilist))) return
        relatedTask = Comics.related(series, media === "novel" ? "novel" : "comic")
        relatedTask.finished.connect(() => findOrder())
        charactersTask = Trackers.characters(seriesId, series, media === "novel" ? "novel" : "comic")
    }
    property var charactersTask: null
    readonly property var related: relatedTask && relatedTask.ok ? relatedTask.result : []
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
    readonly property string timeRead: timeSpent && timeSpent.seconds >= 60 ? durationText(timeSpent.seconds) : ""
    readonly property string timeLeft: {
        if (!timeSpent || timeSpent.seconds < 60 || !(timeSpent.perUnit > 0)) return ""
        const left = chapters.filter(c => !isRead(c)).length
        return left > 1 ? durationText(timeSpent.perUnit * left) : ""
    }
    readonly property string rated: series.rating ? "★ " + series.rating : ""
    // What is known of it, for the column and for About.
    readonly property var facts: [
        { label: qsTr("Author"), value: shown.author || "" },
        { label: qsTr("Year"), value: series.year ? String(series.year) : "" },
        { label: qsTr("Status"), value: Router.word(shown.status) },
        { label: side ? qsTr("Rating") : qsTr("Type"), value: side ? rated : Router.word(series.type) },
        { label: side ? qsTr("Type") : qsTr("Rating"), value: side ? Router.word(series.type) : rated },
        { label: qsTr("Progress"), value: chapters.length > 0 ? (() => {
            const done = chapters.filter(c => isRead(c)).length
            return qsTr("%1 / %2 (%3%)").arg(done).arg(chapters.length).arg(Math.round(done * 100 / chapters.length))
        })() : "" },
        { label: qsTr("Left to read"), value: timeLeft },
        { label: qsTr("Time read"), value: timeRead },
        { label: qsTr("Source"), value: sourceName }
    ]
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
    // What is done most with one of these, in this order: the first of them
    // that there is has a button, the rest are under the dots.
    readonly property var quick: sourceless ? [
        { visible: !!summary.catalogUrl, icon: "external-link", text: qsTr("Open on the website"), run: () => openWebsite() }
    ] : [
        // Novels: listen without the reader (it goes on with the screen
        // off, and the mini player has it).
        { visible: !onlineOnly && media === "novel" && Speech.available && chapters.length > 0, icon: "mic-vocal", text: qsTr("Listen"), run: () => listen() },
        { visible: !local && Trackers.anyConnected, icon: "link", text: qsTr("Tracking"), run: () => tracking.open() },
        local ? { icon: "folder-open", text: qsTr("Show in its folder"), run: () => App.openFolder(App.localPath(String(url).replace(/\/[^\/]*$/, ""))) }
              : { icon: "external-link", text: qsTr("Open on the website"), run: () => openWebsite() }
    ]
    function openMore(anchor) {
        if (sourceless) return moreMenu.openAt(anchor, [
            quick[0], Router.recommendEntry(Object.assign({}, series)),
            { visible: !!(shown.title || series.title || ""), icon: "copy", text: qsTr("Copy title"), run: () => { App.copy(shown.title || series.title || ""); Router.toast(qsTr("Title copied"), "success") } },
            { visible: !!summary.catalogUrl, icon: "link", text: qsTr("Copy link"), run: () => { App.copy(summary.catalogUrl); Router.toast(qsTr("Link copied"), "success") } },
            { icon: "refresh-cw", text: qsTr("Refresh"), run: () => { task = load() } }
        ])
        const novel = media === "novel"
        const pinned = Theme.retro && Retro.isPinned(seriesId)
        const builtIn = !!series.source && !(novel ? Novels.isExtension(series.source) : Comics.isExtension(series.source))
        const item = () => ({ id: seriesId, media: media, title: series.title || "", cover: series.cover || "", source: series.source || "",
                              sourceLabel: series.sourceLabel || "", sourceUrl: url, extra: series.extra || {} })
        moreMenu.openAt(anchor, [
            quick[0],
            Object.assign({ value: Router.trackedOn(seriesId) }, quick[1]),
            quick[2],
            // Found on a built-in source: read it from an installed extension.
            { visible: !local && builtIn && (novel ? Novels.hasExtensions() : Comics.hasExtensions()), icon: "puzzle", text: qsTr("Find it on my extensions"),
              run: () => readFrom.get().start(migrate.get().itemFor(item()), true) },
            Object.assign({}, Router.recommendEntry(item()), local ? { visible: false } : {}),
            { visible: !local, icon: "arrow-right-left", text: qsTr("Move to another source"), run: () => migrate.get().start([item()]) },
            { visible: !local && !novel && !onlineOnly && !!seriesId && chapters.length > 0,
              icon: "folder-open", text: qsTr("Re-index downloads"), run: () => reindex.get().start(page.seriesId) },
            // The book for e-readers, from the chapters downloaded, or after
            // downloading the rest.
            { visible: !onlineOnly && novel && chapters.length > 0, icon: "file-text", text: epubPending ? qsTr("Downloading for the EPUB…") : qsTr("Save as EPUB"),
              run: (from) => epubMenu(from) },
            saved && !local ? Router.muteEntry(seriesId) : { visible: false },
            { visible: !!(shown.title || series.title || ""), icon: "copy", text: qsTr("Copy title"), run: () => { App.copy(shown.title || series.title || ""); Router.toast(qsTr("Title copied"), "success") } },
            { visible: !local && !!url, icon: "link", text: qsTr("Copy link"), run: () => copyWebsite() },
            { icon: "pencil", text: qsTr("Edit details"), run: () => editDetails.get().start(shown, seriesId, coverReferer) },
            // Retro: a tile for it on the hub.
            { visible: Theme.retro, icon: pinned ? "pin-off" : "pin", text: pinned ? qsTr("Unpin from the hub") : qsTr("Pin to the hub"),
              run: () => pinned ? Retro.unpin(seriesId)
                                : Retro.pin(Object.assign({}, series, { id: seriesId, media: media, sourceUrl: url, referer: coverReferer }), "medium") },
            { icon: "refresh-cw", text: qsTr("Refresh"), run: () => { task = load() } },
            { visible: saved, icon: "trash", text: qsTr("Remove from library"), danger: true, run: () => toggleSave() }
        ])
    }
    function copyWebsite() {
        if (/^https?:/.test(url)) {
            App.copy(url)
            Router.toast(qsTr("Link copied"), "success")
            return
        }
        const found = media === "novel" ? Novels.webUrl(url) : Comics.webUrl(url)
        found.finished.connect((link) => { App.copy(link); Router.toast(qsTr("Link copied"), "success") })
        found.failed.connect((error) => Router.toast(error, "error"))
    }
    function openWebsite() {
        if (sourceless) return App.openUrl(summary.catalogUrl)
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
    // For About: what the reader wrote and marked, and the other editions.
    readonly property int ownScore: { App.dependOn(page.libraryRevision); return seriesId ? Number(Library.seriesSettings(seriesId).score) || 0 : 0 }
    readonly property int noteCount: { App.dependOn(page.libraryRevision); return aboutSeen ? Library.pageMarks(seriesId).length + (Library.note(seriesId) ? 1 : 0) : 0 }
    readonly property int editions: { App.dependOn(page.libraryRevision); return aboutSeen && saved ? Library.linkedEditions(seriesId).length : 0 }
    readonly property var bookmarks: { App.dependOn(page.libraryRevision); return Library.bookmarks(seriesId) }
    // This series' own chapter list settings: sort and filters.
    readonly property var chapterSettings: { App.dependOn(page.libraryRevision); return Library.seriesSettings(seriesId) }
    // The newest first, of a comic; a novel from its start.
    readonly property bool descending: chapterSettings.sort ? chapterSettings.sort !== "asc" : media !== "novel"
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
    function setChapterSetting(key, value) {
        list.makeRoom()
        Library.setSeriesSetting(seriesId, key, value)
    }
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
        return ["volume", "chapter", "extra"].filter(k => counts[k] > 0).map(k => ({ value: k, name: labels[k], count: counts[k], label: labels[k] + " " + counts[k] }))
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
    // Rows (two to a line where there is room), or a grid of tiles.
    readonly property bool grid: (chapterSettings.layout || App.settings.chapterLayout || "list") === "grid"
    readonly property real listWidth: list.width - 2 * Theme.gutter
    readonly property int columns: grid ? Math.max(2, Math.floor(listWidth / 240)) : Theme.compact || listWidth < 600 ? 1 : banner && listWidth >= 900 ? 3 : 2
    readonly property string coverReferer: media === "comic" ? Comics.imageReferer(url) : ""
    // Comick's catalogue id: the comic's own when opened from the catalogue,
    // else its title matched there. It ties the series to its comments and
    // reviews, shared by every source of it.
    readonly property string ownCatalogId: (series.extra && series.extra.hid) || summary.hid || ""
    readonly property var comickTask: talkSeen && media === "comic" && !ownCatalogId && !local && (seriesId || series.title)
        ? Trackers.comickFor(seriesId, series.title || "", sourceless ? Number((summary.ids || {}).anilist || 0) : 0) : null
    readonly property string catalogId: ownCatalogId || (comickTask && comickTask.ok ? comickTask.result : "")

    // Where in a chapter reading stopped, in words.
    function placeOf(last) {
        if (!last || !(last.percent > 0.02)) return ""
        const at = last.position || {}
        if (at.panels > 0 && at.panel >= 0) return qsTr("Page %1 of %2").arg(at.panel + 1).arg(at.panels)
        return Math.round(last.percent * 100) + "%"
    }
    // What the button does: {index, label, brief, detail, share}.
    readonly property var resumeInfo: {
        App.dependOn(page.libraryRevision)
        const at = (index, label, numbered, detail, share) => {
            const said = Router.chapterName(chapters[index], shown.title)
            // By its number, or with its name under the words.
            const own = said.number ? said.name : said.at ? "" : said.name
            return { index: index, label: said.at && numbered ? numbered.arg(said.at) : label, brief: said.at ? qsTr("Chapter %1").arg(said.at) : own,
                     detail: [said.at && detail ? "" : own, detail].filter(t => !!t).join(" · "), share: share }
        }
        if (chapters.length === 0) return { index: 0, label: qsTr("Start reading"), brief: qsTr("Start reading"), detail: "", share: -1 }
        const last = Library.lastProgress(seriesId)
        if (last && last.unitKey) {
            const i = chapters.findIndex(c => c.key === last.unitKey)
            if (i >= 0) {
                // The next one as the reader goes (group filters, one copy
                // of each chapter).
                const order = Router.readingOrder(seriesId, chapters, i)
                const next = order.positions[order.index + 1]
                if (last.completed && next !== undefined) return at(next, qsTr("Continue"), qsTr("Read chapter %1"), "", -1)
                if (last.completed) return Object.assign(at(i, "", "", "", -1), { label: qsTr("Read again"), detail: Router.chapterName(chapters[i], shown.title).name })
                return Object.assign(at(i, qsTr("Continue"), qsTr("Continue chapter %1"), placeOf(last), last.percent), { place: placeOf(last) })
            }
        }
        return Object.assign(at(0, "", "", "", -1), { label: qsTr("Start reading"), detail: "" })
    }
    readonly property bool begun: { App.dependOn(page.libraryRevision); return !!Library.lastProgress(seriesId).unitKey }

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
        if (tab !== "chapters") return [{ spacer: true }]
        const from = foldable > 0 && !unfolded ? foldable : 0
        const out = foldable > 0 ? [{ fold: true }] : []
        if (columns < 2) return out.concat(from ? shownRows.slice(from) : shownRows)
        for (let i = from; i < shownRows.length; i += columns) out.push({ cells: shownRows.slice(i, i + columns) })
        return out
    }
    // Those read at the start of a list from the beginning, in one line.
    property bool unfolded: false
    readonly property int foldable: {
        if (descending || paged || selecting || filtersOn > 0 || filter.trim()) return 0
        let n = 0
        while (n < rows.length && isRead(rows[n].unit)) n++
        return n >= 3 && n < rows.length ? n : 0
    }
    readonly property string foldedText: {
        if (!foldable) return ""
        const from = Router.chapterName(rows[0].unit, shown.title).at, to = Router.chapterName(rows[foldable - 1].unit, shown.title).at
        return from && to ? qsTr("Chapters %1 to %2").arg(from).arg(to) : qsTr("%1 chapters read").arg(foldable)
    }
    // The list the other way round, or less of it: it comes in anew.
    readonly property string arrangement: [descending, onlyUnread, onlyDownloaded, onlyBookmarked, scanlator, hiddenScanlators.length, part, grid, unfolded, pageIndex].join()
    onArrangementChanged: if (list.settled && tab === "chapters") arrive.rise()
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
    property bool filled: false
    onChaptersChanged: {
        showCurrentPage()
        // They come in where the wait for them was.
        if (!filled && chapters.length > 0 && list.settled && tab === "chapters") arrive.rise()
        filled = chapters.length > 0
    }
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
    // The chapters a download picks from, in reading order.
    function eligibleChapters(units) {
        return units.filter(u => (!scanlator || u.scanlator === scanlator)
                            && !hiddenScanlators.includes(u.scanlator))
    }
    function clearFilters() {
        for (const k of ["onlyUnread", "onlyDownloaded", "onlyBookmarked", "scanlator", "hiddenScanlators"]) setChapterSetting(k, null)
    }
    function pickWhere(test) {
        const s = {}
        for (const r of rows) if (test(r.unit)) s[r.unit.key] = true
        selection = s
    }
    readonly property int pickedCount: Object.keys(selection).length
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
            if (dl && dl.status === "queued" && dl.id > 0)
                items.push({ text: qsTr("Download next"), icon: "arrow-up",
                             run: () => { Downloads.downloadNext(dl.id); Router.toast(qsTr("Moved to front of queue")) } })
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
        Router.toast(units.length === 1 ? qsTr("Downloading 1 chapter") : qsTr("Downloading %1 chapters").arg(units.length))
    }

    // Continue straight from the saved chapter list; the fresh one replaces
    // it on this page when it arrives.
    Component.onCompleted: {
        // A value from here on, not a binding that follows every change.
        libraryRevision = Library.revision
        loadTime()
        findOrder()
        fresh = !local && !sourceless && !saved && !begun
        if (sourceless) tab = "about"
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
            page.findOrder()
            // What is above the list grows once details arrive; the page
            // stays at its top unless the reader has already scrolled.
            if (!list.moving && list.contentY - list.originY < 40)
                Qt.callLater(() => list.positionViewAtBeginning())
            if (page.autoResume) {
                page.autoResume = false
                page.begin()
            }
        }
    }

    LazyPanel { id: reindex; ComicReindexDialog {} }
    LazyPanel { id: removal; RemoveDownloadsDialog { onRemoved: if (page.selecting) page.endSelection() } }
    ActionMenu { id: chapterMenu }
    ActionMenu { id: kindMenu }
    MoreMenu { id: moreMenu; heading: page.shown.title || "" }
    // The chapter list's order and filters (saved with the series), and what
    // can be done with all of it.
    LazyPanel { id: listSheet; ChapterSheet { book: page } }

    LazyPanel { id: scoring; ScoreSheet { seriesId: page.seriesId } }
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

    Arrive { id: arrive }

    // Behind the column and the page's own text, gone as the list goes up.
    Loader {
        active: page.side && page.look === "depth"
        y: -page.inset
        width: parent.width
        height: page.inset + 216
        opacity: Math.max(0, 1 - Math.max(0, list.contentY - list.originY) / 160)
        visible: opacity > 0
        sourceComponent: SoftGround {
            from: 0.24
            source: page.shown.cover || ""
            referer: page.coverReferer
        }
    }
    Loader {
        active: page.side
        width: page.sideWidth
        height: parent.height + page.inset
        y: -page.inset
        sourceComponent: BookSide {
            inset: page.inset
            card: page.look === "depth"
            series: page.shown
            referer: page.coverReferer
            facts: page.facts
            saved: page.saved
            library: ({ id: page.seriesId, media: page.media })
            quick: page.quick
            iconName: page.carriesOn.icon
            primaryText: page.carriesOn.title
            primaryDetail: page.carriesOn.detail
            share: page.carriesOn.share
            busy: page.busy
            onPrimary: page.carriesOn.run()
            onToggled: page.toggleSave()
            onMore: (anchor) => page.openMore(anchor)
        }
    }

    readonly property var headFacts: [series.year ? String(series.year) : "", Router.word(shown.status), rated, timeRead ? qsTr("%1 read").arg(timeRead) : "",
                                      task && task.ok && task.result.offline ? qsTr("Offline copy") : ""]
    readonly property real barHeight: side ? 0 : bar.height
    ListView {
        id: list
        // (Its gutters are inside it.)
        x: page.side ? page.sideWidth + 40 - Theme.gutter : 0
        width: parent.width - x
        anchors.top: parent.top
        // Up under a phone's status bar.
        anchors.topMargin: page.side ? 0 : -page.inset
        anchors.bottom: parent.bottom
        flickDeceleration: Motion.flickDeceleration
        WheelScroll { onWheel: list.letGo() }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        cacheBuffer: 1200
        reuseItems: true
        ScrollBar.vertical: ScScrollBar { onPressedChanged: if (pressed) list.letGo() }
        // Where the row of tabs belongs, in the content's coordinates (the
        // header is above the first row, which is at 0).
        readonly property real slotTop: headerItem ? headerItem.y + headerItem.slotY : 0
        // Once the tabs have been switched, room below them for a whole
        // screen, so a short tab (Reviews loading) keeps them in place.
        property bool keepTabs: false
        property real tabsAt: 0   // the tab row's top, from the list's top
        bottomMargin: (keepTabs ? Math.max(40, height - page.barHeight - contentHeight + tabsAt) : 40) + GlassScene.clearance + pickBar.room
        // Open for a moment: from here on, changes are seen.
        property bool settled: false

        Component.onCompleted: {
            GlassScene.track(list)
            show(page.shownLines)
            Qt.callLater(() => settled = true)
        }

        // A new model array puts a ListView back at its very top, above the
        // details, so reversing the order or a fresh chapter list jumped
        // there (issue #18): keep where the reader was.
        // The header grows as details and pictures arrive; until the
        // reader scrolls, the page stays at its top.
        property bool touched: false
        function staysAtTop() { if (!touched && contentY !== originY) contentY = originY }
        onOriginYChanged: staysAtTop()
        // The reader scrolls: nothing is put back in its place from here on.
        function letGo() {
            touched = true
            holdTabs = false
        }
        onMovementStarted: {
            letGo()
            glide.stop()
        }
        // What is above the rows ends where they begin, so it grows upwards:
        // the page goes along in the same frame, or what is read jumps by
        // what arrived. (The rows themselves stay where they are.)
        readonly property real headTop: headerItem ? headerItem.y : 0
        property real headWas: 0
        onHeadTopChanged: {
            const by = headTop - headWas
            headWas = headTop
            if (touched && !holdTabs && !dragging && contentY < headTop + headerItem.height - 1) contentY += by
        }
        onSlotTopChanged: placeTabs()
        property bool shown: false
        // Another tab: the tab row stays where it was on screen, under the
        // bar if the reader had scrolled past it, instead of the page jumping
        // back up to the details as the rows change.
        function switchTab(value) {
            if (value === page.tab || !headerItem) return
            const order = page.tabs.map(t => t.key)
            tabsOnScreen = Math.max(page.barHeight, slotTop - contentY)
            touched = true
            tabsAt = slotTop - originY
            keepTabs = true
            holdTabs = true
            arrive.side(order.indexOf(value) > order.indexOf(page.tab) ? 1 : -1)
            page.tab = value
            placeTabs()
            Qt.callLater(placeTabs)
        }
        // Where the tab row stays until the reader scrolls: another tab has
        // more or less above its rows, which moves it.
        property bool holdTabs: false
        property real tabsOnScreen: 0
        function placeTabs() {
            if (!headerItem || !holdTabs) return
            tabsAt = slotTop - originY
            contentY = slotTop - tabsOnScreen
        }
        // (Before the list becomes a shorter one: the tabs stay where they are.)
        function makeRoom() {
            if (!headerItem) return
            tabsAt = slotTop - originY
            keepTabs = true
        }
        // The tabs up under the bar, for all the room there is for the list.
        function toTabs() {
            if (!headerItem) return
            makeRoom()
            touched = true
            holdTabs = false
            glide.to = slotTop - page.barHeight
            if (contentY < glide.to) glide.restart()
        }
        NumberAnimation { id: glide; target: list; property: "contentY"; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
        function show(rows) {
            const y = contentY
            const atTop = !shown || y <= originY + 1
            // (An empty one goes to its top by itself, and says so in the
            // header: the tabs are put back where they were.)
            const under = !atTop && !!headerItem && y >= slotTop - page.barHeight - 1 && (count === 0 || rows.length === 0)
            model = rows
            shown = true
            if (under) {
                tabsOnScreen = page.barHeight
                holdTabs = true
                Qt.callLater(placeTabs)
            }
            if (atTop) positionViewAtBeginning()
            else contentY = Math.max(originY, Math.min(y, originY + contentHeight + bottomMargin - height))
        }

        header: Column {
            id: top
            readonly property real slotY: slot.y
            // (A BookHead or a BookBanner.)
            readonly property var head: headSlot.item
            width: list.width
            onHeightChanged: {
                // At once, or a frame in between shows the page moved down
                // by what arrived; and again when the rest is laid out.
                list.staysAtTop()
                if (!list.touched) Qt.callLater(() => { if (!list.touched) list.positionViewAtBeginning() })
            }

            Loader {
                id: headSlot
                active: !page.side
                visible: active
                width: parent.width
                sourceComponent: page.banner ? broad : upright
            }
            Component {
                id: broad
                BookBanner {
                    series: page.shown
                    referer: page.coverReferer
                    facts: page.headFacts
                    saved: page.saved
                    library: ({ id: page.seriesId, media: page.media })
                    quick: page.quick
                    iconName: page.carriesOn.icon
                    primaryText: page.carriesOn.title
                    primaryDetail: page.carriesOn.detail
                    share: page.carriesOn.share
                    busy: page.busy
                    scrolled: list.contentY - list.originY
                    inset: page.inset
                    barHeight: bar.height
                    onPrimary: page.carriesOn.run()
                    onToggled: page.toggleSave()
                    onMore: (anchor) => page.openMore(anchor)
                }
            }
            Component {
                id: upright
                BookHead {
                    look: page.look
                    series: page.shown
                    referer: page.coverReferer
                    facts: page.headFacts
                    saved: page.saved
                    library: ({ id: page.seriesId, media: page.media })
                    quick: page.quick
                    offersSummary: page.fresh
                    waiting: !!page.task && page.task.loading
                    ownPlay: !page.carried
                    iconName: page.carriesOn.icon
                    primaryText: page.carriesOn.title
                    primaryDetail: page.carriesOn.detail
                    share: page.carriesOn.share
                    busy: page.busy
                    scrolled: list.contentY - list.originY
                    inset: page.inset
                    barHeight: bar.height
                    onPrimary: page.carriesOn.run()
                    onToggled: page.toggleSave()
                    onMore: (anchor) => page.openMore(anchor)
                }
            }
            // Beside the column: its name and what it is about.
            Column {
                visible: page.side
                x: Theme.gutter
                width: parent.width - 2 * x
                topPadding: 40
                Text {
                    width: parent.width
                    text: page.shown.title || ""
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Math.round((text.length > 48 ? 30 : text.length > 28 ? 36 : 40) * Math.min(1.15, Theme.textScale))
                    font.weight: Font.Bold
                    font.letterSpacing: -0.9
                    lineHeightMode: Text.FixedHeight
                    lineHeight: Math.round(font.pixelSize * 1.1)
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
                SummaryText {
                    series: page.shown
                    topPadding: 12
                    width: Math.min(parent.width, 620)
                    lines: 4
                    leading: 23
                    color: page.look === "depth" ? Theme.mix(Theme.text, Theme.textMuted, 0.36) : Theme.textMuted
                    font.pixelSize: Math.round(15 * Theme.textScale)
                }
                Item { width: 1; height: 14 }
            }

            NoticeRow {
                visible: page.note.length > 0
                iconName: "circle-alert"
                tone: Theme.textMuted
                text: page.note
            }

            Item { id: slot; width: 1; height: tabRow.height }

            // ------------------------------------------------- the chapters
            Column {
                visible: page.tab === "chapters"
                width: parent.width
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }
                topPadding: Theme.compact ? 0 : 6

                // A connected tracker that could not find this series by its
                // titles: one tap to pick the entry.
                NoticeRow {
                    id: missed
                    readonly property var misses: { App.dependOn(Trackers.services, page.libraryRevision); return page.local ? [] : Trackers.misses(page.seriesId) }
                    readonly property var names: misses.map(k => k === "comick" ? qsTr("Comick") : (Trackers.services.find(s => s.key === k) || { label: k }).label)
                    visible: misses.length > 0
                    iconName: "link-2"
                    text: qsTr("Not found on %1").arg(names.join(", "))
                    actionText: qsTr("Pick it")
                    onActed: tracking.get().pick(misses[0])
                }
                NoticeRow {
                    visible: !!page.task && page.task.ok && page.task.result.offline === true
                    iconName: "wifi-off"
                    text: qsTr("The chapters saved last time")
                    actionText: qsTr("Try again")
                    onActed: page.task = page.load()
                }
                NoticeRow {
                    readonly property var gap: page.media !== "comic" ? ReadingTools.firstGap(page.chapters, page.scanlator, page.hiddenScanlators) : null
                    visible: !!gap
                    tone: Theme.textMuted
                    text: gap ? qsTr("Possible gap between chapters %1 and %2").arg(gap.from).arg(gap.to) : ""
                }

                NoticeRow {
                    visible: page.missing && page.chapters.length > 0
                    iconName: "puzzle"
                    tone: Theme.textMuted
                    // (Without a name, its key says nothing.)
                    text: page.sourceName && page.sourceName.indexOf(":") < 0 ? qsTr("%1 is not installed here.").arg(page.sourceName)
                                                                              : qsTranslate("WatchPage", "Its source is not installed here.")
                }

                // Which chapters to pick at once.
                PickWhich {
                    visible: page.selecting
                    choices: [
                        { text: qsTr("All"), run: () => page.pickWhere(() => true) },
                        { text: qsTr("Unread"), run: () => page.pickWhere(c => !page.isRead(c)) },
                        { text: qsTr("Not downloaded"), visible: !page.local && !page.onlineOnly, run: () => page.pickWhere(c => !page.isDownloaded(c)) },
                        { text: qsTr("None"), visible: page.pickedCount > 0, run: () => { page.selection = ({}); page.lastPicked = -1 } }
                    ]
                }

                RowsComing { visible: page.busy }
                StateView {
                    width: parent.width
                    height: visible ? Math.max(220, needs) : 0
                    // (StateView shows itself when needed.)
                    task: page.busy || (page.missing && page.chapters.length > 0) ? null : page.task
                    errorTitle: page.missing ? qsTranslate("WatchPage", "Its source is not installed here.") : ""
                    empty: !!page.task && page.task.ok && (page.chapters.length === 0 || page.rows.length === 0)
                    emptyTitle: page.chapters.length > 0 ? qsTr("No chapters match") : qsTr("No chapters available")
                    emptyText: page.chapters.length > 0 ? (page.filtersOn > 0 && !page.filter ? qsTr("Your filters hide every chapter.") : qsTr("Nothing matches that search."))
                                                        : qsTr("This source has not published readable chapters for this title.")
                    actionText: page.chapters.length > 0 && page.filtersOn > 0 && !page.filter ? qsTr("Clear filters") : ""
                    onActed: page.clearFilters()
                    onRetry: page.task = page.load()
                }
                Row {
                    visible: !page.local && !!page.task && page.task.done && !page.task.ok
                    // (Under the line that says so; else in the middle, under the error.)
                    x: page.missing && page.chapters.length > 0 ? Theme.gutter : (parent.width - width) / 2
                    spacing: 8
                    bottomPadding: 12
                    InstallSource {
                        id: installSource
                        variant: "primary"
                        sourceKey: page.series.source || page.summary.source || (/^[a-z]+:[^:]+/.exec(page.url) || [""])[0]
                        onInstalled: page.task = page.load()
                    }
                    ScButton {
                        visible: !installSource.visible
                        text: qsTr("Extensions")
                        onClicked: Router.openExtensions()
                    }
                    ScButton {
                        visible: !!page.summary.id && !!page.summary.title
                        text: qsTr("Move to another source")
                        onClicked: migrate.get().start([Object.assign({}, page.series, { id: page.seriesId, media: page.media, sourceUrl: page.url })])
                    }
                }
            }

        }

        delegate: Item {
            id: line
            required property var modelData
            readonly property bool folds: modelData.fold === true
            // A row, or a line of cells.
            readonly property var cells: modelData.spacer || folds ? [] : modelData.cells || [modelData]
            width: list.width
            height: modelData.spacer ? panels.height : folds ? 44 : lineHeight
            opacity: arrive.shown
            transform: Translate { x: arrive.dx; y: arrive.dy }
            // As tall as its tallest cell (titles take one or two lines).
            property real lineHeight: 60
            function measure() {
                let h = 0
                for (let i = 0; i < cellRepeater.count; ++i) {
                    const cell = cellRepeater.itemAt(i)
                    if (cell) h = Math.max(h, cell.implicitHeight)
                }
                if (h > 0) lineHeight = h
            }
            Loader {
                active: line.folds
                width: parent.width
                sourceComponent: FoldRow {
                    open: page.unfolded
                    text: page.foldedText
                    onClicked: page.unfolded = !page.unfolded
                }
            }
            Row {
                x: page.columns < 2 ? 0 : page.grid ? Theme.gutter - 3 : Theme.gutter
                height: line.lineHeight
                spacing: page.columns < 2 || page.grid ? 0 : 36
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
                        readonly property var modelData: line.cells[index] || line.cells[0] || ({ unit: ({}), index: -1 })
                        cell: page.grid
                        lined: !page.grid && page.columns > 1
                        sides: lined ? 0 : Theme.gutter
                        width: page.columns < 2 ? list.width : page.grid ? (page.listWidth + 6) / page.columns
                             : Math.floor((page.listWidth - 36 * (page.columns - 1)) / page.columns)
                        height: line.lineHeight
                        onImplicitHeightChanged: line.measure()
                        unit: modelData.unit
                        of: page.shown.title || ""
                        sourceGap: page.sourceGaps[modelData.index] || null
                        thumbnail: page.media === "comic" && App.settings.chapterThumbnails && unit.thumbnail
                                   ? App.image(unit.thumbnail, page.coverReferer) : ""
                        progress: page.progress[unit.key] || null
                        download: page.downloads[unit.key] || null
                        canDownload: !page.local && !page.onlineOnly
                        current: page.begun && page.resumeInfo.index === modelData.index
                        place: current && page.resumeInfo.share > 0.02 ? page.resumeInfo.place : ""
                        selecting: page.selecting
                        selected: page.selection[unit.key] === true
                        bookmarked: page.bookmarks[unit.key] === true
                        onMenuRequested: (x, y) => page.showMenu(unitRow, x, y, unitRow.unit, unitRow.modelData.index)
                        onRangeRequested: page.pickRange(modelData.index)
                        onClicked: {
                            if (page.selecting) {
                                App.shiftHeld() ? page.pickRange(modelData.index) : page.pick(modelData.index)
                            } else {
                                page.openAt(modelData.index)
                            }
                        }
                        onToggleRead: Library.markUnits(page.series, [unit], !(progress && progress.completed))
                        onSwipedRead: Router.markUnits(page.series, [unit], !(progress && progress.completed))
                        onBookmarkRequested: Library.setBookmarked(page.seriesId, [unit.key], !bookmarked)
                        onRequestDownload: page.download([unit])
                        onManageDownload: removal.get().ask(page.seriesId, [unit])
                        onStopDownload: Downloads.removeUnit(page.seriesId, unit.key)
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
    }

    // The other tabs, in the place of the rows (the one empty line is as tall
    // as they are). Not in the header: that one grows upwards, and everything
    // that came late (who is in it, what else is like it, what is said of it)
    // moved the page under the reader.
    Item {
        id: panels
        parent: list.contentItem
        y: list.headTop + (list.headerItem ? list.headerItem.height : 0)
        width: list.width
        height: page.tab === "order" ? orderPanel.height : page.tab === "about" ? aboutPanel.height : page.tab === "talk" ? talk.height : 0

        // ---------------------------------------------- what to read when
        Loader {
            id: orderPanel
            width: parent.width
            active: page.orderSeen
            visible: page.tab === "order"
            opacity: arrive.shown
            transform: Translate { x: arrive.dx; y: arrive.dy }
            sourceComponent: Item {
                implicitHeight: rows.height
                WatchOrderList {
                    id: rows
                    width: Math.min(parent.width, 820 + 2 * sides)
                    order: family
                    onHere: if (!page.sourceless) list.switchTab("chapters")
                }
            }
        }

        // ----------------------------------------------------- about it
        Loader {
            id: aboutPanel
            width: parent.width
            active: page.aboutSeen
            visible: page.tab === "about"
            opacity: arrive.shown
            transform: Translate { x: arrive.dx; y: arrive.dy }
            sourceComponent: AboutPanel {
                series: page.shown
                // (Said at the top already.)
                summary: !page.wide && !page.fresh
                facts: page.side ? [] : page.facts
                rows: [
                    { visible: !page.sourceless, icon: "star", label: qsTranslate("ScoreSheet", "Your score"), value: page.ownScore > 0 ? page.ownScore + " / 10" : "", run: () => scoring.open() },
                    { visible: !page.local && !page.sourceless && Trackers.anyConnected, icon: "link", label: qsTr("Tracking"), value: Router.trackedOn(page.seriesId) || qsTr("Off"), run: () => tracking.open() },
                    Router.friendsRow(page.media, [page.series.title]),
                    { visible: !page.sourceless, icon: "pencil", label: qsTranslate("SeriesNotes", "Your notes"), value: page.noteCount > 0 ? String(page.noteCount) : "",
                      run: () => Router.push("pages/NotesPage.qml", { seriesId: page.seriesId, media: page.media, chapters: page.chapters,
                                                                     series: Object.assign({}, page.shown, { id: page.seriesId, media: page.media, sourceUrl: page.url }) }) },
                    { visible: page.saved, icon: "arrow-right-left", label: qsTr("Other editions"), value: page.editions > 0 ? String(page.editions) : "",
                      run: () => Router.push("pages/ReadingIndex.qml", { origin: Object.assign({}, page.shown, { id: page.seriesId, media: page.media }) }) }
                ]

                // The same story as an anime or a novel, and where each
                // season leaves off here.
                StoryPanel {
                    visible: !page.local && forms.length > 0
                    width: parent.width
                    seriesId: page.local ? "" : page.seriesId
                    media: page.media
                    title: page.series.title || ""
                    onInfoChanged: if (info) page.findOrder()
                    onOpenChapter: (number) => {
                        const index = page.chapters.findIndex(c => Number(c.number) === number)
                        if (index >= 0) page.openAt(index)
                        else Router.toast(qsTr("Chapter %1 is not on this source yet").arg(number))
                    }
                }
                CharacterShelf { task: page.charactersTask; from: page.series.title || "" }
                Shelf {
                    visible: page.related.length > 0
                    title: qsTranslate("ShowDetails", "More like this")
                    items: page.related
                    subtitleFor: (it) => [it.type, it.year || ""].filter(s => s).join(" · ")
                    onOpened: (it, cover) => readFrom.get().start(it)
                }
            }
        }

        // ------------------------------------------------ what is said
        Loader {
            id: talk
            x: Theme.gutter
            width: parent.width - 2 * x
            active: page.talkSeen
            Binding { target: page; property: "talkCount"; value: talk.item ? talk.item.count : 0 }
            visible: page.tab === "talk"
            opacity: arrive.shown
            transform: Translate { x: arrive.dx; y: arrive.dy }
            sourceComponent: TalkPanel {
                width: Math.min(parent.width, 820)
                media: page.media
                title: page.series.title || ""
                friends: true
                comickHid: page.catalogId
                url: page.url
            }
        }
    }

    // One row of what there is of it, in sight under the bar as the page
    // scrolls (in the list's content, over its rows).
    DetailsTabs {
        id: tabRow
        parent: list.contentItem
        z: 5
        width: list.width
        y: Math.max(list.slotTop, list.contentY + page.barHeight)
        stuck: list.contentY + page.barHeight > list.slotTop + 0.5
        model: page.tabs
        current: page.tab
        onPicked: (key) => list.switchTab(key)
        // Volumes, chapters or extras.
        onChosen: (key, anchor) => kindMenu.openAt(anchor, 0, anchor.height, page.partOptions.map(o => ({
            text: o.label, checked: page.part === o.value, run: () => page.setChapterSetting("part", o.value) })))
        IconButton {
            visible: page.tab === "chapters" && page.chapters.length > 10 && !page.selecting
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 20
            iconName: "search"
            tip: qsTr("Find chapter")
            onClicked: page.finding = true
        }
        IconButton {
            visible: page.tab === "chapters" && page.chapters.length > 0
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 20
            iconName: page.selecting ? "x" : "sliders-horizontal"
            active: page.selecting || page.filtersOn > 0
            tip: page.selecting ? qsTr("Cancel") : qsTr("Chapter list")
            onClicked: page.selecting ? page.endSelection() : listSheet.open()
        }
        IconButton {
            visible: page.tab === "order" && family.rows.length > 1
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 20
            iconName: "share-2"
            tip: qsTranslate("PartyPanel", "Share")
            onClicked: family.share(page.shown.title || "")
        }
        IconButton {
            id: wayButton
            visible: page.tab === "order" && family.choice
            anchors.verticalCenter: parent.verticalCenter
            diameter: 44
            iconSize: 20
            iconName: "arrow-up-down"
            tip: family.ways[family.told ? 1 : 0].label
            onClicked: kindMenu.openAt(wayButton, 0, height, family.ways.map(w => ({
                text: w.label, checked: (w.value === "story") === family.told, run: () => { arrive.rise(); family.choose(w.value) } })))
        }
    }
    FindBar {
        z: 5
        x: list.x
        y: list.y + tabRow.y - list.contentY
        width: list.width
        height: tabRow.height
        placeholder: qsTr("Find chapter")
        open: page.finding
        onOpenChanged: if (open) list.toTabs()
        onTextChanged: page.filter = text
        onClosed: page.finding = false
    }

    // What to do with the chapters picked.
    PickBar {
        id: pickBar
        x: list.x
        width: list.width
        open: page.selecting
        count: page.pickedCount
        onClosed: page.endSelection()
        actions: [
            { text: qsTr("Download"), icon: "download", primary: true, visible: !page.local && !page.onlineOnly, enabled: page.pickedCount > 0,
              run: () => { page.download(page.selectedUnits()); page.endSelection() } },
            { text: qsTr("Mark read"), icon: "eye", enabled: page.pickedCount > 0,
              run: () => { Router.markUnits(Object.assign({}, page.series, { id: page.seriesId }), page.selectedUnits(), true); page.endSelection() } },
            { text: qsTr("Mark unread"), icon: "eye-off", enabled: page.pickedCount > 0,
              run: () => { Router.markUnits(Object.assign({}, page.series, { id: page.seriesId }), page.selectedUnits(), false); page.endSelection() } },
            { text: qsTr("Bookmark"), icon: "bookmark-plus", enabled: page.pickedCount > 0,
              run: () => {
                  const keys = page.selectedUnits().map(c => c.key)
                  // All bookmarked already: the button takes them off.
                  Library.setBookmarked(page.seriesId, keys, !keys.every(k => page.bookmarks[k]))
                  page.endSelection()
              } },
            { text: qsTr("Remove downloads"), icon: "trash", visible: !page.local && !page.onlineOnly, enabled: page.selectedUnits().some(c => page.isDownloaded(c)),
              run: () => removal.get().ask(page.seriesId, page.selectedUnits()) }
        ]
    }

    DetailsBar {
        id: bar
        visible: !page.side
        readonly property var head: list.headerItem ? list.headerItem.head : null
        // (The page itself starts under the status bar.)
        y: -page.inset
        inset: page.inset
        title: page.shown.title || ""
        ground: head ? head.ground : 0
        named: head ? head.named : 0
        moreShown: ground
        overArt: page.look !== "corner"
        rests: page.banner ? 16 : 0
        onMore: (anchor) => page.openMore(anchor)
    }

    BackToTop { flick: list; onClicked: list.letGo() }
}
