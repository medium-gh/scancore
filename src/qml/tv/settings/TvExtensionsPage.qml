import QtQuick
import Scancore

// Extensions on the TV: what is installed and what it needs, one
// extension's sources, what the repositories offer, and the repositories.
TvPage {
    id: page
    title: qsTr("Extensions")
    property var refreshTask: null
    property var updateTask: null
    property string query: ""
    property int most: 60
    property int offerRevision: 0
    readonly property var repositories: { App.dependOn(Extensions.revision); return Extensions.repositories() }
    readonly property var installed: { App.dependOn(Extensions.revision); return Extensions.installedBrief("", query) }
    readonly property int count: { App.dependOn(Extensions.revision); return Extensions.installedCount() }
    readonly property var offer: { App.dependOn(Extensions.revision, page.offerRevision); return Extensions.setupOffer() }
    readonly property int offered: (offer.packages || []).length
    readonly property string share: { App.dependOn(Extensions.revision); return count > 0 ? Extensions.setupLink() : "" }
    // (Novel plugins and Mana's sources run in SCANCORE itself.)
    readonly property bool needsRuntime: !App.mobile && Extensions.runtimeAvailable && !Extensions.runtimeInstalled
        && (repositories.length === 0 || repositories.some(r => !["lnreader", "music", "mana"].includes(r.kind)))
    readonly property bool checking: !!refreshTask && refreshTask.loading
    readonly property bool updating: !!updateTask && updateTask.loading
    property Connections offers: Connections { target: Extensions; function onSetupOfferChanged() { page.offerRevision++ } }

    readonly property var mediaNames: ({ comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"), music: qsTr("Music") })
    function busyWith(id) { return Extensions.installing.indexOf(id) >= 0 }
    function word(n, one, many) { return n === 1 ? one : many.arg(n) }
    function needs(x) {
        return busyWith(x.id) ? qsTr("Installing…") : !x.trusted ? qsTr("Not trusted") : x.update ? qsTr("Update") : x.problem || x.brokenCount > 0 ? qsTr("Error") : ""
    }
    function install(x) {
        const task = Extensions.install(x.kind, x.pkg)
        task.finished.connect((r) => Router.toast(qsTr("%1 installed").arg(r.name), "success"))
        task.failed.connect((e) => Router.toast(e, "error"))
    }
    function check() {
        const t = Extensions.refreshRepositories()
        refreshTask = t
        t.finished.connect((n) => Router.toast(n > 0 ? page.word(n, qsTr("1 update ready"), qsTr("%1 updates ready")) : qsTr("Everything is up to date"), "success"))
        t.failed.connect((e) => Router.toast(e, "error"))
    }
    function updateAll() {
        const t = Extensions.updateAll()
        updateTask = t
        t.finished.connect((r) => Router.toast(page.word(r.installed, qsTr("1 extension updated"), qsTr("%1 extensions updated")), "success"))
        t.failed.connect((e) => Router.toast(e, "error"))
    }

    empty: repositories.length ? qsTr("Nothing installed yet.") : ""
    groups: [
        { rows: [
            { kind: "page", label: page.offered === 0 ? qsTranslate("ExtensionsPage", "Repositories from your other devices") : page.word(page.offered, qsTr("1 extension to set up"), qsTr("%1 extensions to set up")), icon: "download", tint: "#4ade80", shown: page.offered > 0 || (page.offer.repos || []).length > 0,
              sub: (page.offer.devices || []).length ? qsTr("From %1").arg(page.offer.devices.join(", ")) : "", run: () => Router.openExtensionSetup(page.offer, "account") },
            { kind: "action", label: qsTr("Install the Extensions runtime"), icon: "download", shown: page.needsRuntime, busy: Extensions.busyWith === "runtime",
              sub: Extensions.busyWith === "runtime" ? Extensions.status : qsTr("About 100 MB"), run: () => { if (!Extensions.busy) Extensions.installRuntime() } },
            { kind: "action", label: qsTr("Installing %1 of %2").arg(Math.min(Extensions.queueDone + 1, Extensions.queueTotal)).arg(Extensions.queueTotal), icon: "loader-circle", busy: true, value: qsTr("Stop"),
              shown: Extensions.queueTotal > 0, run: () => Extensions.stopInstalls() },
            { kind: "action", label: qsTr("Update all"), icon: "download", tint: "#4ade80", shown: Extensions.updateCount > 0, busy: page.updating,
              sub: page.word(Extensions.updateCount, qsTr("1 update ready"), qsTr("%1 updates ready")), run: () => { if (!page.updating) page.updateAll() } },
            { kind: "action", label: qsTr("Check for updates"), icon: "refresh-cw", shown: Extensions.updateCount === 0 && page.repositories.length > 0, busy: page.checking,
              sub: Extensions.checkedAt > 0 ? qsTr("Checked %1").arg(Router.ago(Extensions.checkedAt)) : "", run: () => { if (!page.checking) page.check() } },
            { kind: "page", label: qsTr("Add extensions"), icon: "plus", shown: page.repositories.length > 0, run: () => page.pane.openPage(offeredPage) },
            { kind: "page", label: qsTr("Repositories"), icon: "package", value: page.repositories.length ? String(page.repositories.length) : "", run: () => page.pane.openPage(repositoriesPage) },
            { kind: "page", label: qsTr("Set up another device"), icon: "share-2", shown: page.share.length > 0 && Account.qr(page.share).length > 0,
              run: () => page.pane.ask({ title: qsTr("Set up another device"), link: page.share, bare: true }) },
            { kind: "text", label: qsTr("Find"), icon: "search", shown: page.count > 12, value: page.query, placeholder: qsTr("Extension or site"), set: (t) => page.query = t.trim() }] }
    ].concat(["comic", "novel", "anime", "music"].map(m => ({
        label: page.mediaNames[m],
        rows: page.installed.filter(x => x.media === m).slice(0, page.most).map(x => ({
            kind: "page", label: x.name, letter: (x.name || "?").slice(0, 1), picture: x.icon || "", value: page.needs(x), busy: page.busyWith(x.id),
            sub: [x.languageName, x.sourceCount > 1 ? qsTr("%1 sources").arg(x.sourceCount) : ""].filter(s => s).join(" · "),
            run: () => page.pane.openPage(onePage, { ext: x.id }) })) })))
        .concat([{ rows: [{ kind: "action", label: qsTr("Show more"), icon: "chevron-down", run: () => page.most += 60,
                            shown: ["comic", "novel", "anime", "music"].some(m => page.installed.filter(x => x.media === m).length > page.most) }] }])

    // ----------------------------------------------------- one extension
    Component {
        id: onePage
        TvPage {
            id: one
            property string ext
            readonly property var info: { App.dependOn(Extensions.revision); return Extensions.installedBrief("", "").find(r => r.id === one.ext) || null }
            readonly property var sources: { App.dependOn(Extensions.revision); return Extensions.installedSources(one.ext) }
            title: info ? info.name : ""
            text: [info ? info.problem || "" : ""].concat(sources.map(s => s.error ? (sources.length > 1 ? s.name + ": " : "") + s.error : "")).filter(t => t).slice(0, 6).join("\n")
            function remove() {
                const x = info
                confirm(qsTr("Remove %1?").arg(x.name), qsTr("Its sources go. Your series stay."), qsTr("Remove"), () => { page.pane.closePage(1); Extensions.uninstall(x.kind, x.pkg) })
            }
            function trust() {
                const x = info
                confirm(qsTr("Trust %1?").arg(x.name), qsTr("It is not signed by a repository you added (key %1…). Extensions run code from the internet on this device; trust only ones you know.").arg(x.signer),
                        qsTr("Trust"), () => Extensions.trust(x.kind, x.pkg))
            }
            groups: !info ? [] : [
                { rows: [
                    { kind: "action", label: qsTr("Trust"), icon: "shield-check", tint: "#fbbf24", shown: !one.info.trusted, sub: qsTr("Not signed by a repository you added"), run: () => one.trust() },
                    { kind: "action", label: qsTr("Update"), icon: "download", tint: "#4ade80", shown: !!one.info.update, busy: page.busyWith(one.ext), value: one.info.update || "",
                      run: () => { if (!page.busyWith(one.ext)) page.install(one.info) } },
                    { kind: "toggle", label: qsTr("Pin"), icon: "pin", sub: qsTr("Its sources come first"), shown: one.sources.length > 1, on: one.info.pinned === true, set: (v) => Extensions.setExtensionPinned(one.ext, v) }]
                    .concat(one.sources.length === 1 ? page.sourceRows(one.sources[0]) : []) },
                { label: qsTr("Sources"), shown: one.sources.length > 1, rows: one.sources.slice(0, 80).map(s => ({ kind: "page", label: s.name, dim: !s.enabled, error: s.error || "",
                    sub: s.languageName, value: !s.enabled ? qsTr("Off") : s.pinned ? qsTr("Pinned") : "", run: () => page.pane.openPage(sourcePage, { ext: one.ext, key: s.key }) })) },
                { rows: [{ kind: "info", label: qsTr("Version"), icon: "info", value: one.info.version || "" },
                         { kind: "action", label: qsTranslate("ExtensionSheet", "Go back to %1").arg(one.info.earlier || ""), icon: "undo-2", shown: !!one.info.earlier, busy: page.busyWith(one.ext),
                           run: () => { if (!page.busyWith(one.ext)) one.send(Extensions.goBack(one.info.kind, one.info.pkg), (r) => Router.toast(qsTranslate("ExtensionSheet", "%1 is back at %2").arg(r.name).arg(r.version), "success"),
                                                                              (e) => Router.toast(e, "error")) } },
                         { kind: "toggle", label: qsTranslate("ExtensionSheet", "Stay on this version"), icon: "lock", shown: one.info.held === true || !!one.info.update || !!one.info.earlier,
                           on: one.info.held === true, set: (v) => Extensions.hold(one.info.kind, one.info.pkg, v) },
                         { kind: "action", label: qsTr("Remove"), icon: "trash", danger: true, run: () => one.remove() }] }
            ]
        }
    }
    // What can be done with a source.
    function sourceRows(s) {
        const site = (s.baseUrl || "").replace(/^https?:\/\//, "").replace(/\/.*$/, "")
        return [
            { kind: "page", label: qsTr("Browse"), icon: "compass", off: !s.enabled, shown: !s.key.startsWith("echo:") && !s.key.startsWith("music:"), run: () => Router.openSource(s.key) },
            { kind: "toggle", label: qsTr("Turned on"), icon: "zap", on: s.enabled, set: (v) => Extensions.setSourceEnabled(s.key, v) },
            { kind: "toggle", label: qsTr("Pin"), icon: "pin", sub: qsTr("It comes first"), on: s.pinned === true, set: (v) => Extensions.setPinned(s.key, v) },
            { kind: "page", label: qsTr("Source settings"), icon: "sliders-horizontal", run: () => page.pane.openPage(settingsPage, { key: s.key, name: s.name }) },
            { kind: "page", label: qsTr("Open the site"), icon: "globe", sub: qsTr("Browser check, sign in"), value: site, shown: site.length > 0, run: () => Router.openSiteCheck(s.baseUrl + "/") }]
    }
    Component { id: settingsPage; TvSourceSettings {} }
    Component {
        id: sourcePage
        TvPage {
            id: single
            property string ext
            property string key
            readonly property var source: { App.dependOn(Extensions.revision); return Extensions.installedSources(ext).find(s => s.key === key) || null }
            title: source ? source.name : ""
            text: source ? source.error || "" : ""
            groups: [{ rows: single.source ? page.sourceRows(single.source) : [] }]
        }
    }

    // ----------------------------------------- what the repositories offer
    Component {
        id: offeredPage
        TvPage {
            id: offered
            property string repo
            property string media
            property string language
            property string words
            property int limit: 40
            title: repo ? (page.repositories.find(r => r.url === repo) || {}).name || "" : qsTr("Add extensions")
            readonly property var summary: { App.dependOn(Extensions.revision, App.settings.showNsfwSources); return Extensions.availableSummary() }
            readonly property var kinds: { const seen = []; for (const r of page.repositories) if (!repo || r.url === repo) if (seen.indexOf(r.media) < 0) seen.push(r.media); return seen }
            readonly property var found: {
                App.dependOn(Extensions.revision, App.settings.showNsfwSources)
                return Extensions.availableRows({ query: words, language: language, media: media, repo: repo, limit: limit + 1 })
            }
            readonly property var shownRows: found.slice(0, limit)
            empty: words || language || media ? qsTr("No extension matches.") : qsTr("Everything offered is installed.")
            // Under the language they are in, as the list is sorted.
            readonly property var byLanguage: {
                const out = []
                for (const x of shownRows) {
                    if (!out.length || out[out.length - 1].label !== x.languageName) out.push({ label: x.languageName, rows: [] })
                    out[out.length - 1].rows.push({ kind: "action", label: x.name, letter: (x.name || "?").slice(0, 1), picture: x.icon || "", error: x.problem || "", busy: page.busyWith(x.id),
                        sub: [kinds.length > 1 ? page.mediaNames[x.media] : "", x.nsfw ? "18+" : ""].filter(s => s).join(" · "),
                        value: page.busyWith(x.id) ? qsTr("Installing…") : qsTr("Install"), run: () => { if (!page.busyWith(x.id)) page.install(x) } })
                }
                return out
            }
            groups: [{ rows: [
                { kind: "text", label: qsTr("Find"), icon: "search", value: offered.words, placeholder: qsTr("Extension or site"), set: (t) => { offered.words = t.trim(); offered.limit = 40 } },
                { kind: "choice", label: qsTr("Kind"), icon: "layout-grid", shown: offered.kinds.length > 1, at: offered.media, set: (v) => { offered.media = v; offered.limit = 40 },
                  options: [{ value: "", label: qsTr("All kinds") }].concat(offered.kinds.map(m => ({ value: m, label: page.mediaNames[m] || m }))) },
                { kind: "choice", label: qsTr("Language"), icon: "languages", shown: (offered.summary.languages || []).length > 1, at: offered.language, set: (v) => { offered.language = v; offered.limit = 40 },
                  options: [{ value: "", label: qsTr("All languages") }].concat(Array.from(offered.summary.languages || []).map(l => ({ value: l, label: l }))) }] }]
                .concat(offered.byLanguage)
                .concat([{ rows: [{ kind: "action", label: qsTr("Show more"), icon: "chevron-down", shown: offered.found.length > offered.limit, run: () => offered.limit += 40 }] }])
        }
    }

    // ------------------------------------------------------- repositories
    Component {
        id: repositoriesPage
        TvPage {
            id: repos
            title: qsTr("Repositories")
            function open(r) {
                page.pane.ask({ title: r.name, text: r.error || r.domain, options: [
                    { value: "see", label: qsTr("See its extensions"), icon: "puzzle" },
                    { value: "remove", label: qsTr("Remove"), icon: "trash", danger: true }],
                    onPick: (v) => {
                        if (v === "see") page.pane.openPage(offeredPage, { repo: r.url })
                        else repos.confirm(qsTr("Remove %1?").arg(r.name), qsTr("Its extensions stay but stop updating."), qsTr("Remove"), () => Extensions.removeRepository(r.url))
                    } })
            }
            groups: [{ rows: page.repositories.map(r => ({ kind: "page", label: r.name, icon: "package", error: r.error && !r.count ? r.error : "", sub: [page.mediaNames[r.media], r.domain].filter(s => s).join(" · "),
                                                          value: r.count ? String(r.count) : "", run: () => repos.open(r) })) },
                     { rows: [{ kind: "text", label: qsTr("Add a repository"), icon: "plus", value: "", placeholder: qsTr("Address"), maximum: 4000, hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase,
                                set: (t) => { if (t.trim()) Router.addRepository(t.trim()) } }] }]
        }
    }
}
