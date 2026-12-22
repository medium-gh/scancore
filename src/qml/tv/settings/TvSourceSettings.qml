import QtQuick
import Scancore

// A source's own settings on the TV, as its extension describes them. Each
// change is saved at once; the source may then show others.
TvPage {
    id: page
    property string key
    property string name
    title: qsTr("Source settings")
    property var task: Extensions.sourceSettings(key)
    property var settings: []
    empty: task && !task.loading ? task.error || qsTr("This source has no settings.") : ""
    property Connections reading: Connections {
        target: page.task
        function onFinished(list) { page.settings = list }
    }
    function save(setting, value) {
        send(Extensions.setSourceSetting(key, setting, value), (list) => page.settings = list)
    }
    function rowOf(s) {
        const label = s.title || s.key, values = Array.from(s.values || []), entries = s.entries || []
        const options = values.map((v, i) => ({ value: v, label: entries[i] || v }))
        const chosen = (options.find(o => o.value === s.value) || {}).label || ""
        // Android's "%s" stands for the chosen entry.
        const sub = (s.summary || "").replace("%s", chosen).replace(/\s*\n\s*/g, " ")
        switch (s.type) {
        case "switch": return { kind: "toggle", label: label, sub: sub, on: s.value === true, set: (v) => page.save(s.key, v) }
        case "list": return { kind: "choice", label: label, sub: sub === chosen ? "" : sub, options: options, at: s.value, set: (v) => page.save(s.key, v) }
        case "multiselect": return { kind: "several", label: label, sub: sub, options: options, picked: Array.from(s.value || []), set: (v) => page.save(s.key, v) }
        case "text": return { kind: "text", label: label, sub: sub === String(s.value || "") ? "" : sub, value: s.value === null || s.value === undefined ? "" : String(s.value),
                              secret: /passw/i.test(s.key + label), placeholder: s.dialogTitle || "", hints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText, set: (t) => page.save(s.key, t) }
        }
        return { kind: "info", label: label, sub: sub }
    }
    groups: [{ rows: page.settings.map(page.rowOf) }]
}
