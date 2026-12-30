import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A titled row of covers, or a grid, or a chart (titles in their order).
// Inside a PageSection it follows the user's look for it, and may be one of
// several that take turns under one heading (run).
Column {
    id: shelf
    property string title
    property string subtitle
    property var items: []
    property bool loading: false
    property bool refreshable: false
    property bool refreshing: false
    // Said of its refresh button, which then always shows ("Other picks").
    property string refreshTip: ""
    property bool cached: false
    property string error: ""
    property string verifyUrl: ""
    // PageLayout's look for this shelf ({style, size, count, subtitles,
    // progress}); null outside an arranged page.
    property var look: null
    readonly property bool grid: !!look && look.style === "grid"
    readonly property bool listMode: !!look && look.style === "list"
    // (Its look can be a chart: PageSection.)
    property bool charts: form.length === 0
    readonly property bool chart: !!look && look.style === "chart"
    // A form of its own besides those (tiles, cards that tell, wide
    // pictures, posters with their places): its name in the look, the word
    // for it there, what builds it, and how high it is before it is built.
    property string form: ""
    property string formWord: ""
    property Component formed: null
    property real formHeight: 0
    // It needs no heading in that form.
    property bool formBare: false
    readonly property bool special: form.length > 0 && !!look && look.style === form
    readonly property bool plain: !grid && !chart && !special && !listMode
    // Novels: taller rows, with how each begins.
    property bool told: false
    // The lists it takes turns with ({keys, words}), and its own key there.
    property var run: null
    property string runKey
    signal wordPicked(string key, real scroll, bool keyed)
    property bool fromStart: false
    // It takes the place of the one before: its titles come in from the side.
    function arrive(direction, before, scroll, keyed) {
        head.arrive(before, scroll, keyed)
        turn(direction)
    }
    // What it shows is another lot of the same.
    function turn(direction) {
        if (Motion.reduced) return
        shift.x = 14 * direction
        contents.opacity = 0
        coming.restart()
    }
    readonly property real lookScale: !look ? 1 : look.size === "small" ? 0.8 : look.size === "large" ? 1.25 : 1
    readonly property var shownItems: look && look.count > 0 ? items.slice(0, look.count) : items
    readonly property bool hasContent: loading || error.length > 0 || items.length > 0
    readonly property string effectiveTitle: (look && look.title) ? look.title : title
    property int cardWidth: Math.round((Theme.compact ? 118 : 132) * Theme.coverScale * lookScale)
    readonly property int gap: {
        const s = look && look.spacing ? look.spacing : "default"
        if (s === "compact") return Theme.compact ? 8 : 10
        if (s === "spacious") return Theme.compact ? 18 : 22
        return Theme.compact ? 12 : 14
    }
    readonly property int effectiveGap: gap
    property real coverRatio: 1.5
    readonly property real effectiveRatio: !look || !look.coverShape || look.coverShape === "portrait" ? coverRatio
        : look.coverShape === "square" ? 1.0 : 0.5625
    readonly property int effectiveCardWidth: {
        if (grid && look && Number(look.columns) >= 2) {
            const cols = Math.min(6, Math.max(2, Math.round(Number(look.columns))))
            const avail = Math.max(120, width - 2 * Theme.gutter - (cols - 1) * effectiveGap)
            return Math.floor(avail / cols)
        }
        return cardWidth
    }
    readonly property real chartHeight: 3 * Math.round((told ? 124 : 92) * Math.max(1, Theme.textScale))
    property string actionText: ""
    // Said in words at the heading's end instead of an arrow ("Clear").
    property string quietText: ""
    signal quietAction()
    // A last card that runs action() too ("See all" at the row's end, as
    // Comick's "See more"; a button under the grid).
    property bool moreTile: false
    property var subtitleFor: (item) => ""
    // Under the covers: a title of two lines, and the line under it when
    // these have one (it left an empty strip above the next row).
    readonly property bool captioned: (!look || look.subtitles) && shownItems.some(i => !!subtitleFor(i))
    readonly property real captionRoom: 9 + Math.ceil(Theme.textMd * 2.75) + (captioned ? 2 + Math.ceil(Theme.textSm * 1.4) : 0) + 6
    property var badgeFor: (item) => ""
    property var progressFor: (item) => -1
    // Its cards' own options (CoverCard.menuFor), or none at all.
    property bool hasMenu: true
    property var menuFor: null
    signal action()
    signal retry()
    property var openTab: null
    signal opened(var item, Item coverItem)

    // As in CoverGrid: only the first fill rises in.
    property bool settled: false
    onItemsChanged: if (items.length > 0 && !settled) Qt.callLater(() => { if (shelf) shelf.settled = true })

    spacing: 4
    width: parent ? parent.width : 800
    visible: hasContent

    // Horizontal lists create their first delegates even far below the
    // page. On phones, populate the row as it approaches the viewport.
    // Reserve the full row height. Keep nearby rows warm in both directions
    // and remember the horizontal anchor when a distant row goes cold.
    readonly property Flickable pageView: {
        for (let p = parent; p; p = p.parent)
            if (p instanceof Flickable) return p as Flickable
        return null
    }
    property bool rowVisited: false
    readonly property int scrolled: pageView ? Math.round(pageView.contentY / 96) * 96 : 0
    readonly property real pageTop: {
        if (!Theme.touch || !pageView) return 0
        let top = 0
        for (let p = shelf; p && p !== pageView.contentItem; p = p.parent)
            top += p.y
        return top - scrolled
    }
    readonly property bool nearPage: !Theme.touch || !pageView || (visible && pageView.height > 0
        && pageTop < pageView.height * 1.6 && pageTop + height > -pageView.height * 0.6)
    // Request metadata before delegates need covers. A fast flick gets a
    // longer lead, bounded so it cannot fan out across the entire catalogue.
    readonly property bool preload: !Theme.touch || !pageView || (visible && pageView.height > 0
        && pageTop < pageView.height * 1.9 + Math.min(pageView.height, Math.max(0, pageView.verticalVelocity) * 0.25)
        && pageTop + height > -pageView.height)
    function rememberRow() {
        if (nearPage && visible && pageView && pageView.height > 0) rowVisited = true
    }
    onNearPageChanged: if (nearPage) Qt.callLater(rememberRow)
    // Kept past this row's own life, by section and title (a row without a
    // title has no name to be found by).
    readonly property string placeKey: title.length ? Router.section + "/" + title : ""
    // With a mouse: a row out of sight (another tab, another source) keeps
    // its covers for a while, so coming back to it builds nothing.
    property bool warm: false
    onVisibleChanged: {
        if (!visible) { cool.restart(); return }
        cool.stop()
        warm = true
    }
    Timer {
        id: cool
        interval: 120000
        onTriggered: shelf.warm = false
    }
    property string madeKey
    Component.onCompleted: {
        warm = visible
        madeKey = placeKey
        Qt.callLater(rememberRow)
    }
    Component.onDestruction: if (Theme.touch && plain && madeKey) list.keepPlace(madeKey)
    Timer {
        interval: 3500
        running: Theme.touch && shelf.rowVisited && !!shelf.pageView && shelf.visible && !list.moving
                 && !shelf.pageView.moving && (shelf.pageTop > shelf.pageView.height * 4
                     || shelf.pageTop + shelf.height < -shelf.pageView.height * 3)
        onTriggered: shelf.rowVisited = false
    }

    ShelfHead {
        id: head
        visible: !(shelf.special && shelf.formBare && !shelf.run)
        refreshTip: shelf.refreshTip
        title: shelf.effectiveTitle
        note: shelf.cached ? qsTr("Showing saved results") : shelf.subtitle
        run: shelf.run
        runKey: shelf.runKey
        more: shelf.actionText
        quiet: shelf.quietText
        refreshable: shelf.refreshable
        refreshing: shelf.refreshing
        onPicked: (key, scroll, keyed) => shelf.wordPicked(key, scroll, keyed)
        onAction: shelf.action()
        onQuietAction: shelf.quietAction()
        onRefresh: shelf.retry()
    }

    Loader {
        active: shelf.refreshable && !shelf.loading && (shelf.cached || shelf.error.length > 0)
        visible: active
        x: Theme.gutter
        width: Math.max(120, shelf.width - 2 * Theme.gutter)
        sourceComponent: Rectangle {
            width: parent ? parent.width : 300
            height: Math.max(38, staleRow.implicitHeight + 12)
            radius: Theme.radiusMd
            color: shelf.error.length > 0 ? Theme.alpha(Theme.danger, 0.1) : Theme.surface2
            border.width: 1
            border.color: shelf.error.length > 0 ? Theme.alpha(Theme.danger, 0.35) : Theme.border
            Row {
                id: staleRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: 12
                anchors.rightMargin: 8
                spacing: 10
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: shelf.error.length > 0 ? "triangle-alert" : "clock"
                    size: 14
                    color: shelf.error.length > 0 ? Theme.danger : Theme.textMuted
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(60, staleRow.width - refreshSectionBtn.width - 34)
                    text: shelf.error.length > 0
                        ? qsTr("Could not load this section")
                        : qsTr("Showing saved results — refresh to update")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    elide: Text.ElideRight
                }
                ScButton {
                    id: refreshSectionBtn
                    anchors.verticalCenter: parent.verticalCenter
                    text: shelf.refreshing ? qsTr("Refreshing…") : qsTr("Refresh this section")
                    iconName: "refresh-cw"
                    variant: "tonal"
                    compact: true
                    enabled: !shelf.refreshing
                    onClicked: shelf.retry()
                }
            }
        }
    }

    Column {
    id: contents
    width: parent.width
    spacing: 14
    transform: Translate { id: shift }
    ParallelAnimation {
        id: coming
        NumberAnimation { target: shift; property: "x"; to: 0; duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
        NumberAnimation { target: contents; property: "opacity"; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
    }

    // A phone builds these too only as they come near, and gives them up
    // far away; how far along the row was is kept.
    component Form: Loader {
        id: former
        property bool wanted: false
        property real tall: 0
        property real along: 0
        active: wanted && shelf.items.length > 0 && (!Theme.touch || !shelf.pageView || shelf.rowVisited)
        visible: wanted && !shelf.loading && shelf.error.length === 0 && shelf.items.length > 0
        width: parent.width
        height: item ? item.implicitHeight : tall
        onLoaded: if (along > 1 && (item as ListView)) Qt.callLater(() => {
            const row = former.item as ListView
            if (!row) return
            row.forceLayout()
            row.contentX = Math.max(row.originX - row.leftMargin, Math.min(row.originX + row.contentWidth + row.rightMargin - row.width, row.originX - row.leftMargin + former.along))
        })
        Connections {
            target: former.item as ListView
            function onContentXChanged() { if (target.count > 0) former.along = target.contentX - target.originX + target.leftMargin }
        }
    }

    // Chart: in their order, three to a column.
    Form {
        wanted: shelf.chart
        tall: shelf.chartHeight
        sourceComponent: ChartRow {
            items: shelf.shownItems
            told: shelf.told
            lineFor: (it) => shelf.look && !shelf.look.subtitles ? "" : shelf.subtitleFor(it)
            openTab: shelf.openTab
            onOpened: (it, cover) => shelf.opened(it, cover)
        }
    }
    Form {
        wanted: shelf.special && shelf.formed !== null
        tall: shelf.formHeight
        sourceComponent: shelf.formed
    }

    // Grid: every card at once, wrapped.
    Loader {
        active: shelf.grid
        visible: active && !shelf.loading && shelf.error.length === 0
        x: Theme.gutter
        width: parent.width - 2 * Theme.gutter
        sourceComponent: Flow {
        spacing: shelf.effectiveGap
        Repeater {
            model: shelf.shownItems
            delegate: CoverCard {
                required property var modelData
                required property int index
                width: shelf.effectiveCardWidth
                height: shelf.effectiveCardWidth * shelf.effectiveRatio + shelf.captionRoom
                item: modelData
                order: index
                animateIn: !shelf.settled
                coverRatio: shelf.effectiveRatio
                subtitle: shelf.look && !shelf.look.subtitles ? "" : shelf.subtitleFor(modelData)
                badge: shelf.badgeFor(modelData)
                showStatus: !shelf.look || !!shelf.look.progress
                progress: showStatus ? shelf.progressFor(modelData) : -1
                hasMenu: shelf.hasMenu
                menuFor: shelf.menuFor
                openTab: shelf.openTab
                onOpened: (it, cover) => shelf.opened(it, cover)
            }
        }
        }
    }
    Loader {
        active: shelf.grid && shelf.moreTile && shelf.items.length > 0 && !shelf.loading && shelf.error.length === 0
        visible: active
        x: Theme.gutter
        sourceComponent: ScButton {
            text: shelf.actionText
            iconName: "chevron-right"
            variant: "secondary"
            onClicked: shelf.action()
        }
    }

    // List: compact horizontal rows with thumbnail, title, subtitle and optional progress.
    Loader {
        active: shelf.listMode
        visible: active && !shelf.loading && shelf.error.length === 0
        x: Theme.gutter
        width: parent.width - 2 * Theme.gutter
        sourceComponent: Column {
            spacing: Math.max(4, Math.round(shelf.effectiveGap * 0.6))
            Repeater {
                model: shelf.shownItems
                delegate: Rectangle {
                    id: listRow
                    required property var modelData
                    readonly property string sub: shelf.look && !shelf.look.subtitles ? "" : shelf.subtitleFor(modelData)
                    readonly property bool showProg: !shelf.look || !!shelf.look.progress
                    readonly property real prog: showProg ? shelf.progressFor(modelData) : -1
                    readonly property real thumbW: Math.round(48 * shelf.lookScale)
                    readonly property real thumbH: Math.round(thumbW * (shelf.look && shelf.look.coverShape === "wide" ? 0.65 : shelf.look && shelf.look.coverShape === "square" ? 1.0 : 1.38))
                    width: parent ? parent.width : 300
                    height: Math.max(56, thumbH + 14)
                    radius: Theme.radiusMd
                    color: rowArea.containsMouse || listRow.activeFocus ? Theme.surface2 : Theme.surface
                    border.width: listRow.activeFocus ? 2 : 1
                    border.color: listRow.activeFocus ? Theme.accent : rowArea.containsMouse ? Theme.borderStrong : Theme.border
                    activeFocusOnTab: true
                    Keys.onReturnPressed: shelf.opened(listRow.modelData, rowThumb)
                    Keys.onEnterPressed: shelf.opened(listRow.modelData, rowThumb)
                    Keys.onSpacePressed: shelf.opened(listRow.modelData, rowThumb)
                    Accessible.role: Accessible.Button
                    Accessible.name: listRow.modelData.title || ""
                    Behavior on color { ColorAnimation { duration: Motion.fast } }

                    Cover {
                        id: rowThumb
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: listRow.thumbW
                        height: listRow.thumbH
                        radius: Theme.radiusSm
                        source: listRow.modelData.cover || ""
                        referer: Router.refererOf(listRow.modelData)
                    }
                    Column {
                        x: rowThumb.x + rowThumb.width + 12
                        width: Math.max(0, listRow.width - x - 14)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            width: parent.width
                            text: listRow.modelData.title || ""
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: listRow.sub.length > 0
                            width: parent.width
                            text: listRow.sub
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            elide: Text.ElideRight
                        }
                        Rectangle {
                            visible: listRow.prog >= 0
                            width: Math.min(parent.width, 180)
                            height: 4
                            radius: 2
                            color: Theme.surface3
                            Rectangle {
                                width: Math.max(0, Math.min(1, listRow.prog)) * parent.width
                                height: parent.height
                                radius: 2
                                color: Theme.accent
                            }
                        }
                    }
                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: !Theme.touch
                        cursorShape: Qt.PointingHandCursor
                        onClicked: shelf.opened(listRow.modelData, rowThumb)
                    }
                }
            }
        }
    }

    Item {
        width: parent.width
        visible: shelf.plain || shelf.loading || shelf.error.length > 0
        height: shelf.loading && (shelf.listMode || shelf.grid) && shimmerLoader.item ? shimmerLoader.item.implicitHeight
            : shelf.chart ? shelf.chartHeight : shelf.special && shelf.formHeight > 0 ? shelf.formHeight : shelf.cardWidth * shelf.effectiveRatio + shelf.captionRoom

        ListView {
            id: list
            maximumFlickVelocity: Motion.flickVelocity
            anchors.fill: parent
            visible: shelf.plain && !shelf.loading && shelf.error.length === 0
            orientation: ListView.Horizontal
            leftMargin: Theme.gutter
            rightMargin: Theme.gutter
            spacing: shelf.effectiveGap
            clip: true
            // Effective visibility also changes when a tab fades out. Keep
            // the hot row intact so returning to Home needs no delegate churn.
            readonly property var cards: shelf.plain && (Theme.touch && shelf.pageView ? shelf.rowVisited : shelf.visible || shelf.warm)
                ? shelf.shownItems : []
            // ListView resets its offset when a JS array is replaced. Anchor
            // refreshes to the first visible card, even if new titles arrived.
            property var savedAnchor: null
            function keepPlace(key) {
                const stride = shelf.cardWidth + spacing
                const offset = contentX - originX + leftMargin
                const first = Math.max(0, Math.floor(offset / stride))
                const place = savedAnchor || (offset > 1 && cards.length ? { key: cards[first]?.id, index: first, fraction: offset / stride - first } : null)
                if (place) Router.rowPlaces[key] = place
                else delete Router.rowPlaces[key]
            }
            onCardsChanged: {
                if (shelf.fromStart) {
                    shelf.fromStart = false
                    savedAnchor = null
                    model = cards
                    return
                }
                if (shelf.placeKey && !savedAnchor && !model?.length && cards.length && Router.rowPlaces[shelf.placeKey]) {
                    savedAnchor = Router.rowPlaces[shelf.placeKey]
                    delete Router.rowPlaces[shelf.placeKey]
                }
                // Nothing was here yet: from the start. (Filled as it is made,
                // it is not at its margin yet, which looks like a scroll.)
                if (!savedAnchor && !model?.length) {
                    model = cards
                    if (cards.length) contentX = originX - leftMargin
                    return
                }
                const stride = shelf.cardWidth + spacing
                const offset = contentX - originX + leftMargin
                const previous = Math.max(0, Math.floor(offset / stride))
                const anchor = savedAnchor || { key: model?.[previous]?.id, index: previous,
                    fraction: (offset / stride) - previous }
                if (!cards.length && model?.length)
                    savedAnchor = !shelf.rowVisited && shelf.shownItems.length ? anchor : null
                model = cards
                if (!cards.length) return
                savedAnchor = null
                if (!anchor.key && !anchor.index && anchor.fraction <= 0) return
                const index = anchor.key ? cards.findIndex(card => card.id === anchor.key) : -1
                const distance = Math.max(0, ((index < 0 ? anchor.index : index) + anchor.fraction) * stride)
                if (distance <= 1) return
                const snapshot = cards
                Qt.callLater(() => {
                    if (snapshot !== cards || moving) return
                    forceLayout()
                    contentX = originX - leftMargin + Math.min(distance,
                        Math.max(0, contentWidth + leftMargin + rightMargin - width))
                })
            }
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: Motion.flickDeceleration
            reuseItems: true
            cacheBuffer: Theme.touch ? shelf.cardWidth * 2 : 600
            // Covers that scroll into view later appear at once; the
            // staggered entrance is for the first screenful.
            property bool scrolled: false
            onContentXChanged: if (contentX > originX - leftMargin + 2) scrolled = true

            function scrollBy(delta) {
                const target = Math.max(-leftMargin, Math.min(contentWidth - width + rightMargin + originX, contentX + delta))
                scroller.to = target
                scroller.restart()
            }
            NumberAnimation {
                id: scroller
                target: list
                property: "contentX"
                duration: Motion.slow + 120
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Motion.emphasized
            }
            // Sideways wheels, and Shift with an ordinary wheel, scroll the row;
            // a plain wheel must reach the page. A WheelHandler takes every
            // event it is offered before onWheel runs (setting
            // event.accepted = false there changes nothing), so each one is
            // only offered the events it uses: with the cursor over a row,
            // the page used not to scroll at all.
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse
                orientation: Qt.Horizontal
                onWheel: (event) => list.scrollBy(-event.angleDelta.x * 1.4)
            }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse
                acceptedModifiers: Qt.ShiftModifier
                onWheel: (event) => list.scrollBy(-(event.angleDelta.y || event.angleDelta.x) * 1.4)
            }

            footer: Item {
                // Never on its own, before the row has its covers.
                visible: shelf.moreTile && list.count > 0
                width: visible ? shelf.cardWidth + list.spacing : 0
                height: list.height
                Loader {
                active: shelf.moreTile
                sourceComponent: Rectangle {
                    id: moreCard
                    x: list.spacing
                    width: shelf.cardWidth
                    height: shelf.cardWidth * shelf.effectiveRatio
                    radius: Theme.radiusCover
                    color: moreArea.containsMouse || moreCard.activeFocus ? Theme.surface3 : Theme.surface2
                    border.color: moreArea.containsMouse ? Theme.borderStrong : Theme.border
                    activeFocusOnTab: true
                    Keys.onReturnPressed: shelf.action()
                    Keys.onEnterPressed: shelf.action()
                    Keys.onSpacePressed: shelf.action()
                    Accessible.role: Accessible.Button
                    Accessible.name: shelf.actionText
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Column {
                        anchors.centerIn: parent
                        spacing: 10
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 44
                            height: 44
                            radius: 22
                            color: Theme.alpha(Theme.accent, moreArea.containsMouse ? 0.24 : 0.14)
                            Icon { anchors.centerIn: parent; name: "chevron-right"; size: 22; color: Theme.accent }
                        }
                        Text {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: shelf.actionText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                        }
                    }
                    MouseArea {
                        id: moreArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: shelf.action()
                    }
                }
                }
            }

            delegate: CoverCard {
                required property var modelData
                required property int index
                width: shelf.cardWidth
                height: list.height
                item: modelData
                order: list.scrolled ? 0 : index
                animateIn: !shelf.settled
                coverRatio: shelf.effectiveRatio
                subtitle: shelf.look && !shelf.look.subtitles ? "" : shelf.subtitleFor(modelData)
                badge: shelf.badgeFor(modelData)
                showStatus: !shelf.look || !!shelf.look.progress
                progress: showStatus ? shelf.progressFor(modelData) : -1
                hasMenu: shelf.hasMenu
                menuFor: shelf.menuFor
                openTab: shelf.openTab
                onOpened: (it, cover) => shelf.opened(it, cover)
            }
        }

        Loader {
            active: !Theme.touch && list.visible
            anchors.fill: parent
            sourceComponent: RowArrows { row: list; middle: shelf.cardWidth * shelf.effectiveRatio / 2; stride: shelf.cardWidth + shelf.effectiveGap }
        }

        Loader {
            id: shimmerLoader
            active: shelf.loading
            x: Theme.gutter
            width: parent.width - 2 * Theme.gutter
            // (In the shape of what comes.)
            sourceComponent: shelf.chart ? chartWait : shelf.listMode ? listWait : shelf.grid ? gridWait : rowWait
            Component {
                id: rowWait
                Row {
                    spacing: shelf.effectiveGap
                    Repeater {
                        model: shelf.visible && shelf.loading && shelf.nearPage
                            ? Math.min(10, Math.ceil(shelf.width / (shelf.cardWidth + shelf.effectiveGap)) + 1) : 0
                        Column {
                            spacing: 9
                            Shimmer { width: shelf.cardWidth; height: shelf.cardWidth * shelf.effectiveRatio; radius: Theme.radiusCover }
                            Shimmer { width: shelf.cardWidth * 0.8; height: 12; radius: 6 }
                            Shimmer { width: shelf.cardWidth * 0.5; height: 10; radius: 5 }
                        }
                    }
                }
            }
            Component {
                id: gridWait
                Flow {
                    width: parent ? parent.width : shelf.width - 2 * Theme.gutter
                    spacing: shelf.effectiveGap
                    Repeater {
                        model: shelf.visible && shelf.loading && shelf.nearPage
                            ? Math.min(12, Math.max(2, Math.floor((shelf.width - 2 * Theme.gutter + shelf.effectiveGap) / (shelf.effectiveCardWidth + shelf.effectiveGap)) * 2))
                            : 0
                        Column {
                            spacing: 9
                            Shimmer { width: shelf.effectiveCardWidth; height: shelf.effectiveCardWidth * shelf.effectiveRatio; radius: Theme.radiusCover }
                            Shimmer { width: shelf.effectiveCardWidth * 0.8; height: 12; radius: 6 }
                            Shimmer { width: shelf.effectiveCardWidth * 0.5; height: 10; radius: 5 }
                        }
                    }
                }
            }
            Component {
                id: listWait
                Column {
                    width: parent ? parent.width : shelf.width - 2 * Theme.gutter
                    spacing: Math.max(4, Math.round(shelf.effectiveGap * 0.6))
                    Repeater {
                        model: shelf.visible && shelf.loading && shelf.nearPage ? 4 : 0
                        Rectangle {
                            readonly property real thumbW: Math.round(48 * shelf.lookScale)
                            readonly property real thumbH: Math.round(thumbW * (shelf.look && shelf.look.coverShape === "wide" ? 0.65 : shelf.look && shelf.look.coverShape === "square" ? 1.0 : 1.38))
                            width: parent ? parent.width : 300
                            height: Math.max(56, thumbH + 14)
                            radius: Theme.radiusMd
                            color: Theme.surface
                            border.width: 1
                            border.color: Theme.border
                            Shimmer {
                                x: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.thumbW
                                height: parent.thumbH
                                radius: Theme.radiusSm
                            }
                            Column {
                                x: parent.thumbW + 22
                                width: Math.max(60, parent.width - x - 14)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 7
                                Shimmer { width: Math.min(parent.width, 190); height: 13; radius: 6 }
                                Shimmer { width: Math.min(parent.width * 0.6, 110); height: 10; radius: 5 }
                            }
                        }
                    }
                }
            }
            Component {
                id: chartWait
                Row {
                    spacing: 16
                    Repeater {
                        model: shelf.visible && shelf.loading && shelf.nearPage ? Math.ceil(shelf.width / 334) : 0
                        Column {
                            Repeater {
                                model: 3
                                Item {
                                    width: 318
                                    height: shelf.told ? 124 : 92
                                    Shimmer { y: 6; width: shelf.told ? 74 : 56; height: shelf.told ? 108 : 80; radius: Theme.radiusMd }
                                    Shimmer { x: shelf.told ? 120 : 102; y: parent.height / 2 - 16; width: 150; height: 13; radius: 6 }
                                    Shimmer { x: shelf.told ? 120 : 102; y: parent.height / 2 + 5; width: 96; height: 11; radius: 5 }
                                }
                            }
                        }
                    }
                }
            }
        }

        Loader {
            active: !shelf.loading && shelf.error.length > 0
            anchors.fill: parent
            anchors.leftMargin: Theme.gutter
            anchors.rightMargin: Theme.gutter
            sourceComponent: StateView {
                error: shelf.error
                verifyUrl: shelf.verifyUrl
                compact: true
                onRetry: shelf.retry()
            }
        }
    }
    }
}
