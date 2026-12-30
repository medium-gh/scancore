import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Everything read or watched, by the day it was.
Item {
    id: page
    property string media: ""
    property string filter: ""
    property string statusFilter: "all"
    property string rangeFilter: "all"
    property bool searching: false
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: filter.length > 0
    readonly property Flickable scroller: list
    readonly property var keeps: ["media"]
    property var task: Library.history("", 300)

    function search(text) { head.field.text = text }

    // The last result, kept while a refresh runs.
    property var all: []
    Connections {
        target: page.task
        function onFinished() { page.all = Router.keepTask(page.all, page.task) }
    }

    // Library changes come every couple of seconds while reading (progress):
    // a page out of sight (another section, under a reader or the player)
    // only notes them and reloads once it shows again.
    property bool libraryStale: false
    onVisibleChanged: if (visible && libraryStale) { libraryStale = false; refresh.restart() }
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.libraryStale = true }
    }
    Timer { id: refresh; interval: 300; onTriggered: page.task = Library.history("", 300) }

    function dayLabel(seconds) {
        const d = new Date(seconds * 1000)
        const today = new Date()
        today.setHours(0, 0, 0, 0)
        const diff = Math.round((today - new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000)
        return diff <= 0 ? qsTr("Today") : diff === 1 ? qsTr("Yesterday") : diff < 7 ? Router.weekday(d) : Router.dayText(d)
    }
    function filterHistoryDays(all, media, query, statusFilter, labelFn, rangeFilter, nowSec) {
        const q = String(query || "").trim().toLowerCase()
        const rows = all || []
        const range = rangeFilter || "all"
        let cutoff = 0
        if (range !== "all") {
            const refSec = nowSec !== undefined && nowSec !== null ? Number(nowSec) : Math.floor(Date.now() / 1000)
            if (range === "today") {
                const start = new Date(refSec * 1000)
                start.setHours(0, 0, 0, 0)
                cutoff = Math.floor(start.getTime() / 1000)
            } else if (range === "7d") {
                cutoff = refSec - 7 * 86400
            } else if (range === "30d") {
                cutoff = refSec - 30 * 86400
            }
        }
        const out = []
        for (let i = 0; i < rows.length; i++) {
            const e = rows[i]
            if (!e) continue
            if (media && e.media !== media) continue
            if (q && String(e.title || "").toLowerCase().indexOf(q) < 0) continue
            if (statusFilter === "progress" && e.completed === true) continue
            if (statusFilter === "finished" && e.completed !== true) continue
            if (cutoff > 0 && Number(e.progressAt || 0) < cutoff) continue
            const label = labelFn ? labelFn(e.progressAt) : String(e.progressAt || "")
            if (!out.length || out[out.length - 1].label !== label) out.push({ label: label, items: [] })
            out[out.length - 1].items.push(e)
        }
        return out
    }
    readonly property var medias: ["comic", "novel", "anime"].filter(m => all.some(e => e.media === m))
    readonly property var days: filterHistoryDays(all, media, filter, statusFilter, dayLabel, rangeFilter)
    readonly property int filteredCount: {
        let total = 0
        for (let i = 0; i < days.length; i++) total += days[i].items.length
        return total
    }

    Arrive { id: comes }
    DayList {
        id: list
        days: page.days
        arrive: comes
        header: Column {
            width: list.width
            Item { width: 1; height: head.above + head.height + 6 }
            PageWords {
                visible: page.medias.length > 1
                arrive: comes
                options: [{ value: "", label: qsTr("All") }, { value: "comic", label: qsTr("Comics") }, { value: "novel", label: qsTr("Novels") },
                          { value: "anime", label: qsTranslate("ShowsPage", "Shows") }].filter(o => !o.value || page.medias.indexOf(o.value) >= 0)
                value: page.media
                onPicked: value => page.media = value
            }
            Item { width: 1; height: 8; visible: page.all.length > 0 }
            Flow {
                visible: page.all.length > 0
                x: Theme.gutter
                width: Math.max(120, list.width - 2 * Theme.gutter)
                spacing: 8
                Chip {
                    text: qsTr("All")
                    selected: page.statusFilter === "all"
                    onClicked: page.statusFilter = "all"
                }
                Chip {
                    text: qsTr("In progress")
                    selected: page.statusFilter === "progress"
                    onClicked: page.statusFilter = "progress"
                }
                Chip {
                    text: qsTr("Finished")
                    selected: page.statusFilter === "finished"
                    onClicked: page.statusFilter = "finished"
                }
                Item { width: 4; height: 1 }
                Chip {
                    text: qsTr("Today")
                    selected: page.rangeFilter === "today"
                    onClicked: page.rangeFilter = "today"
                }
                Chip {
                    text: qsTr("7 days")
                    selected: page.rangeFilter === "7d"
                    onClicked: page.rangeFilter = "7d"
                }
                Chip {
                    text: qsTr("30 days")
                    selected: page.rangeFilter === "30d"
                    onClicked: page.rangeFilter = "30d"
                }
                Chip {
                    text: qsTr("All time")
                    selected: page.rangeFilter === "all"
                    onClicked: page.rangeFilter = "all"
                }
                Text {
                    height: 32
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 4
                    text: page.filteredCount === 1 ? qsTr("1 item") : qsTr("%1 items").arg(page.filteredCount)
                    color: Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                }
            }
            Item { width: 1; height: Theme.compact ? 10 : 12 }
            StateView {
                width: list.width
                within: list
                task: page.all.length === 0 ? page.task : null
                empty: page.task && page.task.ok && page.days.length === 0
                emptyTitle: page.filter || page.media || page.statusFilter !== "all" || page.rangeFilter !== "all" ? qsTr("Nothing matches") : qsTr("Nothing read yet")
                emptyIcon: "history"
                onRetry: page.task = Library.history("", 300)
            }
        }
        cell: DayLine {
            id: line
            item: parent?.entry ?? ({})
            detail: [item.media === "anime" ? VideoPrefs.unitLine(item) : Router.unitText(item.unitTitle), item.completed ? qsTr("finished") : ""].filter(Boolean).join(" · ")
            part: item.completed ? 1 : item.percent || 0
            readonly property bool offers: hovered && !Theme.touch
            tail: offers || !item.progressAt ? "" : Router.clock(new Date(item.progressAt * 1000))
            onOpened: item => Router.resume(item)
            IconButton { visible: line.offers; iconName: "info"; tip: qsTr("Details"); onClicked: Router.openSeries(line.item, line.coverItem) }
            IconButton { visible: line.offers; iconName: "x"; tip: qsTr("Remove from history"); onClicked: Router.forget(line.item) }
        }
    }
    // (Not inside the list: its field would lose the keyboard whenever the
    // rows change. It moves with the list all the same.)
    TabHead {
        id: head
        readonly property int above: Theme.compact ? 0 : 20
        y: above + (list.headerItem ? list.headerItem.y : 0) - list.contentY
        visible: y + height > 0
        title: qsTr("History")
        searches: page.all.length > 0
        hint: qsTr("Search history")
        fieldWidth: 300
        searchOpen: page.searching || page.filter.length > 0
        moreFor: page.all.length > 0 ? () => [{ text: qsTr("Clear history"), icon: "trash", danger: true, run: () => confirm.open() }] : null
        Component.onCompleted: field.text = page.filter
        Connections {
            target: head.field
            function onTextChanged() { page.filter = head.field.text }
            function onActiveFocusChanged() { if (!head.field.activeFocus) page.searching = false }
        }
        RoundButton {
            visible: head.barSearches && head.searches && !head.fieldRow
            iconName: "search"
            tip: qsTr("Search history")
            onClicked: { page.searching = true; head.field.forceActiveFocus() }
        }
    }

    ConfirmDialog {
        id: confirm
        heading: qsTr("Clear history?")
        message: qsTr("Clears your place in every series. Library and downloads stay.")
        confirmText: qsTr("Clear")
        destructive: true
        onConfirmed: Library.clearHistory(page.media)
    }
    BackToTop { flick: list }
}
