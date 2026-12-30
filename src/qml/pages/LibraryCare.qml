import QtQuick
import QtQuick.Controls.Basic
import Scancore

// What the library needs: sources that stopped answering or updating, with
// a move to another source one tap away, and series saved twice, to merge.
Item {
    id: page
    property var task: Upkeep.report()
    readonly property var report: task && task.ok ? task.result : ({ gaps: [], sources: [], failing: [], stalled: [], duplicates: [] })
    // Long lists show their first rows until asked: a big library can have
    // hundreds of series on a source that stopped.
    readonly property int firstRows: 20
    property var expanded: ({})
    function capped(list, key) { return expanded[key] ? list : list.slice(0, firstRows) }
    component ShowAll: ScButton {
        property string listKey
        property int total: 0
        visible: total > page.firstRows
        x: Theme.gutter
        variant: "ghost"
        text: page.expanded[listKey] ? qsTr("Show fewer") : qsTr("Show all %1").arg(total)
        onClicked: page.expanded = Object.assign({}, page.expanded, { [listKey]: !page.expanded[listKey] })
    }
    property var choices: Sync.positionChoices()
    readonly property bool empty: !choices.length && report.gaps.length + report.sources.length + report.failing.length + report.stalled.length + report.duplicates.length === 0
    // The series to keep in each duplicate group, by group index.
    property var keep: ({})
    property var mergeTask: null

    function reload() { choices = Sync.positionChoices(); task = Upkeep.report() }
    // Library changes come every couple of seconds while reading (progress):
    // a page out of sight (another section, under a reader or the player)
    // only notes them and reloads once it shows again.
    property bool libraryStale: false
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; reloadTimer.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) reloadTimer.restart(); else page.libraryStale = true }
    }
    Timer { id: reloadTimer; interval: 600; onTriggered: page.reload() }

    function sourceLabel(row) {
        const name = row.media === "novel" ? (Novels.sources().find(x => x.key === row.source) || {}).label : Comics.sourceLabel(row.source)
        if (name && name !== row.source) return name
        return Extensions.offering(row.source).source
            || (/^[a-z]+:./.test(row.source) ? qsTranslate("SourcesSettings", "Unknown extension") : row.source)
    }
    function entry(row) {
        return { id: row.id, media: row.media, title: row.title, cover: row.cover || "", source: row.source,
                 sourceLabel: sourceLabel(row), sourceUrl: row.sourceUrl, extra: row.extra || {} }
    }
    function move(rows) { migrate.start(rows.map(r => entry(r))) }
    // By default the copy read furthest stays.
    function keptIn(group, index) {
        if (keep[index]) return keep[index]
        return group.slice().sort((a, b) => b.read - a.read || b.units - a.units)[0].id
    }
    function merge(group, index) {
        const keepId = keptIn(group, index)
        mergeTask = Upkeep.merge(keepId, group.map(r => r.id).filter(id => id !== keepId))
        mergeTask.finished.connect(() => Router.toast(qsTr("Merged"), "success"))
        mergeTask.failed.connect((error) => Router.toast(error, "error"))
    }

    function formatHealthReport(choicesList, rep) {
        const c = choicesList || []
        const r = rep || ({ gaps: [], sources: [], failing: [], stalled: [], duplicates: [] })
        const lines = [
            "SCANCORE Library Health Report",
            "Sync conflicts: " + c.length,
            "Offline gaps: " + (r.gaps || []).length,
            "Dead sources: " + (r.sources || []).length,
            "Not answering: " + (r.failing || []).length,
            "Stopped updating: " + (r.stalled || []).length,
            "Duplicate groups: " + (r.duplicates || []).length
        ]
        if ((r.sources || []).length > 0) {
            lines.push("", "Dead sources:")
            for (const s of r.sources.slice(0, 15))
                lines.push("- " + sourceLabel(s) + " (" + s.count + " series, " + s.days + " days)")
        }
        return lines.join("\n")
    }
    readonly property var sourceBreakdown: {
        App.dependOn(Library.revision)
        const out = []
        const kinds = [
            { media: "comic", label: qsTr("Comics") },
            { media: "novel", label: qsTr("Novels") },
            { media: "anime", label: qsTranslate("ShowsPage", "Shows") }
        ]
        for (let i = 0; i < kinds.length; i++) {
            const k = kinds[i]
            const counts = Library.sourceCounts(k.media) || {}
            const keys = Object.keys(counts)
            for (let j = 0; j < keys.length; j++) {
                const key = keys[j]
                const n = Number(counts[key] || 0)
                if (n > 0) {
                    out.push({
                        media: k.media,
                        mediaLabel: k.label,
                        source: key,
                        label: page.sourceLabel({ media: k.media, source: key }),
                        count: n
                    })
                }
            }
        }
        out.sort((a, b) => b.count - a.count || a.label.localeCompare(b.label))
        return out
    }
    property bool allSourcesShown: false

    MigrateDialog {
        id: migrate
        onMigrated: page.reload()
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60

        Column {
            id: column
            width: parent.width
            spacing: 18

            PageHeader {
                title: qsTr("Library health")
                showBack: true
                ScButton {
                    text: qsTr("Copy summary")
                    iconName: "copy"
                    variant: "ghost"
                    compact: true
                    enabled: page.task && page.task.ok
                    onClicked: {
                        App.copy(page.formatHealthReport(page.choices, page.report))
                        Router.toast(qsTr("Health report copied"), "success")
                    }
                }
                ScButton {
                    text: qsTr("Recount")
                    iconName: "check-check"
                    variant: "ghost"
                    compact: true
                    onClicked: {
                        Upkeep.recount()
                        Router.toast(qsTr("Badge count refreshed"), "info")
                    }
                }
                ScButton {
                    text: qsTr("Refresh")
                    iconName: "refresh-cw"
                    variant: "ghost"
                    compact: true
                    onClicked: page.reload()
                }
            }

            Flow {
                visible: !page.empty
                x: Theme.gutter
                width: column.width - 2 * Theme.gutter
                spacing: 8
                Repeater {
                    model: [
                        { label: qsTr("Conflicts"), count: page.choices.length, color: Theme.warning },
                        { label: qsTr("Offline gaps"), count: page.report.gaps.length, color: Theme.accent },
                        { label: qsTr("Dead sources"), count: page.report.sources.length, color: Theme.danger },
                        { label: qsTr("Failing"), count: page.report.failing.length, color: Theme.danger },
                        { label: qsTr("Stalled"), count: page.report.stalled.length, color: Theme.warning },
                        { label: qsTr("Duplicates"), count: page.report.duplicates.length, color: Theme.textMuted }
                    ].filter(item => item.count > 0)
                    Rectangle {
                        required property var modelData
                        height: 28
                        width: chipText.implicitWidth + 20
                        radius: 14
                        color: Theme.alpha(modelData.color, 0.14)
                        Text {
                            id: chipText
                            anchors.centerIn: parent
                            text: modelData.label + ": " + modelData.count
                            color: modelData.color
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }

            SettingsGroup {
                visible: page.sourceBreakdown.length > 0
                x: Theme.gutter
                width: column.width - 2 * Theme.gutter
                title: qsTr("Sources in library")
                note: page.sourceBreakdown.length === 1 ? qsTr("1 active source") : qsTr("%1 active sources").arg(page.sourceBreakdown.length)
                Flow {
                    x: 16
                    width: parent.width - 32
                    topPadding: 10
                    bottomPadding: 12
                    spacing: 8
                    Repeater {
                        model: page.allSourcesShown ? page.sourceBreakdown : page.sourceBreakdown.slice(0, 20)
                        Rectangle {
                            required property var modelData
                            height: 28
                            width: srcText.implicitWidth + 20
                            radius: 14
                            color: Theme.surface2
                            border.width: 1
                            border.color: Theme.border
                            Text {
                                id: srcText
                                anchors.centerIn: parent
                                text: modelData.label + " · " + modelData.count
                                textFormat: Text.PlainText
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.features: { "tnum": 1 }
                            }
                        }
                    }
                    ScButton {
                        visible: page.sourceBreakdown.length > 20
                        compact: true
                        variant: "ghost"
                        text: page.allSourcesShown ? qsTr("Show fewer") : qsTr("Show all %1").arg(page.sourceBreakdown.length)
                        onClicked: page.allSourcesShown = !page.allSourcesShown
                    }
                }
            }

            Repeater {
                model: page.choices
                Column {
                    required property var modelData
                    x: Theme.gutter
                    width: column.width - x * 2
                    function resolve(previous) {
                        if (!Sync.choosePosition(modelData.token, previous)) Router.toast(qsTr("Position changed"))
                        page.choices = Sync.positionChoices()
                    }
                    Text {
                        width: parent.width
                        text: modelData.title + " · " + modelData.unit
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: Theme.text
                    }
                    Flow {
                        width: parent.width
                        ScButton { text: qsTr("Restore %1%").arg(Math.round(modelData.before * 100)); onClicked: parent.parent.resolve(true) }
                        ScButton { text: qsTr("Keep synced %1%").arg(Math.round(modelData.after * 100)); variant: "ghost"; onClicked: parent.parent.resolve(false) }
                    }
                }
            }
            Repeater {
                model: page.capped(page.report.gaps, "gaps")
                ScButton {
                    required property var modelData
                    width: column.width - 2 * Theme.gutter
                    x: Theme.gutter
                    text: qsTr("%1 · Offline gap %2–%3").arg(modelData.title).arg(modelData.first).arg(modelData.last)
                    variant: "ghost"
                    onClicked: Router.openSeries(Library.seriesRow(modelData.id))
                }
            }
            ShowAll { listKey: "gaps"; total: page.report.gaps.length }
            // ---------------------------------------------- whole sources
            Repeater {
                model: page.capped(page.report.sources, "sources")
                Rectangle {
                    id: sourceCard
                    required property var modelData
                    x: Theme.gutter
                    width: column.width - 2 * Theme.gutter
                    height: sourceRow.height + 28
                    radius: Theme.radiusLg
                    color: Theme.alpha(Theme.warning, 0.08)
                    border.width: 1
                    border.color: Theme.alpha(Theme.warning, 0.35)
                    Item {
                        id: sourceRow
                        x: 16
                        y: 14
                        width: parent.width - 32
                        height: Math.max(sourceTexts.height, sourceActions.height)
                        Column {
                            id: sourceTexts
                            anchors.left: parent.left
                            anchors.right: sourceActions.left
                            anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: qsTr("%1 has not answered for %2 days").arg(page.sourceLabel(sourceCard.modelData)).arg(sourceCard.modelData.days)
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textMd
                                font.weight: Font.DemiBold
                            }
                            Text {
                                width: parent.width
                                wrapMode: Text.Wrap
                                text: sourceCard.modelData.count === 1 ? qsTr("1 series of yours is on it. Moving it keeps what you read.")
                                    : qsTr("%1 series of yours are on it. Moving them keeps what you read.").arg(sourceCard.modelData.count)
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                            }
                        }
                        Column {
                            id: sourceActions
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            InstallSource {
                                id: installSource
                                anchors.right: parent.right
                                variant: "primary"
                                compact: true
                                sourceKey: sourceCard.modelData.source
                            }
                            ScButton {
                                anchors.right: parent.right
                                variant: installSource.visible ? "secondary" : "primary"
                                compact: true
                                text: qsTr("Move them")
                                onClicked: page.move(sourceCard.modelData.series)
                            }
                        }
                    }
                }
            }
            ShowAll { listKey: "sources"; total: page.report.sources.length }

            // ---------------------------------------------- single series
            Component {
                id: seriesRow
                Item {
                    id: rowItem
                    property var row: ({})
                    property string line: ""
                    property string action: qsTr("Move")
                    readonly property var alternatives: Upkeep.alternatives(row.id || "")
                    width: column.width - 2 * Theme.gutter
                    height: 76
                    Cover {
                        id: rowCover
                        anchors.verticalCenter: parent.verticalCenter
                        width: 42
                        height: 60
                        radius: 8
                        source: rowItem.row.cover || ""
                    }
                    Column {
                        anchors.left: rowCover.right
                        anchors.leftMargin: 14
                        anchors.right: rowActions.left
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: rowItem.row.title || ""
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                        }
                        Text {
                            width: parent.width
                            elide: Text.ElideRight
                            text: rowItem.line
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                    Row {
                        id: rowActions
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        // A source it was merged from: straight back to it.
                        ScButton {
                            visible: rowItem.alternatives.length > 0 && !Theme.compact
                            compact: true
                            variant: "ghost"
                            text: qsTr("Back to %1").arg(page.sourceLabel(Object.assign({ media: rowItem.row.media }, rowItem.alternatives[0] || {})))
                            onClicked: {
                                const t = Library.migrate(rowItem.row.id, rowItem.alternatives[0].id, {})
                                t.finished.connect(() => Router.toast(qsTr("Moved"), "success"))
                                t.failed.connect((error) => Router.toast(error, "error"))
                            }
                        }
                        ScButton {
                            compact: true
                            text: rowItem.action
                            onClicked: page.move([rowItem.row])
                        }
                    }
                }
            }

            Column {
                visible: page.report.failing.length > 0
                width: column.width
                Column {
                    width: parent.width
                    spacing: 4
                    Text {
                        x: Theme.gutter
                        text: qsTr("Not answering")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textXl
                        font.weight: Font.DemiBold
                    }
                    ShowAll { listKey: "failing"; total: page.report.failing.length }
                    Repeater {
                        model: page.capped(page.report.failing, "failing")
                        Loader {
                            required property var modelData
                            x: Theme.gutter
                            sourceComponent: seriesRow
                            onLoaded: {
                                item.row = modelData
                                item.line = [page.sourceLabel(modelData), qsTr("failing for %1 days").arg(modelData.days)].join(" · ")
                            }
                        }
                    }
                }
            }

            Column {
                visible: page.report.stalled.length > 0
                width: column.width
                Column {
                    width: parent.width
                    spacing: 4
                    Text {
                        x: Theme.gutter
                        text: qsTr("Stopped updating")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textXl
                        font.weight: Font.DemiBold
                    }
                    Text {
                        x: Theme.gutter
                        width: column.width - 2 * Theme.gutter
                        wrapMode: Text.Wrap
                        text: qsTr("No new chapters for months. Another source may be ahead.")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                    ShowAll { listKey: "stalled"; total: page.report.stalled.length }
                    Repeater {
                        model: page.capped(page.report.stalled, "stalled")
                        Loader {
                            required property var modelData
                            x: Theme.gutter
                            sourceComponent: seriesRow
                            onLoaded: {
                                item.row = modelData
                                item.action = Theme.compact ? qsTr("Move") : qsTr("Look elsewhere")
                                item.line = [page.sourceLabel(modelData), qsTr("nothing new for %1 days").arg(modelData.days)].join(" · ")
                            }
                        }
                    }
                }
            }

            // ---------------------------------------------- duplicates
            Column {
                visible: page.report.duplicates.length > 0
                width: column.width
                Column {
                    width: parent.width
                    spacing: 10
                    Text {
                        x: Theme.gutter
                        text: qsTr("Saved twice")
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textXl
                        font.weight: Font.DemiBold
                    }
                    Text {
                        x: Theme.gutter
                        width: column.width - 2 * Theme.gutter
                        wrapMode: Text.Wrap
                        text: qsTr("The same series on several sources. Merge keeps all progress.")
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                    ShowAll { listKey: "duplicates"; total: page.report.duplicates.length }
                    Repeater {
                        model: page.capped(page.report.duplicates, "duplicates")
                        Rectangle {
                            id: group
                            required property var modelData
                            required property int index
                            readonly property string kept: page.keptIn(modelData, index)
                            x: Theme.gutter
                            width: column.width - 2 * Theme.gutter
                            height: groupColumn.height + 24
                            radius: Theme.radiusLg
                            color: Theme.surface
                            border.width: 1
                            border.color: Theme.border
                            Column {
                                id: groupColumn
                                x: 12
                                y: 12
                                width: parent.width - 24
                                spacing: 4
                                Repeater {
                                    model: group.modelData
                                    AbstractButton {
                                        id: copy
                                        required property var modelData
                                        readonly property bool chosen: group.kept === modelData.id
                                        width: groupColumn.width
                                        height: 64
                                        hoverEnabled: true
                                        onClicked: {
                                            const next = Object.assign({}, page.keep)
                                            next[group.index] = modelData.id
                                            page.keep = next
                                        }
                                        background: Rectangle {
                                            radius: Theme.radiusMd
                                            color: copy.chosen ? Theme.alpha(Theme.accent, 0.10) : copy.hovered ? Theme.surface2 : "transparent"
                                            border.width: copy.chosen ? 1 : 0
                                            border.color: Theme.alpha(Theme.accent, 0.45)
                                        }
                                        contentItem: Row {
                                            leftPadding: 8
                                            spacing: 12
                                            Cover {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: 34
                                                height: 48
                                                radius: 6
                                                source: copy.modelData.cover || ""
                                            }
                                            Column {
                                                anchors.verticalCenter: parent.verticalCenter
                                                width: copy.width - 8 - 34 - 12 - 90
                                                spacing: 2
                                                Text {
                                                    width: parent.width
                                                    elide: Text.ElideRight
                                                    text: copy.modelData.title
                                                    color: Theme.text
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.textMd
                                                    font.weight: Font.Medium
                                                }
                                                Text {
                                                    width: parent.width
                                                    elide: Text.ElideRight
                                                    text: [page.sourceLabel(copy.modelData),
                                                           qsTr("%1 of %2 read").arg(copy.modelData.read).arg(copy.modelData.units)].join(" · ")
                                                    color: Theme.textMuted
                                                    font.family: Theme.fontSans
                                                    font.pixelSize: Theme.textSm
                                                }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                visible: copy.chosen
                                                text: qsTr("Keep")
                                                color: Theme.accent
                                                font.family: Theme.fontSans
                                                font.pixelSize: Theme.textSm
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }
                                }
                                Row {
                                    anchors.right: parent.right
                                    spacing: 8
                                    topPadding: 4
                                    ScButton {
                                        compact: true
                                        variant: "ghost"
                                        text: qsTr("Not the same")
                                        onClicked: { Upkeep.keepApart(group.modelData.map(r => r.id)); page.reload() }
                                    }
                                    ScButton {
                                        compact: true
                                        variant: "primary"
                                        text: qsTr("Merge")
                                        loading: page.mergeTask !== null && page.mergeTask.loading
                                        onClicked: page.merge(group.modelData, group.index)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            StateView {
                width: parent.width
                within: flick
                end: 60
                task: page.task
                empty: page.task && page.task.ok && page.empty
                emptyTitle: qsTr("All is well")
                onRetry: page.reload()
            }
        }
    }
}
