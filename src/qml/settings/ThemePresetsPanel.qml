import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Local theme presets panel: saves, applies, deletes, and resets the user's
// visual look settings in App.settings.localPresets (a local JSON string array,
// capped at 32 entries, intentionally excluded from cross-device sync).
SettingsGroup {
    id: panel
    title: qsTr("Saved presets")

    readonly property int maxPresets: 32
    readonly property var presetKeys: ["theme", "accent", "customAccent", "visualStyle", "materialYou",
                                       "glassBlur", "glassTint", "glassOpacity", "glassRim",
                                       "transitionStyle", "roundness", "pageSpacing"]
    readonly property var styleDefaults: ({
        visualStyle: "default",
        materialYou: false,
        glassBlur: 6.0,
        glassTint: 0.38,
        glassOpacity: 0.85,
        glassRim: 0.50,
        transitionStyle: "slide"
    })

    property var presets: parsePresets(App.settings.localPresets)

    Connections {
        target: App
        function onSettingKeysChanged() { panel.presets = panel.parsePresets(App.settings.localPresets) }
    }

    function parsePresets(raw) {
        if (typeof raw !== "string" || raw.length === 0) return []
        try {
            const parsed = JSON.parse(raw)
            if (!Array.isArray(parsed)) return []
            return parsed.filter((p) => p && typeof p.id === "string" && typeof p.name === "string" && p.settings && typeof p.settings === "object")
                         .slice(0, maxPresets)
        } catch (e) {
            return []
        }
    }

    function writePresets(list) {
        const trimmed = list.slice(0, maxPresets)
        App.setSetting("localPresets", JSON.stringify(trimmed))
        presets = trimmed
    }

    function captureCurrent() {
        const s = {}
        for (const k of presetKeys) {
            const v = App.settings[k]
            if (v !== undefined) s[k] = v
        }
        return s
    }

    function savePreset() {
        const name = nameField.text.trim()
        if (name.length === 0) return
        const entry = {
            id: String(Date.now()) + "-" + String(Math.floor(Math.random() * 10000)),
            name: name.slice(0, 40),
            createdAt: new Date().toISOString(),
            settings: captureCurrent()
        }
        const next = [entry].concat(presets).slice(0, maxPresets)
        writePresets(next)
        nameField.text = ""
        Router.toast(qsTr("Saved preset “%1”").arg(entry.name), "info")
    }

    function applyPreset(preset) {
        if (!preset || !preset.settings) return
        for (const k of presetKeys) {
            if (preset.settings[k] !== undefined)
                App.setSetting(k, preset.settings[k])
        }
        Router.toast(qsTr("Applied “%1”").arg(preset.name), "info")
    }

    function deletePreset(id) {
        writePresets(presets.filter((p) => p.id !== id))
    }

    function resetStyleDefaults() {
        for (const k in styleDefaults)
            App.setSetting(k, styleDefaults[k])
        Router.toast(qsTr("Style settings reset to defaults"), "info")
    }

    function summaryText(preset) {
        const s = preset.settings || {}
        const parts = []
        if (s.visualStyle && s.visualStyle !== "default") parts.push(s.visualStyle)
        if (s.theme) parts.push(s.theme)
        if (s.transitionStyle && s.transitionStyle !== "slide") parts.push(s.transitionStyle)
        const d = preset.createdAt ? String(preset.createdAt).slice(0, 10) : ""
        if (d) parts.push(d)
        return parts.join(" · ")
    }

    SettingRow {
        iconName: "bookmark"
        title: qsTr("Save current look")
        description: qsTr("Stored locally on this device (up to %1 presets)").arg(panel.maxPresets)
        Row {
            spacing: 8
            TextField {
                id: nameField
                width: Theme.compact ? Math.max(120, panel.width - 150) : 180
                height: 36
                maximumLength: 40
                placeholderText: qsTr("Preset name")
                placeholderTextColor: Theme.textFaint
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                leftPadding: 12
                selectByMouse: true
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: Theme.surface2
                    border.width: 1
                    border.color: nameField.activeFocus ? Theme.accent : Theme.border
                }
                onAccepted: panel.savePreset()
            }
            ScButton {
                text: qsTr("Save")
                compact: true
                enabled: nameField.text.trim().length > 0
                onClicked: panel.savePreset()
            }
        }
    }

    Repeater {
        model: panel.presets
        SettingRow {
            required property var modelData
            iconName: "palette"
            title: modelData.name
            description: panel.summaryText(modelData)
            Row {
                spacing: 6
                ScButton {
                    text: qsTr("Apply")
                    compact: true
                    variant: "ghost"
                    onClicked: panel.applyPreset(modelData)
                }
                ScButton {
                    text: qsTr("Delete")
                    compact: true
                    variant: "ghost"
                    onClicked: panel.deletePreset(modelData.id)
                }
            }
        }
    }

    Text {
        visible: panel.presets.length === 0
        x: 16
        topPadding: 10
        bottomPadding: 10
        width: parent.width - 32
        wrapMode: Text.Wrap
        text: qsTr("No saved presets yet. Name your current look above to keep it handy.")
        color: Theme.textFaint
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
    }

    SettingRow {
        iconName: "rotate-ccw"
        title: qsTr("Style defaults")
        description: qsTr("Reset visual style, Material You, transitions and glass sliders")
        ScButton {
            text: qsTr("Reset style")
            compact: true
            variant: "ghost"
            onClicked: panel.resetStyleDefaults()
        }
    }
}
