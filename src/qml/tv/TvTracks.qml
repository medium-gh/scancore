import QtQuick
import Scancore

// Audio and subtitles side by side over the video, which plays on: a pick
// is heard and seen at once. Beside them what belongs to them (size,
// timing), each with its own choices. Up and Down in a list, Left and Right
// from one to the next.
Item {
    id: panel
    // NativePlayer.
    property Item np: null
    property bool open: false
    // One of the third list was picked: (section, all of them).
    signal more(var section, var all)
    signal closed()

    property var sections: []
    readonly property var lists: {
        const has = (key) => sections.find(s => s.key === key)
        const own = sections.filter(s => s.under === "audio" || s.under === "subtitles")
        return [has("audio"), has("subtitles"),
                own.length ? { key: "own", label: qsTr("Adjust"), choices: own.map(s => ({ label: s.label, detail: s.value || "", section: s })) } : null].filter(s => s && s.choices.length)
    }
    property int list: 0
    // Where the remote is in each of them.
    property var rows: ({})
    function rowOf(l) { return Math.max(0, Math.min((lists[l]?.choices.length || 1) - 1, rows[lists[l]?.key] ?? Math.max(0, lists[l]?.choices.findIndex(c => c.selected) ?? 0))) }
    function goTo(l, row) {
        const now = Object.assign({}, rows)
        now[lists[l].key] = Math.max(0, Math.min(lists[l].choices.length - 1, row))
        rows = now
        list = l
    }
    function refresh() { sections = np && np.settingsSections ? np.settingsSections() : [] }
    function show() {
        rows = ({})
        refresh()
        // On the subtitles, what is changed most; the audio without any.
        list = Math.max(0, lists.findIndex(l => l.key === "subtitles"))
        open = true
        forceActiveFocus()
    }
    function close() { open = false; closed() }
    function pick() {
        const choice = lists[list]?.choices[rowOf(list)]
        if (!choice) return
        if (choice.section) { more(choice.section, sections); return }
        choice.pick()
        again.restart()
    }
    // (The player says so once it has changed over.)
    Timer { id: again; interval: 120; onTriggered: panel.refresh() }
    Connections { target: panel.open && panel.np ? panel.np.player : null; function onTracksChanged() { again.restart() } }

    activeFocusOnTab: false
    readonly property bool tvOwnFocus: true
    Keys.onPressed: (event) => {
        const k = event.key
        if (k === Qt.Key_Up) goTo(list, rowOf(list) - 1)
        else if (k === Qt.Key_Down) goTo(list, rowOf(list) + 1)
        else if (k === Qt.Key_Left) { if (list > 0) list-- }
        else if (k === Qt.Key_Right) { if (list < lists.length - 1) list++ }
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Select) { if (!event.isAutoRepeat) pick() }
        else if (k === Qt.Key_Escape) close()
        else return
        event.accepted = true
    }

    property real shown: open ? 1 : 0
    Behavior on shown { NumberAnimation { duration: Tv.ms(420); easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive } }
    visible: shown > 0.01
    opacity: shown
    height: 640
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: 0.2; color: Qt.rgba(0, 0, 0, 0.74) }
            GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.94) }
        }
    }
    Row {
        x: 120
        y: 116 + 30 * (1 - panel.shown)
        spacing: 48
        Repeater {
            model: panel.lists.length
            Column {
                id: column
                required property int index
                readonly property var section: panel.lists[index] || ({ choices: [] })
                readonly property bool here: panel.list === index && panel.activeFocus
                width: index === 2 ? 480 : 520
                spacing: 16
                Text {
                    text: column.section.label || ""
                    color: column.here ? Tv.text : Tv.textMuted
                    font.family: Tv.display
                    font.pixelSize: 30
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                    Behavior on color { ColorAnimation { duration: Tv.quick } }
                }
                ListView {
                    id: view
                    x: -24
                    width: parent.width + 24
                    height: 6 * 66
                    clip: true
                    interactive: false
                    model: column.section.choices.length
                    readonly property int at: panel.rowOf(column.index)
                    contentY: Math.max(0, Math.min(count * 66 - height, (at - 3) * 66))
                    Behavior on contentY { NumberAnimation { duration: Tv.move; easing.type: Easing.OutCubic } }
                    delegate: Item {
                        id: row
                        required property int index
                        readonly property var choice: column.section.choices[index] || ({})
                        readonly property bool lit: column.here && view.at === index
                        width: view.width
                        height: 66
                        Rectangle {
                            width: parent.width
                            height: 62
                            radius: 18
                            color: Tv.focus
                            opacity: row.lit ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: Tv.quick } }
                        }
                        Icon {
                            id: tick
                            x: 24
                            y: 18
                            visible: row.choice.selected === true
                            name: "check"
                            size: 26
                            color: row.lit ? Tv.focusInk : Tv.text
                        }
                        Text {
                            x: row.choice.section ? 24 : 66
                            width: parent.width - x - 24 - (value.visible ? value.width + 16 : 0)
                            height: 62
                            verticalAlignment: Text.AlignVCenter
                            text: row.choice.label || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: row.lit ? Tv.focusInk : row.choice.selected ? Tv.text : Tv.textSoft
                            font.family: Tv.sans
                            font.pixelSize: 26
                            font.weight: row.choice.selected ? Font.DemiBold : Font.Medium
                            font.variableAxes: ({ "wght": row.choice.selected ? 600 : 500 })
                        }
                        Text {
                            id: value
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            visible: text.length > 0
                            width: Math.min(implicitWidth, 190)
                            height: 62
                            verticalAlignment: Text.AlignVCenter
                            text: row.choice.detail || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: row.lit ? Qt.rgba(Tv.focusInk.r, Tv.focusInk.g, Tv.focusInk.b, 0.62) : Tv.textMuted
                            font.family: Tv.sans
                            font.pixelSize: 22
                        }
                        TapHandler { onTapped: { panel.goTo(column.index, row.index); panel.pick() } }
                    }
                }
            }
        }
    }
}
