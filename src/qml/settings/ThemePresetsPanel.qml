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

    readonly property var presets: parsePresets(App.settings.localPresets)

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

    function sanitizeName(raw) {
        if (typeof raw !== "string") return ""
        return raw.replace(/[\u0000-\u001f\u007f]/g, " ").trim().slice(0, 40)
    }

    function sanitizeSettings(obj) {
        if (!obj || typeof obj !== "object" || Array.isArray(obj)) return null
        const out = {}
        const enums = {
            theme: ["system", "light", "dark", "black", "custom"],
            visualStyle: ["default", "yugen", "editorial"],
            transitionStyle: ["slide", "fade", "minimal"],
            roundness: ["square", "subtle", "default", "round"],
            pageSpacing: ["compact", "default", "spacious"]
        }
        const clamps = {
            glassBlur: [0.0, 16.0],
            glassTint: [0.10, 0.90],
            glassOpacity: [0.20, 1.0],
            glassRim: [0.0, 1.0]
        }
        for (const k of presetKeys) {
            if (!Object.prototype.hasOwnProperty.call(obj, k)) continue
            const v = obj[k]
            if (v === undefined || v === null) continue
            if (enums[k]) {
                if (typeof v === "string" && enums[k].indexOf(v) >= 0) out[k] = v
            } else if (clamps[k]) {
                const n = Number(v)
                if (typeof v !== "boolean" && !(typeof v === "string" && v.trim() === "") && isFinite(n))
                    out[k] = Math.max(clamps[k][0], Math.min(clamps[k][1], n))
            } else if (k === "materialYou") {
                if (typeof v === "boolean") out[k] = v
            } else if (k === "customAccent") {
                if (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v.trim()))
                    out[k] = Theme.hexOr(v.trim(), "#7c9cff")
            } else if (k === "accent") {
                if (typeof v === "string") {
                    const cleaned = v.replace(/[\x00-\x1f\x7f]/g, "").trim()
                    if (cleaned.length > 0 && cleaned.length <= 24)
                        out[k] = cleaned
                }
            }
        }
        return Object.keys(out).length > 0 ? out : null
    }

    function copyPreset(preset) {
        if (!preset) return
        App.copy(JSON.stringify(preset))
        Router.toast(qsTr("Copied preset JSON"), "info")
    }

    function importPreset(raw) {
        if (typeof raw !== "string" || raw.trim().length === 0) {
            Router.toast(qsTr("Paste valid preset JSON first"), "error")
            return false
        }
        let parsed
        try {
            parsed = JSON.parse(raw.trim())
        } catch (e) {
            Router.toast(qsTr("Invalid preset JSON"), "error")
            return false
        }
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
            Router.toast(qsTr("Invalid preset format"), "error")
            return false
        }
        const source = parsed.settings && typeof parsed.settings === "object" ? parsed.settings : parsed
        const clean = sanitizeSettings(source)
        if (!clean) {
            Router.toast(qsTr("No valid theme settings found in JSON"), "error")
            return false
        }
        const name = sanitizeName(parsed.name) || qsTr("Imported preset")
        const entry = {
            id: String(Date.now()) + "-" + String(Math.floor(Math.random() * 10000)),
            name: name,
            createdAt: new Date().toISOString(),
            settings: clean
        }
        writePresets([entry].concat(presets).slice(0, maxPresets))
        Router.toast(qsTr("Imported “%1”").arg(entry.name), "info")
        return true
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
                width: Theme.compact ? Math.max(100, panel.width - 210) : 160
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
            ScButton {
                text: qsTr("Import…")
                compact: true
                variant: "ghost"
                onClicked: { importField.text = ""; importDialog.open() }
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
                    text: qsTr("Copy")
                    compact: true
                    variant: "ghost"
                    onClicked: panel.copyPreset(modelData)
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

    Dialog {
        id: importDialog
        parent: Overlay.overlay
        x: Math.round(((parent ? parent.width : 420) - width) / 2)
        y: Keyboard.dialogY(parent, height)
        width: Math.min(440, (parent ? parent.width : 440) - 32)
        modal: true
        focus: true
        padding: 24
        title: ""
        Overlay.modal: Rectangle { color: Theme.overlay }
        onOpened: { importField.forceActiveFocus() }

        background: SurfacePanel {
            radius: Theme.radiusXl
            fill: Theme.surface
            border.width: 1
            border.color: Theme.borderStrong
        }

        contentItem: Column {
            spacing: 14
            Text {
                width: parent.width
                text: qsTr("Import preset JSON")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                text: qsTr("Paste exported preset JSON below. Only safe theme properties are kept.")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }
            ScrollView {
                width: parent.width
                height: 110
                clip: true
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: Theme.surface2
                    border.width: 1
                    border.color: importField.activeFocus ? Theme.accent : Theme.border
                }
                TextArea {
                    id: importField
                    placeholderText: "{\"name\":\"Night\",\"settings\":{\"theme\":\"dark\"}}"
                    placeholderTextColor: Theme.textFaint
                    color: Theme.text
                    font.family: Theme.fontMono
                    font.pixelSize: Theme.textXs
                    wrapMode: TextEdit.WrapAnywhere
                    selectByMouse: true
                    padding: 10
                    background: null
                }
            }
            DialogActions {
                ScButton {
                    text: qsTr("Cancel")
                    onClicked: importDialog.close()
                }
                ScButton {
                    text: qsTr("Import")
                    variant: "primary"
                    enabled: importField.text.trim().length > 0
                    onClicked: {
                        if (panel.importPreset(importField.text))
                            importDialog.close()
                    }
                }
            }
        }
    }
}
