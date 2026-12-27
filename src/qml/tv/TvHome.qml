import QtQuick
import Scancore

// Home on the TV, and the Shows, Comics and Novels sections (`section`):
// a spotlight (the week's titles, their art across the screen) over rows
// of titles. Down into the rows, the art steps back to the top right, the
// bar goes, and the focused title's name and details take the top of the
// screen; the row the remote is on stays at one height and the rest move
// up and down to it.
TvStage {
    id: home
    anchors.fill: parent

    property var tv: null
    // "home", "anime" (Shows), "comics" or "novels".
    property string section: "home"
    // Home without Shows (Settings → Look) is about what there is to read.
    readonly property bool shows: Router.sectionShown("anime")
    readonly property bool video: section === "anime" || (section === "home" && shows)
    readonly property bool prose: section === "novels" || (section === "home" && !Router.sectionShown("comics"))

    // ------------------------------------------------------------ rows
    readonly property bool mature: App.settings.showNsfwSources === true && !Profiles.restricted
    readonly property var animeSources: {
        App.dependOn(Extensions.revision, App.settings.showNsfwSources)
        return Anime.sources().filter(s => s.enabled && (!s.nsfw || home.mature))
    }
    property var animeHomeTask: null
    function animeHome() {
        if (!animeHomeTask || (animeHomeTask.done && !animeHomeTask.ok)) animeHomeTask = Anime.home()
        return animeHomeTask
    }
    property var feedsTask: null
    onMatureChanged: {
        if (!feedsTask || mature) return
        feedsTask = null
        tasks = ({})
        rowData = ({})
        loadNear()
    }
    function feeds() {
        if (!feedsTask || (feedsTask.done && !feedsTask.ok))
            feedsTask = prose ? Novels.catalogFeeds(mature) : Comics.catalogFeeds(mature)
        return feedsTask
    }

    function strip(html) { return String(html || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim() }
    function join(parts) { return parts.filter(p => p !== undefined && p !== null && p !== "" && p !== 0).join(" · ") }
    function kindLabel(kind) { return kind === "movie" ? qsTr("Movie") : qsTr("Series") }

    function tmdbCard(t, kind) {
        const k = t.kind || kind
        return { key: "tmdb:" + k + ":" + t.tmdbId, title: t.title, poster: t.cover || "", logo: { kind: k, tmdbId: t.tmdbId, title: t.title },
                 wide: t.backdrop ? t.backdrop.replace("/w780/", "/w1280/") : "",
                 meta: join([kindLabel(k), t.year, t.score ? Math.round(t.score) + "%" : ""]),
                 overview: t.overview || "", watchable: true,
                 open: () => Router.openShow(k, t, null), play: () => Router.watchShow(k, t) }
    }
    function animeCard(m) {
        return { key: "anilist:" + m.anilistId, title: m.title, poster: m.cover || "", wide: m.banner || "", anime: m, logo: VideoPrefs.logoOf(m),
                 meta: join([qsTr("Anime"), m.year, m.score ? m.score + "%" : "", (m.genres || []).slice(0, 2).map(Router.word).join(", ")]),
                 overview: strip(m.description), watchable: true,
                 open: () => Router.openSeries(m, null), play: () => Router.openSeries(m, null) }
    }
    function sourceCard(it, source) {
        const item = Object.assign({ media: "anime", source: source }, it)
        const genres = it.genres || item.extra?.genres || []
        const details = typeof genres !== "string" ? Array.from(genres).slice(0, 2).map(Router.word).join(", ") : String(genres)
        return { key: "src:" + source + ":" + (it.url || it.title), title: it.title, poster: it.cover || "", wide: "", series: item, logo: VideoPrefs.logoOf(item),
                 referer: Anime.imageReferer(source), meta: join([Anime.sourceLabel(source), it.year || item.extra?.year, details]), overview: strip(it.description),
                 watchable: true, open: () => Router.openSeries(item, null), play: () => Router.openSeries(item, null) }
    }
    function continueCard(e) {
        const pos = e.position || {}
        const film = e.media === "anime" && VideoPrefs.isFilm(e)
        const progress = pos.duration > 0 ? (pos.seconds || 0) / pos.duration : -1
        const unit = e.media === "anime" ? VideoPrefs.unitLine(e) : e.unitNumber ? qsTr("Chapter %1").arg(e.unitNumber) : ""
        return { key: "cont:" + e.id, title: e.title, poster: e.cover || "", wide: (e.extra || {}).banner || "", logo: e.media === "anime" ? VideoPrefs.logoOf(e) : null,
                 referer: e.media === "anime" ? Anime.imageReferer(e.source) : "",
                 sub: unit, unitShort: film ? qsTr("Film") : e.unitNumber ? (e.media === "anime" ? "E" : "Ch. ") + e.unitNumber : "",
                 progress: film || e.media === "anime" ? progress : -1,
                 meta: join([e.media === "anime" ? qsTr("Anime") : e.media === "novel" ? qsTr("Novel") : qsTr("Comic"),
                             ((e.extra || {}).year) || ""]),
                 resume: unit, watchable: true, entry: e,
                 open: () => Router.resume(e), play: () => Router.resume(e) }
    }
    function catalogCard(it) {
        return { key: "cat:" + (it.id || it.title), title: it.title, poster: it.cover || "", wide: "",
                 meta: join([(it.genres || []).slice(0, 3).map(Router.word).join(", "), it.year]), overview: strip(it.description),
                 open: () => readFrom.get().start(it), play: () => readFrom.get().start(it) }
    }
    // Covers of the lists anybody sees (not of what is read or watched here).
    function covers() {
        const out = []
        for (const key in rowData)
            for (const card of rowData[key].items || [])
                if (/^(tmdb|anilist):/.test(card.key) && card.poster && !(card.anime && card.anime.isAdult) && out.indexOf(card.poster) < 0) out.push(card.poster)
        return out
    }
    function seriesCard(it) {
        return { key: "s:" + (it.id || it.url), title: it.title, poster: it.cover || "", wide: "",
                 meta: "", overview: strip(it.description),
                 open: () => Router.openSeries(it, null), play: () => Router.openSeries(it, null) }
    }

    // The listener's own audiobooks (not a task: they are there, or not).
    readonly property bool audiobooks: section === "novels" && Audiobooks.available
    function audiobookRow() {
        return { key: "audiobooks", title: qsTranslate("AudiobooksPage", "Audiobooks"), shape: "square", own: true,
                 fetch: () => ({ done: true, ok: true, result: Audiobooks.books }), map: r => Array.from(r).slice(0, 40).map(b => ({
                     key: "book:" + b.id, title: b.title, poster: b.cover || "", wide: "", sub: b.author, meta: b.author, audiobook: b,
                     progress: b.state === "finished" ? 1 : b.state === "current" ? b.part : -1,
                     open: () => Router.openAudiobook(b.id), play: () => Router.openAudiobook(b.id) })) }
    }
    Connections {
        target: home.audiobooks ? Audiobooks : null
        function onBooksChanged() { for (const r of home.rows) if (r.own) home.load(r, true) }
    }

    // A row: { key, title, note, shape, fetch: () => Task, map: result => [cards] }
    function tmdbRow(kind, list, title) {
        return { key: "tmdb:" + kind + ":" + list, title: title, shape: "poster",
                 fetch: () => Shows.list(kind, list, 1), map: r => (r.results || []).filter(t => t.cover).map(t => tmdbCard(t, kind)) }
    }
    function animeRow(field, title) {
        return { key: "anime:" + field, title: title, shape: "poster", fetch: () => home.animeHome(),
                 map: r => (r[field] || []).map(animeCard), note: field === "season" ? (r => r.seasonName || "") : null }
    }
    function sourceRow(s) {
        return { key: "source:" + s.key, title: s.label, shape: "poster",
                 fetch: () => Anime.browse(s.key, "popular", 1, "", []), map: r => (r.items || r.results || r || []).map(it => sourceCard(it, s.key)) }
    }
    function continueRow(media, title) {
        return { key: "continue:" + media, title: title, shape: media === "anime" ? "still" : "poster",
                 fetch: () => Library.continueItems(media, 16), map: r => Array.from(r || []).map(continueCard), library: true }
    }
    function shelfRow(i) {
        return { key: "shelf:" + i, shape: "poster", fetch: () => home.feeds(),
                 titleOf: r => { const s = (r.shelves || [])[i]; return s ? Router.shelfTitle(s.key) : "" },
                 map: r => { const s = (r.shelves || [])[i]; return s ? (s.items || []).map(catalogCard) : [] } }
    }

    // The rows shown: kept by key, so a change to the sources (an extension
    // installed) adds or takes away only the rows it touches. Rebuilt
    // whole, every rail and its covers were made again on the interface
    // thread at each change (installing a repository's extensions froze
    // the TV for half a minute).
    property var rows: []
    readonly property var rowByKey: ({})
    ListModel { id: rowModel }
    function syncRows() {
        // One row per key (the first).
        const seen = new Set()
        const next = freshRows.filter(r => !seen.has(r.key) && seen.add(r.key))
        const keys = next.map(r => r.key)
        if (keys.join("|") === rows.map(r => r.key).join("|")) return
        const wanted = new Set(keys)
        for (let i = rowModel.count - 1; i >= 0; --i)
            if (!wanted.has(rowModel.get(i).key)) { delete rowByKey[rowModel.get(i).key]; rowModel.remove(i) }
        for (let i = 0; i < keys.length; ++i) {
            if (i < rowModel.count && rowModel.get(i).key === keys[i]) continue
            let from = -1
            for (let j = i + 1; j < rowModel.count; ++j) if (rowModel.get(j).key === keys[i]) { from = j; break }
            if (from >= 0) rowModel.move(from, i, 1)
            else { rowByKey[keys[i]] = next[i]; rowModel.insert(i, { key: keys[i] }) }
        }
        // The rows kept are the ones the rails were made with.
        rows = keys.map(k => rowByKey[k])
    }
    onFreshRowsChanged: syncRows()
    readonly property var freshRows: {
        App.dependOn(Extensions.revision)
        const tmdb = Shows.available
        const src = animeSources.slice(0, 3).map(sourceRow)
        switch (section) {
        case "anime":
            return [continueRow("anime", qsTr("Continue watching"))]
                .concat(tmdb ? [tmdbRow("all", "trending", qsTr("Trending now")), tmdbRow("movie", "popular", qsTr("Popular movies")),
                                tmdbRow("tv", "popular", qsTr("Popular series"))] : [])
                .concat([animeRow("trending", qsTr("Trending anime")), animeRow("season", qsTr("This season"))])
                .concat(src.slice(0, 2))
                .concat(tmdb ? [tmdbRow("movie", "now", qsTr("In cinemas")), tmdbRow("tv", "top", qsTr("Top rated series")),
                                tmdbRow("movie", "top", qsTr("Top rated movies")), tmdbRow("tv", "now", qsTr("On the air"))] : [])
                .concat([animeRow("popular", qsTr("All-time popular")), animeRow("top", qsTr("Top rated anime"))])
                .concat(src.slice(2))
        case "comics":
        case "novels":
            return [continueRow(section === "novels" ? "novel" : "comic", qsTr("Continue reading"))]
                .concat(audiobooks && Audiobooks.books.length ? [audiobookRow()] : [])
                .concat([0, 1, 2, 3, 4, 5].map(shelfRow))
        }
        const comics = Router.sectionShown("comics") ? [continueRow("comic", qsTr("Continue reading"))] : []
        const novels = Router.sectionShown("novels") ? [continueRow("novel", qsTr("Novels you’re reading"))] : []
        if (!shows) return comics.concat(novels, [0, 1, 2, 3, 4, 5].map(shelfRow))
        return [continueRow("anime", qsTr("Continue watching"))]
            .concat(tmdb ? [tmdbRow("all", "trending", qsTr("Trending now"))] : [animeRow("trending", qsTr("Trending now"))])
            .concat(comics)
            .concat(tmdb ? [tmdbRow("movie", "popular", qsTr("Popular movies")), tmdbRow("tv", "popular", qsTr("Popular series"))] : [])
            // Without TMDB, anime's trending is the row at the top already.
            .concat(tmdb ? [animeRow("trending", qsTr("Trending anime"))] : [])
            .concat(novels)
            .concat(tmdb ? [tmdbRow("movie", "now", qsTr("In cinemas")), tmdbRow("tv", "top", qsTr("Top rated series"))] : [])
            .concat([animeRow("season", qsTr("This season"))])
    }

    // Each row's titles, kept by its key (a row's task is asked once).
    property var rowData: ({})
    property var tasks: ({})
    function load(row, force) {
        if (!force && tasks[row.key]) return
        const task = row.fetch()
        const t = Object.assign({}, tasks)
        t[row.key] = task
        tasks = t
        const done = () => {
            if (tasks[row.key] !== task) return
            const d = Object.assign({}, rowData)
            let items = []
            try { items = task.ok ? row.map(task.result) : (rowData[row.key] || {}).items || [] } catch (e) { items = [] }
            const note = row.note && task.ok ? row.note(task.result) : ""
            const title = row.titleOf && task.ok ? row.titleOf(task.result) : row.title
            d[row.key] = { items: items, done: true, note: note, title: title }
            rowData = d
            if (!items.length && zone === "rows" && currentRail && currentRail.key === row.key && home.activeFocus) {
                if (!shownRows.length && heroItem) zone = "hero"
                Qt.callLater(focusIn)
            }
        }
        if (task.done) done()
        else { task.finished.connect(done); task.failed.connect(done) }
    }
    function dataOf(row) { return rowData[row.key] || { items: [], done: false } }
    // Rows near the one in view ask for their titles.
    function loadNear() {
        for (let i = 0; i < rows.length && i <= rowIndex + 3; ++i) load(rows[i])
    }
    Component.onCompleted: { if (audiobooks) Audiobooks.refresh(); syncRows(); loadNear(); loadHero() }
    onRowsChanged: loadNear()

    // The library changed (a title watched): its rows again, once shown.
    property bool libraryStale: false
    Connections {
        target: Library
        function onChanged() { home.libraryStale = true; if (home.visible) libraryRefresh.restart() }
    }
    Timer {
        id: libraryRefresh
        interval: 600
        onTriggered: {
            home.libraryStale = false
            for (const r of home.rows) if (r.library) home.load(r, true)
        }
    }
    onVisibleChanged: if (visible && libraryStale) libraryRefresh.restart()

    // ------------------------------------------------------------ spotlight
    property var heroTask: null
    readonly property bool hasHero: video
    onVideoChanged: if (!heroTask) loadHero()
    function loadHero() {
        if (!video) return
        heroTask = Shows.available && section !== "animeOnly" ? Shows.list("all", "trending", 1) : animeHome()
    }
    readonly property var heroItems: {
        if (!heroTask || !heroTask.ok) return []
        const r = heroTask.result
        if (r.results)
            return r.results.filter(t => t.backdrop && t.cover).slice(0, 5).map((t, i) => Object.assign(tmdbCard(t, t.kind),
                { kicker: qsTr("#%1 this week").arg(i + 1) + " · " + kindLabel(t.kind) }))
        return (r.spotlight || r.trending || []).filter(m => m.banner).slice(0, 5).map((m, i) => Object.assign(animeCard(m),
                { kicker: qsTr("#%1 in anime").arg(i + 1) }))
    }
    property int heroIndex: 0
    readonly property var heroItem: heroItems.length ? heroItems[heroIndex % heroItems.length] : null
    // The spotlight arriving after the start: its Watch takes the focus.
    onHeroItemChanged: if (heroItem && zone === "hero" && tv && tv.phase === "app" && tv.page === home && tv.focusLost()) Qt.callLater(focusIn)
    // Left of Watch and right of Details: the one before and the next. It
    // never changes by itself under the remote (Select would open another
    // than the one just read).
    function turnHero(by) {
        const n = heroItems.length
        if (n < 2) return
        heroIndex = (heroIndex + by + n) % n
        heroButton = 0
        focusIn()
    }
    Timer {
        interval: 9000
        repeat: true
        running: home.zone === "hero" && home.heroItems.length > 1 && home.visible && !Tv.still
                 && home.tv && home.tv.phase === "app" && !watchButton.focused && !detailsButton.focused
        onTriggered: home.heroIndex = (home.heroIndex + 1) % home.heroItems.length
    }

    // ------------------------------------------------------------ focus
    // "hero" (the spotlight's buttons) or "rows".
    property string zone: hasHero ? "hero" : "rows"
    property int rowIndex: 0
    property int heroButton: 0
    readonly property var shownRows: rows.map((r, i) => i).filter(i => {
        const d = dataOf(rows[i])
        return !d.done || d.items.length > 0
    })
    // (The count says a row is there a moment before the row is.)
    property int railsMade: 0
    readonly property Item currentRail: { App.dependOn(railsMade); return railRepeater.count > rowIndex ? railRepeater.itemAt(rowIndex) : null }
    readonly property var focusedCard: zone === "hero" ? heroItem
        : currentRail && currentRail.currentItem ? currentRail.currentItem : null
    // The top of the screen as first seen: the spotlight, or (no
    // spotlight) the first row under the bar.
    readonly property bool lead: zone === "hero" || (!hasHero && shownRows.indexOf(rowIndex) <= 0)
    readonly property bool wantsBar: lead
    // (The first row too: nothing arrives while the lockup is on its way.)
    readonly property bool ready: hasHero ? (heroTask && heroTask.done && (!heroItem || backdrop.settledOnce)
                                             && (rows.length === 0 || dataOf(rows[0]).done))
                                          : (rows.length > 0 && dataOf(rows[0]).done)

    function focusIn() {
        if (zone === "hero" && hasHero && heroItem) (heroButton === 0 ? watchButton : detailsButton).forceActiveFocus()
        // The spotlight still loading: the page holds the focus until it comes.
        else if (zone === "hero" && hasHero && !(heroTask && heroTask.done)) home.forceActiveFocus()
        else {
            zone = "rows"
            if (shownRows.indexOf(rowIndex) < 0 && shownRows.length) rowIndex = shownRows[0]
            const r = railRepeater.itemAt(rowIndex)
            if (r && r.visible) r.forceActiveFocus()
            else home.forceActiveFocus()
        }
    }
    function toTop() {
        zone = hasHero ? "hero" : "rows"
        rowIndex = shownRows.length ? shownRows[0] : 0
    }
    function stepRow(d) {
        const at = shownRows.indexOf(rowIndex)
        const next = at + d
        if (next < 0) {
            if (hasHero && heroItem) { zone = "hero"; focusIn() }
            else if (tv) tv.toBar()
            return
        }
        if (next >= shownRows.length) return
        zone = "rows"
        rowIndex = shownRows[next]
        loadNear()
        focusIn()
    }
    function enterFromStart() { enter(0); Qt.callLater(focusIn) }
    function shownAgain() { enter(0); Qt.callLater(focusIn) }

    Keys.onPressed: (event) => {
        switch (event.key) {
        case Qt.Key_Up:
            if (zone === "hero") { if (tv) tv.toBar() }
            else stepRow(-1)
            break
        case Qt.Key_Down:
            if (zone === "hero") { zone = "rows"; rowIndex = shownRows.length ? shownRows[0] : 0; focusIn() }
            else stepRow(1)
            break
        case Qt.Key_Left:
            if (zone !== "hero") break
            if (heroButton === 1) { heroButton = 0; focusIn() } else turnHero(-1)
            break
        case Qt.Key_Right:
            if (zone !== "hero") break
            if (heroButton === 0) { heroButton = 1; focusIn() } else turnHero(1)
            break
        default:
            return
        }
        event.accepted = true
    }

    LazyPanel { id: readFrom; ReadFromDialog {} }

    // ------------------------------------------------------------ picture
    TvBackdrop {
        id: backdrop
        property bool settledOnce: false
        anchors.right: parent.right
        anchors.top: parent.top
        width: home.lead && home.hasHero ? home.width : 1340
        height: home.lead && home.hasHero ? 1080 : 754
        wide: home.focusedCard ? home.focusedCard.wide || "" : ""
        poster: home.focusedCard ? home.focusedCard.poster || "" : ""
        square: !!(home.focusedCard && home.focusedCard.audiobook)
        referer: home.focusedCard ? home.focusedCard.referer || "" : ""
        settleDelay: home.zone === "hero" ? 0 : 260
        // Over the row in view, never behind its covers (its title sits 56 above).
        posterBottom: rowsArea.y + rowsArea.anchorY - 56
        // (Down the rows the bar is away.)
        posterTop: home.wantsBar ? 140 : 32
        opacity: Tv.phase(home.enterT, 0, 1600, [0.2, 0.6, 0.2, 1])
        Behavior on width { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        Behavior on height { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
        Timer { running: !backdrop.settledOnce; interval: 2500; onTriggered: backdrop.settledOnce = true }
        Component.onCompleted: settleCheck.start()
        Timer {
            id: settleCheck
            interval: 100
            repeat: true
            onTriggered: {
                // The spotlight's picture has arrived (the opening waits for it).
                for (const c of backdrop.children)
                    if (c.status === Image.Ready && c.source != "") { backdrop.settledOnce = true; stop(); return }
            }
        }
    }

    // The logos of the titles the remote may go to next, one at a time, so
    // they are there when it does.
    property Task logoTask: null
    function logosAhead() {
        if (logoTask && logoTask.loading) return
        const rail = home.currentRail
        const list = home.zone === "hero" ? heroItems.concat(heroItems).slice(heroIndex + 1, heroIndex + heroItems.length)
            : rail && rail.items ? rail.items.slice(Math.max(0, rail.current - 1), rail.current + 6) : []
        const next = list.find(c => { if (!c || !c.logo) return false; const k = Shows.knownLogo(c.logo); return !k.url && !k.none })
        logoTask = next ? Shows.logo(next.logo) : null
    }
    onFocusedCardChanged: ahead.restart()
    Timer { id: ahead; interval: 700; onTriggered: if (home.tv && home.tv.page === home) home.logosAhead() }
    Connections {
        target: home.logoTask
        function onFinished() { Qt.callLater(home.logosAhead) }
    }

    // ------------------------------------------------------------ info
    // What the remote is on: the spotlight's title, or the focused one's.
    Item {
        id: info
        x: 120
        y: home.lead ? (home.hasHero ? 258 : 228) : 150
        width: 860
        height: infoColumn.height
        Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }

        // A new title: its text comes in a little from below.
        property string shownKey: ""
        property real swap: 1
        readonly property var card: home.focusedCard
        onCardChanged: {
            const k = card ? card.key : ""
            if (k === shownKey) return
            shownKey = k
            swapAnim.restart()
        }
        NumberAnimation {
            id: swapAnim
            target: info
            property: "swap"
            from: 0
            to: 1
            duration: Tv.ms(420)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Tv.arrive
        }

        Column {
            id: infoColumn
            width: parent.width
            opacity: info.swap
            transform: Translate { y: 10 * (1 - info.swap) }

            Text {
                width: parent.width
                text: (home.zone === "hero" ? (home.heroItem ? home.heroItem.kicker : "")
                       : home.currentRail ? home.currentRail.title : "").toUpperCase()
                color: Tv.textSoft
                font.family: Tv.sans
                font.pixelSize: 18
                font.weight: Font.DemiBold
                font.variableAxes: ({ "wght": 600 })
                font.letterSpacing: 18 * 0.14
                elide: Text.ElideRight
                opacity: home.rise(0) * art.titleShown
                transform: Translate { y: home.lift(0) }
            }
            Item { width: 1; height: 16 }
            // As tall as its lines (a height set on the text itself would
            // cut a long name after the first).
            Item {
                id: titleBox
                width: parent.width
                height: (titleText.twoLines ? titleText.implicitHeight + 8 : 96) * titleText.scale
                Text {
                    id: titleText
                    width: parent.width / scale
                    text: info.card ? info.card.title : ""
                    color: Tv.text
                    font.family: Tv.display
                    font.pixelSize: !twoLines ? 96 : text.length > 56 ? 48 : text.length > 44 ? 56 : 66
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    font.letterSpacing: -96 * 0.025
                    // One line; a name too long for it takes two, smaller.
                    readonly property bool twoLines: text.length > 24
                    fontSizeMode: twoLines ? Text.FixedSize : Text.HorizontalFit
                    minimumPixelSize: 58
                    wrapMode: twoLines ? Text.Wrap : Text.NoWrap
                    maximumLineCount: twoLines ? 2 : 1
                    lineHeight: twoLines ? 0.92 : 1
                    elide: Text.ElideRight
                    scale: home.lead && home.hasHero ? 1 : 0.79
                    transformOrigin: Item.TopLeft
                    Behavior on scale { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
                    opacity: home.rise(60) * art.titleShown
                    transform: Translate { y: home.lift(60) }
                }
            }
            Item { width: 1; height: 22 }
            Text {
                width: parent.width
                visible: text.length > 0
                text: (art.rest ? art.rest + " · " : "") + (info.card ? info.card.meta || "" : "")
                color: Tv.textSoft
                font.family: Tv.sans
                font.pixelSize: 24
                elide: Text.ElideRight
                opacity: home.rise(120)
                transform: Translate { y: home.lift(120) }
            }
            // Where it was left (Continue rows).
            Row {
                visible: !!(info.card && info.card.resume)
                topPadding: 22
                spacing: 18
                opacity: home.rise(160)
                Rectangle {
                    visible: (info.card ? info.card.progress : -1) >= 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: 220
                    height: 6
                    radius: 3
                    color: Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.22)
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(1, info.card ? info.card.progress : 0))
                        height: 6
                        radius: 3
                        color: Tv.text
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: info.card ? info.card.resume || "" : ""
                    color: Tv.textMuted
                    font.family: Tv.sans
                    font.pixelSize: 22
                }
            }
            // What it is about: the spotlight, or the first row of a page
            // without one, where there is room.
            Text {
                visible: home.lead && text.length > 0
                topPadding: 16
                width: 760
                text: info.card ? info.card.overview || "" : ""
                color: Tv.textMuted
                font.family: Tv.sans
                font.pixelSize: 24
                lineHeightMode: Text.FixedHeight
                lineHeight: 36
                wrapMode: Text.Wrap
                maximumLineCount: home.zone === "hero" ? 2 : 3
                elide: Text.ElideRight
                opacity: home.rise(160)
                transform: Translate { y: home.lift(160) }
            }
        }
        // The show's own logo, in its title's place.
        TitleLogo {
            id: art
            readonly property real by: titleText.scale
            of: info.card ? info.card.logo || null : null
            here: !!home.tv && home.tv.page === home && !(Router.logos && Router.logos.covered)
            settle: home.zone === "hero" ? 0 : 260
            patience: home.zone === "hero" ? 600 : 0
            anchors.bottom: infoColumn.top
            anchors.bottomMargin: -(titleBox.y + titleBox.height - 4)
            mostWidth: 640 * by
            mostHeight: home.zone === "hero" ? 190 : titleBox.y + titleBox.height + 56
            area: 88000 * by * by
            opacity: drawn * info.swap * home.rise(0)
            transform: Translate { y: art.travelling ? 0 : home.lift(0) + 10 * (1 - info.swap) }
        }
        Row {
            id: heroButtons
            anchors.top: infoColumn.bottom
            anchors.topMargin: 34
            spacing: 18
            visible: home.zone === "hero" && !!home.heroItem
            opacity: home.rise(210)
            transform: Translate { y: home.lift(210) }
            TvButton {
                id: watchButton
                kind: "primary"
                icon: "play"
                text: qsTr("Watch")
                onActiveFocusChanged: if (activeFocus) home.heroButton = 0
                onActivated: if (home.heroItem) home.heroItem.play()
            }
            TvButton {
                id: detailsButton
                kind: "glassy"
                icon: "info"
                text: qsTr("Details")
                onActiveFocusChanged: if (activeFocus) home.heroButton = 1
                onActivated: if (home.heroItem) home.heroItem.open()
            }
        }
    }

    // The spotlight's place among its titles.
    Row {
        anchors.right: parent.right
        anchors.rightMargin: 120
        y: 606
        spacing: 10
        visible: home.zone === "hero" && home.heroItems.length > 1
        opacity: home.rise(210)
        Repeater {
            model: home.heroItems.length
            Rectangle {
                required property int index
                width: index === home.heroIndex % home.heroItems.length ? 36 : 8
                height: 8
                radius: 4
                color: index === home.heroIndex % home.heroItems.length ? Tv.text : Qt.rgba(242 / 255, 242 / 255, 243 / 255, 0.4)
                Behavior on width { NumberAnimation { duration: Tv.move; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            }
        }
    }

    // ------------------------------------------------------------ rows
    Item {
        id: rowsArea
        x: 120
        width: parent.width - 120
        height: parent.height
        // The row the remote is on sits at 470 (the spotlight's first row
        // peeks in lower, at 690).
        // (With no spotlight whole covers fit, and a TV that crops its edges
        // still shows them.)
        readonly property real anchorY: home.lead ? (home.hasHero ? 690 : 636) : 470
        readonly property Item focusRow: home.currentRail
        readonly property real offset: home.zone === "hero" || !focusRow ? 0 : focusRow.y
        Column {
            id: rowsColumn
            width: parent.width
            y: rowsArea.anchorY - rowsArea.offset
            spacing: 80
            Behavior on y { NumberAnimation { duration: Tv.ms(450); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.glide } }
            Repeater {
                id: railRepeater
                onItemAdded: home.railsMade++
                onItemRemoved: home.railsMade++
                model: rowModel
                TvRail {
                    id: rail
                    required property string key
                    // Read once: the row stays the one the rail was made for.
                    readonly property var modelData: home.rowByKey[key]
                    required property int index
                    readonly property var rowInfo: home.dataOf(modelData)
                    width: rowsColumn.width
                    title: rowInfo.title || modelData.title || ""
                    note: rowInfo.note || ""
                    shape: modelData.shape
                    items: rowInfo.items
                    loading: !rowInfo.done
                    visible: !rowInfo.done || rowInfo.items.length > 0
                    height: visible ? implicitHeight : -rowsColumn.spacing
                    // Rows gone past fade out above the one in view.
                    opacity: (home.zone === "rows" && index < home.rowIndex ? 0 : 1) * home.rise(260 + Math.min(index, 3) * 80)
                    Behavior on opacity { enabled: home.enterT > 1200; NumberAnimation { duration: Tv.move } }
                    transform: Translate { y: home.lift(260 + Math.min(rail.index, 3) * 80) }
                    onActiveFocusChanged: if (activeFocus) { home.zone = "rows"; home.rowIndex = index }
                    onOpened: (item) => item.open()
                    menus: true
                    onMenu: (item) => home.tv?.titleMenu(item)
                }
            }
        }
    }
}
