import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Saved comics, novels, shows and songs, each on its own under its name at the
// top: its lists (reading, planned, on hold, completed, dropped, the user's
// own), what is new, favourites, and three views (grid, compact grid, list).
Item {
    id: page
    property string filter: ""
    property var task: Library.entries("", true)
    property var checkTask: null
    property var skipped: []
    // Select: pick several series to move, list or remove together.
    property bool selecting: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: selecting || filter.length > 0 || (!!checkTask && checkTask.loading)
    readonly property Flickable scroller: flick
    // Picking series has the bar's place, and Back leaves it.
    readonly property bool takesBar: selecting
    readonly property bool holdsBack: selecting
    function stepBack() { if (!selecting) return false; endSelection(); return true }
    property var selection: ({})
    readonly property int selectedCount: Object.keys(selection).length
    onMediaChanged: { selecting = false; selection = ({}) }

    readonly property string media: {
        const m = App.settings.libraryMedia || "comic"
        return m === "music" && !Router.sectionShown("music") ? "comic" : m
    }
    // A list hidden or removed (on another device too) shows All.
    readonly property string category: {
        const c = App.settings.libraryCategory || "all"
        return c === "all" || c === "new" || c === "favourites" || categories.some(x => x.value === c) ? c : "all"
    }
    readonly property string view: App.settings.libraryView || "grid"
    readonly property string coverKey: "libraryCoverSize_" + media
    readonly property string coverSize: App.settings[coverKey] || "inherit"
    readonly property real coverScale: coverSize === "inherit" ? Theme.coverScale : Theme.scaleForCover(coverSize)
    readonly property var coverOptions: [
        { value: "inherit", label: qsTr("Use interface size") },
        { value: "small", label: qsTr("Small covers") },
        { value: "default", label: qsTr("Default covers") },
        { value: "large", label: qsTr("Large covers") },
        { value: "extraLarge", label: qsTr("Extra large covers") }
    ]

    readonly property string sort: Router.sortOf("librarySort", media, category) || "updates"
    function defaultSortDir(mode) { return mode === "title" || mode === "source" ? "asc" : "desc" }
    readonly property string sortDir: {
        const stored = (App.settings.librarySortDir || {})[media + ":" + category]
        return stored === "asc" || stored === "desc" ? stored : defaultSortDir(sort)
    }
    function setSortDir(dir) {
        const next = dir === "asc" ? "asc" : "desc"
        if (next === sortDir) return
        const map = Object.assign({}, App.settings.librarySortDir || {})
        map[media + ":" + category] = next
        slide.turn(0, () => App.setSetting("librarySortDir", map))
    }
    function toggleSortDir() { setSortDir(sortDir === "asc" ? "desc" : "asc") }
    readonly property var categories: Router.libraryCategories(media)
    // The app's own lists show once something is on them (or while open).
    readonly property var lists: categories.filter(c => c.custom || counts[c.value] > 0 || c.value === category)

    // The last result, kept while a refresh runs.
    property var all: []
    Connections {
        target: page.task
        function onFinished() {
            page.all = Router.keepTask(page.all, page.task)
            if (page.sifting) page.sift()
        }
    }
    // Downloaded and Unread: "" (off), "only" or "not"; together they narrow
    // the list (both must hold).
    readonly property string downloadedFilter: App.settings.libraryDownloaded || ""
    readonly property string unreadFilter: App.settings.libraryUnread || ""
    // The rest, kept for each medium: {status, genres, notGenres, sources,
    // notSources, langs: [...], started, tracked: "only" or "not"}.
    readonly property var filters: (App.settings.libraryFilters || {})[media] || ({})
    readonly property bool ruled: Object.keys(filters).length > 0
    readonly property int filterCount: (downloadedFilter ? 1 : 0) + (unreadFilter ? 1 : 0)
        + Object.keys(filters).reduce((n, k) => n + (typeof filters[k] === "string" ? 1 : filters[k].length), 0)
    function setFilters(next) {
        const kept = {}
        for (const k in next) if (next[k] && next[k].length) kept[k] = typeof next[k] === "string" ? next[k] : Array.from(next[k])
        App.setSetting("libraryFilters", Object.assign({}, App.settings.libraryFilters || {}, { [media]: kept }))
    }
    function setFilter(key, value) { setFilters(Object.assign({}, filters, { [key]: value })) }
    function toggleFilter(key, value) {
        const now = Array.from(filters[key] || [])
        setFilter(key, now.indexOf(value) >= 0 ? now.filter(v => v !== value) : now.concat([value]))
    }
    function clearFilters() {
        App.setSetting("libraryDownloaded", "")
        App.setSetting("libraryUnread", "")
        setFilters({})
    }
    function statusLabel(s) {
        return { ongoing: qsTr("Ongoing"), finished: qsTr("Finished"), hiatus: qsTr("On hiatus"), cancelled: qsTr("Cancelled") }[s] || qsTr("Unknown")
    }
    // The medium's sources by key, read when a filter first asks.
    // Kept in place: bindings call this.
    property var readRows: ({})
    function sourceRows() {
        const at = media + App.manifestVersion
        if (readRows.at !== at) {
            readRows.at = at
            readRows.rows = {}
            for (const s of (media === "novel" ? Novels : media === "anime" ? Anime : Comics).sources()) readRows.rows[s.key] = s
        }
        return readRows.rows
    }
    function sourceName(key) {
        const row = sourceRows()[key]
        return row ? row.label : key === "anilist" ? "AniList" : media === "comic" ? Comics.sourceLabel(key) : key
    }
    function languagesOf(sources) {
        const seen = {}, out = []
        for (const s of sources) {
            const row = sourceRows()[s.value]
            if (!row || !row.language || row.language === "*" || seen[row.language]) continue
            seen[row.language] = true
            out.push({ value: row.language, label: row.languageName || row.language })
        }
        return out
    }
    // What is on, each a chip that takes itself off.
    readonly property var filterChips: {
        const out = [], add = (label, not, off) => out.push({ label: label, not: not, off: off })
        const f = filters, drop = (k, v) => () => setFilter(k, Array.from(filters[k] || []).filter(x => x !== v))
        if (downloadedFilter) add(qsTr("Downloaded"), downloadedFilter === "not", () => App.setSetting("libraryDownloaded", ""))
        if (unreadFilter) add(media === "anime" ? qsTr("Unwatched") : qsTr("Unread"), unreadFilter === "not", () => App.setSetting("libraryUnread", ""))
        if (f.started) add(qsTr("Started"), f.started === "not", () => setFilter("started", ""))
        if (f.tracked) add(qsTr("Tracked"), f.tracked === "not", () => setFilter("tracked", ""))
        for (const v of f.status || []) add(statusLabel(v), false, drop("status", v))
        for (const k of ["genres", "notGenres"]) for (const v of f[k] || []) add(v, k === "notGenres", drop(k, v))
        for (const k of ["sources", "notSources"]) for (const v of f[k] || []) add(sourceName(v), k === "notSources", drop(k, v))
        for (const v of f.langs || []) add(App.languageName(v), false, drop("langs", v))
        return out
    }

    // Filters kept under a name, as chips beside the lists.
    readonly property var views: Array.from(App.settings.libraryViews || []).filter(v => v.media === media)
    function sameView(v) {
        const plain = r => JSON.stringify(Object.keys(r || {}).sort().map(k => [k, typeof r[k] === "string" ? r[k] : Array.from(r[k]).sort()]))
        return v.category === category && (v.downloaded || "") === downloadedFilter && (v.unread || "") === unreadFilter && plain(v.rules) === plain(filters)
            && (!v.sort || v.sort === sort) && (!v.sortDir || v.sortDir === sortDir) && (!v.view || v.view === view)
    }
    readonly property var savedView: filterCount > 0 ? views.find(sameView) || null : null
    function openView(v) {
        const nextCat = v.category || "all"
        slide.turn(0, () => {
            App.setSetting("libraryDownloaded", v.downloaded || "")
            App.setSetting("libraryUnread", v.unread || "")
            setFilters(v.rules || {})
            App.setSetting("libraryCategory", nextCat)
            if (v.sort) Router.setSortOf("librarySort", media, nextCat, v.sort)
            if (v.sortDir === "asc" || v.sortDir === "desc") {
                const map = Object.assign({}, App.settings.librarySortDir || {})
                map[media + ":" + nextCat] = v.sortDir
                App.setSetting("librarySortDir", map)
            }
            if (v.view === "grid" || v.view === "compact" || v.view === "list")
                App.setSetting("libraryView", v.view)
        })
    }
    function duplicateView(v) {
        const all = Array.from(App.settings.libraryViews || [])
        const copy = Object.assign({}, v, { id: String(Date.now()) + "-" + all.length, name: qsTr("%1 copy").arg(v.name) })
        App.setSetting("libraryViews", all.concat([copy]))
        Router.toast(qsTr("%1 duplicated").arg(v.name), "success")
    }
    function updateView(v) {
        const all = Array.from(App.settings.libraryViews || [])
        const updated = { category: page.category, downloaded: page.downloadedFilter, unread: page.unreadFilter,
                          rules: page.filters, sort: page.sort, sortDir: page.sortDir, view: page.view }
        App.setSetting("libraryViews", all.map(x => x.id === v.id ? Object.assign({}, x, updated) : x))
        Router.toast(qsTr("%1 updated").arg(v.name), "success")
    }
    function nameView(id, name) { viewName.ask(id, name) }
    function viewMenu(chip, x, y, v) {
        menu.openAt(chip, x, y, [
            { text: qsTr("Update from current"), icon: "refresh-cw", run: () => updateView(v) },
            { text: qsTr("Duplicate"), icon: "copy", run: () => duplicateView(v) },
            { text: qsTr("Rename"), icon: "pencil", run: () => nameView(v.id, v.name) },
            { text: qsTr("Remove"), icon: "trash", danger: true, run: () => {
                const was = Array.from(App.settings.libraryViews || [])
                App.setSetting("libraryViews", was.filter(x => x.id !== v.id))
                Router.toast(qsTr("%1 removed").arg(v.name), "info", { label: qsTr("Undo"), run: () => App.setSetting("libraryViews", was) })
            } }])
    }

    // Library.sift's answer: which series pass, which hold the search text
    // in their author or genres, and what there is to filter by.
    property var sifted: null
    property var siftTask: null
    readonly property string find: filter.trim()
    readonly property bool sifting: !songs && (ruled || find.length > 1 || (!!filterSheet.instance && filterSheet.instance.visible))
    readonly property string siftKey: JSON.stringify([media, filters, find, sifting])
    onSiftKeyChanged: if (sifting) siftSoon.restart()
    Timer { id: siftSoon; interval: page.sifted ? 60 : 0; onTriggered: page.sift() }
    function sift() {
        const rules = Object.assign({}, filters)
        if (rules.langs) {
            const rows = sourceRows()
            rules.from = Object.keys(rows).filter(k => rules.langs.indexOf(rows[k].language) >= 0)
        }
        siftTask = Library.sift(media, rules, find)
    }
    Connections {
        target: page.siftTask
        function onFinished(result) { page.sifted = result }
    }
    // Nothing is shown before the filters have been asked once: a whole
    // library that shrinks a moment later reads as a glitch.
    readonly property bool unsifted: ruled && (!sifted || sifted.media !== media)
    // (Rows are not handed to functions of the page here: each such call
    // copies the whole row, and thousands of them held the page up.)
    readonly property var inMedia: {
        const of = media, ids = !ruled ? null : unsifted ? {} : sifted.ids
        const here = downloadedFilter, left = unreadFilter
        return all.filter(e => e.media === of && (!ids || ids[e.id] === true)
            && (here === "" || ((e.downloaded || 0) > 0) === (here === "only"))
            && (left === "" || ((e.unread || 0) > 0) === (left === "only")))
    }
    // Lists kept out of All: their series show only under their own chip.
    readonly property var outOfAll: Array.from(App.settings.libraryOutOfAll || [])
    function setOutOfAll(id, out) {
        const next = outOfAll.filter(x => x !== id)
        if (out) next.push(id)
        App.setSetting("libraryOutOfAll", next)
    }
    // How many series each chip holds.
    readonly property var counts: {
        const c = { all: 0, favourites: 0, new: 0 }, out = outOfAll
        for (const e of inMedia) {
            const on = [e.category || "reading"].concat(e.lists ? e.lists.split(",") : [])
            if (!out.length || !on.some(k => out.indexOf(k) >= 0)) c.all += 1
            if (e.newUnits > 0) c.new += 1
            for (const k of on) if (k) c[k] = (c[k] || 0) + 1
            if (e.favourite) c.favourites += 1
        }
        return c
    }
    readonly property var entries: {
        const f = filter.trim().toLowerCase(), list = category, off = outOfAll.map(id => "," + id + ","), mark = "," + list + ","
        const named = f && sifted && sifted.media === media && sifted.text === find ? sifted.named : null
        const out = inMedia.filter(e => {
            if (list === "favourites") { if (!e.favourite) return false }
            else if (list === "new") { if (!(e.newUnits > 0)) return false }
            else if (list !== "all" || off.length) {
                const on = "," + (e.category || "reading") + "," + (e.lists || "")
                if (list === "all" ? off.some(k => on.indexOf(k) >= 0) : on.indexOf(mark) < 0) return false
            }
            return !f || (e.title || "").toLowerCase().includes(f) || (!!named && !!named[e.id])
        })
        // "updates" keeps the stored order: new chapters first, then recent.
        // (What it goes by is read once for each, not at every comparison.)
        const dir = sortDir === "asc" ? 1 : -1
        if (sort === "title") return out.map(e => [String(e.title || ""), e]).sort((a, b) => a[0].localeCompare(b[0]) * dir).map(r => r[1])
        if (sort === "source") return out.map(e => [String(e.sourceLabel || e.source || ""), String(e.title || ""), e]).sort((a, b) => (a[0].localeCompare(b[0]) || a[1].localeCompare(b[1])) * dir).map(r => r[2])
        if (sort === "progress") return out.map(e => [Number(Seasons.share(e)) || 0, String(e.title || ""), e]).sort((a, b) => ((a[0] - b[0]) || a[1].localeCompare(b[1])) * dir).map(r => r[2])
        if (sort === "recent") return out.map(e => [e.progressAt || 0, e]).sort((a, b) => (a[0] - b[0]) * dir).map(r => r[1])
        if (sort === "added") return out.map(e => [e.addedAt || 0, e]).sort((a, b) => (a[0] - b[0]) * dir).map(r => r[1])
        if (sort === "score") return out.slice().sort((a, b) => ((a.ownScore || 0) - (b.ownScore || 0)) * dir || (b.progressAt || 0) - (a.progressAt || 0))
        if (sort === "unread") return out.map(e => [e.unread || 0, e.progressAt || 0, e]).sort((a, b) => ((a[0] - b[0]) || (a[1] - b[1])) * dir).map(r => r[2])
        return sortDir === "asc" ? out.slice().reverse() : out
    }
    // Shows' logos, there before their pages are.
    Timer {
        interval: 600
        running: page.visible && page.media === "anime" && page.entries.length > 0
        onTriggered: Shows.keepLogos(page.entries.slice(0, 24).map(e => VideoPrefs.logoOf(e)).filter(Boolean))
    }
    readonly property bool hasNew: counts.new > 0 || category === "new"
    readonly property var listOrder: ["all"].concat(hasNew ? ["new"] : [], ["favourites"], lists.map(c => c.value))
    function stepCategory(step) {
        const next = listOrder[listOrder.indexOf(category) + step]
        if (next !== undefined) pick("libraryCategory", next)
        return next !== undefined
    }
    // Another list, medium, order or view: the new one slides in from the
    // side it is on (or fades in, where there is no side).
    function pick(key, value) {
        const order = key === "libraryCategory" ? listOrder : key === "libraryMedia" ? mediaOptions.map(o => o.value) : null
        const from = order ? order.indexOf(key === "libraryMedia" ? media : category) : 0, to = order ? order.indexOf(value) : 0
        const leaves = key === "libraryCategory" && !!savedView
        if (order && from === to && !leaves) return
        // Out of a saved view: its filters go with it.
        slide.turn(Math.sign(to - from), () => { if (leaves) clearFilters(); App.setSetting(key, value) })
    }
    // Each list in its own order.
    function pickSort(value) {
        if (value === sort) { toggleSortDir(); return }
        slide.turn(0, () => {
            Router.setSortOf("librarySort", media, category, value)
            const map = Object.assign({}, App.settings.librarySortDir || {})
            delete map[media + ":" + category]
            App.setSetting("librarySortDir", map)
        })
    }
    readonly property string categoryLabel: category === "favourites" ? qsTr("Favourites") : category === "new" ? qsTr("New")
        : (categories.find(c => c.value === category) || { label: "" }).label

    readonly property bool checking: checkTask ? checkTask.loading : false
    readonly property var mediaOptions: [{ value: "comic", label: qsTr("Comics"), icon: "book-open" },
        { value: "novel", label: qsTr("Novels"), icon: "book-text" }, { value: "anime", label: qsTranslate("ShowsPage", "Shows"), icon: "tv" }]
        .concat(Router.sectionShown("music") ? [{ value: "music", label: qsTr("Music"), icon: "music" }] : [])
    // Songs saved from Music: files and plugins' songs.
    readonly property bool songs: media === "music"
    readonly property var savedSongs: {
        App.dependOn(Music.libraryRevision)
        if (!songs) return []
        const q = filter.toLowerCase()
        const all = Music.library()
        return q ? all.filter(s => (s.title + " " + (s.artists || []).join(" ") + " " + (s.anime || s.album || "")).toLowerCase().includes(q)) : all
    }
    // Rows on screen; more come 50 at a time (a Repeater of hundreds is
    // slow to build and to tear down on phones).
    property int songsShown: 50
    readonly property var sortOptions: [{ value: "updates", label: qsTr("New chapters first") },
        { value: "recent", label: media === "anime" ? qsTr("Recently watched") : qsTr("Recently read") },
        { value: "added", label: qsTr("Recently added") }, { value: "title", label: qsTr("Title") },
        { value: "unread", label: media === "anime" ? qsTr("Unwatched count") : qsTr("Unread count") },
        { value: "progress", label: qsTr("Progress %") }, { value: "source", label: qsTr("Source") },
        { value: "score", label: qsTranslate("ScoreSheet", "Your score") }]
    readonly property var viewOptions: [{ value: "grid", icon: "layout-grid", label: qsTr("Grid") },
        { value: "compact", icon: "grid-2x2", label: qsTr("Compact grid") }, { value: "list", icon: "list", label: qsTr("List") }]

    readonly property var tiles: Seasons.gather(entries)
    function open(it, cover) {
        if (selecting) toggle(it)
        else if (it.members) Router.openSet(it)
        else Router.openSeries(it, cover)
    }

    function search(text) { head.field.text = text }
    function toggleSelecting() { if (selecting) endSelection(); else selecting = true }
    function isPicked(it, s) { return it.members ? it.members.every(m => !!s[m.id]) : !!s[it.id] }
    function toggle(it) {
        const s = Object.assign({}, selection), off = isPicked(it, s)
        for (const m of it.members || [it]) {
            if (off) delete s[m.id]
            else s[m.id] = true
        }
        selection = s
    }
    // Series shown as one (Seasons): put together what is picked, or take a
    // set apart when it is all that is picked.
    readonly property bool onlySet: {
        const ids = Object.keys(selection), all = entries.filter(e => !!selection[e.id])
        return ids.length > 1 && all.length === ids.length && !!all[0].setId && all.every(e => e.setId === all[0].setId)
    }
    function combineSelected() {
        const ids = Object.keys(selection)
        if (onlySet) Library.separate(ids)
        else Library.combine(ids)
        endSelection()
    }
    function selectAll() {
        const s = {}
        for (const e of entries) s[e.id] = true
        selection = s
    }
    function invertSelection() {
        const s = {}
        for (const e of entries) if (!selection[e.id]) s[e.id] = true
        selection = s
    }
    readonly property bool allSelectedFavourited: {
        const ids = Object.keys(selection)
        if (ids.length === 0) return false
        const chosen = all.filter(e => !!selection[e.id])
        return chosen.length > 0 && chosen.every(e => !!e.favourite)
    }
    function favouriteSelected(on) {
        const ids = Object.keys(selection)
        if (ids.length === 0) return
        for (const id of ids) Library.setFavourite(id, on)
        Router.toast(on ? (ids.length === 1 ? qsTr("1 series favourited") : qsTr("%1 series favourited").arg(ids.length))
                        : (ids.length === 1 ? qsTr("1 series unfavourited") : qsTr("%1 series unfavourited").arg(ids.length)), "success")
        endSelection()
    }
    function markSeenSelected() {
        const ids = Object.keys(selection)
        if (ids.length === 0) return
        for (const id of ids) Library.markSeen(id)
        Router.toast(ids.length === 1 ? qsTr("1 series marked seen") : qsTr("%1 series marked seen").arg(ids.length), "success")
        endSelection()
    }
    function endSelection() { selecting = false; selection = ({}) }
    function moveSelected() {
        const list = []
        for (const id of Object.keys(selection)) {
            const row = Library.seriesRow(id)
            if (!row.id || String(row.sourceUrl || "").startsWith("file:")) continue
            list.push({ id: row.id, media: row.media, title: row.title, cover: row.cover || "", source: row.source,
                        sourceLabel: row.media === "novel" ? ((Novels.sources().find(x => x.key === row.source) || {}).label || row.source)
                                                         : Comics.sourceLabel(row.source),
                        sourceUrl: row.sourceUrl, extra: row.extra || {} })
        }
        if (list.length === 0) { Router.toast(qsTr("Files on this device stay where they are."), "info"); return }
        migrate.start(list)
    }

    // Library changes come every couple of seconds while reading (progress):
    // a page out of sight (another section, under a reader or the player)
    // only notes them and reloads once it shows again.
    property bool libraryStale: false
    // A phone: how covers look is in the sheet with the filters.
    readonly property bool tight: Theme.compact
    // Things that want a look, until the user has seen them.
    readonly property bool caring: Upkeep.attention > Number(App.settings.libraryCareHiddenAt || 0)
    // Instant stats header strip (#16).
    readonly property var libraryStats: {
        App.dependOn(Library.revision)
        return Library.stats()
    }
    // Quick random pick from current filtered entries (#14).
    function openRandom() {
        if (entries.length === 0) return
        const pick = entries[Math.floor(Math.random() * entries.length)]
        if (pick) Router.openSeries(pick, null)
    }
    // RFC 4180 CSV escaping for visible library export (#15).
    function formatEntriesCsv(list) {
        const esc = function(v) {
            const s = String(v === undefined || v === null ? "" : v)
            // Titles and source labels can come from outside the app.
            const cell = /^[\s\uFEFF]*[=+@-]|^[\t\r\n]/.test(s) ? "'" + s : s
            return /[",\r\n]/.test(cell) ? "\"" + cell.replace(/"/g, "\"\"") + "\"" : cell
        }
        const rows = ["Title,Media,Category,Source,Unread,Favourite"]
        const arr = list || []
        for (let i = 0; i < arr.length; i++) {
            const e = arr[i]
            rows.push([
                esc(e.title || ""),
                esc(e.media || ""),
                esc(e.category || "reading"),
                esc(e.sourceLabel || e.source || ""),
                esc(e.unread || 0),
                esc(e.favourite ? "yes" : "no")
            ].join(","))
        }
        return rows.join("\n")
    }
    function exportVisible() {
        if (entries.length === 0) {
            Router.toast(qsTr("Nothing to export"), "info")
            return
        }
        const csv = formatEntriesCsv(entries)
        if (App.mobile && App.shareText(csv, qsTr("Library export"))) return
        App.copy(csv)
        Router.toast(entries.length === 1 ? qsTr("Copied 1 title as CSV") : qsTr("Copied %1 titles as CSV").arg(entries.length), "success")
    }

    // What is behind ⋯.
    function more() {
        const waiting = Library.unreadUpdates
        // Of what is shown, one not read or watched to its end.
        const unfinished = songs ? [] : entries.filter(e => e.category !== "completed" && e.category !== "dropped")
        const items = [
            songs || selecting ? undefined : { text: qsTr("Select"), icon: "list-checks", run: () => toggleSelecting() },
            { text: qsTr("Updates"), icon: waiting > 0 ? "bell-dot" : "bell", detail: waiting > 0 ? String(waiting) : "", run: () => Router.openUpdates() },
            // Seen without reading them: the badges go, nothing is marked read.
            waiting > 0 ? { text: qsTr("Clear updates"), icon: "check-check", run: () => Library.markAllSeen() } : undefined,
            { text: checking ? qsTr("Checking…") : qsTr("Check for updates"), icon: "refresh-cw", enabled: !checking, run: () => checkTask = Library.checkUpdates() },
            { text: qsTr("Upcoming", "release radar"), icon: "calendar", run: () => Router.openUpcoming() },
            unfinished.length > 1 ? { text: qsTr("Surprise me"), icon: "shuffle", run: () => Router.openSeries(unfinished[Math.floor(Math.random() * unfinished.length)], null) } : undefined]
        if (!songs && entries.length > 0) {
            items.push({ text: qsTranslate("ListPicture", "List as a picture"), icon: "image", run: () => listPicture.get().show(category === "all" ? mediaOptions.find(o => o.value === media).label : categoryLabel, entries) })
            items.push({ text: qsTr("Export visible as CSV"), icon: "download", run: () => page.exportVisible() })
        }
        if (!songs) {
            items.push(null, { text: qsTr("Notes"), icon: "file-text", run: () => Router.shell.push("pages/ReadingIndex.qml", {}) },
                { text: qsTr("Library health"), icon: "activity", detail: caring ? String(Upkeep.attention) : "",
                  run: () => { App.setSetting("libraryCareHiddenAt", Upkeep.attention); Router.openLibraryCare() } })
            if (skipped.length > 0)
                items.push({ text: qsTr("%1 skipped").arg(skipped.length), icon: "list", run: () => Router.shell.push("pages/ReadingIndex.qml", { skipped: skipped }) })
        }
        return items.filter(i => i !== undefined)
    }
    function looks() {
        return viewOptions.map(o => ({ text: o.label, icon: o.icon, checked: o.value === view, run: () => pick("libraryView", o.value) }))
            .concat(view === "list" ? [] : [null], view === "list" ? [] : coverOptions.map(o => ({
                text: o.label, checked: o.value === coverSize, run: () => App.setSetting(coverKey, o.value) })))
    }
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; refresh.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.libraryStale = true }
    }
    Connections {
        target: Downloads
        function onChanged() {
            if (!page.visible) page.libraryStale = true
            else if (!refresh.running) refresh.start()
        }
    }
    Timer { id: refresh; interval: 300; onTriggered: page.task = Library.entries("", true) }
    Connections {
        target: page.checkTask
        function onFinished(result) {
            page.skipped = result.skipped || []
            Router.toast(result.newUnits > 0 ? result.newUnits + qsTr(" new chapters found") : qsTr("Everything is up to date"),
                         result.newUnits > 0 ? "success" : "info")
        }
        function onFailed(error) { Router.toast(error, "error") }
    }

    // Picked in the welcome and still without a source to read them from.
    property var expected: Importer.unmatched
    readonly property var waiting: {
        if (media === "anime" || songs) return []
        const have = new Set(all.map(e => String(e.title).toLowerCase()))
        return Array.from(expected).filter(t => t.picked && t.media === media && !have.has(String(t.title).toLowerCase()))
    }

    ActionMenu { id: menu }
    LazyPanel { id: filterSheet; LibraryFilters { library: page } }
    LazyPanel { id: listPicture; ListPicture {} }
    ConfirmDialog {
        id: viewName
        property string viewId: ""
        asksText: true
        heading: viewId ? qsTr("Rename") : qsTr("Save these filters")
        placeholder: qsTr("Name")
        confirmText: viewId ? qsTr("Rename") : qsTr("Save")
        onConfirmed: {
            const clean = String(value || "").replace(/[\u0000-\u001f\u007f]/g, "").trim()
            if (!clean) return
            const all = Array.from(App.settings.libraryViews || [])
            if (viewId) App.setSetting("libraryViews", all.map(v => v.id === viewId ? Object.assign({}, v, { name: clean }) : v))
            else App.setSetting("libraryViews", all.concat([{ id: String(Date.now()), name: clean, media: page.media, category: page.category,
                                                             downloaded: page.downloadedFilter, unread: page.unreadFilter, rules: page.filters,
                                                             sort: page.sort, sortDir: page.sortDir, view: page.view }]))
        }
        function ask(id, name) { viewId = id; value = name; open() }
    }
    // The user's own lists (issue #9): made, renamed and removed here and
    // in Settings → Library.
    ConfirmDialog {
        id: listName
        property string listId: ""
        asksText: true
        heading: listId ? qsTr("Rename list") : qsTr("New list")
        placeholder: qsTr("Name, like Isekai or Weekly")
        confirmText: listId ? qsTr("Rename") : qsTr("Add")
        onConfirmed: {
            if (listId) Library.renameCategory(listId, value)
            else App.setSetting("libraryCategory", Library.addCategory(value, page.media))
        }
        function ask(id, name) { listId = id; value = name; open() }
    }
    ConfirmDialog {
        id: listRemove
        property var list: null
        heading: list ? qsTr("Remove the list %1?").arg(list.label) : ""
        message: qsTr("Its series stay in your library.")
        confirmText: qsTr("Remove")
        destructive: true
        onConfirmed: Library.removeCategory(list.value)
    }
    // Every list: rename, move or hide it; the user's own can be removed.
    // Built-in lists keep their meaning (trackers, sync and backups use
    // them), so they are hidden rather than removed.
    function listMenu(chip, x, y, list) {
        const at = page.lists.findIndex(c => c.value === list.value)
        menu.openAt(chip, x, y, [
            { text: qsTr("Rename"), icon: "pencil", run: () => listName.ask(list.value, list.label) },
            list.renamed ? { text: qsTr("Use the name %1").arg(list.defaultLabel), icon: "rotate-ccw",
                             run: () => Library.renameCategory(list.value, "") } : undefined,
            { text: qsTr("Move left"), icon: "chevron-left", enabled: at > 0, run: () => page.moveList(list.value, page.lists[at - 1].value) },
            { text: qsTr("Move right"), icon: "chevron-right", enabled: at < page.lists.length - 1,
              run: () => page.moveList(list.value, page.lists[at + 1].value) },
            null,
            page.outOfAll.indexOf(list.value) >= 0
                ? { text: qsTr("Show in All"), icon: "eye", run: () => page.setOutOfAll(list.value, false) }
                : { text: qsTr("Keep out of All"), icon: "eye-off", run: () => page.setOutOfAll(list.value, true) },
            { text: qsTr("Hide list"), icon: "eye-off", run: () => page.hideList(list) },
            list.custom ? { text: qsTr("Remove list"), icon: "trash", danger: true, run: () => { listRemove.list = list; listRemove.open() } }
                        : undefined].filter(i => i !== undefined))
    }
    // Past the next one showing, and any empty ones between.
    function moveList(value, past) {
        const order = categories.map(c => c.value)
        Library.moveCategory(value, order.indexOf(past) - order.indexOf(value), true)
    }
    function hideList(list) {
        Library.setCategoryHidden(list.value, true)
        Router.toast(qsTr("%1 is hidden.").arg(list.label), "info",
                     { label: qsTr("Undo"), run: () => Library.setCategoryHidden(list.value, false) })
    }
    MigrateDialog {
        id: migrate
        onClosed: page.endSelection()
    }
    function removeSelected() {
        const ids = Object.keys(selection)
        Router.undoable(ids, false, ids.length === 1 ? qsTr("1 series left your library") : qsTr("%1 series left your library").arg(ids.length),
                        () => ids.forEach(id => Library.remove(id)))
        endSelection()
    }

    ActionMenu { id: lookMenu; roomy: true }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60 + pickBar.room

        // Touch screens: a sideways swipe moves to the next list (All,
        // Favourites, then the reader's lists), as in Mihon; in Retro, to the
        // next pivot.
        DragHandler {
            enabled: Theme.touch
            target: null
            xAxis.enabled: true
            yAxis.enabled: false
            property real lastX: 0
            property real speed: 0
            onTranslationChanged: {
                if (!active) return
                lastX = translation.x
                speed = centroid.velocity.x
                if (!Theme.retro && !page.songs) slide.follow(lastX, page.listOrder[page.listOrder.indexOf(page.category) + (lastX < 0 ? 1 : -1)] === undefined)
            }
            onActiveChanged: {
                if (active) { lastX = 0; speed = 0; return }
                // Far enough, or thrown (and not back again).
                const step = lastX < -80 || (lastX < -24 && speed < -500) ? 1 : lastX > 80 || (lastX > 24 && speed > 500) ? -1 : 0
                if (Theme.retro) { if (step) step > 0 ? mediaPivot.next() : mediaPivot.previous(); return }
                if (page.songs || !step || speed * step > 300 || !page.stepCategory(step)) slide.letGo()
            }
        }

        Column {
            id: column
            width: parent.width

            Item { width: 1; height: Theme.compact ? 8 : 20 }
            TabHead {
                id: head
                title: qsTr("Library")
                words: page.mediaOptions
                word: page.media
                onWordPicked: (value) => page.pick("libraryMedia", value)
                moreFor: page.more
                moreCount: Library.unreadUpdates > 0 || page.caring ? -1 : 0
                searches: true
                searchOpen: page.filter.length > 0
                hint: page.songs ? qsTr("Filter songs") : qsTr("Filter")
                fieldWidth: 260
                Component.onCompleted: field.text = page.filter
                RoundButton {
                    visible: page.selecting
                    iconName: "list-checks"
                    tip: qsTr("Select all")
                    Accessible.name: tip
                    onClicked: page.selectAll()
                }
                RoundButton {
                    visible: page.selecting
                    iconName: "arrow-right-left"
                    tip: qsTr("Invert selection")
                    Accessible.name: tip
                    onClicked: page.invertSelection()
                }
                RoundButton {
                    id: checkButton
                    visible: page.checking
                    iconName: "refresh-cw"
                    tip: qsTr("Checking…")
                    Accessible.name: tip
                    RotationAnimator on rotation {
                        running: page.checking && !Motion.reduced
                        loops: Animation.Infinite
                        from: 0; to: 360; duration: 900
                        onRunningChanged: if (!running) checkButton.rotation = 0
                    }
                }
                RoundButton {
                    visible: !page.songs && !page.selecting && page.entries.length > 0
                    iconName: "shuffle"
                    tip: qsTr("Random pick")
                    Accessible.name: tip
                    onClicked: page.openRandom()
                }
                RoundButton {
                    visible: !page.songs && !page.tight
                    iconName: "sliders-horizontal"
                    count: page.filterCount
                    tip: qsTr("Sort and filter")
                    Accessible.name: tip
                    onClicked: filterSheet.get().open()
                }
                RoundButton {
                    id: lookButton
                    visible: !page.songs && !page.tight
                    iconName: (page.viewOptions.find(o => o.value === page.view) || page.viewOptions[0]).icon
                    tip: qsTr("How covers look")
                    Accessible.name: tip
                    togglesPopup: lookMenu
                    onClicked: if (!popupWasUp) lookMenu.openAt(lookButton, width - lookMenu.implicitWidth, height + 6, page.looks())
                }
            }
            Connections {
                target: head.field
                function onTextChanged() { page.filter = head.field.text }
            }
            // (Something else than typing changed it.)
            Connections {
                target: page
                function onFilterChanged() { if (head.field.text !== page.filter) head.field.text = page.filter }
            }
            Item { width: 1; height: Theme.compact ? 12 : 18 }

            // Retro: the media as pivot headers (swiping the page sideways
            // turns them too).
            PivotHeaders {
                id: mediaPivot
                visible: Theme.retro
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                height: visible ? implicitHeight : 0
                options: page.mediaOptions
                value: page.media
                onPicked: (v) => page.pick("libraryMedia", v)
            }
            Item { width: 1; height: 14; visible: mediaPivot.visible }

            ChipRow {
                visible: !page.songs
                RoundButton {
                    visible: page.tight
                    diameter: 40
                    iconSize: 18
                    iconName: "sliders-horizontal"
                    count: page.filterCount
                    tip: qsTr("Sort and filter")
                    Accessible.name: tip
                    onClicked: filterSheet.get().open()
                }
                Repeater {
                    model: page.savedView ? [] : page.filterChips
                    Chip {
                        required property var modelData
                        roomy: true
                        text: modelData.label
                        excluded: modelData.not
                        trailingIcon: "x"
                        onClicked: modelData.off()
                    }
                }
                Chip {
                    visible: !page.savedView && page.filterCount > 0
                    roomy: true
                    selected: true
                    text: qsTr("Clear all")
                    detail: String(page.filterCount)
                    trailingIcon: "x"
                    Accessible.name: qsTr("Clear all %1 active filters").arg(page.filterCount)
                    onClicked: page.clearFilters()
                }
                Rectangle {
                    visible: !page.savedView && page.filterChips.length > 0
                    width: 1
                    height: 20
                    y: 10
                    color: Theme.border
                }
                Chip {
                    roomy: true
                    text: qsTr("All")
                    detail: String(page.counts.all || 0)
                    selected: page.category === "all" && !page.savedView
                    onClicked: page.pick("libraryCategory", "all")
                }
                Chip {
                    roomy: true
                    visible: page.hasNew
                    text: qsTr("New")
                    detail: String(page.counts.new || 0)
                    selected: page.category === "new" && !page.savedView
                    onClicked: page.pick("libraryCategory", "new")
                }
                Chip {
                    roomy: true
                    text: qsTr("Favourites")
                    detail: String(page.counts.favourites || 0)
                    selected: page.category === "favourites" && !page.savedView
                    onClicked: page.pick("libraryCategory", "favourites")
                }
                Repeater {
                    model: page.lists
                    Chip {
                        id: listChip
                        roomy: true
                        required property var modelData
                        text: modelData.label
                        iconName: page.outOfAll.indexOf(modelData.value) >= 0 ? "eye-off" : ""
                        detail: String(page.counts[modelData.value] || 0)
                        selected: page.category === modelData.value && !page.savedView
                        onClicked: page.pick("libraryCategory", modelData.value)
                        // Rename, move, hide (or remove) the list.
                        onPressAndHold: page.listMenu(listChip, width / 2, height, modelData)
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            // Mice only: touch taps ignore acceptedButtons (a tap would open it).
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onTapped: (point) => page.listMenu(listChip, point.position.x, point.position.y, listChip.modelData)
                        }
                    }
                }
                Repeater {
                    model: page.views
                    Chip {
                        id: viewChip
                        roomy: true
                        required property var modelData
                        text: modelData.name
                        iconName: "funnel"
                        selected: !!page.savedView && page.savedView.id === modelData.id
                        onClicked: selected ? page.clearFilters() : page.openView(modelData)
                        onPressAndHold: page.viewMenu(viewChip, width / 2, height, modelData)
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            // Mice only: touch taps ignore acceptedButtons (a tap would open it).
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onTapped: (point) => page.viewMenu(viewChip, point.position.x, point.position.y, viewChip.modelData)
                        }
                    }
                }
                Chip {
                    roomy: true
                    iconName: "plus"
                    Accessible.name: qsTr("New list")
                    onClicked: listName.ask("", "")
                }
            }

            Flow {
                visible: !page.songs && (page.libraryStats.saved || 0) > 0
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                topPadding: 8
                spacing: 10
                Text {
                    text: qsTr("%1 saved").arg(page.libraryStats.saved || 0)
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.features: { "tnum": 1 }
                }
                Text { text: "·"; color: Theme.textFaint; font.pixelSize: Theme.textXs }
                Text {
                    text: qsTr("%1 read").arg(page.libraryStats.read || 0)
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.features: { "tnum": 1 }
                }
                Text { text: "·"; color: Theme.textFaint; font.pixelSize: Theme.textXs }
                Text {
                    text: qsTr("%1 started").arg(page.libraryStats.series || 0)
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.features: { "tnum": 1 }
                }
                Text {
                    visible: page.filterCount > 0 || page.filter.trim().length > 0 || page.category !== "all"
                    text: "·"
                    color: Theme.textFaint
                    font.pixelSize: Theme.textXs
                }
                Text {
                    visible: page.filterCount > 0 || page.filter.trim().length > 0 || page.category !== "all"
                    text: qsTr("%1 shown").arg(page.entries.length)
                    color: Theme.accent
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.weight: Font.DemiBold
                    font.features: { "tnum": 1 }
                }
            }

            Item { width: 1; height: Theme.compact ? 14 : 18; visible: !page.songs }

            // What the lists above change, sliding as one (SideSlide).
            Column {
            id: shown
            width: parent.width
            transform: Translate { x: slide.offset }

            // Music: the songs saved, played as one list.
            Column {
                visible: page.songs
                width: parent.width
                Row {
                    visible: page.savedSongs.length > 0
                    x: Theme.gutter
                    spacing: 10
                    bottomPadding: 6
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: page.savedSongs.length === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(page.savedSongs.length)
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                    }
                    ScButton {
                        anchors.verticalCenter: parent.verticalCenter
                        compact: true
                        variant: "ghost"
                        iconName: "play"
                        text: qsTr("Play all")
                        onClicked: MusicQueue.playList(page.savedSongs, 0)
                    }
                }
                Repeater {
                    model: page.savedSongs.slice(0, page.songsShown)
                    SongRow {
                        required property var modelData
                        required property int index
                        x: Theme.gutter - 8
                        width: Math.min(parent.width - 2 * Theme.gutter + 16, 776)
                        song: modelData
                        onPlayed: MusicQueue.playList(page.savedSongs, index)
                    }
                }
                ScButton {
                    visible: page.savedSongs.length > page.songsShown
                    x: Theme.gutter
                    variant: "ghost"
                    compact: true
                    text: qsTr("Show %1 more").arg(Math.min(50, page.savedSongs.length - page.songsShown))
                    onClicked: page.songsShown += 50
                }
                StateView {
                    width: parent.width
                    within: flick
                    end: 60
                    visible: page.savedSongs.length === 0
                    empty: true
                    emptyTitle: page.filter ? qsTr("Nothing matches") : qsTr("No songs saved yet")
                    emptyIcon: "volume-2"
                }
            }

            CoverGrid {
                visible: page.view !== "list" && !page.songs
                items: page.view !== "list" && !page.songs ? page.tiles : []
                titlesInside: page.view === "compact"
                titleLines: 1
                showStatus: false
                spacing: Theme.compact ? 12 : 15
                rowGap: page.view === "compact" ? spacing : 18
                twoColumns: Theme.compact && page.coverSize === "extraLarge"
                minCardWidth: page.view === "compact" ? Math.round((Theme.compact ? 84 : 120) * page.coverScale)
                                                      : Math.round((Theme.compact ? 104 : 126) * page.coverScale)
                badgeFor: (it) => it.newUnits > 0 ? "+" + it.newUnits : ""
                progressFor: (it) => Seasons.share(it)
                subtitleFor: (it) => Seasons.subtitle(it)
                markedFor: { const s = page.selection; return (it) => page.isPicked(it, s) }
                onOpened: (it, cover) => page.open(it, cover)
            }
            CoverList {
                visible: page.view === "list" && !page.songs
                items: page.view === "list" && !page.songs ? page.tiles : []
                badgeFor: (it) => it.newUnits > 0 ? "+" + it.newUnits : ""
                progressFor: (it) => Seasons.share(it)
                subtitleFor: (it) => [it.members ? qsTr("%1 in one").arg(it.members.length) : "", Seasons.subtitle(it), it.sourceLabel || ""].filter(s => s).join(" · ")
                markedFor: { const s = page.selection; return (it) => page.isPicked(it, s) }
                onOpened: (it, cover) => page.open(it, cover)
            }

            Shelf {
                id: waitingShelf
                visible: items.length > 0
                width: parent.width
                topPadding: page.entries.length > 0 ? Theme.sectionGap : 0
                title: qsTr("Waiting for a source")
                items: page.category === "all" && !page.selecting && !page.filter && page.filterCount === 0 ? page.waiting : []
                onOpened: (it, cover) => Router.readFrom(it)
            }

            StateView {
                visible: !page.songs && !waitingShelf.visible
                width: parent.width
                within: flick
                end: 60
                task: page.all.length === 0 ? page.task : null
                empty: page.task && page.task.ok && !page.unsifted && page.entries.length === 0
                emptyTitle: page.filter || page.filterCount > 0 ? qsTr("Nothing matches")
                    : page.all.length === 0 ? qsTr("Your library is empty")
                    : page.category === "all" ? qsTr("Nothing saved here yet")
                    : qsTr("Nothing in %1").arg(page.categoryLabel)
                emptyText: page.filter || page.filterCount > 0 || page.all.length === 0 || page.category === "all" ? ""
                    : page.category === "new" ? "" : page.category === "favourites" ? qsTr("Tap the heart on a saved series to keep it here.")
                    : qsTr("Choose a category on a saved series' page to move it here.")
                emptyIcon: page.category === "favourites" ? "heart" : "library"
                onRetry: page.task = Library.entries("", true)
            }
            }
        }
    }

    SideSlide { id: slide; anchors.fill: flick; body: shown; flick: flick }
    // What to do with the series picked.
    PickBar {
        id: pickBar
        width: parent.width
        open: page.selecting
        count: page.selectedCount
        hint: qsTr("Tap series to pick them")
        onClosed: page.endSelection()
        actions: [
            { text: page.allSelectedFavourited ? qsTr("Unfavourite") : qsTr("Favourite"), icon: "heart", run: () => page.favouriteSelected(!page.allSelectedFavourited) },
            { text: qsTr("Mark seen"), icon: "check-check", run: () => page.markSeenSelected() },
            { text: page.onlySet ? qsTr("Separate") : qsTr("Combine"), icon: "layers", enabled: page.selectedCount > 1, run: () => page.combineSelected() },
            { text: qsTr("Move to another source"), icon: "arrow-right-left", visible: page.media !== "anime", run: () => page.moveSelected() },
            { text: qsTr("Lists"), icon: "library", run: (b) => Router.listMenu(Object.keys(page.selection), page.media, b, 0, -6, null, () => page.endSelection()) },
            { text: qsTr("Remove"), icon: "trash", run: () => page.removeSelected() }]
    }
    PullLine {
        flick: flick
        on: !page.selecting && !page.songs
        any: true
        busy: page.checking
        onPulled: if (!page.checking) page.checkTask = Library.checkUpdates()
    }
    BackToTop { flick: flick }
}
