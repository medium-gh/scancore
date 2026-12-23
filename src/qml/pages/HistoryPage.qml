import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Everything read or watched, by the day it was.
Item {
    id: page
    property string media: ""
    property string filter: ""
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
        return diff <= 0 ? qsTr("Today") : diff === 1 ? qsTr("Yesterday") : diff < 7 ? Qt.formatDate(d, "dddd") : Qt.formatDate(d, "d MMMM yyyy")
    }
    readonly property var medias: ["comic", "novel", "anime"].filter(m => all.some(e => e.media === m))
    readonly property var days: {
        const f = filter.trim().toLowerCase(), out = []
        for (const e of all) {
            if ((media && e.media !== media) || (f && !(e.title || "").toLowerCase().includes(f))) continue
            const label = dayLabel(e.progressAt)
            if (!out.length || out[out.length - 1].label !== label) out.push({ label: label, items: [] })
            out[out.length - 1].items.push(e)
        }
        return out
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
            Item { width: 1; height: Theme.compact ? 10 : 12 }
            StateView {
                width: list.width
                within: list
                task: page.all.length === 0 ? page.task : null
                empty: page.task && page.task.ok && page.days.length === 0
                emptyTitle: page.filter || page.media ? qsTr("Nothing matches") : qsTr("Nothing read yet")
                emptyIcon: "history"
                onRetry: page.task = Library.history("", 300)
            }
        }
        cell: DayLine {
            id: line
            item: parent?.entry ?? ({})
            detail: [item.media === "anime" ? VideoPrefs.unitLine(item) : item.unitTitle || "", item.completed ? qsTr("finished") : ""].filter(Boolean).join(" · ")
            part: item.completed ? 1 : item.percent || 0
            readonly property bool offers: hovered && !Theme.touch
            tail: offers || !item.progressAt ? "" : new Date(item.progressAt * 1000).toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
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
        heading: qsTr("Clear ") + (page.media ? page.media + " " : "") + qsTr("history?")
        message: qsTr("Clears your place in every series. Library and downloads stay.")
        confirmText: qsTr("Clear")
        destructive: true
        onConfirmed: Library.clearHistory(page.media)
    }
    BackToTop { flick: list }
}
