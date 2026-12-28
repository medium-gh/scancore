import QtQuick
import Scancore

// What to take along where there is no network: the next chapters and
// episodes of what was read and watched last, a few of each at one press.
SheetDialog {
    id: sheet
    heading: qsTr("For a trip")
    gap: 18
    property int comics: 5
    property int novels: 10
    property int episodes: 2
    // Left at home.
    property var off: ({})
    // All there could be, for the choices worth asking about.
    property var there: []
    property var titles: []
    readonly property var going: titles.filter(t => !off[t.id])
    readonly property int count: going.reduce((n, t) => n + t.units.length, 0)
    readonly property var medias: Array.from(new Set(there.map(t => t.media)))

    function plan() { titles = Downloads.trip({ comic: comics, novel: novels, anime: episodes }, 12) }
    function start() {
        there = Downloads.trip({ comic: 1, novel: 1, anime: 1 }, 24)
        off = ({})
        plan()
        open()
    }
    function pack() {
        const n = count
        for (const t of going)
            if (t.units.length) Downloads.enqueue({ id: t.id, title: t.title, media: t.media, cover: t.cover, source: t.source, sourceUrl: t.sourceUrl }, t.units)
        close()
        Router.toast(Downloads.waiting || Downloads.paused ? qsTr("%1 in the queue").arg(n) : qsTr("Downloading %1").arg(n), "success")
    }
    function choices(name, values) {
        return values.map(n => ({ text: n ? String(n) : qsTr("None"), on: sheet[name] === n, run: () => { sheet[name] = n; sheet.plan() } }))
    }

    SheetChips { visible: sheet.medias.includes("comic"); label: qsTr("Chapters of each comic"); options: sheet.choices("comics", [0, 3, 5, 10, 20]) }
    SheetChips { visible: sheet.medias.includes("novel"); label: qsTr("Chapters of each novel"); options: sheet.choices("novels", [0, 5, 10, 25, 50]) }
    SheetChips { visible: sheet.medias.includes("anime"); label: qsTr("Episodes of each show"); options: sheet.choices("episodes", [0, 1, 2, 3, 5]) }

    Grid {
        id: covers
        visible: sheet.titles.length > 0
        width: parent.width
        columns: Math.max(4, Math.floor((width + 10) / 78))
        columnSpacing: 10
        rowSpacing: 14
        topPadding: 4
        Repeater {
            model: sheet.titles
            Item {
                id: one
                required property var modelData
                readonly property bool goes: !sheet.off[modelData.id]
                readonly property int more: modelData.units.length
                width: (covers.width - (covers.columns - 1) * covers.columnSpacing) / covers.columns
                height: Math.round(width * 1.45) + 24
                activeFocusOnTab: true
                Accessible.role: Accessible.CheckBox
                Accessible.name: modelData.title + ", " + under.text
                Accessible.checked: goes
                Accessible.onPressAction: flip()
                Keys.onSpacePressed: flip()
                Keys.onReturnPressed: flip()
                function flip() { sheet.off = Object.assign({}, sheet.off, { [modelData.id]: goes }) }
                Cover {
                    width: parent.width
                    height: parent.height - 24
                    radius: Math.round(10 * Theme.roundness)
                    source: one.modelData.cover || ""
                    referer: Router.refererOf(one.modelData)
                    title: one.modelData.title || ""
                    titleSize: 9
                    titleMargin: 5
                    opacity: one.goes ? 1 : 0.35
                    Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                }
                Rectangle {
                    visible: one.activeFocus
                    width: parent.width
                    height: parent.height - 24
                    radius: Math.round(10 * Theme.roundness)
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accent
                }
                Text {
                    id: under
                    anchors.bottom: parent.bottom
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    // (What is here already needs nothing.)
                    text: !one.goes ? "–" : one.more ? String(one.more) : qsTr("Here")
                    color: one.goes && one.more ? Theme.text : Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.Medium
                }
                TapHandler { onTapped: one.flip() }
            }
        }
    }
    EmptyLine { visible: sheet.titles.length === 0; text: qsTr("Nothing being read or watched") }

    actions: ScButton {
        visible: sheet.titles.length > 0
        variant: "primary"
        iconName: "download"
        enabled: sheet.count > 0
        text: sheet.count > 0 ? qsTr("Download %1").arg(sheet.count) : qsTr("All here")
        onClicked: sheet.pack()
    }
}
