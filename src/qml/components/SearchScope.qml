import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Where a search looks, under the search field: the page's catalogue
// (Comick, AniList, Novel Updates, MyAnimeList: each title once, opened on your sources),
// Global (every source that is on) or Selected (the sources you pick, shown
// as chips with their result counts), and for pages with files of your own,
// this device. Labels and counts only: what each does shows in the results.
Column {
    id: root
    // The catalogue's name; empty when the page has none.
    property string catalogLabel: ""
    // "catalogue", "global", "picked" or "local"
    property string mode: "catalogue"
    property bool offersLocal: false
    // The picked sources as rows ({key, label, language}), and the running
    // search's entry per source key ({pending, ok, count}).
    property var picked: []
    property var providers: ({})
    // Without the choice itself, where the page's head has it.
    property bool choice: true
    signal chose(string mode)
    signal editPicks()
    signal openSource(string key)

    width: parent ? parent.width : 400
    spacing: 10

    readonly property var options: {
        const wide = !Theme.compact
        const out = []
        if (catalogLabel) out.push({ value: "catalogue", label: !wide && catalogLabel === "Novel Updates" ? "NU" : catalogLabel, icon: wide ? "library" : "" })
        out.push({ value: "global", label: qsTr("Global"), icon: wide ? "globe" : "" })
        out.push({ value: "picked", label: qsTr("Selected"), icon: wide ? "list-checks" : "" })
        if (offersLocal) out.push({ value: "local", icon: "hard-drive", tip: qsTr("On this device") })
        return out
    }

    Segmented {
        visible: root.choice
        x: Theme.gutter
        width: Theme.compact ? root.width - 2 * Theme.gutter : implicitWidth
        fill: Theme.compact
        options: root.options
        value: root.mode
        onPicked: (v) => { if (v === root.mode && v === "picked") root.editPicks(); else root.chose(v) }
    }

    // Selected: the sources, each with its count while a search runs, and
    // a chip to change them.
    ChipRow {
        visible: root.mode === "picked"
        Chip {
            visible: root.picked.length === 0
            text: qsTr("Choose sources")
            iconName: "plus"
            selected: true
            onClicked: root.editPicks()
        }
        Repeater {
            model: root.picked
            Chip {
                id: sourceChip
                required property var modelData
                readonly property var p: root.providers[modelData.key]
                readonly property bool failed: !!p && !p.pending && !p.ok
                text: modelData.label + (modelData.language && modelData.language !== "en" && modelData.language !== "*"
                                         ? " · " + modelData.language.toUpperCase() : "")
                detail: !p ? "" : p.pending ? "…" : p.ok ? String(p.count) : "!"
                Accessible.description: failed ? qsTr("Search failed — tap to open source and retry") : ""
                onClicked: {
                    if (failed) Router.toast(qsTr("%1 failed to respond — opening source").arg(modelData.label))
                    root.openSource(modelData.key)
                }
                ToolTip.visible: sourceChip.hovered && sourceChip.failed
                ToolTip.text: qsTr("Source failed — click to open and retry")
                ToolTip.delay: 300
            }
        }
        Chip {
            visible: root.picked.length > 0
            text: qsTr("Edit")
            iconName: "pencil"
            onClicked: root.editPicks()
        }
    }
}
