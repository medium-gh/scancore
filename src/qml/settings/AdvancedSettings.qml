import QtQuick
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Advanced")
    iconName: "settings"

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
