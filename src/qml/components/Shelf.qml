import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A titled horizontal row of covers with smooth arrow and wheel scrolling,
// or a grid. Inside a PageSection it follows the user's look for it.
Column {
    id: shelf
    property string title
    property string subtitle
    property var items: []
    property bool loading: false
    property bool refreshable: false
    property bool refreshing: false
    property bool cached: false
    property string error: ""
    property string verifyUrl: ""
    // PageLayout's look for this shelf ({style, size, count, subtitles,
    // progress}); null outside an arranged page.
    property var look: null
    readonly property bool grid: !!look && look.style === "grid"
    readonly property real lookScale: !look ? 1 : look.size === "small" ? 0.8 : look.size === "large" ? 1.25 : 1
    readonly property var shownItems: look && look.count > 0 ? items.slice(0, look.count) : items
    readonly property bool hasContent: loading || error.length > 0 || items.length > 0
    property int cardWidth: Math.round((Theme.compact ? 118 : 156) * Theme.coverScale * lookScale)
    property real coverRatio: 1.5
    property string actionText: ""
    // A last card that runs action() too ("See all" at the row's end, as
    // Comick's "See more"; a button under the grid).
    property bool moreTile: false
    property var subtitleFor: (item) => ""
    // Under the covers: a title of two lines, and the line under it when
    // these have one (it left an empty strip above the next row).
    readonly property bool captioned: (!look || look.subtitles) && shownItems.some(i => !!subtitleFor(i))
    readonly property real captionRoom: 10 + Math.ceil(Theme.textMd * 2.75) + (captioned ? 2 + Math.ceil(Theme.textSm * 1.4) : 0) + 6
    property var badgeFor: (item) => ""
    property var progressFor: (item) => -1
    signal action()
    signal retry()
    property var openTab: null
    signal opened(var item, Item coverItem)

    // As in CoverGrid: only the first fill rises in.
    property bool settled: false
    onItemsChanged: if (items.length > 0 && !settled) Qt.callLater(() => { if (shelf) shelf.settled = true })

    spacing: 14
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
    Component.onDestruction: if (Theme.touch && !grid && madeKey) list.keepPlace(madeKey)
    Timer {
        interval: 3500
        running: Theme.touch && shelf.rowVisited && !!shelf.pageView && shelf.visible && !list.moving
                 && !shelf.pageView.moving && (shelf.pageTop > shelf.pageView.height * 4
                     || shelf.pageTop + shelf.height < -shelf.pageView.height * 3)
        onTriggered: shelf.rowVisited = false
    }

    Item {
        width: parent.width
        height: 30
        Row {
            anchors.left: parent.left
            anchors.leftMargin: Theme.gutter
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Text {
                // Elide rather than run under the buttons on narrow screens.
                width: Math.min(implicitWidth, shelf.width - Theme.gutter - actions.width - Theme.gutter)
                elide: Text.ElideRight
                text: shelf.title
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textXl
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                visible: shelf.subtitle.length > 0
                text: shelf.subtitle
                textFormat: Text.PlainText
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: 2
            }
        }
        Row {
            id: actions
            anchors.right: parent.right
            anchors.rightMargin: Theme.gutter - 6
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            // Pages are made of rows: each one builds only what it shows.
            Loader {
                active: shelf.refreshable
                visible: active
                sourceComponent: IconButton {
                    enabled: !shelf.refreshing
                    tip: qsTr("Refresh shelf")
                    iconName: "refresh-cw"
                    onClicked: shelf.retry()
                }
            }
            Loader {
                active: shelf.actionText.length > 0
                visible: active
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: ScButton {
                    text: shelf.actionText
                    variant: "ghost"
                    compact: true
                    onClicked: shelf.action()
                }
            }
            Loader {
                active: !Theme.compact && !shelf.grid
                visible: active
                sourceComponent: Row {
                    spacing: 4
                    IconButton {
                        iconName: "chevron-left"
                        enabled: list.contentX > 1
                        onClicked: list.scrollBy(-list.width * 0.8)
                    }
                    IconButton {
                        iconName: "chevron-right"
                        enabled: list.contentX < list.contentWidth - list.width - 1
                        onClicked: list.scrollBy(list.width * 0.8)
                    }
                }
            }
        }
    }

    Loader {
        active: shelf.cached
        visible: active
        x: Theme.gutter
        sourceComponent: Text {
            text: qsTr("Showing saved results")
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            color: Theme.textMuted
        }
    }

    // Grid: every card at once, wrapped.
    Loader {
        active: shelf.grid
        visible: active && !shelf.loading && shelf.error.length === 0
        x: Theme.gutter
        width: parent.width - 2 * Theme.gutter
        sourceComponent: Flow {
        spacing: 18
        Repeater {
            model: shelf.shownItems
            delegate: CoverCard {
                required property var modelData
                required property int index
                width: shelf.cardWidth
                height: shelf.cardWidth * shelf.coverRatio + shelf.captionRoom
                item: modelData
                order: index
                animateIn: !shelf.settled
                coverRatio: shelf.coverRatio
                subtitle: shelf.look && !shelf.look.subtitles ? "" : shelf.subtitleFor(modelData)
                badge: shelf.badgeFor(modelData)
                showStatus: !shelf.look || !!shelf.look.progress
                progress: showStatus ? shelf.progressFor(modelData) : -1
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

    Item {
        width: parent.width
        visible: !shelf.grid || shelf.loading || shelf.error.length > 0
        height: shelf.cardWidth * shelf.coverRatio + shelf.captionRoom

        ListView {
            id: list
            maximumFlickVelocity: Motion.flickVelocity
            Glide { flick: list }
            anchors.fill: parent
            visible: !shelf.grid && !shelf.loading && shelf.error.length === 0
            orientation: ListView.Horizontal
            leftMargin: Theme.gutter
            rightMargin: Theme.gutter
            spacing: 18
            clip: true
            // Effective visibility also changes when a tab fades out. Keep
            // the hot row intact so returning to Home needs no delegate churn.
            readonly property var cards: !shelf.grid && (Theme.touch && shelf.pageView ? shelf.rowVisited : shelf.visible || shelf.warm)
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
                if (shelf.placeKey && !savedAnchor && !model?.length && cards.length && Router.rowPlaces[shelf.placeKey]) {
                    savedAnchor = Router.rowPlaces[shelf.placeKey]
                    delete Router.rowPlaces[shelf.placeKey]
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
                    height: shelf.cardWidth * shelf.coverRatio
                    radius: Theme.radiusMd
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
                coverRatio: shelf.coverRatio
                subtitle: shelf.look && !shelf.look.subtitles ? "" : shelf.subtitleFor(modelData)
                badge: shelf.badgeFor(modelData)
                showStatus: !shelf.look || !!shelf.look.progress
                progress: showStatus ? shelf.progressFor(modelData) : -1
                openTab: shelf.openTab
                onOpened: (it, cover) => shelf.opened(it, cover)
            }
        }

        // Desktop: the row fades out at an edge with more to scroll to (not over
        // a background picture, which has no single colour to fade into).
        Loader {
            active: list.visible && !Theme.compact && !Theme.layered && !Theme.glass
            anchors.fill: parent
            sourceComponent: Item {
        Rectangle {
            anchors.left: parent.left
            width: Theme.gutter + 24
            height: parent.height
            opacity: list.contentX > list.originX - list.leftMargin + 4 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.bg }
                GradientStop { position: 0.45; color: Theme.alpha(Theme.bg, 0.85) }
                GradientStop { position: 1.0; color: Theme.alpha(Theme.bg, 0) }
            }
        }
        Rectangle {
            anchors.right: parent.right
            width: Theme.gutter + 24
            height: parent.height
            opacity: list.contentWidth > list.width && list.contentX < list.originX + list.contentWidth - list.width + list.rightMargin - 4 ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.alpha(Theme.bg, 0) }
                GradientStop { position: 0.55; color: Theme.alpha(Theme.bg, 0.85) }
                GradientStop { position: 1.0; color: Theme.bg }
            }
        }
            }
        }

        Loader {
            active: shelf.loading
            x: Theme.gutter
            sourceComponent: Row {
            spacing: 18
            Repeater {
                model: shelf.visible && shelf.loading && shelf.nearPage
                    ? Math.min(8, Math.ceil(shelf.width / (shelf.cardWidth + 18)) + 1) : 0
                Column {
                    spacing: 10
                    Shimmer { width: shelf.cardWidth; height: shelf.cardWidth * shelf.coverRatio }
                    Shimmer { width: shelf.cardWidth * 0.8; height: 12; radius: 6 }
                    Shimmer { width: shelf.cardWidth * 0.5; height: 10; radius: 5 }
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
