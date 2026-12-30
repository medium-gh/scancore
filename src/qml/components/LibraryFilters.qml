import QtQuick
import Scancore

// How the Library shows its list: its order, its layout where the page's
// header has no button for that, and its filters. Everything applies at once; the
// page behind follows.
SheetDialog {
    id: sheet
    required property var library   // LibraryPage
    readonly property var rules: library.filters
    readonly property var choices: library.sifted && library.sifted.media === library.media ? library.sifted : ({ statuses: [], genres: [], sources: [] })

    heading: qsTr("Sort and filter")

    component Name: Text {
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
        font.weight: Font.DemiBold
    }
    component Group: Column {
        property alias name: label.text
        default property alias chips: flow.data
        width: parent.width
        spacing: 8
        Name { id: label }
        Flow { id: flow; width: parent.width; spacing: 8 }
    }
    // Off, only these, all but these.
    component Either: Chip {
        property string rule: ""
        signal turned(string next)
        selected: rule === "only"
        excluded: rule === "not"
        onClicked: turned(rule === "" ? "only" : rule === "only" ? "not" : "")
    }
    component Pick: Item {
        id: pick
        property string name
        property var options: []
        property var on: []
        property var out: []
        property bool excludable: true
        signal picked(var on, var out)
        width: parent.width
        height: 38
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: pick.name
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        MultiSelect {
            id: many
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(260, pick.width * 0.62)
            placeholder: qsTr("Any")
            title: pick.name
            excludable: pick.excludable
            model: pick.options
            selected: pick.on
            excluded: pick.out
            onPicked: (on, out) => pick.picked(on, out)
        }
    }

    Group {
        name: qsTr("Sort")
        Repeater {
            model: sheet.library.sortOptions
            Chip {
                required property var modelData
                text: modelData.label
                selected: sheet.library.sort === modelData.value
                onClicked: sheet.library.pickSort(modelData.value)
            }
        }
    }
    Segmented {
        width: parent.width
        fill: true
        Accessible.name: qsTr("Sort direction")
        options: [
            { value: "asc", label: qsTr("Ascending ↑") },
            { value: "desc", label: qsTr("Descending ↓") }
        ]
        value: sheet.library.sortDir
        onPicked: (v) => sheet.library.setSortDir(v)
    }
    Column {
        visible: sheet.library.tight
        width: parent.width
        spacing: 8
        Name { text: qsTr("View") }
        Segmented {
            width: parent.width
            fill: true
            options: sheet.library.viewOptions
            value: sheet.library.view
            onPicked: (v) => sheet.library.pick("libraryView", v)
        }
        Select {
            visible: sheet.library.view !== "list"
            width: parent.width
            model: sheet.library.coverOptions
            value: sheet.library.coverSize
            onPicked: (v) => App.setSetting(sheet.library.coverKey, v)
        }
    }
    Group {
        name: qsTr("Show")
        Either {
            text: qsTr("Downloaded")
            rule: sheet.library.downloadedFilter
            onTurned: (next) => App.setSetting("libraryDownloaded", next)
        }
        Either {
            text: sheet.library.media === "anime" ? qsTr("Unwatched") : qsTr("Unread")
            rule: sheet.library.unreadFilter
            onTurned: (next) => App.setSetting("libraryUnread", next)
        }
        Either {
            text: qsTr("Started")
            rule: sheet.rules.started || ""
            onTurned: (next) => sheet.library.setFilter("started", next)
        }
        Either {
            text: qsTr("Tracked")
            rule: sheet.rules.tracked || ""
            onTurned: (next) => sheet.library.setFilter("tracked", next)
        }
    }
    Group {
        visible: sheet.choices.statuses.length > 1
        name: qsTr("Status")
        Repeater {
            model: sheet.choices.statuses
            Chip {
                required property var modelData
                text: sheet.library.statusLabel(modelData.value)
                detail: String(modelData.count)
                selected: Array.from(sheet.rules.status || []).indexOf(modelData.value) >= 0
                onClicked: sheet.library.toggleFilter("status", modelData.value)
            }
        }
    }
    Pick {
        visible: sheet.choices.genres.length > 0
        name: qsTr("Genres")
        options: sheet.choices.genres.map(g => ({ value: g.value, label: g.value, detail: String(g.count) }))
        on: Array.from(sheet.rules.genres || [])
        out: Array.from(sheet.rules.notGenres || [])
        onPicked: (on, out) => sheet.library.setFilters(Object.assign({}, sheet.rules, { genres: on, notGenres: out }))
    }
    Pick {
        visible: sheet.choices.sources.length > 1
        name: qsTr("Sources")
        options: sheet.choices.sources.map(s => ({ value: s.value, label: sheet.library.sourceName(s.value), detail: String(s.count) }))
        on: Array.from(sheet.rules.sources || [])
        out: Array.from(sheet.rules.notSources || [])
        onPicked: (on, out) => sheet.library.setFilters(Object.assign({}, sheet.rules, { sources: on, notSources: out }))
    }
    Pick {
        readonly property var languages: sheet.visible ? sheet.library.languagesOf(sheet.choices.sources) : []
        visible: languages.length > 1
        name: qsTr("Language")
        excludable: false
        options: languages
        on: Array.from(sheet.rules.langs || [])
        onPicked: (on) => sheet.library.setFilter("langs", on)
    }

    actions: [
        ScButton {
            visible: sheet.library.filterCount > 0
            variant: "ghost"
            text: qsTr("Clear")
            onClicked: sheet.library.clearFilters()
        },
        ScButton {
            visible: sheet.library.filterCount > 0 && !sheet.library.savedView
            iconName: "bookmark-plus"
            text: qsTr("Save")
            onClicked: { sheet.close(); sheet.library.nameView("", "") }
        },
        ScButton {
            variant: "primary"
            text: qsTr("Show %1").arg(sheet.library.entries.length)
            onClicked: sheet.close()
        }
    ]
}
