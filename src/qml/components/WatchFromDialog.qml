import QtQuick
import QtQuick.Controls.Basic
import Scancore

// "Watch from": where an AniList anime plays. Finds it on the installed
// anime sources (under any of its names), content language first, and
// remembers the one picked for this anime. With `quiet`, it picks by itself
// when exactly one source in the content language has it. A source that
// splits the anime into seasons asks which one.
Item {
    id: logic
    property var media: ({})
    property bool quiet: false
    property var task: null
    // A source's seasons, when the match picked has them.
    property var seasonsTask: null
    property var seasonsOf: null
    readonly property var matches: task && task.ok ? task.result.matches
        : task?.loading && task.partial ? task.partial.matches || [] : []
    readonly property var seasons: seasonsTask && seasonsTask.ok ? seasonsTask.result.seasons : []
    readonly property var current: media.anilistId ? Anime.provider(media.anilistId) : ({})
    // The extensions looked in: ticked chips, none = all (starts from
    // Settings → Anime).
    property var ticked: []
    readonly property var extensionSources: { App.dependOn(Extensions.revision); return Anime.sources().filter(s => s.enabled).map(s => ({ key: s.key, label: s.label, language: s.language })) }
    // A match's source, with its language when that is not English.
    function named(m) {
        return m.sourceLabel + (["", "en", "*", "all"].includes(m.language || "") ? "" : " · " + m.language.toUpperCase())
    }
    // The user's default source for a kind (Settings → Sources), when it is
    // here; and the one being asked alone now, before all the others.
    function usual(kind) {
        const key = (App.settings.defaultSources || {})[kind || "anime"] || ""
        return extensionSources.some(s => s.key === key) ? key : ""
    }
    property string alone: ""
    function stopSearch() {
        const old = task
        task = null
        if (old?.loading) old.cancel()
    }
    function search() {
        stopSearch()
        task = Anime.watchFrom(media, alone ? [alone] : ticked)
    }
    // It does not have it: the others, as ever.
    function askOthers() {
        alone = ""
        search()
        if (task.done) task.ok ? decide(task.result) : quiet && !shown && open()
    }
    function tick(key) {
        alone = ""
        if (key === "all") ticked = []
        else ticked = ticked.indexOf(key) >= 0 ? ticked.filter(k => k !== key) : ticked.concat([key])
        search()
    }

    function lookIn(keys) {
        alone = ""
        ticked = keys
        search()
    }

    // The provider picked ({source, url, title, sourceLabel}; empty for the
    // built-in player).
    signal chosen(var provider)
    // Closed without a choice.
    signal dismissed()
    property bool picked: false

    // `usually`: the default source's goes without a question.
    function start(entry, quietly, usually) {
        media = entry
        quiet = !!quietly
        alone = usually ? usual(entry.kind) : ""
        picked = false
        seasonsTask = null
        seasonsOf = null
        ticked = Array.from(App.settings.animeMatchSources || []).filter(k => extensionSources.some(s => s.key === k))
        search()
        if (alone && task.done) task.ok ? decide(task.result) : askOthers()
        // Quietly, it only shows when there is a choice to make.
        if (!quiet) picked || shown || open()
        else if (!alone && task && task.done && !picked && !shown) task.ok ? decide(task.result) : open()
    }

    // Looks only in `keys` and plays the match when there is one to pick
    // (the source chips on the watch page); asks otherwise.
    function startWith(entry, keys) {
        media = entry
        quiet = true
        alone = ""
        picked = false
        seasonsTask = null
        seasonsOf = null
        ticked = Array.from(keys)
        search()
        if (task.done) task.ok ? decide(task.result) : open()
    }

    function choose(match) {
        if (task?.loading) stopSearch()
        if (match.seasons) {
            seasonsOf = match
            seasonsTask = Anime.sourceAnime(match.url, { title: match.title, seasons: true })
            if (!shown) open()
            return
        }
        const provider = match.source ? { source: match.source, url: match.url, title: match.title, sourceLabel: match.sourceLabel } : {}
        if (media.anilistId) Anime.setProvider(media.anilistId, provider)
        picked = true
        close()
        chosen(provider)
    }

    function decide(result) {
        if (alone) return result.matches.length ? choose(result.matches[0]) : askOthers()
        if (!quiet) return
        // Found by its ids: exact, so it plays without asking.
        const exact = result.matches.filter(m => m.byId)
        const preferred = result.matches.filter(m => m.preferred)
        const only = exact.length === 1 ? exact[0] : preferred.length === 1 ? preferred[0] : result.matches.length === 1 ? result.matches[0] : null
        if (only) choose(only)
        else if (!shown) open()
    }

    Connections {
        target: logic.task
        function onFinished(result) { logic.decide(result) }
        function onFailed() {
            if (logic.alone) logic.askOthers()
            else if (logic.quiet && !logic.shown) logic.open()
        }
    }
    Connections {
        target: logic.seasonsTask
        function onFinished(result) {
            // One season: nothing to ask.
            if (result.seasons.length === 1) logic.choose(Object.assign({}, logic.seasonsOf, result.seasons[0], { seasons: false, sourceLabel: logic.seasonsOf.sourceLabel }))
        }
    }
    // Going, and gone.
    function leaving() {
        quiet = false
        alone = ""
        stopSearch()
    }
    function wentAway() { if (!picked) dismissed() }


    // Shown in a sheet or, on a TV, in rows for the remote; made when first
    // needed.
    readonly property bool shown: !!face.item && face.item.visible
    function open() { face.active = true; face.item.open() }
    function close() { if (face.item) face.item.close() }
    Loader {
        id: face
        active: false
        sourceComponent: App.tv ? tvFace : sheetFace
    }
    Component { id: sheetFace; WatchFromSheet { core: logic } }
    Component { id: tvFace; TvWatchFrom { core: logic } }
}
