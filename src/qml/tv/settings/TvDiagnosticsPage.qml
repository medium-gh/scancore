import QtQuick
import Scancore

// Diagnostics on the TV, for when an extension misbehaves: how the sources
// used lately have done, the runtime, a
// test of one source step by step, the sites contacted and the log's end.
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
    readonly property bool testing: !!test && test.loading
    readonly property var steps: test ? Array.from((test.ok ? test.result : test.partial) || []) : []
    function stopTest() { if (testing) test.cancel(); test = null }
    function runTest() { if (tested) test = Extensions.testSource(tested) }
    Connections {
        target: page.test
        function onFinished() { page.task = Extensions.diagnostics() }
    }
    Component.onDestruction: stopTest()
    // The sources used lately, those that fail first (as SourceHealth.qml).
    readonly property var health: { App.dependOn(Extensions.healthRevision); App.dependOn(Extensions.revision); return Extensions.sourceHealth() }
    property int most: 6
    SourceTester { id: tester }
    text: report.log || ""
    groups: [
        { label: qsTranslate("SourceHealth", "Sources"), shown: health.length > 0, rows: health.slice(0, most).map(s => {
            const said = tester.describe(s.key), busy = tester.testing === s.key || tester.repairing === s.key
            const bad = tester.results[s.key] ? !tester.results[s.key].ok : s.state === "failing"
            return { kind: s.media === "music" ? "info" : "action", label: s.name + (s.language ? " · " + s.language : ""), icon: s.state === "good" ? "circle-check" : s.state === "failing" ? "circle-alert" : "triangle-alert", busy: busy,
                     value: s.worked + "/" + s.recent.length, sub: [busy ? said : "", Router.workedText(s)].filter(Boolean).join(" · "),
                     error: busy ? "" : said && !tester.results[s.key].ok ? said : s.state === "failing" ? Router.testStep(s.step) + ": " + s.error : "", run: () => bad ? tester.repair(s.key) : tester.start([s.key]) } })
            .concat([{ kind: "action", label: tester.total > 1 ? qsTranslate("TvExtensionsPage", "Stop") : qsTranslate("SourceHealth", "Test all"), icon: "gauge", value: tester.total > 1 ? tester.done + "/" + tester.total : "",
                       run: () => tester.total > 1 ? tester.stop() : tester.start(page.health.filter(s => s.media !== "music").map(s => s.key)) },
                     { kind: "action", label: qsTranslate("SourceHealth", "Show all %1").arg(health.length), icon: "chevron-down", shown: health.length > most, run: () => page.most = page.health.length }]) },
        { rows: [
            { kind: "action", label: qsTr("Extensions runtime"), icon: "refresh-cw", busy: !!page.task && page.task.loading, run: () => page.task = Extensions.diagnostics(), error: page.report.hostError || "",
              value: !page.task || page.task.loading ? "" : page.report.runtimeInstalled ? qsTr("Installed") : page.report.runtimeAvailable ? qsTr("Not installed") : qsTr("Not for this system"),
              sub: page.report.host ? qsTr("Host %1 answered in %2 ms").arg(page.report.host.version).arg(page.report.hostAnswerMs) : "" },
            { kind: "info", label: qsTr("Database"), icon: "database", shown: !!page.report.database, value: page.report.database === "ok" ? qsTr("OK") : page.report.database || "" },
            { kind: "info", label: qsTr("Free space"), icon: "hard-drive", shown: page.report.cacheFreeMiB !== undefined, value: qsTr("%1 MiB").arg(page.report.cacheFreeMiB || 0) },
            { kind: "info", label: qsTr("System"), icon: "info", shown: !!page.report.system, value: page.report.system || "" }] },
        { label: qsTr("Test a source"), shown: page.options.length > 0, rows: [
            { kind: "choice", label: qsTr("Source"), icon: "globe", options: page.options, at: page.tested, set: (v) => { page.stopTest(); page.tested = v } },
            { kind: "action", label: page.testing ? qsTranslate("TvExtensionsPage", "Stop") : qsTr("Test"), icon: "gauge", error: page.test && page.test.error || "", run: () => page.testing ? page.stopTest() : page.runTest() }]
            .concat(page.steps.map(s => ({ kind: "info", label: Router.testStep(s.step), icon: s.state === "ok" ? "circle-check" : s.state === "failed" || s.state === "none" ? "circle-alert" : "circle",
                                           busy: s.state === "busy", dim: s.state === "left", value: Router.testOutcome(s), error: s.error || "" }))) },
        { label: qsTr("Sites contacted"), rows: page.contacted.map(c => ({ kind: "page", label: c.name, icon: "globe", sub: c.hosts.map(h => h.host).join(", "), value: String(c.hosts.reduce((n, h) => n + h.requests, 0)),
            run: () => page.pane.ask({ title: c.name, text: c.hosts.map(h => h.host + "  ·  " + h.requests + (h.last > 0 ? "  ·  " + Router.ago(Math.round(h.last / 1000)) : "")).join("\n") }) })) }
    ]
}
