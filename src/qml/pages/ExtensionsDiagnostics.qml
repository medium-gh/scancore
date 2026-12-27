import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Extensions → Diagnostics: for when an extension misbehaves. How the
// sources used lately have done (SourceHealth.qml), whether the
// runtime is there and answers, a test of one source step by step, the
// sites each extension contacted this session, and the end of the host's
// log, with Copy report for an issue.
Item {
    id: page

    property var task: Extensions.diagnostics()
    readonly property var report: task && task.ok ? task.result : ({})
    readonly property var installedList: { App.dependOn(Extensions.revision); return Extensions.installed("") }
    // Every extension source with titles to browse, for the test (music
    // sources have songs).
    readonly property var sourceOptions: {
        const out = []
        for (const ext of installedList)
            for (const s of (ext.media === "music" ? [] : (ext.sources || [])))
                out.push({ value: s.key, label: s.name + (s.languageName ? " · " + s.languageName : ""), kind: ext.kind })
        return out
    }
    // Extensions by package, for names in the network list.
    readonly property var byPackage: {
        const out = {}
        for (const ext of installedList) out[ext.pkg] = ext
        return out
    }
    readonly property var networkRows: {
        const use = report.networkUse || {}
        return Object.keys(use).map(pkg => ({
            pkg: pkg,
            name: (byPackage[pkg] || {}).name || pkg,
            hosts: Array.from(use[pkg]).sort((a, b) => b.requests - a.requests)
        })).sort((a, b) => a.name.localeCompare(b.name))
    }

    // The source test.
    property string testKey: sourceOptions.length ? sourceOptions[0].value : ""
    property var testTask: null
    readonly property bool testing: !!testTask && testTask.loading
    readonly property var testSteps: testTask ? Array.from((testTask.ok ? testTask.result : testTask.partial) || []) : []
    onTestKeyChanged: stopTest()
    Component.onDestruction: stopTest()
    function stopTest() {
        if (testing) testTask.cancel()
        testTask = null
    }
    function runTest() { if (testKey) testTask = Extensions.testSource(testKey) }
    Connections {
        target: page.testTask
        function onFinished() { page.task = Extensions.diagnostics() }
    }

    function reportText() {
        const r = report
        const lines = ["SCANCORE " + App.version, (r.system || "") + " · Qt " + (r.qt || ""),
                       "Extensions runtime: " + (r.runtimeInstalled ? "installed" : r.runtimeAvailable ? "not installed" : "not available here")
                       + " · host " + (r.host ? r.host.version : "?") + " (app wants " + (r.hostVersion || "?") + ")"]
        if (r.hostError) lines.push("Host error: " + r.hostError)
        if (r.host) lines.push("Extension libraries: " + Array.from(r.host.libs || []).join(", ") + " · anime: " + Array.from(r.host.animeLibs || []).join(", "))
        lines.push("Installed: " + installedList.map(e => e.name + " " + (e.version || "")).join(", "))
        if (testSteps.length) lines.push("Test of " + testKey + ": " + testSteps.map(s => s.step + " " + s.state + (s.count !== undefined ? " (" + s.count + ")" : "")
                                          + (s.ms !== undefined ? " " + s.ms + " ms" : "") + (s.error ? ": " + s.error : "")).join("; "))
        for (const s of Extensions.sourceHealth())
            lines.push(s.name + ": " + s.state + ", " + s.worked + " of " + s.recent.length + (s.state !== "good" && s.error ? " · " + s.step + ": " + s.error : ""))
        lines.push("Database " + (r.database || "?") + " · schema " + (r.schema || "?"))
        lines.push("Cache writable " + !!r.cacheWritable + " · free MiB " + (r.cacheFreeMiB ?? "?"))
        for (const row of networkRows) lines.push(row.name + ": " + row.hosts.map(h => h.host + " ×" + h.requests).join(", "))
        if (r.log) lines.push("", "Host log (end):", r.log)
        return App.sanitizeDiagnostics(lines.join("\n"))
    }

    function age(ms) { return ms > 0 ? Router.ago(Math.round(ms / 1000)) : "" }

    CrashReportsDialog { id: reportPreview }
    SmoothFlickable {
        anchors.fill: parent
        contentHeight: column.height + 60
        Column {
            id: column
            width: parent.width
            spacing: Theme.sectionGap * 0.6

            PageHeader {
                title: qsTr("Diagnostics")
                showBack: true
                ScButton {
                    text: qsTr("Preview report")
                    iconName: "copy"
                    enabled: page.task && page.task.done
                    onClicked: {
                        reportPreview.file = ""
                        reportPreview.diagnosticsPreview = page.reportText()
                        reportPreview.open()
                    }
                }
                ScButton {
                    text: qsTr("Refresh")
                    iconName: "refresh-cw"
                    variant: "ghost"
                    onClicked: page.task = Extensions.diagnostics()
                }
            }

            SourceHealth {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
            }

            SettingsGroup {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                title: qsTr("Runtime")
                SettingRow {
                    iconName: "package"
                    title: page.report.runtimeInstalled === undefined ? qsTr("Runtime") : page.report.runtimeInstalled ? qsTr("Extensions runtime installed")
                        : page.report.runtimeAvailable ? qsTr("Extensions runtime not installed") : qsTr("No runtime for this system")
                    description: page.task && page.task.loading ? qsTr("Checking…")
                        : page.report.hostError ? page.report.hostError
                        : page.report.host ? qsTr("Host %1 answered in %2 ms").arg(page.report.host.version).arg(page.report.hostAnswerMs)
                        : ""
                    Spinner { visible: page.task ? page.task.loading : false }
                }
                SettingRow {
                    visible: !!page.report.host
                    iconName: "layers"
                    title: qsTr("Extension libraries it takes")
                    description: page.report.host ? qsTr("Comics %1 · Shows %2").arg(Array.from(page.report.host.libs || []).join(", "))
                                                        .arg(Array.from(page.report.host.animeLibs || []).join(", ")) : ""
                }
                SettingRow {
                    iconName: "monitor"
                    title: qsTr("This device")
                    description: (page.report.system ? page.report.system + " · " : "") + "SCANCORE " + App.version
                }
                SettingRow {
                    visible: !!page.report.database
                    iconName: "database"
                    title: qsTr("Library database")
                    description: page.report.database === "ok" ? qsTr("Integrity check passed · schema %1").arg(page.report.schema)
                        : qsTr("Integrity check failed. Restore a known good backup from Storage settings.")
                }
                SettingRow {
                    visible: !!page.report.database
                    iconName: "hard-drive"
                    title: qsTr("Cache storage")
                    description: !page.report.cacheWritable ? qsTr("The cache folder is unavailable. Check storage permissions and free space.")
                        : page.report.cacheFreeMiB !== undefined ? qsTr("%1 MiB available").arg(page.report.cacheFreeMiB) : qsTr("Writable")
                }
            }

            SettingsGroup {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                visible: page.sourceOptions.length > 0
                title: qsTr("Test a source")
                SettingRow {
                    iconName: "gauge"
                    title: qsTr("Source")
                    description: page.testTask && page.testTask.error || ""
                    Row {
                        spacing: 8
                        Select {
                            model: page.sourceOptions
                            value: page.testKey
                            onPicked: (v) => page.testKey = v
                        }
                        ScButton {
                            text: page.testing ? qsTranslate("ExtensionsPage", "Stop") : qsTr("Test")
                            onClicked: page.testing ? page.stopTest() : page.runTest()
                        }
                    }
                }
                Repeater {
                    model: page.testSteps.length
                    SettingRow {
                        id: step
                        required property int index
                        readonly property var info: page.testSteps[index] || ({})
                        readonly property bool bad: info.state === "failed" || info.state === "none"
                        iconName: info.state === "ok" ? "circle-check" : bad ? "circle-alert" : "circle"
                        iconTint: bad ? Theme.danger : info.state === "ok" ? Theme.text : Theme.textFaint
                        title: Router.testStep(info.step)
                        description: info.error || ""
                        Row {
                            spacing: 10
                            ScButton {
                                visible: !!step.info.verifyUrl
                                variant: "ghost"
                                iconName: "shield-check"
                                text: qsTranslate("SourcesSettings", "Open")
                                onClicked: Router.openSiteCheck(step.info.verifyUrl)
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                text: Router.testOutcome(step.info)
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                font.features: { "tnum": 1 }
                            }
                            Spinner { visible: step.info.state === "busy" }
                        }
                    }
                }
            }

            SettingsGroup {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                activeFocusOnTab: App.tv
                title: qsTr("Sites the extensions contacted")
                note: qsTr("This session only.")
                SettingRow {
                    visible: page.networkRows.length === 0
                    iconName: "globe"
                    title: qsTr("Nothing yet")
                    description: qsTr("Browse or read with an extension and come back.")
                }
                Repeater {
                    // One row per extension that went online (a handful).
                    model: page.networkRows
                    SettingRow {
                        required property var modelData
                        iconName: "globe"
                        title: modelData.name
                        description: modelData.hosts.map(h => qsTr("%1 · %2 requests, %3").arg(h.host).arg(h.requests).arg(page.age(h.last))).join("\n")
                    }
                }
            }

            SettingsGroup {
                x: Theme.gutter
                width: parent.width - 2 * Theme.gutter
                visible: (page.report.log || "").length > 0
                activeFocusOnTab: App.tv
                title: qsTr("Host log")
                note: qsTr("The end of extensions/host.log.")
                Text {
                    x: 16
                    width: parent.width - 32
                    topPadding: 12
                    bottomPadding: 12
                    text: page.report.log || ""
                    color: Theme.textMuted
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.textXs
                    wrapMode: Text.WrapAnywhere
                    textFormat: Text.PlainText
                }
            }
        }
    }
}
