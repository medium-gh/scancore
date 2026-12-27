import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Favourite characters: all of somebody's, or the reader's own to choose
// (up to Social.mostStars), each with a line about them, the best liked first.
SheetDialog {
    id: sheet
    property bool edits: false
    property var picked: []
    // The one whose line is written.
    property int at: 0
    readonly property var one: picked[at] || null
    property var found: []
    property string query: ""
    property var task: null
    property int turn: 0
    property bool saving: false
    signal saved(var characters)
    panelWidth: 640
    heading: qsTr("Favourite characters")
    readonly property var on: { const o = {}; for (const it of picked) o[Social.starKey(it)] = true; return o }

    function show(list, change) {
        picked = Array.from(list || []).map(it => Object.assign({}, it))
        edits = change
        saving = false
        query = ""
        found = []
        choose(0)
        open()
        if (edits) find()
    }
    function find() {
        const mine = ++turn
        later.stop()
        task = Comics.findCharacters(query.trim())
        task.finished.connect(rows => { if (mine === sheet.turn) sheet.found = rows })
    }
    function choose(i) {
        at = Math.max(0, Math.min(i, picked.length - 1))
        line.text = picked[at]?.note || ""
        if (at < strip.count) strip.positionViewAtIndex(at, ListView.Contain)
    }
    function put(list, i) { picked = list; choose(i) }
    function press(it) {
        const k = Social.starKey(it), i = picked.findIndex(p => Social.starKey(p) === k)
        if (i >= 0) put(picked.filter((p, j) => j !== i), at > i ? at - 1 : at)
        else if (picked.length < Social.mostStars) put(picked.concat([{ title: it.title, from: it.from, cover: it.cover, link: it.link, born: it.born }]), picked.length)
        else Router.toast(qsTr("%1 at most").arg(Social.mostStars), "info")
    }
    Timer { id: later; interval: 400; onTriggered: sheet.find() }

    Column {
        visible: sheet.edits && sheet.picked.length > 0
        width: parent.width
        spacing: 10
        ListView {
            id: strip
            width: parent.width
            height: 72
            orientation: ListView.Horizontal
            spacing: 8
            boundsBehavior: Flickable.StopAtBounds
            model: sheet.picked
            delegate: TitleButton {
                id: tile
                required property var modelData
                required property int index
                item: modelData
                hasMenu: false
                width: 48
                height: 72
                radius: Math.round(8 * Theme.roundness)
                Accessible.checkable: true
                Accessible.checked: index === sheet.at
                onOpened: sheet.choose(index)
                background: null
                contentItem: Item {
                    Cover {
                        anchors.fill: parent
                        radius: tile.radius
                        source: tile.modelData.cover || ""
                        title: tile.modelData.title
                        titleSize: 9
                        titleMargin: 4
                        opacity: tile.index === sheet.at ? 1 : 0.6
                        Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: tile.radius
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.accent
                        visible: tile.index === sheet.at
                    }
                }
            }
        }
        Row {
            width: parent.width
            spacing: 6
            InlineField {
                id: line
                width: parent.width - parent.spacing - drop.width - (first.visible ? first.width + parent.spacing : 0)
                maximumLength: 140
                placeholderText: sheet.one ? qsTr("A line about %1").arg(sheet.one.title) : ""
                Accessible.name: placeholderText
                // (In place: the row above need not be built again.)
                onTextEdited: if (sheet.one) sheet.one.note = text
            }
            IconButton {
                id: first
                visible: sheet.at > 0
                diameter: line.height
                iconName: "star"
                tip: qsTr("Show first")
                onClicked: sheet.put([sheet.one].concat(sheet.picked.filter((p, i) => i !== sheet.at)), 0)
            }
            IconButton {
                id: drop
                diameter: line.height
                iconName: "x"
                tip: qsTr("Remove")
                onClicked: if (sheet.one) sheet.press(sheet.one)
            }
        }
    }
    SearchField {
        visible: sheet.edits
        width: parent.width
        text: sheet.query
        placeholderText: qsTr("Search characters")
        onTextEdited: { sheet.query = text; later.restart() }
        onSubmitted: sheet.find()
    }
    Grid {
        id: grid
        width: parent.width
        columns: Math.max(3, Math.floor((width + 12) / 116))
        columnSpacing: 12
        rowSpacing: 14
        Repeater {
            model: sheet.edits ? sheet.found : sheet.picked
            CoverCard {
                required property var modelData
                item: modelData
                subtitle: modelData.from || ""
                hasMenu: false
                animateIn: false
                titleLines: 1
                marked: sheet.edits && sheet.on[Social.starKey(modelData)] === true
                width: (grid.width - (grid.columns - 1) * grid.columnSpacing) / grid.columns
                onOpened: it => { if (sheet.edits) sheet.press(it); else if (it.link) App.openUrl(it.link) }
            }
        }
    }
    EmptyLine { visible: sheet.edits && !!sheet.task && !sheet.task.loading && sheet.found.length === 0; text: sheet.task?.error || qsTr("Nothing by that name") }
    actions: ScButton {
        visible: sheet.edits
        variant: "primary"
        text: qsTr("Save")
        loading: sheet.saving
        onClicked: {
            sheet.saving = true
            Social.setStars(sheet.picked, list => { sheet.saving = false; sheet.close(); sheet.saved(list) }, e => { sheet.saving = false; Router.toast(e, "error") })
        }
    }
}
