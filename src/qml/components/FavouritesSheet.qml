import QtQuick
import Scancore

// The titles on the reader's own profile: up to six, from the library.
SheetDialog {
    id: sheet
    readonly property int most: 6
    // What is on the profile, and what was picked here ([{title, …}]).
    property var picked: []
    property var library: []
    property string query: ""
    property bool saving: false
    property var task: null
    signal saved(var favourites)
    panelWidth: 640
    heading: qsTr("Favourites")
    function key(it) { return it.media + "|" + String(it.title).toLowerCase() }
    readonly property var on: { const o = {}; for (const it of picked) o[key(it)] = true; return o }
    // The picked ones first, then what was read last.
    readonly property var shown: {
        const words = query.trim().toLowerCase()
        const rest = library.filter(it => words ? it.title.toLowerCase().includes(words) : true)
        if (words) return rest.slice(0, 48)
        const first = {}
        for (const it of start) first[key(it)] = true
        return start.concat(rest.filter(it => !first[key(it)])).slice(0, 48)
    }
    property var start: []
    function show(favourites) {
        start = Array.from(favourites || [])
        picked = start
        query = ""
        saving = false
        open()
        task = Library.entries("", true)
        task.finished.connect(rows => {
            sheet.library = rows.filter(e => e.source !== "local").sort((a, b) => (b.progressAt || 0) - (a.progressAt || 0)).map(e => Social.titleOf(e))
        })
    }
    function turn(it) {
        const k = key(it)
        if (on[k]) picked = picked.filter(p => key(p) !== k)
        else if (picked.length < most) picked = picked.concat([it])
        else Router.toast(qsTr("Six at most"), "info")
    }
    SearchField {
        width: parent.width
        text: sheet.query
        placeholderText: qsTr("Search your library")
        onTextEdited: sheet.query = text
    }
    Grid {
        id: grid
        width: parent.width
        columns: Math.max(3, Math.floor((width + 12) / 116))
        columnSpacing: 12
        rowSpacing: 14
        Repeater {
            model: sheet.shown
            TitleButton {
                id: card
                required property var modelData
                readonly property bool on: sheet.on[sheet.key(modelData)] === true
                item: modelData
                hasMenu: false
                width: (grid.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns
                height: Math.round(width * 1.48)
                radius: Theme.radiusCover
                Accessible.checkable: true
                Accessible.checked: on
                onOpened: sheet.turn(modelData)
                background: null
                contentItem: Item {
                    Cover {
                        anchors.fill: parent
                        radius: Theme.radiusCover
                        source: card.modelData.cover || ""
                        referer: card.referer
                        title: card.modelData.title
                        titleSize: 11
                        titleMargin: 8
                        opacity: card.on || sheet.picked.length < sheet.most ? 1 : 0.45
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -3
                        radius: Theme.radiusCover + 3
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.accent
                        visible: card.on
                    }
                    TickBox { anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 8; visible: card.on; on: true }
                }
            }
        }
    }
    EmptyLine { visible: !!sheet.task && !sheet.task.loading && sheet.shown.length === 0; text: qsTr("Nothing by that name") }
    actions: ScButton {
        variant: "primary"
        text: qsTr("Save")
        loading: sheet.saving
        onClicked: {
            sheet.saving = true
            Social.ask("PUT", "/api/app/favourites", { items: sheet.picked }, r => { sheet.saving = false; sheet.close(); sheet.saved(r.favourites) },
                e => { sheet.saving = false; Router.toast(e, "error") })
        }
    }
}
