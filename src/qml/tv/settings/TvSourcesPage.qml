import QtQuick
import Scancore

// Settings → Sources on the TV: languages, extensions and one's own servers.
TvPage {
    id: page
    readonly property int installed: { App.dependOn(Extensions.revision); return Extensions.installedCount() }
    readonly property var languages: { App.dependOn(Extensions.revision); return [{ value: "", label: qsTr("All languages") }].concat(Comics.languages()) }
    readonly property var hidden: App.settings.hiddenSources || ({})
    property var servers: Comics.servers()
    onOpened: servers = Comics.servers()
    readonly property var kinds: [{ value: "komga", label: "Komga" }, { value: "kavita", label: "Kavita" }, { value: "suwayomi", label: "Suwayomi" }, { value: "opds", label: "OPDS" },
                                  { value: "jellyfin", label: "Jellyfin" }, { value: "emby", label: "Emby" }]
    function kindName(k) { return (kinds.find(o => o.value === k) || {}).label || k }
    // The source asked first, alone (as in SourcesSettings).
    function usual(kind, label, icon, list) {
        const all = App.settings.defaultSources || ({}), on = list.filter(s => s.enabled && s.key !== "local")
        return { kind: "choice", label: label, icon: icon, shown: on.length > 1, at: all[kind] || "",
                 options: [{ value: "", label: qsTranslate("AnimeSettings", "Ask") }].concat(on.map(s => ({ value: s.key, label: s.label }))),
                 set: (v) => App.setSetting("defaultSources", Object.assign({}, all, { [kind]: v })) }
    }
    readonly property var books: { App.dependOn(Extensions.revision); return Comics.sources() }
    readonly property var novels: { App.dependOn(Extensions.revision); return Novels.sources() }
    readonly property var videos: { App.dependOn(Extensions.revision); return Anime.sources() }
    groups: [
        { rows: [
            page.toggle(qsTr("English only"), "languages", "englishOnlySources", false),
            page.choice(qsTr("Languages"), "languages", "sourceLanguages", page.languages, App.settings.sourceLanguages || "", { shown: App.settings.englishOnlySources !== true }),
            page.toggle(qsTr("Show adult sources"), "eye", "showNsfwSources", false, "", { shown: !Profiles.restricted })] },
        { label: qsTranslate("SourcesSettings", "Default source"), rows: [
            page.usual("comic", qsTranslate("SourcesSettings", "Comics"), "book-open", page.books),
            page.usual("novel", qsTranslate("SourcesSettings", "Novels"), "book-text", page.novels),
            page.usual("anime", qsTranslate("ShowsPage", "Anime"), "tv", page.videos),
            page.usual("series", qsTranslate("ShowsPage", "Shows"), "tv", page.videos),
            page.usual("movie", qsTranslate("ShowsPage", "Movies"), "circle-play", page.videos)] },
        { label: qsTr("Extensions"), rows: [
            { kind: "page", label: qsTr("Extensions"), icon: "puzzle", value: [page.installed + qsTr(" installed"), Extensions.updateCount > 0 ? Extensions.updateCount + qsTr(" updates") : ""].filter(s => s).join(" · "),
              run: () => page.openInner("extensions") },
            { kind: "text", label: qsTr("Add a repository"), icon: "plus", value: "", placeholder: qsTr("Address"), maximum: 4000, hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase,
              set: (t) => { if (t.trim()) Router.addRepository(t.trim()) } },
            page.toggle(qsTr("Update extensions automatically"), "refresh-cw", "autoUpdateExtensions", true),
            { kind: "page", label: qsTr("Hidden sources"), icon: "eye-off", shown: Object.keys(page.hidden).length > 0, value: String(Object.keys(page.hidden).length), run: () => page.pane.openPage(hiddenPage) },
            { kind: "page", label: qsTr("Diagnostics"), icon: "gauge", run: () => page.openInner("diagnostics") }] },
        { label: qsTr("Your servers"), rows: page.servers.filter(s => s.kind !== "addon").map(s => ({ kind: "page", label: s.label, icon: "server", sub: s.url, value: page.kindName(s.kind),
            run: () => page.pane.ask({ title: s.label, options: [{ value: "change", label: qsTr("Change"), icon: "pencil" }, { value: "remove", label: qsTr("Remove"), icon: "trash", danger: true }],
                onPick: (v) => { if (v === "change") page.pane.openPage(serverPage, { server: s }); else { Comics.removeServer(s.id); page.servers = Comics.servers() } } }) }))
            .concat([{ kind: "page", label: qsTr("Add your server"), icon: "plus", run: () => page.pane.openPage(serverPage) },
                     { kind: "page", label: qsTranslate("AddonsPage", "Add-ons"), icon: "puzzle", value: page.servers.filter(s => s.kind === "addon").length || "", run: () => page.openInner("addons") }]) }
    ]
    function openInner(name) {
        if (name === "repository") pane.openPage(repositoryPage, { link: Router.repositoryLink })
        else pane.openPage(name === "diagnostics" ? diagnosticsPage : name === "addons" ? addonsPage : extensionsPage)
    }
    Component { id: extensionsPage; TvExtensionsPage {} }
    Component { id: diagnosticsPage; TvDiagnosticsPage {} }
    Component { id: addonsPage; TvAddonsPage {} }
    Component { id: repositoryPage; TvRepositoryPage {} }
    Component {
        id: hiddenPage
        TvPage {
            id: inner
            title: qsTr("Hidden sources")
            empty: qsTr("None")
            groups: [{ rows: Object.keys(page.hidden).map(k => ({ kind: "action", label: page.hidden[k] || k, icon: "eye", value: qsTr("Unhide"),
                run: () => { const next = Object.assign({}, page.hidden); delete next[k]; App.setSetting("hiddenSources", next) } })) }]
        }
    }
    Component {
        id: serverPage
        TvPage {
            id: entry
            title: server ? server.label : qsTr("Add your server")
            property var server: null
            property string kind: server ? server.kind : "komga"
            property string name: server ? server.label : ""
            property string address: server ? server.url : ""
            property string user: server ? server.username || "" : ""
            property string password
            property string key
            property string outcome
            property bool failed: false
            property string saved: server ? server.id : ""
            readonly property var samples: ({ komga: "http://192.168.1.20:25600", kavita: "http://192.168.1.20:5000", suwayomi: "http://192.168.1.20:4567", opds: "http://192.168.1.20:8083/opds",
                                              jellyfin: "http://192.168.1.20:8096", emby: "http://192.168.1.20:8096" })
            function save() {
                saved = Comics.saveServer({ id: saved, kind: kind, label: name, url: address, username: user, password: password, apiKey: key })
                failed = false
                outcome = qsTr("Trying it…")
                send(Comics.testServer(saved), (r) => {
                    entry.outcome = r.video ? qsTr("Connected: %1 shows and films found.").arg(r.count)
                        : r.count === 1 ? qsTr("Connected: 1 series found.") : qsTr("Connected: %1 series found.").arg(r.count)
                }, (e) => { entry.failed = true; entry.outcome = e })
            }
            groups: [{ rows: [
                { kind: "choice", label: qsTr("Type"), icon: "server", options: page.kinds, at: entry.kind, set: (v) => entry.kind = v },
                { kind: "text", label: qsTr("Name"), icon: "pencil", value: entry.name, placeholder: page.kindName(entry.kind), set: (t) => entry.name = t.trim() },
                { kind: "text", label: qsTr("Address"), icon: "globe", value: entry.address, placeholder: entry.samples[entry.kind], maximum: 2000, hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase, set: (t) => entry.address = t.trim() },
                { kind: "text", label: entry.kind === "komga" ? qsTr("Email") : qsTr("User name"), icon: "user", value: entry.user, hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => entry.user = t.trim() },
                { kind: "text", label: qsTr("Password"), icon: "key", secret: true, value: entry.password, placeholder: entry.server && entry.server.hasPassword ? qsTr("Saved") : "", set: (t) => entry.password = t },
                { kind: "text", label: qsTr("API key"), icon: "key", secret: true, shown: entry.kind === "kavita", value: entry.key, placeholder: entry.server && entry.server.hasKey ? qsTr("Saved") : "", set: (t) => entry.key = t },
                { kind: "action", label: qsTr("Save and try"), icon: "check", off: !entry.address, busy: entry.busy, sub: entry.failed ? "" : entry.outcome, error: entry.failed ? entry.outcome : "", run: () => entry.save() }] }]
        }
    }
}
