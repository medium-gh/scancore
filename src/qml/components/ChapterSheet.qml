import QtQuick
import Scancore

// What a comic's or a novel's chapter list shows and in which order, and
// what can be done with all of it at once. `book` is the SeriesPage.
SheetDialog {
    id: sheet
    property var book: null
    readonly property bool loads: !!book && !book.local && !book.onlineOnly && book.chapters.length > 0
    // (From the first moment on: looked up once it was open, it made the
    // sheet jump.)
    readonly property var batch: visible && loads ? ReadingTools.batch(book.eligibleChapters(book.chapters), book.downloads, book.progress)
                                                 : ({ missing: [], unread: [], failed: [] })
    readonly property bool grouped: !!book && book.scanlators.length > 1
    property bool hiding: false
    property bool ranking: false
    heading: qsTr("Chapters")
    gap: 12
    onClosed: hiding = ranking = false
    function load(list) { close(); book.download(list) }

    SheetChips {
        label: qsTr("List")
        options: !sheet.book || sheet.book.partOptions.length < 2 ? []
            : sheet.book.partOptions.map(p => ({ text: p.label, on: sheet.book.part === p.value, run: () => sheet.book.setChapterSetting("part", p.value) }))
    }
    SheetChips {
        label: qsTr("Order")
        options: !sheet.book ? [] : [
            { text: qsTr("Newest first"), on: sheet.book.descending, run: () => sheet.book.setChapterSetting("sort", "desc") },
            { text: qsTr("Oldest first"), on: !sheet.book.descending, run: () => sheet.book.setChapterSetting("sort", "asc") }]
    }
    SheetChips {
        label: qsTr("Show only")
        options: !sheet.book ? [] : [
            { text: qsTr("Unread"), on: sheet.book.onlyUnread, run: () => sheet.book.setChapterSetting("onlyUnread", sheet.book.onlyUnread ? null : true) },
            { text: qsTr("Downloaded"), visible: !sheet.book.local && !sheet.book.onlineOnly, on: sheet.book.onlyDownloaded, run: () => sheet.book.setChapterSetting("onlyDownloaded", sheet.book.onlyDownloaded ? null : true) },
            { text: qsTr("Bookmarked"), on: sheet.book.onlyBookmarked, run: () => sheet.book.setChapterSetting("onlyBookmarked", sheet.book.onlyBookmarked ? null : true) }]
    }
    SheetChips {
        visible: sheet.loads && present.length > 0
        label: qsTr("Download")
        options: {
            const left = sheet.batch.unread, missing = sheet.batch.missing, failed = sheet.batch.failed
            return [
                { text: qsTr("Retry %1 failed").arg(failed.length), visible: failed.length > 0, run: () => { sheet.close(); for (const id of failed) Downloads.retry(id) } },
                { text: qsTr("Next %1").arg(Math.min(5, left.length)), visible: left.length > 0, run: () => sheet.load(left.slice(0, 5)) },
                { text: qsTr("Next %1").arg(Math.min(10, left.length)), visible: left.length > 5, run: () => sheet.load(left.slice(0, 10)) },
                { text: qsTr("All unread, %1").arg(left.length), visible: left.length > 10, run: () => sheet.load(left) },
                { text: qsTr("Everything, %1").arg(missing.length), visible: missing.length > left.length, run: () => sheet.load(missing) }
            ]
        }
    }
    Column {
        width: parent.width
        SheetRow {
            id: aheadRow
            visible: sheet.loads
            readonly property int limit: { App.dependOn(Downloads.revision); return sheet.visible && sheet.loads ? Downloads.aheadLimit(sheet.book.seriesId) : 0 }
            property int chosen: -1
            iconName: "refresh-cw"
            text: qsTr("Download ahead")
            value: (chosen >= 0 ? chosen : limit) ? qsTr("%1 max").arg(chosen >= 0 ? chosen : limit) : qsTr("Off")
            onClicked: choices.openAt(aheadRow, aheadRow.width, aheadRow.height, [0, 10, 25].map(n => ({
                text: n ? qsTr("Next 2 on Wi-Fi · %1 max").arg(n) : qsTr("Off"), checked: n === (chosen >= 0 ? chosen : limit),
                run: () => { Downloads.setAheadLimit(sheet.book.seriesId, n); aheadRow.chosen = n } })))
        }
        SheetRow {
            id: groupRow
            visible: sheet.grouped
            iconName: "languages"
            text: qsTr("Translated by")
            value: sheet.book && sheet.book.scanlator || qsTr("Every group")
            onClicked: choices.openAt(groupRow, groupRow.width, groupRow.height,
                [{ text: qsTr("Every group"), checked: !sheet.book.scanlator, run: () => sheet.book.setChapterSetting("scanlator", null) }]
                .concat(sheet.book.scanlators.slice(0, 40).map(s => ({ text: s, checked: sheet.book.scanlator === s, run: () => sheet.book.setChapterSetting("scanlator", s) }))))
        }
        SheetRow {
            visible: !!sheet.book && sheet.book.media === "comic" && !sheet.book.local
            iconName: "layers"
            text: qsTr("Fill gaps from other sources")
            switches: true
            checked: !!sheet.book && sheet.book.chapterSettings.unifiedChapters === true
            enabled: !sheet.book?.task?.loading
            value: !checked ? "" : sheet.book.task?.loading ? qsTr("Checking…") : sheet.book.task?.result?.matchedSources ? String(sheet.book.task.result.matchedSources) : qsTr("None found")
            onClicked: {
                sheet.book.setChapterSetting("unifiedChapters", checked ? null : true)
                sheet.book.task = sheet.book.load()
            }
        }
        SheetRow {
            visible: sheet.grouped || (!!sheet.book && sheet.book.chapterSettings.completeOtherGroups === true)
            iconName: "check-check"
            text: qsTr("Mark other translations read")
            switches: true
            checked: !!sheet.book && sheet.book.chapterSettings.completeOtherGroups === true
            onClicked: sheet.book.setChapterSetting("completeOtherGroups", !checked)
        }
        SheetRow {
            visible: sheet.grouped || (!!sheet.book && sheet.book.hiddenScanlators.length > 0)
            iconName: "eye-off"
            text: qsTr("Hide groups")
            value: sheet.book && sheet.book.hiddenScanlators.length ? String(sheet.book.hiddenScanlators.length) : ""
            onClicked: sheet.hiding = !sheet.hiding
        }
        Reveal {
            id: hideFold
            open: sheet.hiding
            SheetChips {
                bottomPadding: 10
                // The groups here (most chapters first) and any hidden that have
                // none here now; a long tail stays out.
                options: !hideFold.visible || !sheet.book ? [] : sheet.book.scanlators.slice(0, 30).concat(sheet.book.hiddenScanlators.filter(s => sheet.book.scanlators.indexOf(s) < 0)).map(s => ({
                    text: s, on: sheet.book.hiddenScanlators.indexOf(s) >= 0,
                    run: () => {
                        const next = sheet.book.hiddenScanlators.filter(h => h !== s)
                        if (next.length === sheet.book.hiddenScanlators.length) next.push(s)
                        sheet.book.setChapterSetting("hiddenScanlators", next.length ? next : null)
                    }
                }))
            }
        }
        // Which group's copy the reader goes on with when a chapter is out
        // by more than one.
        SheetRow {
            visible: sheet.grouped
            iconName: "arrow-up-down"
            text: qsTr("Preferred groups")
            value: sheet.book && sheet.grouped && (sheet.book.chapterSettings.groupOrder || []).length ? sheet.book.groupOrder[0] : ""
            onClicked: sheet.ranking = !sheet.ranking
        }
        Reveal {
            id: rankFold
            open: sheet.ranking
            Repeater {
                model: rankFold.visible && sheet.book ? sheet.book.groupOrder.slice(0, 12) : []
                delegate: Item {
                    id: place
                    required property string modelData
                    required property int index
                    width: parent ? parent.width : 300
                    height: 40
                    Text {
                        x: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - ways.width - 8
                        text: (place.index + 1) + "   " + place.modelData
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        elide: Text.ElideRight
                    }
                    Row {
                        id: ways
                        anchors.right: parent.right
                        anchors.rightMargin: -8
                        anchors.verticalCenter: parent.verticalCenter
                        IconButton {
                            diameter: 38
                            iconName: "chevron-up"
                            enabled: place.index > 0
                            tip: qsTr("Higher")
                            onClicked: sheet.book.moveGroup(place.index, -1)
                        }
                        IconButton {
                            diameter: 38
                            iconName: "chevron-down"
                            enabled: place.index < Math.min(12, sheet.book.groupOrder.length) - 1
                            tip: qsTr("Lower")
                            onClicked: sheet.book.moveGroup(place.index, 1)
                        }
                    }
                }
            }
        }
        SheetRow {
            iconName: "layout-grid"
            text: qsTr("Show as a grid")
            switches: true
            checked: !!sheet.book && sheet.book.grid
            onClicked: sheet.book.setChapterSetting("layout", checked ? "list" : "grid")
        }
        SheetRow { iconName: "list-checks"; text: qsTr("Select chapters"); onClicked: { sheet.close(); sheet.book.startPicking() } }
        SheetRow {
            iconName: "check"
            text: qsTr("Mark all as read")
            onClicked: {
                sheet.close()
                Router.markUnits(Object.assign({}, sheet.book.series, { id: sheet.book.seriesId }), sheet.book.chapters, true)
            }
        }
        SheetRow {
            visible: !!sheet.book && sheet.book.filtersOn > 0
            iconName: "funnel-x"
            text: qsTr("Clear filters")
            onClicked: sheet.book.clearFilters()
        }
    }
    ActionMenu { id: choices; implicitWidth: 230 }
}
