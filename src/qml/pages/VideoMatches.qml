import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What the reader's own videos were found to be, a row for each season: the
// ones nothing sure was found for first. One press takes the likeliest title,
// or picks another one, for all the files of that season.
Item {
    id: page
    // "open", "found" or "off"; "" until something is known.
    property string shown: ""
    property var task: null
    property var rows: []
    readonly property var parts: ({
        open: rows.filter(r => r.state === "open" || r.state === "waits"),
        found: rows.filter(r => r.state === "found"),
        off: rows.filter(r => r.state === "off")
    })
    readonly property string part: shown || (parts.open.length || !rows.length ? "open" : "found")

    function reload() { task = OwnVideos.rows() }
    Connections {
        target: page.task
        function onFinished() { page.rows = Array.from(page.task.result || []) }
    }
    Connections {
        target: OwnVideos
        function onFound() { again.restart() }
        function onChanged() { if (!OwnVideos.looking) again.restart() }
    }
    Timer { id: again; interval: 300; onTriggered: page.reload() }
    // (Files come and go while it is open in the background.)
    onVisibleChanged: if (visible) again.restart()
    Component.onCompleted: { reload(); OwnVideos.look() }

    function files(row) {
        return row.episodes && !row.film ? qsTr("Episodes %1").arg(row.episodes)
            : row.files === 1 ? qsTr("1 file") : qsTr("%1 files").arg(row.files)
    }
    function named(row) { return row.season > 0 ? row.title + " · " + qsTr("Season %1").arg(row.season) : row.title }
    function likeliest(row) { return row.state === "open" && row.season <= 0 && row.maybe && row.maybe.length ? row.maybe[0] : null }
    function said(t) { return [t.title, t.year || "", t.episodes > 1 ? qsTr("%1 episodes").arg(t.episodes) : Router.word(t.format)].filter(Boolean).join(" · ") }

    LazyPanel {
        id: picking
        MatchSheet { file: true }
    }
    function pick(row) {
        const sheet = picking.get()
        sheet.seriesId = row.seriesId
        sheet.show = row.title
        sheet.season = row.season
        sheet.open()
    }

    ListView {
        id: list
        anchors.fill: parent
        flickDeceleration: Motion.flickDeceleration
        maximumFlickVelocity: Motion.flickVelocity
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScScrollBar {}
        WheelScroll {}
        bottomMargin: 40 + GlassScene.clearance
        cacheBuffer: 800
        reuseItems: true
        model: page.parts[page.part]
        header: Column {
            width: list.width
            bottomPadding: 10
            spacing: 14
            PageHeader {
                title: qsTr("Your videos")
                note: OwnVideos.looking && OwnVideos.total > 0 ? qsTr("%1 of %2").arg(OwnVideos.done + 1).arg(OwnVideos.total) : ""
                showBack: true
                keepBeside: true
                IconButton {
                    iconName: "refresh-cw"
                    tip: qsTr("Look again")
                    enabled: !OwnVideos.looking
                    opacity: enabled ? 1 : 0.4
                    onClicked: OwnVideos.look(true)
                }
            }
            ChipRow {
                visible: page.rows.length > 0
                Repeater {
                    model: [{ key: "open", text: qsTr("To check") }, { key: "found", text: qsTr("Found") }, { key: "off", text: qsTr("Left alone") }]
                    Chip {
                        required property var modelData
                        text: modelData.text + " " + page.parts[modelData.key].length
                        selected: page.part === modelData.key
                        onClicked: page.shown = modelData.key
                    }
                }
            }
        }
        delegate: AbstractButton {
            id: row
            required property var modelData
            readonly property var maybe: page.likeliest(modelData)
            readonly property var match: modelData.match || null
            width: list.width
            height: 84
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            Accessible.name: [page.named(modelData), about.text, gone.text].filter(Boolean).join(", ")
            onClicked: page.pick(modelData)
            background: Rectangle {
                anchors.fill: parent
                anchors.leftMargin: Theme.gutter - 10
                anchors.rightMargin: Theme.gutter - 10
                radius: Theme.radiusMd
                color: Theme.alpha(Theme.text, row.pressed ? 0.08 : row.hovered || row.visualFocus ? 0.05 : 0)
            }
            contentItem: Item {
                Cover {
                    id: art
                    x: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    width: 46
                    height: 66
                    radius: 7
                    source: (row.match || row.maybe || {}).cover || ""
                    // (Not sure of it.)
                    opacity: row.match ? 1 : 0.5
                }
                Column {
                    anchors.left: art.right
                    anchors.leftMargin: 14
                    anchors.right: yes.visible ? yes.left : parent.right
                    anchors.rightMargin: yes.visible ? 8 : Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 3
                    Text {
                        width: parent.width
                        text: page.named(row.modelData)
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(15 * Theme.textScale)
                        font.weight: Font.Medium
                    }
                    Text {
                        id: about
                        width: parent.width
                        text: row.match ? [row.match.title && row.match.title !== row.modelData.title ? row.match.title : "", page.files(row.modelData)].filter(Boolean).join(" · ")
                            : row.maybe ? qsTr("Maybe %1").arg(page.said(row.maybe))
                            : [page.files(row.modelData), row.modelData.state === "waits" && OwnVideos.looking ? qsTr("Looking…") : ""].filter(Boolean).join(" · ")
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                    Text {
                        id: gone
                        visible: text.length > 0
                        width: parent.width
                        text: row.modelData.missing ? qsTr("Not in the folder: %1").arg(row.modelData.missing) : ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Theme.warning
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                }
                ScButton {
                    id: yes
                    visible: !!row.maybe
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    compact: true
                    text: qsTr("Take it")
                    onClicked: OwnVideos.choose(row.modelData.seriesId, 0, { anilistId: row.maybe.anilistId, title: row.maybe.title })
                }
            }
        }
        StateView {
            within: list
            task: page.rows.length ? null : page.task
            empty: !!page.task && page.task.done && page.parts[page.part].length === 0
            emptyTitle: page.rows.length ? page.part === "open" ? qsTr("Nothing left to check") : qsTr("Nothing here yet") : qsTr("No videos in your folders")
            onRetry: page.reload()
        }
    }
}
