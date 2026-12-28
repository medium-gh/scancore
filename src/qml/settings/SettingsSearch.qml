import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Settings found by a search: each with where it is, the words found
// marked, and its switch or choices to change it right here.
Column {
    id: root
    property string query: ""
    // SettingsIndex's rows, and the categories (SettingsPage.sections).
    property var entries: []
    property var sections: []
    property int limit: 12
    signal opened(string cat, string group)

    function section(key) { return sections.find(s => s.key === key) }
    function shown(e) {
        if (!section(e.cat)) return false
        switch (e.only || "") {
        case "desktop": return !App.mobile
        case "mobile": return App.mobile
        case "pairs": return Theme.pairs
        case "windows": return App.platform === "windows"
        case "android": return App.platform === "android"
        case "notandroid": return App.platform !== "android"
        case "ios": return App.platform === "ios"
        }
        return true
    }
    readonly property var results: {
        const q = query.trim().toLowerCase()
        if (!q) return []
        const out = []
        for (const e of entries) {
            if (!shown(e)) continue
            const title = qsTranslate(e.ctx, e.title)
            const group = e.group ? qsTranslate(e.groupCtx, e.group) : ""
            const desc = e.desc ? qsTranslate(e.descCtx, e.desc) : ""
            const s = section(e.cat)
            const hay = (title + " " + group + " " + desc + " " + s.title).toLowerCase()
            if (!hay.includes(q)) continue
            // Titles that match first.
            out.push({ e: e, title: title, crumb: s.title + (group ? " · " + group : ""), tint: s.tint, rank: title.toLowerCase().includes(q) ? 0 : 1 })
        }
        // Categories themselves (also by their keywords): open them.
        for (const s of sections)
            if ((s.title + " " + s.keywords).toLowerCase().includes(q))
                out.push({ e: { cat: s.key }, title: s.title, crumb: "", tint: s.tint, rank: s.title.toLowerCase().includes(q) ? 0 : 2, category: true })
        out.sort((a, b) => a.rank - b.rank)
        return out.slice(0, limit)
    }
    readonly property int count: results.length

    function esc(t) { return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function marked(text) {
        const q = query.trim().toLowerCase()
        const i = q ? text.toLowerCase().indexOf(q) : -1
        if (i < 0) return esc(text)
        return esc(text.slice(0, i)) + "<span style=\"background-color:" + Theme.alpha(Theme.accent, 0.35) + "\">"
            + esc(text.slice(i, i + q.length)) + "</span>" + esc(text.slice(i + q.length))
    }

    spacing: 0

    Rectangle {
        width: parent.width
        height: list.height
        visible: root.count > 0
        radius: Theme.radiusLg + 6
        color: Theme.glass ? "transparent" : Theme.surface
        border.width: Theme.glass ? 0 : 1
        border.color: Theme.border
        GlassCard { radius: parent.radius; tint: 0.5 }
        clip: true

        Column {
            id: list
            width: parent.width
            Repeater {
                model: root.results
                Item {
                    id: result
                    required property var modelData
                    required property int index
                    readonly property var e: modelData.e
                    readonly property bool hasSeg: !!e.seg && !e.conditional
                    readonly property bool hasToggle: !!e.toggle && !e.conditional
                    width: list.width
                    height: body.height + 26

                    Rectangle {
                        visible: result.index > 0
                        x: 16
                        width: parent.width - 32
                        height: 1
                        color: Theme.border
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: Theme.alpha(Theme.text, open.pressed ? 0.06 : open.hovered ? 0.03 : 0)
                    }
                    AbstractButton {
                        id: open
                        anchors.fill: parent
                        hoverEnabled: true
                        Accessible.name: result.modelData.title
                        onClicked: root.opened(result.e.cat, result.e.group || "")
                    }
                    Column {
                        id: body
                        x: 16
                        y: 13
                        width: parent.width - 32
                        spacing: 10
                        Row {
                            width: parent.width
                            spacing: 12
                            Column {
                                width: parent.width - (result.hasToggle ? toggle.width + parent.spacing : 0) - (chevron.visible ? 18 + parent.spacing : 0)
                                spacing: 2
                                Text {
                                    width: parent.width
                                    visible: text.length > 0
                                    text: result.modelData.crumb
                                    color: result.modelData.tint
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textXs + 1
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    text: root.marked(result.modelData.title)
                                    textFormat: Text.RichText
                                    color: Theme.text
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textMd + 1
                                    font.weight: Font.Medium
                                    wrapMode: Text.Wrap
                                }
                            }
                            Toggle {
                                id: toggle
                                visible: result.hasToggle
                                anchors.verticalCenter: parent.verticalCenter
                                checked: result.hasToggle ? (result.e.toggle.def ? App.settings[result.e.toggle.key] !== false : App.settings[result.e.toggle.key] === true) : false
                                onToggled: App.setSetting(result.e.toggle.key, checked)
                            }
                            Icon {
                                id: chevron
                                visible: !result.hasToggle
                                anchors.verticalCenter: parent.verticalCenter
                                name: "chevron-right"
                                size: 18
                                color: Theme.textFaint
                            }
                        }
                        Segmented {
                            visible: result.hasSeg
                            width: parent.width
                            fill: true
                            options: result.hasSeg ? result.e.seg.options.map(o => ({ value: o.value, label: qsTranslate(o.ctx, o.label) })) : []
                            value: result.hasSeg ? (App.settings[result.e.seg.key] ?? result.e.seg.def) : ""
                            onPicked: (v) => App.setSetting(result.e.seg.key, v)
                        }
                    }
                }
            }
        }
    }

    Text {
        visible: root.count === 0 && root.query.trim().length > 0
        width: parent.width
        topPadding: 28
        bottomPadding: 28
        horizontalAlignment: Text.AlignHCenter
        text: qsTr("Nothing matches")
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
}
