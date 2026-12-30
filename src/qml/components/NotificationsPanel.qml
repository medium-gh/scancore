import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The notification area: new chapters, announcements, extension and app
// updates, newest first. A sheet from the right on desktop, from the bottom
// on phones. Opening one goes where it points and marks it read.
Popup {
    id: panel
    property var task: null
    property var items: []
    property string filter: "all"
    readonly property var filterOptions: [
        { value: "all", label: qsTr("All") },
        { value: "unread", label: qsTr("Unread") },
        { value: "chapters", label: qsTr("Chapters") },
        { value: "comments", label: qsTr("Comments") },
        { value: "friends", label: qsTr("Friends") },
        { value: "updates", label: qsTr("Updates") },
        { value: "announcement", label: qsTr("Announcements") }
    ]
    readonly property var filteredItems: {
        const f = panel.filter
        if (f === "all") return panel.items
        return panel.items.filter(function(item) {
            if (f === "unread") return !item.read
            if (f === "updates") return item.kind === "extensions" || item.kind === "app"
            return item.kind === f
        })
    }
    readonly property bool osBlocked: {
        App.dependOn(Qt.application.state)
        return App.platform === "android" && App.settings.notifyUpdates !== false && !Notifications.systemAllowed()
    }
    readonly property int syncedUnread: {
        App.dependOn(Library.unreadUpdates, Notifications.revision)
        return Number(Notifications.unread || 0)
    }
    readonly property int unreadUpdatesCount: {
        App.dependOn(Library.unreadUpdates, Notifications.revision)
        return Number(Library.unreadUpdates || 0)
    }
    onSyncedUnreadChanged: if (panel.opened) refresh.restart()
    onUnreadUpdatesCountChanged: if (panel.opened) refresh.restart()

    function reload() { task = Notifications.list(100) }
    function formatTime(raw) {
        if (!raw) return ""
        const d = new Date(raw)
        return isNaN(d.getTime()) ? "" : Router.ago(d.toISOString())
    }
    function removeOne(id) {
        Notifications.remove(id)
        panel.items = panel.items.filter(function(it) { return it.id !== id })
    }
    function act(item) {
        if (!item.read) Notifications.markRead(item.id)
        const a = item.action || {}
        close()
        if (a.seriesId) {
            const row = Library.seriesRow(a.seriesId)
            if (row && row.id) Router.openSeries(row, null)
        } else if (a.page === "friends") {
            Router.openFriends()
        } else if (a.url) {
            if (!Router.takeProfileLink(a.url)) App.openUrl(a.url)
        } else if (a.page === "updates") {
            Router.openUpdates()
        } else if (a.page === "extensions") {
            Router.openExtensions()
        } else if (a.settings) {
            Router.openSettings(a.settings)
        } else if (a.section) {
            Router.go(a.section)
        }
    }
    function iconFor(kind) {
        return kind === "chapters" ? "book-open" : kind === "announcement" ? "megaphone"
            : kind === "extensions" ? "puzzle" : kind === "app" ? "download" : kind === "comments" ? "message-circle" : kind === "friends" ? "users" : "bell"
    }

    onOpened: {
        const def = App.settings.notifDefaultFilter
        panel.filter = (def === "unread" || def === "chapters") ? def : "all"
        reload()
    }
    Connections {
        target: Notifications
        function onChanged() { if (panel.opened) refresh.restart() }
    }
    Timer { id: refresh; interval: 150; onTriggered: panel.reload() }
    Connections {
        target: panel.task
        function onFinished(result) { panel.items = result || [] }
    }

    ConfirmDialog {
        id: clearConfirm
        heading: qsTr("Clear all notifications?")
        message: qsTr("This removes every notification in your list.")
        confirmText: qsTr("Clear all")
        destructive: true
        onConfirmed: {
            Notifications.clear()
            panel.items = []
        }
    }

    parent: Overlay.overlay
    modal: true
    focus: true
    padding: 0
    readonly property bool phone: Theme.compact
    width: phone ? parent.width : Math.min(420, parent.width - 32)
    height: phone ? Math.min(parent.height * 0.8, parent.height - 48) : parent.height - 24
    x: phone ? 0 : parent.width - width - 12
    y: phone ? parent.height - height : 12

    Overlay.modal: Rectangle { color: Theme.overlay }
    enter: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
            NumberAnimation {
                property: panel.phone ? "y" : "x"
                from: panel.phone ? panel.parent.height : panel.parent.width
                to: panel.phone ? panel.parent.height - panel.height : panel.parent.width - panel.width - 12
                duration: Motion.slow
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Motion.decelerate
            }
        }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast }
    }

    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    contentItem: Item {
        Item {
            id: head
            width: parent.width
            height: 64
            Row {
                x: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Notifications")
                    color: Theme.text
                    font.family: Theme.fontDisplay
                    font.pixelSize: Theme.textXl
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    visible: panel.syncedUnread > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: 22
                    width: Math.max(22, unreadBadgeText.implicitWidth + 12)
                    radius: 11
                    color: Theme.accent
                    Text {
                        id: unreadBadgeText
                        anchors.centerIn: parent
                        text: panel.syncedUnread > 99 ? "99+" : String(panel.syncedUnread)
                        color: Theme.accentInk
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.DemiBold
                    }
                }
                Rectangle {
                    visible: panel.unreadUpdatesCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    height: 22
                    width: updBadgeText.implicitWidth + 14
                    radius: 11
                    color: Theme.surface2
                    border.width: 1
                    border.color: Theme.border
                    Text {
                        id: updBadgeText
                        anchors.centerIn: parent
                        text: qsTr("%1 new").arg(panel.unreadUpdatesCount)
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.Medium
                    }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                IconButton {
                    visible: panel.syncedUnread > 0
                    iconName: "list-checks"
                    tip: qsTr("Mark all as read")
                    onClicked: Notifications.markAllRead()
                }
                IconButton {
                    visible: panel.items.length > 0
                    iconName: "trash"
                    tip: qsTr("Clear all")
                    onClicked: clearConfirm.open()
                }
                IconButton { iconName: "x"; tip: qsTr("Close"); onClicked: panel.close() }
            }
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border }
        }

        Column {
            id: topArea
            anchors.top: head.bottom
            width: parent.width

            Rectangle {
                visible: panel.osBlocked
                width: parent.width
                height: visible ? permRow.implicitHeight + 16 : 0
                color: Theme.alpha(Theme.danger, 0.12)
                Row {
                    id: permRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 14
                    spacing: 10
                    Icon {
                        name: "bell"
                        size: 16
                        color: Theme.danger
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        width: Math.max(80, parent.width - 104)
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Android notifications are blocked")
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                    }
                    ScButton {
                        text: qsTr("Allow")
                        variant: "primary"
                        compact: true
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: Notifications.askPermission()
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border }
            }

            Item {
                width: parent.width
                height: panel.items.length > 0 ? filterChips.height + 16 : 0
                visible: panel.items.length > 0
                ChipRow {
                    id: filterChips
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    padding: 14
                    Repeater {
                        model: panel.filterOptions
                        Chip {
                            required property var modelData
                            text: modelData.label
                            selected: panel.filter === modelData.value
                            onClicked: panel.filter = modelData.value
                        }
                    }
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border; opacity: 0.7 }
            }
        }

        ListView {
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            WheelScroll {}
            id: list
            anchors.top: topArea.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            clip: true
            model: panel.filteredItems
            bottomMargin: 12 + panel.SafeArea.margins.bottom
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScScrollBar {}
            delegate: AbstractButton {
                id: row
                required property var modelData
                width: list.width
                height: Math.max(64, texts.implicitHeight + 24)
                hoverEnabled: true
                onClicked: panel.act(modelData)
                background: Rectangle {
                    color: row.hovered ? Theme.alpha(Theme.text, 0.04) : "transparent"
                    Rectangle { anchors.bottom: parent.bottom; x: 20; width: parent.width - 40; height: 1; color: Theme.border; opacity: 0.6 }
                }
                contentItem: Item {
                    Rectangle {
                        id: badge
                        x: 18
                        y: 14
                        width: 34
                        height: 34
                        radius: 17
                        color: row.modelData.kind === "announcement" ? Theme.alpha(Theme.accent, 0.18) : Theme.surface2
                        Icon {
                            anchors.centerIn: parent
                            name: panel.iconFor(row.modelData.kind)
                            size: 16
                            color: row.modelData.kind === "announcement" ? Theme.accent : Theme.textMuted
                        }
                    }
                    Column {
                        id: texts
                        anchors.left: badge.right
                        anchors.leftMargin: 12
                        anchors.right: rowActions.left
                        anchors.rightMargin: 8
                        y: 12
                        spacing: 3
                        Text {
                            width: parent.width
                            text: row.modelData.title || ""
                            textFormat: Text.PlainText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: row.modelData.read ? Font.Medium : Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            width: parent.width
                            visible: text.length > 0
                            text: row.modelData.body || ""
                            textFormat: Text.PlainText
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            wrapMode: Text.Wrap
                            maximumLineCount: row.modelData.kind === "announcement" ? 6 : 2
                            elide: Text.ElideRight
                        }
                        Text {
                            readonly property string agoText: panel.formatTime(row.modelData.createdAt)
                            visible: agoText.length > 0
                            text: agoText
                            color: Theme.textFaint
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textXs
                        }
                    }
                    Row {
                        id: rowActions
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Rectangle {
                            width: 8
                            height: 8
                            radius: 4
                            color: Theme.accent
                            visible: !row.modelData.read
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        IconButton {
                            iconName: "x"
                            tip: qsTr("Remove")
                            opacity: (row.hovered || Theme.touch) ? 0.85 : 0.45
                            onClicked: panel.removeOne(row.modelData.id)
                        }
                    }
                }
            }
        }

        StateView {
            anchors.top: topArea.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            visible: panel.filteredItems.length === 0
            task: panel.items.length === 0 && panel.task && panel.task.loading ? panel.task : null
            empty: panel.task !== null && panel.task.ok && panel.filteredItems.length === 0
            emptyTitle: panel.items.length > 0 ? qsTr("No matching notifications") : qsTr("Nothing new")
        }
    }
}
