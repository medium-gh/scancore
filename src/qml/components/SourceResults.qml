import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A search across several sources (Global, Selected): a row per source, as
// it answers, the one with the best match first (or, switched, one grid of
// everything). Sources still searching, with nothing, or in trouble fold
// into one line of chips under the rows; one that met a browser check
// passes it on a tap.
Column {
    id: root
    // {<itemsKey>: [...], providers: [{source, label, ok, count, pending, error, verifyUrl}]}
    property var found: null
    property string itemsKey: "comics"
    property bool loading: false
    property var subtitleFor: (item) => ""
    // Sources that open by themselves (with this search) from their row.
    property var canOpen: (key) => false
    signal opened(var item, Item cover)
    signal openSource(string key)

    readonly property bool mixed: App.settings.searchResults === "mixed"
    readonly property var items: found ? (found[itemsKey] || []) : []
    readonly property var providers: found ? (found.providers || []) : []
    // Rows: the sources with results, by where their best match ranks.
    readonly property var groups: {
        const best = {}, byKey = {}
        items.forEach((it, i) => {
            if (!(it.source in best)) { best[it.source] = i; byKey[it.source] = [] }
            byKey[it.source].push(it)
        })
        return providers.filter(p => byKey[p.source])
            .sort((a, b) => best[a.source] - best[b.source])
            .map(p => ({ key: p.source, label: p.label, items: byKey[p.source] }))
    }
    readonly property var waiting: providers.filter(p => p.pending)
    readonly property var troubled: providers.filter(p => !p.pending && !p.ok)
    readonly property var empty: providers.filter(p => !p.pending && p.ok && !groups.some(g => g.key === p.source))

    width: parent ? parent.width : 800
    spacing: 18

    // How many, and the switch between rows and one grid.
    Item {
        width: parent.width
        height: 36
        visible: root.providers.length > 0
        Row {
            x: Theme.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Spinner {
                visible: root.waiting.length > 0
                size: 14
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: root.items.length + " · " + (root.groups.length === 1 ? qsTr("1 source") : qsTr("%1 sources").arg(root.groups.length))
                      + (root.waiting.length ? "  " + qsTr("(%1 searching)").arg(root.waiting.length) : "")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
        Segmented {
            anchors.right: parent.right
            anchors.rightMargin: Theme.gutter
            anchors.verticalCenter: parent.verticalCenter
            implicitHeight: 32
            options: [{ value: "sources", icon: "rows-3", tip: qsTr("A row per source") },
                      { value: "mixed", icon: "layout-grid", tip: qsTr("All in one grid") }]
            value: root.mixed ? "mixed" : "sources"
            onPicked: (v) => App.setSetting("searchResults", v)
        }
    }

    Repeater {
        model: root.mixed ? [] : root.groups
        Shelf {
            required property var modelData
            width: root.width
            title: modelData.label
            subtitle: String(modelData.items.length)
            items: modelData.items
            subtitleFor: root.subtitleFor
            actionText: root.canOpen(modelData.key) ? qsTr("More") : ""
            onAction: root.openSource(modelData.key)
            onOpened: (it, cover) => root.opened(it, cover)
        }
    }

    CoverGrid {
        visible: root.mixed
        items: root.mixed ? root.items : []
        subtitleFor: (it) => [it.sourceLabel, root.subtitleFor(it)].filter(s => s).join(" · ")
        onOpened: (it, cover) => root.opened(it, cover)
    }

    // The rest, folded: nothing found there, or a problem (a browser check
    // passes on a tap; others say why on a tap).
    ChipRow {
        visible: root.troubled.length + root.empty.length > 0
        Repeater {
            model: root.troubled
            Chip {
                required property var modelData
                text: modelData.label
                iconName: modelData.verifyUrl ? "shield-check" : "circle-alert"
                onClicked: modelData.verifyUrl ? Router.openSiteCheck(modelData.verifyUrl)
                                               : Router.toast(modelData.label + ": " + (modelData.error || qsTr("unavailable")), "error")
                ToolTip.visible: hovered && !Theme.touch
                ToolTip.text: modelData.verifyUrl ? qsTr("Pass the site's browser check") : (modelData.error || "")
            }
        }
        Repeater {
            model: root.empty
            Chip {
                required property var modelData
                text: modelData.label
                detail: "0"
                opacity: 0.6
                enabled: root.canOpen(modelData.key)
                onClicked: root.openSource(modelData.key)
            }
        }
    }
}
