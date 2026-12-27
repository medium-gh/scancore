import QtQuick
import Scancore

// A comic or a novel on the TV: its cover at the left, and beside it what it
// is, Continue and its chapters. Down into them the words make way, and the
// list has the room beside the cover.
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
        peopleTask = Comics.characters(series, media === "novel" ? "novel" : "comic")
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
    onTabChanged: {
        if (tab === "people" && Social.who) Social.needStars()
        if (tab === "order") {
            orderSeen = true
            if (family.error) family.ask()
        }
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
        if (sourceless) tab = "info"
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
    // "about", "buttons", "tabs" (with a place to jump to and the filters
    // beside them), "list" (chapters), "more" (titles or characters) or
    // "info" (the whole description, longer than its room).
    property string zone: "buttons"
    // "chapters", "order", "people", "more" or "info".
    property string tab: "chapters"
    property int buttonAt: 0
    property int tabAt: 0
    readonly property var buttonItems: [findButton, playButton, saveButton, moreButton, retryButton].filter(b => b.visible)
    readonly property var tabs: [sourceless ? "" : "chapters", family.there ? "order" : "", peopleCards.length > 0 ? "people" : "", moreCards.length > 0 ? "more" : "", loading ? "" : "info"].filter(Boolean)
    function listName(key) {
        return key === "chapters" ? qsTr("Chapters") : key === "order" ? family.name : key === "more" ? qsTr("More like this")
            : key === "people" ? qsTranslate("CharacterShelf", "Characters") : qsTranslate("TvShell", "Details")
    }
    // One more of them: the remote stays on the one it was on.
    property string tabHeld
    onTabsChanged: {
        if (zone === "tabs") {
            const at = tabs.indexOf(tabHeld)
            if (at >= 0) tabAt = at
            Qt.callLater(focusIn)
        }
        // Until the remote has been on them: the first there is, also when it
        // comes after the others.
        if (tabs.length && (tabs.indexOf(tab) < 0 || zone === "buttons" && !tabHeld)) tab = tabs[0]
    }
    // Places to jump to in a long list.
    readonly property int rangeSize: [50, 100, 200, 250, 500, 1000, 2000].find(n => rows.length / n <= 12) || 5000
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
    readonly property var stops: [choice, filterButton].filter(b => b.visible)
    readonly property int stopCount: tabs.length + stops.length
    readonly property bool raised: zone === "tabs" || zone === "list" || zone === "more" || zone === "info"
    property real p: raised ? 1 : 0
    Behavior on p { NumberAnimation { duration: Tv.ms(480); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
    readonly property var cards: tab === "order" ? orderCards : tab === "people" ? peopleCards : moreCards
    readonly property bool listed: tab === "chapters" ? rows.length > 0 : tab !== "info" && cards.length > 0

    function focusIn() {
        const tabStop = zone !== "tabs" ? null : tabAt < tabs.length ? tabBar.stop(tabAt) : stops[Math.min(tabAt - tabs.length, stops.length - 1)]
        if (zone === "list" && rows.length) list.forceActiveFocus()
        else if (zone === "more" && cards.length) moreGrid.forceActiveFocus()
        else if (zone === "info" && tab === "info" && info.stop) info.words.forceActiveFocus()
        else if (zone === "about" && about.stop) about.forceActiveFocus()
        else if (tabStop) tabStop.forceActiveFocus()
        else { zone = "buttons"; (buttonItems[Math.max(0, Math.min(buttonAt, buttonItems.length - 1))] || playButton).forceActiveFocus() }
    }
    function to(z) { zone = z; focusIn() }
    function toTabs() { tabAt = Math.max(0, tabs.indexOf(tab)); to("tabs") }
    function toBody() {
        if (listed) to(tab === "chapters" ? "list" : "more")
        else if (tab === "info" && info.stop && zone === "tabs") to("info")
        else if (zone === "buttons" && tabs.length) toTabs()
    }
    function shownAgain() { focusIn() }
    function back() {
        if (raised) { to("buttons"); return true }
        return false
    }
    Keys.onPressed: (event) => {
        const step = event.key === Qt.Key_Left ? -1 : event.key === Qt.Key_Right ? 1 : 0
        if (step && zone === "buttons") { buttonAt = Math.max(0, Math.min(buttonItems.length - 1, buttonAt + step)); focusIn() }
        else if (step && zone === "tabs") { tabAt = Math.max(0, Math.min(stopCount - 1, tabAt + step)); focusIn() }
        else if (event.key === Qt.Key_Up) {
            if (zone === "buttons" && about.stop) to("about")
            else if (zone === "tabs") to("buttons")
            else if (zone === "info") toTabs()
        } else if (event.key === Qt.Key_Down) {
            // Straight into the chapters; the tabs are above them.
            if (zone === "about") to("buttons")
            else if (zone === "buttons" || zone === "tabs") toBody()
        } else if (!step) return
        event.accepted = true
    }

    // ------------------------------------------------------------ looks
    readonly property var extra: series.extra || ({})
    readonly property string poster: shown.cover || series.cover || summary.cover || ""
    readonly property string referer: media === "comic" ? Comics.imageReferer(url) : ""
    readonly property string words: String(shown.description || series.description || "").replace(/<[^>]*>/g, " ").replace(/\s+/g, " ").trim()
    readonly property string source: local || sourceless ? "" : series.sourceLabel || summary.sourceLabel || (series.source ? Comics.sourceLabel(series.source) : "")
    readonly property string rated: series.rating ? String(series.rating) : ""
    readonly property var genres: (Array.isArray(series.genres) ? series.genres : series.genres ? String(series.genres).split(",") : []).map(g => Router.word(String(g).trim())).filter(Boolean)
    readonly property string count: chapters.length === 1 ? qsTr("1 chapter") : chapters.length ? qsTr("%1 chapters").arg(chapters.length) : ""
    readonly property var line: [shown.author || series.author || "", series.year ? String(series.year) : "", Router.word(shown.status || series.status), count, genres.slice(0, 3).join(", ")]
    // The words the phone's page has for these.
    function said(text) { return qsTranslate("SeriesPage", text) }
    readonly property int read: chapters.filter(isRead).length
    readonly property var facts: [
        { label: said("Author"), value: shown.author || series.author || "" },
        { label: said("Year"), value: series.year ? String(series.year) : "" },
        { label: said("Status"), value: Router.word(shown.status || series.status) },
        { label: said("Type"), value: Router.word(series.type) },
        { label: said("Rating"), value: rated ? "★ " + rated : "" },
        { label: qsTr("Chapters"), value: chapters.length ? String(chapters.length) : "" },
        { label: qsTranslate("CatalogueFilters", "Genres"), value: genres.slice(0, 6).join(", ") },
        { label: said("Source"), value: source }
    ]
    readonly property var moreCards: relatedTask && relatedTask.ok ? Array.from(relatedTask.result || []).filter(m => m.cover)
        .map(m => ({ key: String(m.id || m.title), title: m.title, poster: m.cover, sub: m.year ? String(m.year) : "", item: m })) : []
    readonly property var orderCards: tab !== "order" ? [] : family.rows.map(r => ({
        key: "o" + r.anilistId, title: r.title, poster: r.coverSmall || r.cover, ep: String(r.place), watched: r.done, here: r.open,
        progress: r.at > 0 && !r.done && r.all > 0 ? r.at / r.all : -1,
        sub: (r.next ? [qsTranslate("NowPlayingPage", "Up next")] : []).concat(family.facts(r)).join(" · "), part: r }))
    // Who is in it.
    property var peopleTask: null
    readonly property var peopleCards: (peopleTask && peopleTask.ok ? Array.from(peopleTask.result || []) : []).filter(c => c.cover).map((c, i) => ({
        key: "p" + (c.id || i), title: c.title, poster: c.cover, person: c,
        sub: c.role === "main" ? qsTranslate("CharacterShelf", "Main") : c.role === "supporting" ? qsTranslate("CharacterShelf", "Supporting") : "" }))
    function openPerson(card) {
        const c = card.person, mine = Social.stars !== null, on = mine && Social.starred(c)
        if (!mine) { if (c.link) tv.link(card.title, c.link); return }
        tv.ask({ kicker: card.sub, title: card.title, options: [
            { value: "star", label: on ? qsTranslate("CharacterShelf", "Remove from profile") : qsTranslate("CharacterShelf", "Add to profile"), icon: on ? "x" : "heart" },
            c.link ? { value: "link", label: qsTr("Open on the website"), icon: "external-link" } : null
        ].filter(Boolean), onPick: (v) => { if (v === "star") Social.star(c, shown.title || ""); else tv.link(card.title, c.link) } })
    }

    // Its own colours over the whole screen, and its cover beside the name,
    // which stays there while the chapters go by.
    TvScene {
        anchors.fill: parent
        banner: page.extra.banner || ""
        cover: page.poster
        referer: page.referer
        come: Tv.phase(page.enterT, 0, 1400, [0.2, 0.6, 0.2, 1])
        down: page.p
        sideShade: 0.55
        footShade: 0.8
    }

    // A mouse's way back (the remote has its own).
    HoverHandler { id: mouse }
    TvButton {
        x: 96
        y: 56
        z: 2
        kind: "glassy"
        icon: "arrow-left"
        visible: mouse.hovered && page.p < 1
        activeFocusOnTab: false
        onActivated: if (page.tv) page.tv.back()
        opacity: page.rise(0) * (1 - page.p)
    }

    // Where the tabs stand: over the first two lines of chapters, or low,
    // with the titles under them still to come.
    readonly property real lowerAt: tab === "chapters" && !sourceless ? 736 : 912
    // (Larger where no chapters need the room.)
    readonly property real side: sourceless ? 440 : 360
    readonly property real textAt: 120 + side + 64

    Item {
        x: 120
        y: Tv.mix(page.lowerAt - 48 - cover.height, 72, page.p)
        width: page.side
        opacity: page.rise(0)
        transform: Translate { y: page.lift(0) }
        Cover {
            id: cover
            width: parent.width
            height: Math.round(width * 1.5)
            radius: 22
            source: page.poster
            referer: page.referer
            title: page.shown.title || ""
            titleSize: 30
            titleMargin: 26
            pixelScale: Tv.unit
            tint: Tv.surface2
        }
        Column {
            y: cover.height + 24
            width: parent.width
            spacing: 14
            // (The name is beside it until the chapters have the room.)
            Text {
                width: parent.width
                visible: page.p > 0
                height: implicitHeight * page.p
                opacity: Math.max(0, page.p * 2 - 1)
                text: page.shown.title || page.series.title || ""
                textFormat: Text.PlainText
                color: Tv.text
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                font.family: Tv.display
                font.pixelSize: 32
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
            }
            // How far through it.
            Rectangle {
                visible: page.read > 0
                width: parent.width
                height: 6
                radius: 3
                color: Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.2)
                Rectangle { width: parent.width * page.read / Math.max(1, page.chapters.length); height: parent.height; radius: 3; color: Tv.text }
            }
            Text {
                visible: page.read > 0
                text: qsTranslate("StoryPanel", "%1 of %2 read").arg(page.read).arg(page.chapters.length)
                color: Tv.textSoft
                font.family: Tv.sans
                font.pixelSize: 22
            }
        }
    }

    Column {
        id: head
        x: page.textAt
        y: page.lowerAt - 48 - height - 120 * page.p
        width: parent.width - x - 120
        opacity: Math.max(0, 1 - page.p * 1.8)
        visible: opacity > 0
        Text {
            text: page.source.toUpperCase()
            visible: text.length > 0
            bottomPadding: 14
            color: Tv.textSoft
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
            opacity: page.rise(0)
            transform: Translate { y: page.lift(0) }
        }
        Text {
            width: parent.width
            text: page.shown.title || page.series.title || ""
            textFormat: Text.PlainText
            color: Tv.text
            font.family: Tv.display
            readonly property int size: text.length > 44 ? 54 : text.length > 24 ? 64 : 80
            font.pixelSize: size
            wrapMode: Text.Wrap
            maximumLineCount: 2
            lineHeight: 0.96
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -size * 0.02
            elide: Text.ElideRight
            opacity: page.rise(60)
            transform: Translate { y: page.lift(60) }
        }
        Item { width: 1; height: 20 }
        TvFacts {
            width: parent.width
            score: page.rated
            facts: page.line
            opacity: page.rise(120)
            transform: Translate { y: page.lift(120) }
        }
        Item { width: 1; height: 24; visible: about.visible }
        TvAbout {
            id: about
            width: Math.min(parent.width, 1080)
            lines: 4
            text: page.words
            title: page.shown.title || ""
            tv: page.tv
            onActiveFocusChanged: if (activeFocus) page.zone = "about"
            opacity: page.rise(180)
            transform: Translate { y: page.lift(180) }
        }
        Text {
            width: 860
            topPadding: 24
            visible: retryButton.visible || page.note.length > 0
            text: page.note || (page.task && page.task.error ? page.task.error : qsTr("No chapters available"))
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
            wrapMode: Text.Wrap
        }
        Item { width: 1; height: 30 }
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
                hint: page.saved ? qsTr("In library") : qsTr("Add to library")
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
                hint: page.sourceless ? qsTr("Open on the website") : ""
                onActiveFocusChanged: if (activeFocus) { page.zone = "buttons"; page.buttonAt = page.buttonItems.indexOf(moreButton) }
                onActivated: page.more()
            }
            Spinner { anchors.verticalCenter: parent.verticalCenter; visible: page.loading; size: 40 }
        }
    }

    // ------------------------------------------------------------ lower
    Item {
        id: lower
        x: page.textAt
        y: Tv.mix(page.lowerAt, 72, page.p)
        width: parent.width - x - 120
        height: 1080 - 72
        visible: page.tabs.length > 0 && !(page.tab === "chapters" && !page.chapters.length)
        opacity: page.rise(300)
        transform: Translate { y: page.lift(300) }
        TvTabs {
            id: tabBar
            width: parent.width - (tools.width > 0 ? tools.width + 40 : 0)
            names: page.tabs.map(key => ({ key: key, label: page.listName(key) }))
            open: page.tab
            // The remote on one opens it.
            onArrived: (index) => { page.zone = "tabs"; page.tabAt = index; page.tabHeld = page.tabs[index]; page.tab = page.tabs[index] }
            onPicked: (key) => { page.tab = key; page.toBody() }
        }
        Row {
            id: tools
            anchors.right: parent.right
            y: 2
            spacing: 12
            TvPill {
                id: choice
                visible: page.chips.length > 1
                more: true
                most: 420
                text: page.chips[page.chipAt]?.label || ""
                onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.tabs.length }
                onActivated: page.tv.ask({ kicker: page.shown.title || "", title: page.listName(page.tab), selected: page.chipAt,
                    options: page.chips.map((c, i) => ({ value: i, label: c.label })), onPick: (i) => {
                        const chip = page.chips[i]
                        if (page.tab === "order") { family.choose(chip.value); return }
                        list.jump(chip.at)
                        page.to("list")
                    } })
            }
            TvButton {
                id: filterButton
                visible: page.tab === "chapters" && page.chapters.length > 1
                size: 56
                iconSize: 26
                kind: "plain"
                on: page.filtersOn > 0
                icon: "sliders-horizontal"
                Accessible.name: qsTr("Chapters")
                onActiveFocusChanged: if (activeFocus) { page.zone = "tabs"; page.tabAt = page.tabs.length + page.stops.indexOf(filterButton) }
                onActivated: page.filterMenu()
            }
        }

        TvChapters {
            id: list
            y: 82
            width: parent.width
            // Two whole lines of them until they have the screen.
            height: Tv.mix(pitch * 2 - 8, 1080 - 72 - 82, page.p)
            visible: page.tab === "chapters"
            rows: page.rows
            progress: page.progress
            bookmarks: page.bookmarks
            downloads: page.downloads
            onActiveFocusChanged: if (activeFocus) page.zone = "list"
            onOpened: (row) => page.openAt(row.index)
            onMenu: (row) => page.chapterMenu(row)
            onLeaving: page.toTabs()
        }
        Text {
            y: 100
            visible: page.tab === "chapters" && page.chapters.length > 0 && page.rows.length === 0
            text: qsTr("No chapters match")
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 26
        }
        Text {
            y: 100
            width: parent.width
            visible: page.tab === "order" && family.error.length > 0
            text: family.error
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
            wrapMode: Text.Wrap
        }
        Spinner {
            y: 100
            visible: page.tab === "order" && !page.orderCards.length && !family.error
            size: 44
        }
        Item {
            // (Room for the frame around the one in focus.)
            x: -20
            y: 100 - 20
            width: parent.width + 40
            height: parent.height - y
            clip: true
            visible: page.tab !== "chapters" && page.tab !== "info" && opacity > 0
            opacity: page.p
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
                onLeaving: (d) => { if (d === "up") page.toTabs() }
                onOpened: (card) => {
                    if (card.person) page.openPerson(card)
                    else if (!card.part) readFrom.get().start(card.item)
                    else if (!card.part.open) family.open(card.part, null)
                }
            }
        }
        TvInfo {
            id: info
            y: 100
            width: parent.width
            visible: page.tab === "info" && opacity > 0
            opacity: page.p
            text: page.words
            title: page.shown.title || ""
            facts: page.facts
            tv: page.tv
            lines: 20
            words.onActiveFocusChanged: if (words.activeFocus) page.zone = "info"
        }
    }
    LazyPanel { id: readFrom; ReadFromDialog {} }
}
