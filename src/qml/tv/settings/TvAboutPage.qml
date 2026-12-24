import QtQuick
import Scancore

// Settings → About on the TV: the version, updates and help.
TvPage {
    id: page
    readonly property string state: Updater.state
    readonly property bool found: state === "available" || state === "ready"
    readonly property string news: state === "checking" ? qsTr("Checking for updates…")
        : state === "current" ? qsTr("You have the latest version.")
        : state === "available" ? qsTr("Version ") + Updater.version + qsTr(" is available.")
        : state === "downloading" ? qsTr("Downloading ") + Updater.version + " · " + Math.round(Updater.progress * 100) + "%"
        : state === "ready" ? qsTr("Version ") + Updater.version + qsTr(" is ready to install.") : ""
    function update() {
        if (state === "downloading" || state === "checking") return
        if (!found) Updater.check(false)
        else if (!Updater.canInstall) pane.link(qsTr("Update"), Updater.pageUrl)
        else if (state === "ready") Updater.install()
        else Updater.download()
    }
    groups: [
        { rows: [
            { kind: "info", label: "SCANCORE", icon: "info", value: App.version },
            { kind: "action", label: page.state === "ready" ? qsTr("Install update") : page.state === "available" ? qsTr("Update") : qsTr("Check now"), icon: "refresh-cw",
              busy: page.state === "checking" || page.state === "downloading", sub: page.news, error: Updater.error || "", run: () => page.update() },
            page.toggle(qsTr("Check for app updates"), "refresh-cw", "checkAppUpdates", true),
            page.toggle(qsTr("Install updates automatically"), "download", "autoUpdate", true, Updater.canInstall ? "" : qsTr("This copy cannot update itself."))] },
        { label: qsTr("Help and community"), rows: [
            { kind: "page", label: "scancore.onl", icon: "brand-scancore", run: () => page.pane.link("SCANCORE", "https://scancore.onl") },
            { kind: "page", label: qsTr("Discord"), icon: "brand-discord", run: () => page.pane.link(qsTr("Discord"), "https://scancore.onl/discord") },
            { kind: "page", label: qsTr("Report a problem"), icon: "brand-github", run: () => page.pane.link(qsTr("Report a problem"), "https://github.com/medium-gh/scancore/issues/new/choose") },
            { kind: "page", label: qsTr("Crash reports and diagnostics"), icon: "file-text", run: () => page.pane.openPage(reportsPage) },
            { kind: "action", label: qsTr("Welcome tour"), icon: "sparkles", run: () => Router.shell.showWelcome() },
            { kind: "page", label: qsTr("Licences"), icon: "file-text", run: () => page.pane.openPage(licencesPage) },
            // TMDB's terms: credited in the app's credits.
            { kind: "info", label: qsTr("Show and film data"), icon: "tv", sub: qsTr("This product uses the TMDB API but is not endorsed or certified by TMDB.") }] }
    ]
    Component { id: wordsPage; TvPage {} }
    Component {
        id: reportsPage
        TvPage {
            id: inner
            title: qsTr("Crash reports and diagnostics")
            property var reports: App.crashReports()
            onOpened: reports = App.crashReports()
            function when(r) { return new Date(r.when * 1000).toLocaleString(Router.locale, Locale.ShortFormat) }
            groups: [
                { rows: [{ kind: "page", label: qsTr("Diagnostics"), icon: "gauge", run: () => inner.pane.openPage(wordsPage, { title: qsTr("Diagnostics"), text: App.diagnostics() }) }] },
                { label: qsTr("Crash reports"), rows: inner.reports.map(r => ({ kind: "page", label: inner.when(r), sub: r.summary || "", icon: "file-text",
                    run: () => inner.pane.openPage(reportPage, { file: r.file, title: inner.when(r), text: App.crashReport(r.file) }) })) }]
        }
    }
    Component {
        id: reportPage
        TvPage {
            id: report
            property string file
            groups: [{ rows: [{ kind: "action", label: qsTr("Remove"), icon: "trash", danger: true, run: () => { App.removeCrashReport(report.file); report.pane.closePage(1) } }] }]
        }
    }
    Component {
        id: licencesPage
        TvPage {
            id: inner
            title: qsTr("Licences")
            readonly property var items: App.licences()
            groups: [{ rows: inner.items.map(l => ({ kind: "page", label: l.name, value: l.licence || "",
                run: () => inner.pane.openPage(wordsPage, { title: l.name, text: App.licenceText(l.file) }) })) }]
        }
    }
}
