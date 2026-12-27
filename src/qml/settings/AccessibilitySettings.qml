import QtQuick
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Accessibility")
    iconName: "hand"

    SettingsGroup {
        title: qsTr("Text and legibility")
        SettingRow {
            iconName: "type"
            title: qsTr("Text size")
            Segmented {
                options: [{ value: 0.92, label: qsTr("Small") }, { value: 1, label: qsTr("Default") },
                          { value: 1.1, label: qsTr("Large") }, { value: 1.2, label: qsTr("Larger") }]
                value: Theme.textScale
                onPicked: (v) => App.setSetting("textScale", v)
            }
        }
        SettingRow {
            iconName: "type"
            title: qsTr("Interface font")
            Select {
                readonly property var own: ["DM Sans", "Space Grotesk", App.bundledFont("Literata"), App.bundledFont("Selawik")]
                model: [{ value: "", label: qsTr("Default") }]
                    .concat(own.map(f => ({ value: f, label: f, font: f })))
                    .concat(Qt.fontFamilies().filter(f => own.indexOf(f) < 0 && !f.startsWith(".") && !f.startsWith("@"))
                    .map(f => ({ value: f, label: f, font: f })))
                value: Theme.uiFont
                onPicked: (v) => App.setSetting("uiFont", v)
            }
        }
    }

    SettingsGroup {
        title: qsTr("Motion and display")
        SettingRow {
            iconName: "sparkles"
            title: qsTr("Reduce motion")
            description: qsTr("Minimizes transitions, stagger and parallax.")
            Toggle { checked: App.settings.reducedMotion === true; onToggled: App.setSetting("reducedMotion", checked) }
        }
        SettingRow {
            iconName: "gauge"
            title: qsTr("Animation speed")
            enabled: !Motion.reduced
            opacity: enabled ? 1 : 0.45
            Segmented {
                options: [{ value: "relaxed", label: qsTr("Relaxed") }, { value: "default", label: qsTr("Default") }, { value: "snappy", label: qsTr("Snappy") }]
                value: App.settings.motionSpeed || "default"
                onPicked: (v) => App.setSetting("motionSpeed", v)
            }
        }
        SettingRow {
            iconName: "book-open"
            title: qsTr("E-ink screen")
            description: qsTr("High-contrast flat UI tuned for e-paper devices.")
            Toggle {
                checked: App.settings.eink === true
                onToggled: {
                    App.setSetting("eink", checked)
                    if (checked) App.setSetting("readerMode", "paged")
                }
            }
        }
        SettingRow {
            visible: App.settings.eink === true
            iconName: "square"
            title: qsTr("Flash on page turns")
            description: qsTr("Clears ghosting")
            Toggle { checked: App.settings.einkFlash !== false; onToggled: App.setSetting("einkFlash", checked) }
        }
        SettingRow {
            visible: App.platform === "android"
            iconName: "gauge"
            title: qsTr("Highest refresh rate")
            description: qsTr("Uses a little more battery")
            Toggle { checked: App.settings.highRefresh !== false; onToggled: App.setSetting("highRefresh", checked) }
        }
    }

    SettingsGroup {
        title: qsTr("Reading aids")
        SettingRow {
            iconName: "sun"
            title: qsTr("Keep screen awake while reading")
            Toggle { checked: App.settings.readerKeepAwake !== false; onToggled: App.setSetting("readerKeepAwake", checked) }
        }
        SettingRow {
            iconName: "volume-2"
            title: qsTr("Turn comic pages with volume keys")
            Toggle { checked: App.settings.readerVolumeKeys === true; onToggled: App.setSetting("readerVolumeKeys", checked) }
        }
        SettingRow {
            iconName: "volume-2"
            title: qsTr("Turn novel pages with volume keys")
            Toggle { checked: App.settings.novelVolumeKeys === true; onToggled: App.setSetting("novelVolumeKeys", checked) }
        }
        SettingRow {
            iconName: "highlighter"
            title: qsTr("Highlight text while reading aloud")
            Toggle { checked: App.settings.ttsHighlight !== false; onToggled: App.setSetting("ttsHighlight", checked) }
        }
    }
}
