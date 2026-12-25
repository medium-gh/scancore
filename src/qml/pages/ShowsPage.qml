import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Shows: a few titles large across the top, what is being watched, what is
// out today, then the catalogue's lists, those that are one thing seen
// several ways under one heading. The word beside the title picks what it is
// about: the anime catalogue ("anime": AniList's or MyAnimeList's), or films
// and series too ("all", "tv", "movie": TMDB, in builds with its key).
Item {
    id: page
    property string kind: "anime"
    signal picked(string kind)
    readonly property bool animeOnly: kind === "anime" || !Shows.available
    // Its key in PageLayout.
    readonly property string arranged: kind === "anime" ? "anime" : kind === "all" ? "shows" : "shows-" + kind

    // Edit page: arrange the sections (PageLayout).
    property bool editing: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: editing
    readonly property Flickable scroller: flick
    readonly property var keeps: ["spot"]
    property alias spot: spotlight.index
    // Its picture goes up under a phone's status bar (PageStack.reaching).
    readonly property bool overTop: true
    readonly property real inset: Router.shell?.topInset ?? 0

    function search(text) {
        Router.openAnimeBrowse(animeOnly ? { q: text } : { catalog: kind, q: text, focus: !text })
    }

    // ------------------------------------------------------------ sources
    readonly property var sources: {
        App.dependOn(Extensions.revision, App.settings.showNsfwSources)
        return Anime.sources().filter(s => s.enabled && (kind === "anime" || !s.nsfw || App.settings.showNsfwSources === true))
    }
    function typesOf(s) { return Array.from(s.mediaTypes || []) }
    function isAnimeSource(s) {
        const t = typesOf(s)
        return !t.length || t.some(x => ["Anime", "AnimeMovie", "OVA"].includes(x))
    }
    readonly property var shownSources: kind === "anime" ? sources : sources.filter(s => {
        const t = typesOf(s)
        if (kind === "movie") return t.includes("Movie")
        if (kind === "tv") return t.some(x => ["TvSeries", "Cartoon", "AsianDrama", "Documentary"].includes(x))
        return true
    }).sort((a, b) => Number(isAnimeSource(a)) - Number(isAnimeSource(b)))
    // Those with a row of their own (as text: a row is not built again
    // because the list was read again).
    readonly property string rowSources: JSON.stringify(kind === "anime" ? [] : shownSources.slice(0, 5).map(s => ({ key: s.key, label: s.label })))
    readonly property var sourceLists: JSON.parse(rowSources).map(s => ({
        key: "source:" + s.key, label: s.label, source: s.key,
        fetch: () => Anime.browse(s.key, "popular", 1, "", []), more: () => Router.openSource(s.key) }))

    // ------------------------------------------------------------ the lists
    property var homeTask: null
    function animeHome(again) {
        if (!homeTask || again || (homeTask.done && !homeTask.ok)) homeTask = Anime.home()
        return homeTask
    }
    readonly property var home: homeTask && homeTask.ok ? homeTask.result : null
    readonly property bool mal: !!home && home.catalog === "mal"
    // Settings → Connections: whose lists the anime ones are.
    readonly property string catalog: App.settings.catalogAnime || "anilist"
    onCatalogChanged: if (homeTask) animeHome(true)
    function anime(field, word, label, ranked) {
        return { key: field, word: word, label: label, ranked: ranked === true, anime: true, fetch: () => page.animeHome(), pick: r => r[field] || [],
                 titleOf: field === "season" ? (r => r.seasonName || label) : null,
                 more: field === "season" ? () => Router.openAnimeSchedule() : field === "movies" ? () => Router.openAnimeBrowse({ format: "MOVIE" }) : () => Router.openAnimeBrowse({}),
                 moreText: field === "season" ? qsTr("Schedule") : "" }
    }
    function tv(key, of, list, word, label, ranked) {
        return { key: key, word: word, label: label, ranked: ranked === true, kind: of, fetch: () => Shows.list(of, list, 1),
                 more: () => Router.openAnimeBrowse({ catalog: of, list: list, title: label }) }
    }
    function genres(of, list) { return list.map(([id, name]) => tv("genre:" + id, of, "genre:" + id, name, name)) }
    // (Not bound to the catalogue's names: MyAnimeList's are put in where
    // they show.)
    readonly property var lists: {
        const trending = qsTr("Trending"), popular = qsTr("Popular"), top = qsTr("Top rated")
        if (animeOnly)
            return [anime("trending", trending, qsTranslate("AnimePage", "Trending now"), true), anime("popular", popular, qsTr("All-time popular"), true),
                    anime("top", top, top, true), anime("movies", qsTr("Movies"), qsTr("Anime movies")), anime("season", qsTr("This season"), qsTr("This season"))]
        if (kind === "movie")
            return [tv("trending", "movie", "trending", trending, qsTr("Trending movies"), true), tv("popular", "movie", "popular", popular, qsTr("Popular movies"), true),
                    tv("top", "movie", "top", top, qsTr("Top rated movies"), true),
                    tv("now", "movie", "now", qsTr("In cinemas"), qsTr("In cinemas")), tv("soon", "movie", "upcoming", qsTr("Coming soon"), qsTr("Coming soon"))]
                .concat(genres("movie", [[28, qsTr("Action")], [35, qsTr("Comedy")], [878, qsTr("Science fiction")], [27, qsTr("Horror")],
                                         [16, qsTr("Animation")], [10749, qsTr("Romance")], [99, qsTr("Documentary")]]))
        if (kind === "tv")
            return [tv("trending", "tv", "trending", trending, qsTr("Trending series"), true), tv("popular", "tv", "popular", popular, qsTr("Popular series"), true),
                    tv("top", "tv", "top", top, qsTr("Top rated series"), true), tv("now", "tv", "now", qsTr("On the air"), qsTr("On the air"))]
                .concat(genres("tv", [[18, qsTr("Drama")], [35, qsTr("Comedy")], [80, qsTr("Crime")], [10765, qsTr("Sci-fi and fantasy")],
                                      [9648, qsTr("Mystery")], [16, qsTr("Animation")], [99, qsTr("Documentary")]]))
        return [tv("trending", "all", "trending", trending, qsTr("Trending now"), true), tv("popular", "all", "popular", popular, qsTr("Popular"), true),
                tv("top", "all", "top", top, top, true),
                tv("movies", "movie", "popular", qsTr("Movies"), qsTr("Popular movies")), tv("series", "tv", "popular", qsTr("Series"), qsTr("Popular series")),
                anime("season", qsTr("This season"), qsTr("This season")),
                tv("now", "movie", "now", qsTr("In cinemas"), qsTr("In cinemas")), tv("air", "tv", "now", qsTr("On the air"), qsTr("On the air")),
                Object.assign(anime("trending", qsTr("Anime"), qsTr("Trending anime")), { key: "anime" })]
    }
    PageArranger {
        id: layout
        page: page.arranged
        column: sections
        editing: page.editing
        defaults: ["spotlight", "continue", "airing"].concat(page.lists.map(l => l.key), page.sourceLists.map(l => l.key), ["sources"])
        groups: [["trending", "popular", "top"], ["movies", "series", "season"], ["now", "soon", "air", "anime"], page.lists.map(l => l.key).filter(k => k.startsWith("genre:"))]
    }

    // ------------------------------------------------------------ the spotlight
    property var spotTask: null
    function loadSpot(again) { spotTask = animeOnly ? animeHome(again) : Shows.list(kind, "trending", 1) }
    Component.onCompleted: loadSpot(false)
    onHomeTaskChanged: if (animeOnly && spotTask !== homeTask) spotTask = homeTask
    function rated(score) { return score > 0 ? "★ " + score + "%" : "" }
    readonly property var spotItems: {
        if (!spotTask || !spotTask.ok) return []
        const r = spotTask.result
        if (animeOnly) {
            const all = Array.from(r.spotlight && r.spotlight.length ? r.spotlight : r.trending || []), wide = all.filter(m => m.banner)
            return (wide.length > 2 ? wide : all).slice(0, 6).map(m => ({
                title: m.title, cover: m.coverLarge || m.cover, wide: m.banner, logo: VideoPrefs.logoOf(m), id: m.id || "", episodes: m.episodes || 0,
                film: m.format === "Movie" || m.format === "Film",
                facts: [m.year || "", m.episodes > 1 ? qsTr("%1 episodes").arg(m.episodes) : m.format, rated(m.score)],
                saves: () => Anime.seriesFor(m), open: () => Router.openSeries(m, null),
                play: () => Router.anilistIdOf(m) > 0 ? Router.resume(Object.assign({ media: "anime" }, m)) : Router.openSeries(m, null) }))
        }
        return Array.from(r.results || []).filter(t => t.backdrop && t.cover).slice(0, 6).map(t => ({
            title: t.title, cover: t.cover.replace("/w342/", "/w780/"), wide: t.backdrop.replace("/w780/", "/w1280/"),
            logo: { kind: t.kind, tmdbId: t.tmdbId, title: t.title }, id: "", film: t.kind === "movie",
            facts: [t.year || "", kind === "all" ? (t.kind === "movie" ? qsTr("Movie") : qsTr("Series")) : "", rated(t.score)],
            open: () => Router.openShow(t.kind, t, null), play: () => Router.watchShow(t.kind, t) }))
    }
    // The first thing on the page: the head lies on it then.
    // (Retro's large name stands over it, not on it.)
    readonly property bool pictureFirst: !editing && spotSection.available && !Theme.retro
    readonly property bool topDark: pictureFirst && spotlight.lit && spotlight.gone < 0.5
        && (PageLayout.revision, PageLayout.order(arranged, layout.declared).filter(k => !PageLayout.isHidden(arranged, k))[0] === "spotlight")

    // ------------------------------------------------------------ what is being watched
    property var historyTask: Library.continueItems("anime", 16)
    // Library changes come every couple of seconds while watching: a page
    // out of sight only notes them, and reads again once it shows.
    property bool libraryStale: false
    onVisibleChanged: if (visible) {
        if (libraryStale) { libraryStale = false; refresh.restart() }
        if (dayStart() !== today) { today = dayStart(); todayTask = schedule() }
    }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.libraryStale = true }
    }
    Timer { id: refresh; interval: 500; onTriggered: page.historyTask = Library.continueItems("anime", 16) }
    property var history: []
    Connections {
        target: page.historyTask
        function onFinished() { page.history = Router.keepTask(page.history, page.historyTask) }
    }
    readonly property var going: kind === "movie" ? history.filter(it => VideoPrefs.isFilm(it))
        : kind === "tv" ? history.filter(it => !VideoPrefs.isFilm(it)) : history
    // The picture of the episode each goes on with, where one is known.
    readonly property string wantedStills: JSON.stringify(history.map(it => ({ id: it.id, anilistId: Router.anilistIdOf(it) || VideoPrefs.logoOf(it)?.anilistId || 0,
        episode: Math.floor(Number(it.unitNumber) || 0) + (Router.nextUp(it) ? 1 : 0) })).filter(r => r.anilistId > 0 && r.episode > 0))
    property var stillsTask: null
    property var stills: null
    onWantedStillsChanged: stillsTask = Anime.stills(JSON.parse(wantedStills))
    Connections {
        target: page.stillsTask
        function onProgressed() { page.stills = page.stillsTask.partial }
        function onFinished(result) { page.stills = result }
        function onFailed() { if (!page.stills) page.stills = ({}) }
    }
    // (Not known yet: nothing, rather than a picture that is changed for
    // another a moment later.)
    function stillOf(it) {
        const own = stills ? stills[it.id] : undefined
        if (own) return own
        if (!stills || own === undefined && stillsTask && stillsTask.loading && wantedStills.indexOf('"' + it.id + '"') >= 0) return null
        const logo = VideoPrefs.logoOf(it)
        return (logo ? Shows.knownLogo(logo).wide : "") || it.extra?.banner || ""
    }
    function stillLine(it) {
        if (Router.nextUp(it)) return qsTr("Next: episode %1").arg(Math.floor(Number(it.unitNumber)) + 1)
        return VideoPrefs.isFilm(it) ? VideoPrefs.unitLine(it) : [Router.unitShort(it), Router.leftOf(it)].filter(Boolean).join(" · ")
    }

    // ------------------------------------------------------------ what is out today
    function dayStart() { return Math.floor(new Date().setHours(0, 0, 0, 0) / 1000) }
    property double today: dayStart()
    property var todayTask: schedule()
    function schedule() { return kind === "anime" || kind === "all" ? Anime.schedule(dayStart(), Math.floor(new Date().setHours(23, 59, 59, 999) / 1000)) : null }
    readonly property var airing: todayTask && todayTask.ok ? Array.from(todayTask.result).map(m => Object.assign({}, m, {
        at: m.airingAt, seriesId: m.id, unit: m.airingEpisode ? m.airingEpisode + (m.airingEpisodeLast ? "–" + m.airingEpisodeLast : "") : "" })) : []

    // The logos of the titles most likely to be opened from here, there
    // before their pages are.
    Timer {
        interval: 600
        running: page.visible && (!!page.home || page.history.length > 0)
        onTriggered: Shows.keepLogos([].concat(page.history.slice(0, 8), page.home ? page.home.trending.slice(0, 8) : [], page.airing.slice(0, 6),
            page.home ? page.home.season.slice(0, 8) : []).map(m => VideoPrefs.logoOf(m)).filter(Boolean))
    }

    // A list that asks for its titles once it nears the screen; of several
    // in one place the one shown first, the others a moment after it.
    component ListSection: PageSection {
        id: section
        required property var modelData
        arranger: layout
        key: modelData.key
        label: page.mal && key === "trending" ? qsTranslate("AnimePage", "Top airing") : page.mal && key === "popular" ? qsTranslate("AnimePage", "Most popular") : modelData.label
        word: page.mal && key === "trending" ? qsTranslate("AnimePage", "Top airing") : modelData.word || modelData.label
        onWanted: row.start()
        // (Not while the arranger is still choosing.)
        onChosenChanged: if (chosen) Qt.callLater(row.start)
        onEditingChanged: if (editing) row.start()
        Shelf {
            id: row
            readonly property var of: section.modelData
            property var task: null
            readonly property var result: task && task.ok ? task.result : null
            function start() { if (!task) task = of.fetch() }
            function consider() {
                if (task || !nearPage || !section.chosen) return
                start()
                layout?.near?.(section.key)
            }
            onNearPageChanged: Qt.callLater(consider)
            Component.onCompleted: Qt.callLater(consider)
            Connections {
                // Another catalogue's.
                target: page
                enabled: row.of.anime === true
                function onHomeTaskChanged() { if (row.task) row.task = page.homeTask }
            }
            Connections {
                target: page
                enabled: row.of.anime !== true && row.task !== null
                function onRenewed() { page.renew(() => row.of.fetch(), t => { row.task = t }) }
            }
            width: parent.width
            title: result && of.titleOf ? of.titleOf(result) : section.label
            items: !result ? [] : of.pick ? of.pick(result) : result.results || result.items || []
            loading: !task || task.loading
            error: task && task.done && !task.ok ? task.error : ""
            verifyUrl: task && task.done ? task.verifyUrl : ""
            actionText: of.moreText || qsTr("More")
            moreTile: !Theme.compact && !run && !special
            charts: true
            form: of.ranked ? "places" : ""
            formWord: qsTr("Places")
            formHeight: of.ranked ? Math.round(171 * Theme.coverScale) + 15 + Math.ceil(Theme.textMd * 1.3) + Math.ceil(Theme.textSm * 1.35) : 0
            formed: RankedRow {
                items: row.shownItems
                lineFor: (it) => row.look && !row.look.subtitles ? "" : it.score > 0 ? it.score + "%" : String(it.year || it.format || "")
                onOpened: (it, cover) => row.opened(it, cover)
            }
            subtitleFor: it => of.key === "season" && it.nextEpisode ? qsTr("Ep ") + it.nextEpisode + " " + Router.ago(it.nextAiringAt)
                : [of.kind === "all" ? (it.kind === "movie" ? qsTr("Movie") : qsTr("Series")) : of.anime && of.key !== "movies" ? it.format : "", it.year || "", it.score > 0 ? it.score + "%" : ""].filter(Boolean).join(" · ")
            onRetry: { if (of.anime) page.animeHome(true); task = of.fetch() }
            onAction: of.more()
            onOpened: (it, cover) => of.source || of.anime ? Router.openSeries(it, cover) : Router.openShow(it.kind || of.kind, it, cover)
            Timer {
                interval: 600
                running: row.nearPage && row.items.length > 0 && !row.of.source && !row.of.anime
                onTriggered: Shows.keepLogos(row.items.slice(0, 6).map(it => VideoPrefs.logoOf(it)).filter(Boolean))
            }
        }
    }

    component Head: ShowsHead {
        kind: page.kind
        editing: page.editing
        onPicked: (kind) => page.picked(kind)
        onEdit: page.editing = !page.editing
        onSearched: (text) => page.search(text)
        onParty: partyPanel.open()
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        anchors.topMargin: -page.inset
        contentHeight: column.height + 48

        Column {
            id: column
            width: parent.width

            Item {
                width: parent.width
                height: page.pictureFirst ? 0 : page.inset + (Theme.compact ? 8 : 20) + plainHead.height + (Theme.compact ? 12 : 18)
                visible: !page.pictureFirst
                Loader {
                    id: plainHead
                    active: !page.pictureFirst
                    y: page.inset + (Theme.compact ? 8 : 20)
                    width: parent.width
                    sourceComponent: Head {}
                }
            }

            Column {
                id: sections
                width: parent.width

                PageSection {
                    id: spotSection
                    arranger: layout
                    key: "spotlight"
                    label: qsTranslate("AnimePage", "Spotlight")
                    shown: spotlight.loading || spotlight.items.length > 0 || !!page.spotTask && page.spotTask.done && !page.spotTask.ok
                    Spotlight {
                        id: spotlight
                        items: page.spotItems
                        loading: !page.spotTask || page.spotTask.loading
                        here: page.visible
                        first: page.pictureFirst
                        inset: page.pictureFirst ? page.inset : 0
                        pageHeight: page.height + page.inset
                        scrolled: flick.contentY - (page.pictureFirst ? 0 : sections.y + spotSection.y)
                        Head {
                            visible: page.pictureFirst
                            over: Theme.dark || spotlight.lit
                        }
                        StateView {
                            parent: spotlight
                            visible: !!page.spotTask && page.spotTask.done && !page.spotTask.ok
                            anchors.fill: parent
                            task: page.spotTask
                            onRetry: page.loadSpot(true)
                        }
                    }
                }

                PageSection {
                    arranger: layout
                    key: "continue"
                    label: qsTranslate("AnimePage", "Continue watching")
                    Shelf {
                        id: goingRow
                        title: qsTranslate("AnimePage", "Continue watching")
                        items: page.going
                        subtitleFor: (it) => special ? page.stillLine(it) : VideoPrefs.unitLine(it)
                        progressFor: (it) => special ? Router.handShare(it) : it.completed ? 1 : (it.percent || 0)
                        actionText: qsTr("History")
                        onAction: Router.go("history")
                        onOpened: (it, cover) => Router.resume(it)
                        form: "stills"
                        formWord: qsTr("Pictures")
                        formed: StillRow {
                            items: goingRow.shownItems
                            pictureFor: { const all = page.stills; return (it) => page.stillOf(it) }
                            lineFor: (it) => goingRow.look && !goingRow.look.subtitles ? "" : page.stillLine(it)
                            shareFor: (it) => goingRow.look && !goingRow.look.progress ? -1 : Router.handShare(it)
                            onOpened: (it, cover) => goingRow.opened(it, cover)
                        }
                    }
                }
                PageSection {
                    arranger: layout
                    key: "airing"
                    label: qsTranslate("AnimePage", "Airing today")
                    shown: !!page.todayTask && (page.todayTask.loading || page.airing.length > 0)
                    Shelf {
                        id: todayRow
                        title: qsTr("Today")
                        actionText: qsTr("Calendar")
                        onAction: Router.openAnimeSchedule()
                        items: page.airing
                        loading: !!page.todayTask && page.todayTask.loading
                        subtitleFor: (it) => (it.unit ? qsTr("Ep ") + it.unit + " · " : "") + Router.clock(new Date(it.at * 1000))
                        onOpened: (it, cover) => Router.openSeries(it, cover)
                        form: "day"
                        formWord: qsTr("By the hour")
                        formHeight: Math.round((Theme.compact ? 89 : 120) + 47 + 39 * Math.max(1, Theme.textScale))
                        formed: DayStrip {
                            items: todayRow.shownItems
                            fromNow: true
                            onOpened: (it, cover) => todayRow.opened(it, cover)
                        }
                    }
                }
                Repeater {
                    model: page.lists
                    delegate: ListSection {}
                }
                Repeater {
                    model: page.sourceLists
                    delegate: ListSection {}
                }
                PageSection {
                    arranger: layout
                    key: "sources"
                    label: qsTranslate("AnimePage", "Your show sources")
                    Column {
                        readonly property bool hasContent: page.shownSources.length > 0
                        width: parent.width
                        spacing: 4
                        ShelfHead {
                            title: qsTr("Sources")
                            more: qsTranslate("AnimePage", "Extensions")
                            onAction: Router.openExtensions()
                        }
                        // A couple of dozen until asked: extensions can add hundreds.
                        Flow {
                            id: chips
                            property bool all: false
                            x: Theme.gutter
                            width: parent.width - 2 * Theme.gutter
                            spacing: 8
                            Repeater {
                                model: chips.all ? page.shownSources : page.shownSources.slice(0, 24)
                                Chip {
                                    required property var modelData
                                    roomy: true
                                    text: modelData.label + (["", "en", "*", "all"].includes(modelData.language || "") ? "" : " · " + modelData.language.toUpperCase())
                                    onClicked: Router.openSource(modelData.key)
                                }
                            }
                            Chip {
                                roomy: true
                                visible: page.shownSources.length > 24
                                text: chips.all ? qsTranslate("AnimePage", "Show fewer") : qsTranslate("AnimePage", "All %1").arg(page.shownSources.length)
                                onClicked: chips.all = !chips.all
                            }
                        }
                    }
                }
            }
        }
    }

    // Under the clock, once the picture has gone up past it.
    Rectangle {
        y: -page.inset
        width: parent.width
        height: page.inset
        visible: height > 0 && opacity > 0
        opacity: page.pictureFirst ? spotlight.gone : 1
        color: Theme.layered || Theme.glass ? Theme.alpha(Theme.base, 0.82) : Theme.palette.bg
    }

    BackToTop { flick: flick }
    // Everything asked again; what is there stays until the new lists came.
    property var again: []
    function renew(ask, take) {
        const task = ask()
        if (!task) return
        again = again.concat([task])
        const over = () => { page.again = page.again.filter(t => t !== task) }
        task.finished.connect(() => { over(); take(task) })
        task.failed.connect(over)
    }
    signal renewed()
    PullLine {
        flick: flick
        on: !page.editing
        busy: page.again.length > 0
        onPulled: {
            if (page.homeTask) page.renew(() => Anime.home(), t => { page.homeTask = t })
            if (!page.animeOnly) page.renew(() => Shows.list(page.kind, "trending", 1), t => { page.spotTask = t })
            page.renew(() => page.schedule(), t => { page.todayTask = t })
            page.renewed()
        }
    }
    EditPageBar {
        editing: page.editing
        arrangers: [layout]
        onDone: page.editing = false
    }
    PartyPanel { id: partyPanel }
}
