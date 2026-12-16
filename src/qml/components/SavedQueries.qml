import QtQuick
import Scancore

IconButton {
    id: pins
    required property string storeKey
    required property string query
    required property string scopeKey
    required property string scopeLabel
    property var filters: ({})
    property bool filtered: false
    signal chosen(var item)
    diameter: 40
    iconName: "bookmark"
    tip: qsTr("Saved searches")
    visible: !App.settings.incognito
    readonly property var saved: App.settings[storeKey] || []
    readonly property var current: ({ version: 1, scope: scopeKey, label: scopeLabel, query: query.trim(), filters })
    function equal(a,b) {
        return a.scope === b.scope && a.query === b.query && JSON.stringify(a.filters) === JSON.stringify(b.filters)
    }
    function openList() {
        if (App.settings.incognito) return
        const pick = current
        const items = [{ text: qsTr("Save this search"), icon: "bookmark-plus",
            enabled: !!scopeKey && (!!pick.query || filtered) && !pick.query.includes("://")
                    && !saved.some(v => equal(v, pick)) && saved.length < 32,
            run: () => {
                if (App.settings.incognito || pick.scope !== scopeKey) return
                App.setSetting(storeKey, [pick].concat(Array.from(saved)))
                Router.toast(qsTr("Search saved"))
            }
        }]
        for (const value of saved) {
            const available = value.version === 1 && value.scope === scopeKey
            items.push({ text: (value.query || qsTr("Filters")) + " · " + value.label, icon: "search",
                run: () => detail.openAt(pins, 0, pins.height, [
                    { text: available ? qsTr("Run search") : qsTr("Select the original source first"),
                      enabled: available, run: () => {
                          if (value.scope === scopeKey && !App.settings.incognito) pins.chosen(value)
                      } },
                    { text: qsTr("Remove"), icon: "trash", run: () => App.setSetting(storeKey, saved.filter(v => !equal(v,value))) }
                ]) })
        }
        list.openAt(pins, 0, height, items)
    }
    onClicked: openList()
    ActionMenu { id: list }
    ActionMenu { id: detail }
}
