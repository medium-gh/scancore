import QtQuick
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Advanced")
    iconName: "settings"

    property bool measuringFrames: false
    property bool benchmarkRunning: false
    property int benchmarkRemaining: 0
    property string frameStatsText: ""
    Timer {
        id: benchmarkTimer
        interval: 1000
        repeat: true
        onTriggered: {
            pane.benchmarkRemaining = Math.max(0, pane.benchmarkRemaining - 1)
            if (pane.benchmarkRemaining <= 0) {
                stop()
                pane.benchmarkRunning = false
                pane.frameStatsText = pane.formatFrameStats(App.stopFrameTimes())
                Router.toast(qsTr("5-second benchmark complete"), "success")
            }
        }
    }
    function formatFrameStats(data) {
        const intervals = data && data.intervals ? data.intervals : []
        const renders = data && data.renders ? data.renders : []
        if (!intervals.length) return qsTr("No frames captured. Scroll around a bit before stopping.")
        const sorted = intervals.slice().sort((a, b) => a - b)
        const avg = intervals.reduce((s, v) => s + v, 0) / intervals.length
        const fps = avg > 0 ? Math.round(1000 / avg) : 0
        const p95 = sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * 0.95))]
        const worst = sorted[sorted.length - 1]
        const slow = intervals.filter(v => v > 16.7).length
        let out = qsTr("%1 frames · ~%2 fps · avg %3 ms · p95 %4 ms · worst %5 ms · %6 slow")
            .arg(intervals.length).arg(fps).arg(avg.toFixed(1)).arg(p95.toFixed(1)).arg(worst.toFixed(1)).arg(slow)
        if (renders.length) {
            const rAvg = renders.reduce((s, v) => s + v, 0) / renders.length
            const rWorst = renders.reduce((m, v) => Math.max(m, v), 0)
            out += qsTr(" (render avg %1 ms, worst %2 ms)").arg(rAvg.toFixed(1)).arg(rWorst.toFixed(1))
        }
        return out
    }

    SettingsGroup {
        title: qsTr("Cache and preloading")
        SettingRow {
            iconName: "layers"
            title: qsTr("Image cache")
            Row {
                spacing: 8
                Select {
                    model: [{ value: 256, label: qsTr("256 MB") }, { value: 512, label: qsTr("512 MB") }, { value: 1024, label: qsTr("1 GB") },
                            { value: 2048, label: qsTr("2 GB") }, { value: 4096, label: qsTr("4 GB") }]
                    value: App.settings.imageCacheMB || 512
                    onPicked: (v) => App.setSetting("imageCacheMB", v)
                }
                ScButton {
                    text: qsTr("Clear")
                    onClicked: {
                        App.clearCache()
                        Router.toast(qsTr("Cache cleared"), "success")
                    }
                }
            }
        }
        SettingRow {
            iconName: "book-open"
            title: qsTr("Comic page preloading")
            Segmented {
                options: [{ value: "low", label: qsTr("Low") }, { value: "balanced", label: qsTr("Balanced") },
                          { value: "high", label: qsTr("High") }]
                value: App.settings.readerPreload || "balanced"
                onPicked: (v) => App.setSetting("readerPreload", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Video decoding and streams")
        SettingRow {
            visible: App.platform === "android"
            iconName: "gauge"
            title: qsTr("Video decoding")
            description: qsTr("From the next video")
            Select {
                model: [{ value: "copy", label: qsTr("Hardware (steady)") }, { value: "direct", label: qsTr("Hardware, direct") },
                        { value: "off", label: qsTr("Software") }]
                value: App.settings.playerHwdec || "copy"
                onPicked: (v) => App.setSetting("playerHwdec", v)
            }
        }
        SettingRow {
            iconName: "sparkles"
            title: qsTr("Sharpen (Anime4K)")
            Segmented {
                options: [{ value: "off", label: qsTr("Off") }, { value: "fast", label: qsTr("Fast") }]
                    .concat(App.mobile ? [] : [{ value: "hq", label: qsTr("Best") }])
                value: App.mobile && App.settings.animeSharpen === "hq" ? "fast" : App.settings.animeSharpen || "off"
                onPicked: (v) => App.setSetting("animeSharpen", v)
            }
        }
        SettingRow {
            iconName: "clock"
            title: qsTr("Wait for more servers")
            Segmented {
                options: [{ value: 2, label: "2 s" }, { value: 4, label: "4 s" }, { value: 10, label: "10 s" }, { value: 30, label: "30 s" }]
                value: VideoPrefs.waitSeconds
                onPicked: (v) => App.setSetting("streamWait", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("System")
        SettingRow {
            visible: !App.mobile
            iconName: "monitor"
            title: qsTr("Keep running in tray when closed")
            Toggle { checked: App.settings.closeToTray === true; onToggled: App.setSetting("closeToTray", checked) }
        }
        SettingRow {
            visible: !App.mobile
            iconName: "hard-drive"
            title: qsTr("App data")
            description: App.dataFolder
            ScButton {
                text: qsTr("Open folder")
                iconName: "folder-open"
                onClicked: App.openFolder(App.dataFolder)
            }
        }
        SettingRow {
            visible: !App.mobile
            iconName: "download"
            title: qsTr("Downloads folder")
            description: Downloads.folder()
            ScButton {
                text: qsTr("Open folder")
                iconName: "folder-open"
                onClicked: App.openFolder(Downloads.folder())
            }
        }
        SettingRow {
            iconName: "info"
            title: qsTr("App version")
            description: App.version
        }
        SettingRow {
            iconName: "globe"
            title: qsTr("Source list version")
            description: String(App.manifestVersion)
        }
    }

    SettingsGroup {
        title: qsTr("Diagnostics")
        SettingRow {
            iconName: "wrench"
            title: qsTr("Extension diagnostics")
            description: qsTr("Inspect source health, network checks and logs.")
            clickable: true
            onClicked: Router.openExtensionsDiagnostics()
        }
        SettingRow {
            iconName: "activity"
            title: qsTr("Crash reports")
            description: qsTr("View, copy or share saved crash reports.")
            clickable: true
            onClicked: {
                crashReports.file = ""
                crashReports.open()
            }
        }
        SettingRow {
            visible: App.platform === "android"
            iconName: App.batteryRestricted ? "battery-warning" : "check"
            title: App.batteryRestricted ? qsTr("Battery optimization is on")
                                         : qsTr("Battery optimization is unrestricted")
            description: App.batteryRestricted
                ? qsTr("Android may pause background downloads and update checks.")
                : qsTr("Background downloads, update checks and reading aloud can keep running.")
            ScButton {
                visible: App.batteryRestricted
                text: qsTr("Allow")
                onClicked: App.askBatteryUnrestricted()
            }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Measure frame times")
            description: pane.measuringFrames
                ? qsTr("Recording… interact with the app, then tap Stop.")
                : (pane.frameStatsText || qsTr("Records frame intervals and render times until stopped."))
            ScButton {
                text: pane.measuringFrames ? qsTr("Stop") : qsTr("Start")
                variant: pane.measuringFrames ? "primary" : "ghost"
                enabled: !pane.benchmarkRunning || pane.measuringFrames
                onClicked: {
                    if (!pane.measuringFrames) {
                        pane.frameStatsText = ""
                        pane.measuringFrames = true
                        App.startFrameTimes()
                        Router.toast(qsTr("Frame-time recording started"))
                    } else {
                        pane.measuringFrames = false
                        pane.frameStatsText = pane.formatFrameStats(App.stopFrameTimes())
                    }
                }
            }
        }
        SettingRow {
            iconName: "copy"
            title: qsTr("Copy sanitized diagnostics")
            description: qsTr("Copies system and app diagnostics with personal paths removed.")
            ScButton {
                text: qsTr("Copy")
                variant: "ghost"
                onClicked: {
                    App.copy(App.sanitizeDiagnostics(App.diagnostics()))
                    Router.toast(qsTr("Diagnostics copied"), "success")
                }
            }
        }
        SettingRow {
            iconName: "clock"
            title: qsTr("5-second frame benchmark")
            description: pane.benchmarkRunning
                ? qsTr("Benchmarking… %1 s left. Scroll or switch tabs.").arg(pane.benchmarkRemaining)
                : qsTr("Captures 5 seconds of frame intervals automatically.")
            ScButton {
                text: pane.benchmarkRunning ? qsTr("%1 s…").arg(pane.benchmarkRemaining) : qsTr("Run 5s test")
                variant: pane.benchmarkRunning ? "primary" : "tonal"
                compact: true
                enabled: !pane.measuringFrames || pane.benchmarkRunning
                onClicked: {
                    if (pane.benchmarkRunning) {
                        benchmarkTimer.stop()
                        pane.benchmarkRunning = false
                        pane.benchmarkRemaining = 0
                        pane.frameStatsText = pane.formatFrameStats(App.stopFrameTimes())
                        return
                    }
                    pane.frameStatsText = ""
                    pane.benchmarkRemaining = 5
                    pane.benchmarkRunning = true
                    App.startFrameTimes()
                    benchmarkTimer.start()
                    Router.toast(qsTr("5-second benchmark started"))
                }
            }
        }
        // Live offline / battery status chips (#53).
        Item {
            width: parent.width
            height: statusChips.implicitHeight + 16
            Flow {
                id: statusChips
                x: 16
                y: 6
                width: parent.width - 32
                spacing: 8
                readonly property bool isOffline: App.offline()
                Rectangle {
                    width: netLabel.implicitWidth + 16
                    height: 24
                    radius: 12
                    color: Theme.alpha(parent.isOffline ? Theme.warning : Theme.success, 0.16)
                    Text {
                        id: netLabel
                        anchors.centerIn: parent
                        text: parent.parent.isOffline ? qsTr("Offline") : qsTr("Online")
                        color: parent.parent.isOffline ? Theme.warning : Theme.success
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.DemiBold
                    }
                }
                Chip {
                    visible: App.platform === "android"
                    height: 24
                    iconName: App.batteryRestricted ? "battery-warning" : "check"
                    text: App.batteryRestricted ? qsTr("Battery restricted — tap to allow") : qsTr("Battery unrestricted")
                    onClicked: {
                        if (App.batteryRestricted) App.askBatteryUnrestricted()
                    }
                }
            }
        }
    }

    SettingsGroup {
        title: qsTr("Reset")
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Reset page layouts")
            description: qsTr("Restores default order, visibility and card styles for all pages.")
            ScButton {
                text: qsTr("Reset layouts")
                variant: "ghost"
                onClicked: resetLayoutsDialog.open()
            }
        }
        SettingRow {
            iconName: "palette"
            title: qsTr("Reset visual style defaults")
            description: qsTr("Resets visual style, transitions, Material You and glass parameters.")
            ScButton {
                text: qsTr("Reset style")
                variant: "ghost"
                onClicked: resetStyleDialog.open()
            }
        }
    }

    CrashReportsDialog { id: crashReports }

    ConfirmDialog {
        id: resetLayoutsDialog
        heading: qsTr("Reset page layouts?")
        message: qsTr("This restores default section order, visibility and card styles for Home, Comics, Novels and Shows.")
        confirmText: qsTr("Reset layouts")
        destructive: true
        onConfirmed: {
            Router.arrangedPages.forEach(p => PageLayout.reset(p))
            Router.toast(qsTr("Page layouts reset"), "success")
        }
    }
    ConfirmDialog {
        id: resetStyleDialog
        heading: qsTr("Reset visual style?")
        message: qsTr("This resets visual style, page transitions, Material You and glass sliders back to their defaults.")
        confirmText: qsTr("Reset style")
        destructive: true
        onConfirmed: {
            App.setSetting("visualStyle", "default")
            App.setSetting("transitionStyle", "slide")
            App.setSetting("materialYou", false)
            App.setSetting("glassBlur", 6.0)
            App.setSetting("glassTint", 0.38)
            App.setSetting("glassOpacity", 0.85)
            App.setSetting("glassRim", 0.50)
            Router.toast(qsTr("Visual style defaults restored"), "success")
        }
    }
}
