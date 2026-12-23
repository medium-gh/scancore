import QtQuick
import Scancore

// The searches a page was told to keep: what its ⋯ menu offers for them.
// `open(rows)` shows a list where that menu was.
Item {
    id: pins
    required property string storeKey
    required property string query
    required property string scopeKey
    required property string scopeLabel
    property var filters: ({})
    property bool filtered: false
    signal chosen(var item)
    visible: false
    readonly property var saved: App.settings[storeKey] || []
    readonly property var current: ({ version: 1, scope: scopeKey, label: scopeLabel, query: query.trim(), filters })
    function equal(a,b) {
        return a.scope === b.scope && a.query === b.query && JSON.stringify(a.filters) === JSON.stringify(b.filters)
    }
    function rows(open) {
        if (App.settings.incognito) return []
        const pick = current, out = []
        if (!!scopeKey && (!!pick.query || filtered) && !pick.query.includes("://") && !Array.from(saved).some(v => equal(v, pick)) && saved.length < 32)
            out.push({ text: qsTr("Save this search"), icon: "bookmark-plus", run: () => {
                if (App.settings.incognito || pick.scope !== scopeKey) return
                App.setSetting(storeKey, [pick].concat(Array.from(saved)))
                Router.toast(qsTr("Search saved"))
            } })
        if (saved.length)
            out.push({ text: qsTr("Saved searches"), icon: "bookmark", detail: String(saved.length), run: () => open(list(open)) })
        return out
    }
    function list(open) {
        return Array.from(saved).map(value => {
            const available = value.version === 1 && value.scope === scopeKey
            return { text: (value.query || qsTr("Filters")) + " · " + value.label, icon: "search",
                run: () => open([
                    { text: available ? qsTr("Run search") : qsTr("Select the original source first"), icon: "search",
                      enabled: available, run: () => {
                          if (value.scope === scopeKey && !App.settings.incognito) pins.chosen(value)
                      } },
                    { text: qsTr("Remove"), icon: "trash", run: () => App.setSetting(storeKey, Array.from(saved).filter(v => !equal(v,value))) }
                ]) }
        })
    }
}
