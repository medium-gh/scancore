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
            wide: Theme.compact
            Segmented {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                fill: Theme.compact
                options: [{ value: 0.92, label: qsTr("Small") }, { value: 1, label: qsTr("Default") },
                          { value: 1.1, label: qsTr("Large") }, { value: 1.2, label: qsTr("Larger") },
                          { value: 1.3, label: qsTr("XL") }]
                value: Theme.textScale
                onPicked: (v) => App.setSetting("textScale", v)
            }
        }
        Rectangle {
            width: parent.width
            height: textPreviewCol.implicitHeight + 20
            color: "transparent"
            Rectangle {
                x: 16
                width: parent.width - 32
                height: 1
                color: Theme.border
            }
            Column {
                id: textPreviewCol
                x: 16
                y: 10
                width: parent.width - 32
                spacing: 4
                Accessible.role: Accessible.StaticText
                Accessible.name: qsTr("Text size preview")
                Text {
                    width: parent.width
                    text: qsTr("The quick brown fox jumps over the lazy dog — Chapter 12 · 24 min read")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    wrapMode: Text.Wrap
                }
                Text {
                    width: parent.width
                    text: qsTr("Preview at %1% scale").arg(Math.round(Theme.textScale * 100))
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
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
            wide: Theme.compact
            Segmented {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                fill: Theme.compact
                options: [{ value: "relaxed", label: qsTr("Relaxed") }, { value: "default", label: qsTr("Default") }, { value: "snappy", label: qsTr("Snappy") }]
                value: App.settings.motionSpeed || "default"
                onPicked: (v) => App.setSetting("motionSpeed", v)
            }
        }
        SettingRow {
            iconName: "layers"
            title: qsTr("Motion intensity")
            description: qsTr("Controls entrance stagger and press feedback depth.")
            enabled: !Motion.reduced
            opacity: enabled ? 1 : 0.45
            wide: Theme.compact
            Segmented {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                fill: Theme.compact
                options: [{ value: "full", label: qsTr("Full") }, { value: "subtle", label: qsTr("Subtle") }, { value: "off", label: qsTr("Off") }]
                value: Motion.motionIntensity
                onPicked: (v) => App.setSetting("motionIntensity", v)
            }
        }
        // Live motion preview card (#45).
        Item {
            id: motionPreview
            property bool toggled: false
            width: parent.width
            height: motionCard.height + 16
            Rectangle {
                id: motionCard
                x: 16
                y: 4
                width: parent.width - 32
                height: motionCol.implicitHeight + 24
                radius: Theme.radiusMd
                color: Theme.surface2
                border.width: 1
                border.color: Theme.border
                Column {
                    id: motionCol
                    x: 14
                    y: 12
                    width: parent.width - 28
                    spacing: 10
                    Row {
                        width: parent.width
                        spacing: 8
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("Live motion preview")
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: qsTr("%1 ms · %2").arg(Motion.ms(240)).arg(Motion.motionIntensity)
                            color: Theme.textMuted
                            font.family: Theme.fontMono
                            font.pixelSize: Theme.textXs
                        }
                    }
                    Row {
                        width: parent.width
                        spacing: 12
                        Rectangle {
                            id: track
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(96, parent.width - previewBtn.width - 12)
                            height: 28
                            radius: 14
                            color: Theme.surface3
                            Rectangle {
                                y: 4
                                x: motionPreview.toggled ? Math.max(4, track.width - width - 4) : 4
                                width: 44
                                height: 20
                                radius: 10
                                color: Theme.accent
                                Behavior on x {
                                    NumberAnimation {
                                        duration: Motion.ms(320)
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }
                        }
                        ScButton {
                            id: previewBtn
                            anchors.verticalCenter: parent.verticalCenter
                            compact: true
                            variant: "tonal"
                            text: qsTr("Test motion")
                            scale: Motion.pulseScale(pressed)
                            Behavior on scale { NumberAnimation { duration: Motion.ms(120) } }
                            onClicked: motionPreview.toggled = !motionPreview.toggled
                        }
                    }
                }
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
            iconName: "pencil"
            title: qsTr("Highlight text while reading aloud")
            Toggle { checked: App.settings.ttsHighlight !== false; onToggled: App.setSetting("ttsHighlight", checked) }
        }
    }

    SettingsGroup {
        title: qsTr("Reset")
        SettingRow {
            iconName: "rotate-ccw"
            title: qsTr("Reset accessibility defaults")
            description: qsTr("Restores text size, font, motion and e-ink preferences.")
            ScButton {
                text: qsTr("Reset")
                variant: "ghost"
                onClicked: resetAccessibilityDialog.open()
            }
        }
    }

    ConfirmDialog {
        id: resetAccessibilityDialog
        heading: qsTr("Reset accessibility defaults?")
        message: qsTr("Text size, interface font, motion settings and e-ink mode will return to their default values.")
        confirmText: qsTr("Reset")
        destructive: true
        onConfirmed: {
            App.setSetting("textScale", 1)
            App.setSetting("uiFont", "")
            App.setSetting("reducedMotion", false)
            App.setSetting("motionSpeed", "default")
            App.setSetting("motionIntensity", "full")
            App.setSetting("eink", false)
            App.setSetting("einkFlash", true)
            Router.toast(qsTr("Accessibility defaults restored"), "success")
        }
    }
}
