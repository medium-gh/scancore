import QtQuick
import Scancore

// Settings → Sources → Add-ons on the TV: the ones added by their address,
// and each one's own page (as AddonsPage and AddonCard elsewhere).
TvPage {
    id: page
    title: qsTranslate("AddonsPage", "Add-ons")
    property var addons: Comics.addons()
    property string outcome
    property bool wrong: false
    property var troubles: ({})
    function reread() { addons = Comics.addons() }
    onOpened: reread()
    readonly property var health: {
        App.dependOn(Extensions.healthRevision)
        App.dependOn(addons)
        const out = {}
        for (const s of Extensions.sourceHealth()) out[s.key] = s
        return out
    }
    function refresh(id) {
        const asked = Comics.askAddon(id)
        asked.finished.connect(() => { page.troubles = Object.assign({}, page.troubles, { [id]: "" }); page.reread() })
        asked.failed.connect((error) => page.troubles = Object.assign({}, page.troubles, { [id]: error }))
    }
    function add(address) {
        if (!address) return
        outcome = qsTranslate("ServerDialog", "Trying it…")
        wrong = false
        send(Comics.askAddon(address), (a) => {
            page.wrong = true
            if (page.addons.some(x => x.address === a.address)) page.outcome = qsTranslate("AddonsPage", "You have this one already.")
            else if (a.needsSetup) page.outcome = qsTranslate("AddonsPage", "Set %1 up on its own page first, then paste the address it gives you.").arg(a.name) + "\n" + a.setup
            else if (!a.usable) page.outcome = qsTranslate("AddonsPage", "%1 has nothing SCANCORE can use.").arg(a.name)
            else {
                page.wrong = false
                page.outcome = qsTranslate("AddonsPage", "%1 added").arg(a.name)
                Comics.saveServer({ kind: "addon", label: a.name, url: a.address })
                page.reread()
            }
        }, (error) => { page.wrong = true; page.outcome = error })
    }
    function facts(a) {
        return [a.streams && qsTranslate("AddonCard", "Streams"), a.subtitles && qsTranslate("WatchPage", "Subtitles"),
                a.catalogues.length > 0 && (a.catalogues.length === 1 ? qsTranslate("AddonCard", "1 catalogue") : qsTranslate("AddonCard", "%1 catalogues").arg(a.catalogues.length))].filter(Boolean).join(" · ")
    }
    // What is wrong with it, in words.
    function problem(a) {
        const h = health[a.source], said = tester.describe(a.source)
        return !a.known ? page.troubles[a.id] || "" : a.needsSetup ? qsTranslate("AddonCard", "Has to be set up first")
            : !a.usable ? qsTranslate("AddonCard", "Nothing in it that SCANCORE can use")
            : page.troubles[a.id] ? page.troubles[a.id]
            : tester.testing === a.source ? "" : said ? (tester.results[a.source] && !tester.results[a.source].ok ? said : "")
            : h && h.state === "failing" ? Router.testStep(h.step) + ": " + h.error : ""
    }
    SourceTester { id: tester }
    Component.onCompleted: {
        for (const a of addons) if (!a.known) refresh(a.id)
        if (Router.addonLink) { const link = Router.addonLink; Router.addonLink = ""; Qt.callLater(() => page.add(link)) }
    }
    property bool linked: Anime.hasTorBox()
    TorBoxPairing { id: pairing; onLinked: page.linked = Anime.hasTorBox() }
    groups: [
        { rows: [
            { kind: "action", label: "TorBox · " + qsTranslate("TvSignIn", "Sign in with your phone"), icon: "link",
              shown: !Profiles.restricted && !page.linked, run: () => pairing.open() },
            { kind: "text", label: "TorBox · " + qsTranslate("TvSourcesPage", "API key"), icon: "key", secret: true,
              maximum: 256, value: "", shown: !Profiles.restricted && !page.linked,
              set: t => page.send(Anime.connectTorBox(t), () => { page.linked = Anime.hasTorBox() }) },
            { kind: "action", label: "TorBox · " + qsTranslate("TvConnectionsPage", "Disconnect"), icon: "unlink",
              shown: !Profiles.restricted && page.linked, run: () => {
                  if (Anime.disconnectTorBox()) page.linked = false
                  else Router.toast(qsTranslate("Debrid", "TorBox request failed."), "error")
              } }] },
        { rows: page.addons.map(a => ({ kind: "page", label: a.name, icon: "puzzle", sub: page.facts(a), error: page.problem(a), busy: tester.testing === a.source,
            value: page.health[a.source] ? page.health[a.source].worked + "/" + page.health[a.source].recent.length : "",
            run: () => { page.refresh(a.id); page.pane.openPage(onePage, { which: a.id }) } })) },
        { rows: [
            { kind: "text", label: qsTranslate("AddonsPage", "Add"), icon: "plus", value: "", placeholder: "https://…/manifest.json", maximum: 4000, busy: page.busy,
              hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase, sub: page.wrong ? "" : page.outcome, error: page.wrong ? page.outcome : "", set: (t) => page.add(t.trim()) },
            { kind: "action", label: tester.total > 1 ? qsTranslate("TvExtensionsPage", "Stop") : qsTranslate("SourceHealth", "Test all"), icon: "gauge", shown: page.addons.filter(a => a.usable).length > 1,
              value: tester.total > 1 ? tester.done + "/" + tester.total : "", run: () => tester.total > 1 ? tester.stop() : tester.start(page.addons.filter(a => a.usable).map(a => a.source)) }] }
    ]
    Component {
        id: onePage
        TvPage {
            id: one
            property string which
            readonly property var a: page.addons.find(x => x.id === which) || ({ catalogues: [] })
            readonly property var h: page.health[a.source] || null
            title: a.name || ""
            text: [a.about, a.version ? qsTranslate("AddonCard", "Version %1").arg(a.version) : ""].filter(Boolean).join("\n")
            groups: [
                { rows: [
                    { kind: "action", label: qsTranslate("ExtensionsDiagnostics", "Test"), icon: "gauge", shown: one.a.usable === true, busy: tester.testing === one.a.source,
                      value: one.h ? one.h.worked + "/" + one.h.recent.length : "", error: page.problem(one.a),
                      sub: page.problem(one.a) ? "" : tester.describe(one.a.source) || (one.h ? Router.workedText(one.h) : page.facts(one.a)), run: () => tester.start([one.a.source]) },
                    { kind: "info", label: one.a.host || "", icon: "circle-alert", shown: one.a.usable !== true, error: page.problem(one.a) }] },
                { label: qsTranslate("SourcesSettings", "Catalogues"), shown: one.a.catalogues.length > 0, rows: one.a.catalogues.map(c => ({ kind: "toggle", label: c.name, icon: c.searches ? "search" : "layout-grid",
                    sub: ({ movie: qsTranslate("ShowsPage", "Movies"), series: qsTranslate("ShowsPage", "Shows"), anime: qsTranslate("ShowsPage", "Anime") })[c.type] || c.type, on: c.on,
                    set: (v) => { Comics.setAddonCatalogue(one.which, c.key, v); page.reread() } })) },
                { rows: [
                    { kind: "toggle", label: qsTranslate("AddonCard", "Tell this add-on what you watch and save"), icon: "history", shown: one.a.hooks === true, on: one.a.events === true,
                      set: (v) => { Comics.setServerEvents(one.which, v); page.reread() } },
                    { kind: "action", label: qsTranslate("AddonCard", "Move up"), icon: "arrow-up", shown: page.addons.findIndex(x => x.id === one.which) > 0,
                      run: () => { Comics.moveAddon(one.which, -1); page.reread() } },
                    { kind: "action", label: qsTranslate("AddonCard", "Move down"), icon: "arrow-down", shown: one.a.id !== undefined && page.addons.findIndex(x => x.id === one.which) < page.addons.length - 1,
                      run: () => { Comics.moveAddon(one.which, 1); page.reread() } },
                    { kind: "page", label: qsTranslate("AddonCard", "Set it up on its own page"), icon: "sliders-horizontal", shown: one.a.configurable === true,
                      run: () => one.pane.link(one.a.name, one.a.setup) },
                    { kind: "text", label: qsTranslate("AddonCard", "Address"), icon: "link", value: one.a.address || "", maximum: 4000, hints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase,
                      set: (t) => { if (!t.trim() || t.trim() === one.a.address) return; Comics.saveServer({ id: one.which, kind: "addon", label: one.a.name, url: t.trim() }); page.reread(); page.refresh(one.which) } },
                    { kind: "action", label: qsTranslate("AddonCard", "Remove"), icon: "trash", danger: true,
                      run: () => one.confirm(qsTranslate("AddonsPage", "Remove %1?").arg(one.a.name), qsTranslate("AddonsPage", "Titles you saved from it stay in your library."), qsTranslate("AddonCard", "Remove"),
                                             () => { const id = one.which; one.pane.closePage(); Comics.removeServer(id); page.reread() }) }] }
            ]
        }
    }
}
