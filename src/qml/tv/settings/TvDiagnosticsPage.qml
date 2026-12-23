import QtQuick
import Scancore

// Diagnostics on the TV, for when an extension misbehaves: the runtime, a
// timed test of one source, the sites contacted and the log's end.
TvPage {
    id: page
    title: qsTr("Diagnostics")
    property var task: Extensions.diagnostics()
    readonly property var report: task && task.ok ? task.result : ({})
    readonly property var installed: { App.dependOn(Extensions.revision); return Extensions.installed("") }
    readonly property var options: {
        const out = []
        for (const x of installed) for (const s of x.media === "music" ? [] : x.sources || []) out.push({ value: s.key, label: s.name + (s.languageName ? " · " + s.languageName : ""), kind: x.kind })
        return out
    }
    readonly property var contacted: {
        const use = report.networkUse || {}, names = {}
        for (const x of installed) names[x.pkg] = x.name
        return Object.keys(use).map(p => ({ name: names[p] || p, hosts: Array.from(use[p]).sort((a, b) => b.requests - a.requests) })).sort((a, b) => a.name.localeCompare(b.name))
    }
    property string tested: options.length ? options[0].value : ""
    property var test: null
    property string outcome
    property bool failed: false
    function stopTest() { if (test && test.loading) test.cancel(); test = null; outcome = "" }
    function runTest() {
        const o = options.find(x => x.value === tested)
        if (!o) return
        const service = o.kind === "aniyomi" || o.kind === "cloudstream" ? Anime : o.kind === "lnreader" ? Novels : Comics
        const from = Date.now(), took = () => ((Date.now() - from) / 1000).toFixed(1)
        // A cache hit is not evidence that the source is reachable.
        const t = service.browse(tested, "popular", 1, "", [], true)
        test = t
        outcome = ""
        t.finished.connect((r) => { if (page.test !== t) return; page.failed = false; page.outcome = qsTr("Answered in %1 s with %2 titles.").arg(took()).arg((r.items || []).length); page.task = Extensions.diagnostics() })
        t.failed.connect((e) => { if (page.test !== t || t.status === 499) return; page.failed = true; page.outcome = qsTr("Failed after %1 s: %2").arg(took()).arg(e); page.task = Extensions.diagnostics() })
    }
    Component.onDestruction: stopTest()
    text: report.log || ""
    groups: [
        { rows: [
            { kind: "action", label: qsTr("Extensions runtime"), icon: "refresh-cw", busy: !!page.task && page.task.loading, run: () => page.task = Extensions.diagnostics(), error: page.report.hostError || "",
              value: !page.task || page.task.loading ? "" : page.report.runtimeInstalled ? qsTr("Installed") : page.report.runtimeAvailable ? qsTr("Not installed") : qsTr("Not for this system"),
              sub: page.report.host ? qsTr("Host %1 answered in %2 ms").arg(page.report.host.version).arg(page.report.hostAnswerMs) : "" },
            { kind: "info", label: qsTr("Database"), icon: "database", shown: !!page.report.database, value: page.report.database === "ok" ? qsTr("OK") : page.report.database || "" },
            { kind: "info", label: qsTr("Free space"), icon: "hard-drive", shown: page.report.cacheFreeMiB !== undefined, value: qsTr("%1 MiB").arg(page.report.cacheFreeMiB || 0) },
            { kind: "info", label: qsTr("System"), icon: "info", shown: !!page.report.system, value: page.report.system || "" }] },
        { label: qsTr("Test a source"), shown: page.options.length > 0, rows: [
            { kind: "choice", label: qsTr("Source"), icon: "globe", options: page.options, at: page.tested, set: (v) => { page.stopTest(); page.tested = v } },
            { kind: "action", label: qsTr("Test"), icon: "gauge", busy: !!page.test && page.test.loading, sub: page.failed ? "" : page.outcome, error: page.failed ? page.outcome : "", run: () => { if (!page.test || !page.test.loading) page.runTest() } }] },
        { label: qsTr("Sites contacted"), rows: page.contacted.map(c => ({ kind: "page", label: c.name, icon: "globe", sub: c.hosts.map(h => h.host).join(", "), value: String(c.hosts.reduce((n, h) => n + h.requests, 0)),
            run: () => page.pane.ask({ title: c.name, text: c.hosts.map(h => h.host + "  ·  " + h.requests + (h.last > 0 ? "  ·  " + App.relativeTime(Math.round(h.last / 1000)) : "")).join("\n") }) })) }
    ]
}
