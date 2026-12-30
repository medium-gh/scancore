import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Local theme presets panel: saves, applies, deletes, and resets the user's
// visual look settings in App.settings.localPresets (a local JSON string array,
// capped at 32 entries, intentionally excluded from cross-device sync).
SettingsGroup {
    id: panel
    title: panel.filterText.trim().length > 0
        ? qsTr("Saved presets · %1 / %2").arg(panel.filteredPresets.length).arg(panel.presets.length)
        : qsTr("Saved presets · %1 / %2").arg(panel.presets.length).arg(panel.maxPresets)

    readonly property int maxPresets: 32
    readonly property int maxPayloadBytes: 65536
    property var pendingDelete: null
    property var pendingRename: null
    property string filterText: ""
    readonly property var presetKeys: ["theme", "accent", "customAccent", "visualStyle", "materialYou",
                                       "glassBlur", "glassTint", "glassOpacity", "glassRim",
                                       "transitionStyle", "roundness", "pageSpacing",
                                       "motionSpeed", "motionIntensity"]
    readonly property var styleDefaults: ({
        visualStyle: "default",
        materialYou: false,
        glassBlur: 6.0,
        glassTint: 0.38,
        glassOpacity: 0.85,
        glassRim: 0.50,
        transitionStyle: "slide",
        motionSpeed: "default",
        motionIntensity: "full"
    })

    readonly property var presets: parsePresets(App.settings.localPresets)
    readonly property var filteredPresets: filterPresets(panel.presets, panel.filterText)

    function filterPresets(list, query) {
        if (!Array.isArray(list)) return []
        const q = typeof query === "string" ? query.trim().toLowerCase() : ""
        if (q.length === 0) return list
        const out = []
        for (let i = 0; i < list.length; i++) {
            const p = list[i]
            if (!p) continue
            const name = typeof p.name === "string" ? p.name.toLowerCase() : ""
            const summary = summaryText(p).toLowerCase()
            if (name.indexOf(q) >= 0 || summary.indexOf(q) >= 0) out.push(p)
        }
        return out
    }

    function parsePresets(raw) {
        if (typeof raw !== "string" || raw.length === 0) return []
        try {
            const parsed = JSON.parse(raw)
            if (!Array.isArray(parsed)) return []
            return parsed.filter((p) => p && typeof p.id === "string" && typeof p.name === "string"
                                      && p.settings && typeof p.settings === "object" && !Array.isArray(p.settings))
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
            version: 1,
            id: String(Date.now()) + "-" + String(Math.floor(Math.random() * 10000)),
            name: sanitizeName(name),
            createdAt: new Date().toISOString(),
            settings: captureCurrent()
        }
        if (!entry.name) return
        const next = [entry].concat(presets).slice(0, maxPresets)
        writePresets(next)
        nameField.text = ""
        Router.toast(qsTr("Saved preset “%1”").arg(entry.name), "info")
    }

    function applyPreset(preset) {
        if (!preset || !preset.settings) return
        const clean = sanitizeSettings(preset.settings)
        if (!clean) {
            Router.toast(qsTr("No valid theme settings found in preset"), "error")
            return
        }
        for (const k of presetKeys) {
            if (clean[k] !== undefined)
                App.setSetting(k, clean[k])
        }
        Router.toast(qsTr("Applied “%1”").arg(preset.name), "info")
    }

    function deletePreset(id) {
        writePresets(presets.filter((p) => p.id !== id))
    }

    function renamePreset(id, newName) {
        const clean = sanitizeName(newName)
        if (!clean) return false
        let changed = false
        const next = []
        for (let i = 0; i < presets.length; i++) {
            const p = presets[i]
            if (p.id !== id) {
                next.push(p)
                continue
            }
            changed = true
            const updated = {}
            const keys = Object.keys(p)
            for (let j = 0; j < keys.length; j++)
                updated[keys[j]] = p[keys[j]]
            updated.version = p.version || 1
            updated.name = clean
            updated.updatedAt = new Date().toISOString()
            next.push(updated)
        }
        if (!changed) return false
        writePresets(next)
        Router.toast(qsTr("Renamed to “%1”").arg(clean), "info")
        return true
    }

    function duplicatePreset(preset) {
        if (!preset || !preset.settings) return ""
        const cleanSettings = sanitizeSettings(preset.settings)
        if (!cleanSettings) {
            Router.toast(qsTr("No valid theme settings found in preset"), "error")
            return ""
        }
        const base = sanitizeName(preset.name) || qsTr("Preset")
        const existingNames = []
        for (let i = 0; i < presets.length; i++)
            existingNames.push(presets[i].name.toLowerCase())
        let suffix = " copy"
        let candidate = (base.slice(0, 40 - suffix.length).trim() + suffix).slice(0, 40)
        let n = 2
        while (n < 100 && existingNames.indexOf(candidate.toLowerCase()) >= 0) {
            suffix = " copy " + n
            candidate = (base.slice(0, 40 - suffix.length).trim() + suffix).slice(0, 40)
            n++
        }
        const entry = {
            version: 1,
            id: String(Date.now()) + "-" + String(Math.floor(Math.random() * 10000)),
            name: candidate,
            createdAt: new Date().toISOString(),
            settings: cleanSettings
        }
        writePresets([entry].concat(presets).slice(0, maxPresets))
        Router.toast(qsTr("Duplicated as “%1”").arg(entry.name), "info")
        return entry.name
    }

    function updatePresetFromCurrent(id) {
        let updatedName = ""
        const next = []
        for (let i = 0; i < presets.length; i++) {
            const p = presets[i]
            if (p.id !== id) {
                next.push(p)
                continue
            }
            updatedName = p.name
            const updated = {}
            const keys = Object.keys(p)
            for (let j = 0; j < keys.length; j++)
                updated[keys[j]] = p[keys[j]]
            updated.version = 1
            updated.updatedAt = new Date().toISOString()
            updated.settings = captureCurrent()
            next.push(updated)
        }
        if (!updatedName) return false
        writePresets(next)
        Router.toast(qsTr("Updated “%1” from current look").arg(updatedName), "info")
        return true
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
            transitionStyle: ["slide", "fade", "minimal", "scale", "none"],
            roundness: ["square", "subtle", "default", "round"],
            pageSpacing: ["compact", "default", "spacious"],
            motionSpeed: ["relaxed", "default", "snappy"],
            motionIntensity: ["full", "subtle", "off"]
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
                if (typeof v === "number" && isFinite(v))
                    out[k] = Math.max(clamps[k][0], Math.min(clamps[k][1], v))
            } else if (k === "materialYou") {
                if (typeof v === "boolean") out[k] = v
            } else if (k === "customAccent") {
                if (typeof v === "string" && /^#[0-9a-fA-F]{6}$/.test(v.trim()))
                    out[k] = Theme.hexOr(v.trim(), "#7c9cff")
            } else if (k === "accent") {
                if (typeof v === "string") {
                    const cleaned = v.replace(/[\u0000-\u001f\u007f]/g, "").trim()
                    if (cleaned === "custom"
                        || Theme.accentNames.indexOf(cleaned) >= 0
                        || Theme.retroAccentNames.indexOf(cleaned) >= 0)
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

    function utf8Length(s) {
        let bytes = 0
        for (let i = 0; i < s.length; i++) {
            const c = s.charCodeAt(i)
            if (c < 0x80) bytes += 1
            else if (c < 0x800) bytes += 2
            else if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) {
                const next = s.charCodeAt(i + 1)
                if (next >= 0xdc00 && next <= 0xdfff) {
                    bytes += 4
                    i++
                } else {
                    bytes += 3
                }
            } else {
                bytes += 3
            }
        }
        return bytes
    }

    function importPreset(raw) {
        if (typeof raw !== "string" || raw.trim().length === 0) {
            Router.toast(qsTr("Paste valid preset JSON first"), "error")
            return false
        }
        const trimmed = raw.trim()
        if (trimmed.length > maxPayloadBytes || utf8Length(trimmed) > maxPayloadBytes) {
            Router.toast(qsTr("Preset JSON is too large"), "error")
            return false
        }
        let parsed
        try {
            parsed = JSON.parse(trimmed)
        } catch (e) {
            Router.toast(qsTr("Invalid preset JSON"), "error")
            return false
        }
        if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
            Router.toast(qsTr("Invalid preset format"), "error")
            return false
        }
        let source = parsed
        if (Object.prototype.hasOwnProperty.call(parsed, "settings")) {
            if (!parsed.settings || typeof parsed.settings !== "object" || Array.isArray(parsed.settings)) {
                Router.toast(qsTr("Invalid preset format"), "error")
                return false
            }
            source = parsed.settings
        }
        const clean = sanitizeSettings(source)
        if (!clean) {
            Router.toast(qsTr("No valid theme settings found in JSON"), "error")
            return false
        }
        const name = sanitizeName(parsed.name) || qsTr("Imported preset")
        const entry = {
            version: 1,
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
        if (s.motionIntensity && s.motionIntensity !== "full") parts.push(s.motionIntensity)
        const d = preset.createdAt ? String(preset.createdAt).slice(0, 10) : ""
        if (d) parts.push(d)
        return parts.join(" · ")
    }

    SettingRow {
        iconName: "bookmark"
        title: qsTr("Save current look")
        description: qsTr("Stored locally on this device (up to %1 presets)").arg(panel.maxPresets)
        wide: Theme.compact
        Flow {
            width: Theme.compact ? parent.controlLimit : implicitWidth
            spacing: 8
            ScTextField {
                id: nameField
                width: Theme.compact ? Math.max(120, parent.width - 156) : 160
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

    SettingRow {
        visible: panel.presets.length > 0
        iconName: "search"
        title: qsTr("Filter presets")
        description: qsTr("%1 of %2 shown").arg(panel.filteredPresets.length).arg(panel.presets.length)
        wide: Theme.compact
        Flow {
            width: Theme.compact ? parent.controlLimit : implicitWidth
            spacing: 6
            InlineField {
                id: filterField
                width: Theme.compact ? Math.max(120, parent.width - 76) : 180
                height: 34
                placeholderText: qsTr("Search name or style…")
                Accessible.name: qsTr("Filter saved presets")
                text: panel.filterText
                onTextChanged: panel.filterText = text
            }
            ScButton {
                visible: panel.filterText.length > 0
                text: qsTr("Clear")
                compact: true
                variant: "ghost"
                onClicked: panel.filterText = ""
            }
        }
    }

    Repeater {
        model: panel.filteredPresets
        SettingRow {
            id: presetRow
            required property var modelData
            iconName: "palette"
            title: modelData.name
            description: panel.summaryText(modelData)
            wide: Theme.compact
            Flow {
                width: Theme.compact ? parent.controlLimit : implicitWidth
                spacing: 6
                Item {
                    width: 28
                    height: 32
                    Rectangle {
                        width: 28
                        height: 18
                        anchors.centerIn: parent
                        radius: Theme.radiusSm
                        color: presetRow.modelData.settings.theme === "light" ? Theme.palettes.light.bg
                             : presetRow.modelData.settings.theme === "black" ? "#000000"
                             : (presetRow.modelData.settings.theme === "system" || presetRow.modelData.settings.theme === "custom") ? Theme.base
                             : Theme.palettes.dark.bg
                        border.width: 1
                        border.color: Theme.borderStrong
                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            anchors.centerIn: parent
                            color: (presetRow.modelData.settings.accent === "custom"
                                    && typeof presetRow.modelData.settings.customAccent === "string"
                                    && /^#[0-9a-fA-F]{6}$/.test(presetRow.modelData.settings.customAccent.trim()))
                                   ? presetRow.modelData.settings.customAccent.trim()
                                 : (typeof presetRow.modelData.settings.accent === "string"
                                    && Theme.retroAccents[presetRow.modelData.settings.accent])
                                   ? Theme.retroAccents[presetRow.modelData.settings.accent]
                                 : (typeof presetRow.modelData.settings.accent === "string"
                                    && Theme.accents[presetRow.modelData.settings.accent])
                                   ? ((presetRow.modelData.settings.theme === "light" ? false
                                       : (presetRow.modelData.settings.theme === "system" || presetRow.modelData.settings.theme === "custom") ? Theme.dark
                                       : true)
                                      ? Theme.accents[presetRow.modelData.settings.accent].dark
                                      : Theme.accents[presetRow.modelData.settings.accent].light)
                                 : Theme.accent
                        }
                    }
                }
                ScButton {
                    text: qsTr("Apply")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Apply preset %1").arg(presetRow.modelData.name)
                    onClicked: panel.applyPreset(presetRow.modelData)
                }
                ScButton {
                    text: qsTr("Update")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Update preset %1 from current look").arg(presetRow.modelData.name)
                    onClicked: panel.updatePresetFromCurrent(presetRow.modelData.id)
                }
                ScButton {
                    text: qsTr("Rename")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Rename preset %1").arg(presetRow.modelData.name)
                    onClicked: {
                        panel.pendingRename = presetRow.modelData
                        renameField.text = presetRow.modelData.name
                        renameDialog.open()
                    }
                }
                ScButton {
                    text: qsTr("Duplicate")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Duplicate preset %1").arg(presetRow.modelData.name)
                    onClicked: panel.duplicatePreset(presetRow.modelData)
                }
                ScButton {
                    text: qsTr("Copy")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Copy preset %1 as JSON").arg(presetRow.modelData.name)
                    onClicked: panel.copyPreset(presetRow.modelData)
                }
                ScButton {
                    text: qsTr("Delete")
                    compact: true
                    variant: "ghost"
                    Accessible.name: qsTr("Delete preset %1").arg(presetRow.modelData.name)
                    onClicked: {
                        panel.pendingDelete = presetRow.modelData
                        deletePresetDialog.open()
                    }
                }
            }
        }
    }

    ConfirmDialog {
        id: deletePresetDialog
        heading: qsTr("Delete preset?")
        message: panel.pendingDelete ? qsTr("Remove “%1” from your saved presets on this device?").arg(panel.pendingDelete.name) : ""
        confirmText: qsTr("Delete")
        destructive: true
        onConfirmed: {
            if (panel.pendingDelete) {
                panel.deletePreset(panel.pendingDelete.id)
                Router.toast(qsTr("Deleted “%1”").arg(panel.pendingDelete.name), "info")
                panel.pendingDelete = null
            }
        }
        onDeclined: panel.pendingDelete = null
    }

    Dialog {
        id: renameDialog
        parent: Overlay.overlay
        x: Math.round(((parent ? parent.width : 420) - width) / 2)
        y: Keyboard.dialogY(parent, height)
        width: Math.min(400, (parent ? parent.width : 400) - 32)
        modal: true
        focus: true
        padding: 24
        title: ""
        Overlay.modal: Rectangle { color: Theme.overlay }
        onOpened: renameField.forceActiveFocus()
        onClosed: panel.pendingRename = null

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
                text: qsTr("Rename preset")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
            }
            InlineField {
                id: renameField
                width: parent.width
                maximumLength: 40
                placeholderText: qsTr("Preset name")
                Accessible.name: qsTr("New preset name")
                onAccepted: {
                    if (panel.pendingRename && panel.renamePreset(panel.pendingRename.id, renameField.text))
                        renameDialog.close()
                }
            }
            DialogActions {
                ScButton {
                    text: qsTr("Cancel")
                    onClicked: renameDialog.close()
                }
                ScButton {
                    text: qsTr("Rename")
                    variant: "primary"
                    enabled: renameField.text.trim().length > 0
                    onClicked: {
                        if (panel.pendingRename && panel.renamePreset(panel.pendingRename.id, renameField.text))
                            renameDialog.close()
                    }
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
    Text {
        visible: panel.presets.length > 0 && panel.filteredPresets.length === 0
        x: 16
        topPadding: 10
        bottomPadding: 10
        width: parent.width - 32
        wrapMode: Text.Wrap
        text: qsTr("No presets match “%1”.").arg(panel.filterText.trim())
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
                ScTextArea {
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
