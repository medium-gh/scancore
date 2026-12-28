import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Opens a title from the chosen tracker's catalogue: finds it on the
// installed extensions (under any of its names) and opens it there. It opens
// straight away when exactly one source in the content language has it, and
// otherwise asks, content language first. Installed extensions are only
// asked when the reader picks one under "My extensions": one tap must not
// wait on every extension. On phones it is a sheet from the bottom. A title
// that no source has opens its page without one (SeriesPage).
Item {
    id: logic
    property var item: ({})
    // "sources": the built-in sources' matches; "pick": choosing an
    // installed extension; "extension": the picked extension's matches.
    property string mode: "sources"
    property var task: null
    // The built-in search, kept so Back does not search again.
    property var sourcesTask: null
    // The extension picked: {key, name, languageName, icon}.
    property var picked: ({})
    // Opened to read it from an extension (a title found on a built-in
    // source): there is no built-in list to go back to.
    property bool extensionsOnly: false
    // Asked from the title's own page, which has no source: what is found
    // takes that page's place.
    property bool fromPage: false
    property string query: ""
    readonly property bool novel: item.media === "novel"
    // A match's source, with its language when that is not the user's.
    function named(m) {
        const own = ((task && (task.ok ? task.result : task.partial)) || {}).contentLanguage || "en"
        const theirs = m.language || ""
        return m.sourceLabel + (!theirs || theirs === "*" || theirs === "all" || theirs.split("-")[0] === own ? "" : " · " + theirs.toUpperCase())
    }
    // While it looks, the matches found so far (sources answer one by one).
    readonly property var matches: mode === "pick" || !task ? []
        : task.ok ? task.result.matches
        : task.loading && task.partial ? task.partial.matches || [] : []
    // Another language to look in (comics), when the user's own has nothing.
    property string language: ""
    property bool choosing: false
    readonly property bool hasExtensions: novel ? Novels.hasExtensions() : Comics.hasExtensions()
    readonly property var otherLanguages: novel || mode !== "sources" ? [] : Comics.otherLanguages().filter(l => l.value !== language)
    readonly property bool showLanguages: mode === "sources" && !!task && task.ok && (matches.length === 0 || choosing) && otherLanguages.length > 0

    // Extensions picked before, most recent first (per media).
    readonly property string recentSetting: "readFromExtensions." + (novel ? "novel" : "comic")
    function recent() {
        try {
            const value = JSON.parse(App.settings[recentSetting] || "[]")
            return Array.isArray(value) ? value : []
        } catch (e) {
            return []
        }
    }
    // The installed extensions with comics, or with novels.
    function installedHere() {
        const media = novel ? "novel" : "comic"
        return Extensions.installed(novel ? "lnreader" : "mihon").concat(Extensions.installed("mana").filter(e => e.media === media))
    }
    // Installed, enabled extension sources for this media: recently picked
    // first, then the content language, then by name.
    readonly property var extensionList: {
        if (mode !== "pick") return []
        App.dependOn(Extensions.revision)
        const recentKeys = recent()
        const out = []
        for (const ext of installedHere())
            for (const s of ext.sources || [])
                if (s.enabled && !s.blocked)
                    out.push({ key: s.key, name: s.name || ext.name, languageName: s.languageName || "", icon: ext.icon || "",
                               recent: recentKeys.indexOf(s.key), own: s.preferred === true })
        out.sort((a, b) => {
            const ra = a.recent < 0 ? 1e6 : a.recent, rb = b.recent < 0 ? 1e6 : b.recent
            if (ra !== rb) return ra - rb
            if (a.own !== b.own) return a.own ? -1 : 1
            return a.name.localeCompare(b.name)
        })
        return out
    }
    readonly property var shownExtensions: {
        const q = query.trim().toLowerCase()
        return q.length ? extensionList.filter(e => e.name.toLowerCase().indexOf(q) >= 0 || e.languageName.toLowerCase().indexOf(q) >= 0)
                        : extensionList
    }

    // The extensions asked without a tap: pinned ones, those picked here
    // before, those in the content language, then the rest; eight at most,
    // so one tap does not ask every site (a broken one is left out).
    function helperScope() {
        const recentKeys = recent()
        const rows = []
        for (const ext of installedHere())
            for (const s of ext.sources || [])
                if (s.enabled && !s.blocked && !s.error)
                    rows.push({ key: s.key, recent: recentKeys.indexOf(s.key),
                                rank: s.pinned ? 0 : recentKeys.indexOf(s.key) >= 0 ? 1 : s.preferred ? 2 : 3 })
        rows.sort((a, b) => a.rank - b.rank || (a.recent < 0 ? 99 : a.recent) - (b.recent < 0 ? 99 : b.recent))
        return "with:" + rows.slice(0, 8).map(r => r.key).join(",")
    }

    // The user's default source (Settings → Sources), asked alone first.
    property string alone: ""
    function usual() {
        const key = (App.settings.defaultSources || {})[novel ? "novel" : "comic"] || ""
        return key && (novel ? Novels : Comics).sources().some(s => s.key === key && s.enabled) ? key : ""
    }
    function look(scope) {
        sourcesTask = novel ? Novels.resolve(item, scope) : Comics.resolve(item, "", scope)
        task = sourcesTask
    }

    function start(entry, onlyExtensions, onItsPage) {
        item = entry
        fromPage = onItsPage === true
        language = ""
        choosing = false
        query = ""
        picked = ({})
        extensionsOnly = onlyExtensions === true
        alone = extensionsOnly ? "" : usual()
        if (extensionsOnly) {
            sourcesTask = null
            task = null
            mode = "pick"
        } else {
            mode = "sources"
            look(alone || helperScope())
        }
        // Without extensions the answer is there at once: no sheet for it.
        if (hasExtensions || extensionsOnly || fromPage) open()
        else soon.restart()
    }
    Timer { id: soon; interval: 120; onTriggered: logic.open() }

    // Its page, without a source.
    function details(note) {
        soon.stop()
        close()
        Router.openUnsourced(Object.assign({}, item, { extra: extraOf(item) }), note)
    }

    function pickExtension() {
        alone = ""
        query = ""
        choosing = false
        mode = "pick"
        task = null
    }

    function lookOn(ext) {
        picked = ext
        mode = "extension"
        const keys = [ext.key].concat(recent().filter(k => k !== ext.key)).slice(0, 8)
        App.setSetting(recentSetting, JSON.stringify(keys))
        task = novel ? Novels.resolve(item, ext.key) : Comics.resolve(item, "", ext.key)
    }

    function back() {
        if (mode === "extension") {
            pickExtension()
        } else if (mode === "pick" && sourcesTask) {
            mode = "sources"
            task = sourcesTask
        }
    }

    function lookIn(code) {
        language = code
        choosing = false
        sourcesTask = Comics.resolve(item, code, helperScope())
        task = sourcesTask
    }

    // The catalogue entry travels with the series (and is stored with it),
    // so comments, reviews and tracking know which title this is.
    function extraOf(it) {
        const ids = it.ids || {}
        const extra = { catalog: it.catalog || "comick", catalogId: it.catalogId || it.hid || "", hid: it.hid || "",
                        catalogTitle: it.title || "", titles: (it.titles || []).slice(0, 20), year: it.year || 0 }
        if (ids.anilist) extra.anilist = ids.anilist
        if (ids.mal) extra.mal = ids.mal
        return extra
    }

    function show(match) {
        soon.stop()
        close()
        const it = logic.item
        const extra = extraOf(it)
        if (fromPage) Router.back()
        Router.openSeries({ media: logic.novel ? "novel" : "comic", source: match.source, sourceUrl: match.url, title: match.title,
                            cover: match.cover || it.cover, description: it.description || "",
                            status: it.status || "", type: it.type || "", rating: it.rating || "",
                            hid: it.hid || "", extra: extra }, null)
    }

    Connections {
        target: logic.task
        function onFinished(result) {
            // (Closed while it looked: not wanted any more.)
            if (!logic.shown && !soon.running) return
            if (logic.alone) {
                logic.alone = ""
                return result.matches.length ? logic.show(result.matches[0]) : logic.look(logic.helperScope())
            }
            const preferred = result.matches.filter(m => m.preferred)
            if (logic.mode === "extension" && result.matches.length === 1) logic.show(result.matches[0])
            else if (logic.mode !== "sources") return
            else if (preferred.length === 1) logic.show(preferred[0])
            else if (result.matches.length === 1) logic.show(result.matches[0])
            else if (!result.matches.length && !logic.fromPage && !logic.language) logic.details(qsTr("None of your sources has it yet."))
        }
        function onFailed(error) {
            if (logic.alone) {
                logic.alone = ""
                if (logic.shown || soon.running) logic.look(logic.helperScope())
            } else if (logic.mode === "sources" && !logic.fromPage && !logic.language && (logic.shown || soon.running)) logic.details(error)
        }
    }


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
    Component { id: sheetFace; ReadFromSheet { core: logic } }
    Component { id: tvFace; TvReadFrom { core: logic } }
}
