import QtQuick
import Scancore

// Settings → Connections on the TV: catalogues, trackers and libraries
// brought in by name. Files are brought in on a phone or computer.
TvPage {
    id: page
    readonly property var none: ({ value: "none", label: qsTr("None") })
    readonly property var mal: Trackers.malAvailable ? [{ value: "mal", label: "MyAnimeList" }] : []
    readonly property var looks: ({ anilist: ["brand-anilist", "#3db4f2"], mal: ["brand-mal", "#6d8fe0"], comick: ["book-open", "#a78bfa"], kitsu: ["brand-kitsu", "#f87171"],
        mangaupdates: ["book-open", "#fb923c"], shikimori: ["list", "#94a3b8"], bangumi: ["list", "#f472b6"], simkl: ["brand-simkl", "#a3a3a3"],
        novellist: ["book-text", "#34d399"], novelupdates: ["book-text", "#60a5fa"], mangabaka: ["book-open", "#f59e0b"] })

    // ------------------------------------------------------------ trackers
    // The one being signed in to, on a page of the web or with a code.
    property string joining: ""
    property var joinTask: null
    function track(service, task, label, done, failed) {
        joining = service
        joinTask = task
        task.finished.connect((r) => {
            page.joining = ""
            page.joinTask = null
            Router.toast(qsTr("Connected to %1 as %2").arg(label).arg(r.name), "success")
            if (done) done()
        })
        task.failed.connect((e) => {
            page.joining = ""
            page.joinTask = null
            if (e === "Cancelled") return
            if (failed) failed(e)
            else Router.toast(e, "error")
        })
    }
    // A sign-in page inside SCANCORE, whose last address (AniList) or
    // cookies (NovelList, Novel Updates) are the sign-in.
    property string visiting: ""
    Connections {
        target: App
        enabled: page.visiting !== ""
        function onSiteChecked(address) {
            const service = page.visiting
            if (service !== "anilist" && String(address) !== Trackers.tokenPage(service)) return
            page.visiting = ""
            if (service === "anilist") {
                if (String(address).indexOf("access_token=") >= 0) page.track("anilist", Trackers.anilistUseToken(address), "AniList")
            } else page.track(service, Trackers.useToken(service, ""), Trackers.signsInTo(address))
        }
    }
    function connect(s) {
        if (joining === s.key && joinTask) { joinTask.cancel(); return }
        if (s.auth === "password") { pane.openPage(passwordPage, { service: s.key, label: s.label, title: s.label }); return }
        if (s.key === "anilist" || Trackers.signsInTo(Trackers.tokenPage(s.key))) {
            const ani = s.key === "anilist"
            visiting = s.key
            if (App.platform === "android" && App.openSiteCheck(ani ? Trackers.anilistAuthorizeUrl() : Trackers.tokenPage(s.key),
                    ani ? qsTr("Sign in to AniList and allow SCANCORE; this closes by itself.") : qsTr("Sign in to %1, then press Done.").arg(s.label), ani ? qsTr("Cancel") : qsTr("Done"))) return
            visiting = ""
            if (ani && App.embeddedBrowser) { Router.openAniListSignIn(); return }
        }
        if (s.auth === "token") { pane.openPage(tokenPage, { service: s.key, label: s.label, title: s.label }); return }
        track(s.key, Trackers.signIn(s.key), s.label)
    }
    function tracker(s) {
        const look = looks[s.key] || (s.auth === "server" ? ["hard-drive", "#a3a3ab"] : ["link", "#a3a3ab"])
        const row = { kind: "page", label: s.label, icon: look[0], tint: look[1], busy: joining === s.key }
        if (s.auth === "server") return Object.assign(row, { kind: "info", value: qsTr("Your server") })
        if (s.connected) return Object.assign(row, { value: s.name, run: () => page.confirm(qsTr("Disconnect %1?").arg(s.label), "", qsTr("Disconnect"), () => Trackers.signOut(s.key), qsTr("Keep")) })
        return Object.assign(row, { value: joining === s.key ? "" : s.expired ? qsTr("Connect again") : qsTr("Connect"), run: () => page.connect(s),
                                    sub: joining !== s.key ? "" : s.auth === "pin" && Trackers.pin.code ? qsTr("Enter %1 on the page that opened.").arg(Trackers.pin.code) : qsTr("Waiting for you to sign in…") })
    }

    // ------------------------------------------------------ songs played
    function player(s) {
        const row = { kind: "page", label: s.label, icon: s.key === "lastfm" ? "brand-lastfm" : "music", tint: s.key === "lastfm" ? "#ff5c5c" : "#f08a4b", busy: joining === s.key }
        if (s.name) return Object.assign(row, { value: s.name, run: () => page.confirm(qsTr("Disconnect %1?").arg(s.label), "", qsTr("Disconnect"), () => Scrobbler.leave(s.key), qsTr("Keep")) })
        return Object.assign(row, { value: joining === s.key ? "" : qsTr("Connect"), sub: joining === s.key ? qsTr("Waiting for you to sign in…") : "", run: () => {
            if (page.joining === s.key && page.joinTask) { page.joinTask.cancel(); return }
            if (s.key === "listenbrainz") { pane.openPage(songsPage, { title: s.label }); return }
            const t = Scrobbler.askLastFm()
            t.finished.connect(r => { pane.link(s.label, r.url); page.track(s.key, Scrobbler.joinLastFm(r.token), s.label) })
            t.failed.connect(e => Router.toast(e, "error"))
        } })
    }
    Component {
        id: songsPage
        TvPage {
            id: entry
            form: true
            property string token
            property string problem
            groups: [{ rows: [
                { kind: "page", label: qsTr("Get a token with your phone"), icon: "smartphone", run: () => entry.pane.link("ListenBrainz", Scrobbler.tokenPage()) },
                { kind: "text", label: qsTr("Token"), icon: "key", secret: true, value: entry.token, error: entry.problem, maximum: 200, set: (t) => { entry.token = t.trim(); entry.problem = "" } },
                { kind: "action", label: qsTr("Use token"), icon: "check", off: !entry.token, busy: page.joining === "listenbrainz",
                  run: () => page.track("listenbrainz", Scrobbler.useToken(entry.token), "ListenBrainz", () => entry.pane.closePage(1), (e) => entry.problem = e) }] }]
        }
    }

    // ------------------------------------------------------------- imports
    property string importing: ""
    function bring(key, task) {
        importing = key
        task.finished.connect((r) => {
            page.importing = ""
            const parts = [r.imported === 1 ? qsTr("1 series added") : r.imported + qsTr(" series added")]
            if (r.unmatched > 0) parts.push(r.unmatched + qsTr(" waiting to be found"))
            Router.toast(parts.join(" · "), "success")
        })
        task.failed.connect((e) => { page.importing = ""; if (e !== "Cancelled") Router.toast(e, "error") })
    }

    groups: [
        { label: qsTr("Catalogues"), rows: [
            page.choice(qsTr("Comics"), "book-open", "catalogComic", [{ value: "comick", label: "Comick" }, { value: "anilist", label: "AniList" }].concat(page.mal, [page.none]), App.settings.catalogComic || "comick"),
            page.choice(qsTr("Novels"), "book-text", "catalogNovel", [{ value: "anilist", label: "AniList" }, { value: "novelupdates", label: "Novel Updates" }].concat(page.mal, [page.none]), App.settings.catalogNovel || "anilist"),
            page.choice(qsTr("Anime"), "tv", "catalogAnime", [{ value: "anilist", label: "AniList" }].concat(page.mal), App.settings.catalogAnime || "anilist", { shown: Trackers.malAvailable })] },
        { label: qsTr("Tracking"), rows: Trackers.services.map(page.tracker).concat([
            { kind: "toggle", label: qsTr("Bring progress back"), icon: "cloud", sub: qsTr("What you read or watched elsewhere"),
              shown: Trackers.anyConnected && App.settings.trackerUpdates !== "none", on: App.settings.trackerPull === true,
              set: (v) => { App.setSetting("trackerPull", v); if (v) Trackers.pull() } }]) },
        { label: qsTr("Songs you play"), shown: App.settings.musicSection === true, rows: Scrobbler.services.map(page.player) },
        { label: qsTr("Bring your library"), rows: [
            { kind: "page", label: "AniList", icon: "brand-anilist", tint: page.looks.anilist[1], busy: page.importing === "anilist", run: () => page.pane.openPage(anilistPage) },
            { kind: "action", label: "Comick", icon: "book-open", tint: page.looks.comick[1], shown: Trackers.comickAvailable, off: !Trackers.comick.name || page.importing !== "", busy: page.importing === "comick",
              run: () => page.bring("comick", Importer.importComick()) },
            { kind: "action", label: "MangaBaka", icon: "book-open", tint: page.looks.mangabaka[1], off: !Trackers.account("mangabaka").name || page.importing !== "", busy: page.importing === "mangabaka",
              run: () => page.bring("mangabaka", Importer.importMangaBaka()) },
            { kind: "page", label: qsTr("Waiting to be found"), icon: "search", shown: Importer.unmatched.length > 0, value: String(Importer.unmatched.length), run: () => page.pane.openPage(waitingPage) }] }
    ]

    Component {
        id: passwordPage
        TvPage {
            id: entry
            form: true
            property string service
            property string label
            property string user
            property string password
            property string problem
            groups: [{ rows: [
                { kind: "text", label: entry.service === "kitsu" ? qsTr("Email") : qsTr("User name"), icon: "user", value: entry.user, hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => entry.user = t.trim() },
                { kind: "text", label: qsTr("Password"), icon: "key", secret: true, value: entry.password, error: entry.problem, sub: qsTr("Goes only to %1").arg(entry.label), set: (t) => { entry.password = t; entry.problem = "" } },
                { kind: "action", label: qsTr("Sign in"), icon: "check", off: !entry.user || !entry.password, busy: page.joining === entry.service,
                  run: () => page.track(entry.service, Trackers.passwordSignIn(entry.service, entry.user, entry.password), entry.label, () => entry.pane.closePage(1), (e) => entry.problem = e) }] }]
        }
    }
    Component {
        id: tokenPage
        TvPage {
            id: entry
            form: true
            property string service
            property string label
            property string token
            property string problem
            groups: [{ rows: [
                { kind: "page", label: qsTr("Get a token with your phone"), icon: "smartphone", run: () => entry.pane.link(entry.label, Trackers.tokenPage(entry.service)) },
                { kind: "text", label: qsTr("Token"), icon: "key", secret: true, value: entry.token, error: entry.problem, maximum: 4000, set: (t) => { entry.token = t.trim(); entry.problem = "" } },
                { kind: "action", label: qsTr("Use token"), icon: "check", off: !entry.token, busy: page.joining === entry.service,
                  run: () => page.track(entry.service, Trackers.useToken(entry.service, entry.token), entry.label, () => entry.pane.closePage(1), (e) => entry.problem = e) }] }]
        }
    }
    Component {
        id: anilistPage
        TvPage {
            id: entry
            title: "AniList"
            form: true
            property string user
            groups: [{ rows: [
                { kind: "text", label: qsTr("User name"), icon: "user", value: entry.user, hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => entry.user = t.trim() },
                { kind: "action", label: qsTr("Import"), icon: "download", off: !entry.user || page.importing !== "", busy: page.importing === "anilist",
                  run: () => page.bring("anilist", Importer.importAniList(entry.user)) }] }]
        }
    }
    // Titles from an import that no source had yet.
    Component {
        id: waitingPage
        TvPage {
            id: waiting
            title: qsTr("Waiting to be found")
            empty: qsTr("Nothing is waiting")
            property var task: null
            // A big import leaves thousands: fifty at a time.
            property int most: 50
            function find() {
                if (task) { task.cancel(); return }
                task = Importer.matchAll()
                task.finished.connect((r) => { waiting.task = null; Router.toast(r.matched > 0 ? qsTr("Found ") + r.matched : qsTr("None found yet"), r.matched > 0 ? "success" : "info") })
                task.failed.connect((e) => { waiting.task = null; if (e !== "Cancelled") Router.toast(e, "error") })
            }
            groups: Importer.unmatched.length === 0 ? [] : [
                { rows: [
                    { kind: "action", label: waiting.task ? qsTr("Stop") : qsTr("Find them"), icon: "search", busy: !!waiting.task, run: () => waiting.find() },
                    { kind: "action", label: qsTr("Forget all"), icon: "trash", danger: true, run: () => waiting.confirm(qsTr("Forget these titles?"), "", qsTr("Forget all"), () => Importer.forgetAll(), qsTr("Keep")) }] },
                { rows: Importer.unmatched.slice(0, waiting.most).map(t => ({ kind: "page", label: t.title, icon: t.media === "novel" ? "book-text" : t.media === "anime" ? "tv" : "book-open", value: t.source || "",
                    run: () => waiting.confirm(qsTr("Forget %1?").arg(t.title), "", qsTr("Forget"), () => Importer.forget(t.title), qsTr("Keep")) }))
                    .concat([{ kind: "action", label: qsTr("Show more"), icon: "chevron-down", shown: Importer.unmatched.length > waiting.most, run: () => waiting.most += 50 }]) }]
        }
    }
}
