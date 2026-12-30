import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A cover with title and subtitle. Lifts and sharpens on hover, settles in
// with a short staggered entrance, and reports its cover for the hero
// transition when opened.
AbstractButton {
    id: card
    property var item: ({})
    property string coverUrl: item.cover || ""
    property string referer: Router.refererOf(item)
    property string title: item.title || ""
    property string subtitle: ""
    property string badge: ""
    property real progress: -1
    property bool showStatus: true
    readonly property var watch: showStatus && item.media === "anime" && Router.showAnimeStatus
        ? Router.animeStatus[item.id] || null : null
    // (The library's cards have only the status's count.)
    readonly property int episodes: Number(item.episodes || item.extra?.episodes || watch?.episodes || 0)
    readonly property bool finished: Router.seenToEnd(item, watch)
    readonly property string watchLabel: !watch ? "" : finished ? qsTr("Watched")
        : watch.category === "paused" ? qsTr("On hold") : watch.category === "dropped" ? qsTr("Dropped")
        : watch.episode && !VideoPrefs.isFilm(item) ? qsTr("Ep %1").arg(watch.episode) + (episodes > 0 ? "/" + episodes : "")
        : watch.completed ? qsTr("Watched") : qsTr("Watching")
    readonly property real shownProgress: {
        if (!watch) return progress
        if (finished) return 1
        if (watch.percent == null) return progress
        const fraction = watch.completed ? 1 : Number(watch.percent || 0)
        if (episodes > 0 && Number(watch.episode) >= 1)
            return (Number(watch.episode) - 1 + fraction) / episodes
        return fraction
    }
    // Picked in a selection (the library's Select).
    property bool marked: false
    // Place in the entrance's stagger.
    property int order: 0
    property bool animateIn: true
    property real coverRatio: 1.5
    // The title over the cover's foot instead of under it (the library's
    // compact grid).
    property bool titleInside: false
    // How many lines its title may take under the cover.
    property int titleLines: 2
    readonly property alias coverItem: cover

    signal opened(var item, Item coverItem)

    implicitWidth: 160
    implicitHeight: width * coverRatio + (titleInside ? 0 : textColumn.implicitHeight + 10)
    hoverEnabled: !Theme.touch
    focusPolicy: Qt.TabFocus

    onClicked: opened(item, cover)
    // A long press or right click: the series' options (Details, Continue,
    // remove from the library or history).
    property var openTab: null
    readonly property bool canTab: !!openTab && !item.catalog && !!(item.sourceUrl || item.url)
    TapHandler {
        enabled: card.canTab
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        acceptedButtons: Qt.MiddleButton
        onTapped: card.openTab(card.item, false)
    }
    property bool hasMenu: true
    // Its own options in place of a title's: (item, card, x, y).
    property var menuFor: null
    function options(x, y) { menuFor ? menuFor(item, card, x, y) : Router.seriesMenu(item, card, x, y) }
    property point startPoint
    property bool menuCandidate: false
    function scrolling() {
        for (let p = parent; p; p = p.parent)
            if (p instanceof Flickable && (p.moving || p.dragging)) return true
        return false
    }
    onPressed: {
        startPoint = Qt.point(pressX, pressY)
        menuCandidate = hasMenu && !scrolling()
    }
    onItemChanged: menuCandidate = false
    onCanceled: menuCandidate = false
    onPressAndHold: {
        if (menuCandidate && !scrolling()
                && Math.hypot(pressX - startPoint.x, pressY - startPoint.y) <= Qt.styleHints.startDragDistance)
            options(card.width / 2, card.width * card.coverRatio / 2)
    }
    TapHandler {
        enabled: card.hasMenu
        acceptedButtons: Qt.RightButton
        // Mice only: touch taps ignore acceptedButtons (a tap would open it).
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onTapped: (point) => card.options(point.position.x, point.position.y)
    }

    // Entrance: rise and fade in, staggered by order.
    opacity: 0
    transform: Translate { id: rise; y: 14 }
    Component.onCompleted: {
        // A saved AniList anime that came without a cover (an import, a sync).
        if (!coverUrl && item.progressAt !== undefined && /^anime:anilist:\d+$/.test(item.id || "")) Library.refreshCover(item.id)
        if (Theme.touch || !animateIn || Motion.reduced) {
            opacity = 1
            rise.y = 0
            return
        }
        entrance.start()
    }
    SequentialAnimation {
        id: entrance
        PauseAnimation { duration: Motion.stagger(card.order % 24) }
        ParallelAnimation {
            NumberAnimation { target: card; property: "opacity"; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
            NumberAnimation { target: rise; property: "y"; to: 0; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
        }
    }

    background: null
    contentItem: Item {
        Item {
            id: coverWrap
            width: parent.width
            height: width * card.coverRatio
            transform: Translate {
                y: card.hovered ? -4 : 0
                Behavior on y { NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.smoothSettle } }
            }

            // Soft shadow that deepens and spreads on hover.
            Shadow {
                target: cover
                lift: card.hovered ? 1 : 0
                visible: cover.ready
            }

            Cover {
                id: cover
                anchors.fill: parent
                source: card.coverUrl
                referer: card.referer
                // Its stand-in shows the title, unless the card already does.
                title: card.titleInside ? "" : card.title
                radius: Theme.radiusCover
                // A saved series whose site moved its pictures.
                onFailedChanged: if (failed && card.item.id && card.item.progressAt !== undefined) Library.refreshCover(card.item.id)
                zoom: card.hovered ? 1.06 : 1
                Behavior on zoom { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                scale: Motion.pulseScale(card.pressed)
                Behavior on scale { NumberAnimation { duration: Motion.fast } }
            }

            Rectangle {
                anchors.fill: cover
                radius: Theme.radiusCover
                color: "transparent"
                border.width: card.visualFocus || card.marked ? 2 : 1
                border.color: card.visualFocus || card.marked ? Theme.accent : Theme.alpha(Theme.text, 0.06)
            }

            Loader {
                active: !!card.watch && !card.marked
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 6
                sourceComponent: Rectangle {
                    // Seen to the end: a check before the word, to read at a glance.
                    readonly property int lead: card.finished ? 16 : 0
                    width: Math.min(watchText.implicitWidth + 12 + lead, Math.max(0, coverWrap.width - 12))
                    height: 22
                    radius: 11
                    color: card.finished ? "#146447" : "#e5191c24"
                    Icon {
                        visible: card.finished
                        x: 7
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: 12
                        color: "white"
                    }
                    Text {
                        id: watchText
                        x: 6 + parent.lead
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - 12 - parent.lead)
                        horizontalAlignment: parent.lead ? Text.AlignLeft : Text.AlignHCenter
                        elide: Text.ElideRight
                        text: card.watchLabel
                        color: "white"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.DemiBold
                    }
                }
            }

            // Several in one (Seasons.gather): how many.
            Loader {
                active: !!card.item.members
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 6
                anchors.bottomMargin: card.titleInside || card.shownProgress >= 0 ? 16 : 6
                visible: !card.titleInside
                sourceComponent: Rectangle {
                    width: many.implicitWidth + 31
                    height: 22
                    radius: 11
                    color: "#e5191c24"
                    Icon { x: 7; anchors.verticalCenter: parent.verticalCenter; name: "layers"; size: 12; color: "white" }
                    Text {
                        id: many
                        x: 23
                        anchors.verticalCenter: parent.verticalCenter
                        text: card.item.members ? card.item.members.length : ""
                        color: "white"
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        font.weight: Font.DemiBold
                    }
                }
            }

            // Selected: a wash and a check in the corner.
            Loader {
                active: card.marked
                anchors.fill: cover
                sourceComponent: Rectangle {
                    radius: Theme.radiusCover
                    color: Theme.alpha(Theme.accent, 0.22)
                    Rectangle {
                        x: 8
                        y: 8
                        width: 24
                        height: 24
                        radius: 12
                        color: Theme.accent
                        Icon { anchors.centerIn: parent; name: "check"; size: 14; color: Theme.accentInk }
                    }
                }
            }

            Loader {
                active: card.badge.length > 0
                // At its left, unless something is there already.
                readonly property bool aside: !!card.watch || card.marked
                x: aside ? parent.width - width - 7 : 7
                y: card.watch && !card.marked ? 32 : 7
                sourceComponent: Rectangle {
                height: 22
                width: badgeText.implicitWidth + 16
                radius: 11
                color: Theme.accent
                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    text: card.badge
                    textFormat: Text.PlainText
                    color: Theme.accentInk
                    font.family: Theme.fontSans
                    font.pixelSize: 12
                    font.weight: Font.Bold
                }
                }
            }

            // Compact grid: the title on a shade over the cover's foot.
            Loader {
                active: card.titleInside
                anchors.left: cover.left
                anchors.right: cover.right
                anchors.bottom: cover.bottom
                sourceComponent: Rectangle {
                height: Math.min(cover.height, insideTitle.implicitHeight + chapterCount.height + (card.shownProgress >= 0 ? 30 : 22))
                radius: Theme.radiusCover
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.55) }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.82) }
                }
                Text {
                    id: chapterCount
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 8
                    anchors.bottomMargin: card.shownProgress >= 0 ? 16 : 8
                    color: "white"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 9
                    height: text ? implicitHeight + 2 : 0
                    text: card.titleInside && card.item?.media === "comic" && card.item.availableUnits > 0
                        && !String(card.item.sourceUrl || "").startsWith("file:")
                        ? "↓ " + card.item.downloaded + "/" + card.item.availableUnits : ""
                }
                Text {
                    id: insideTitle
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 8
                    anchors.bottomMargin: chapterCount.height + (card.shownProgress >= 0 ? 16 : 8)
                    text: card.title
                    textFormat: Text.PlainText
                    color: "white"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    lineHeight: 1.05
                    style: Text.Raised
                    styleColor: Qt.rgba(0, 0, 0, 0.35)
                }
                }
            }

            Loader {
                active: card.shownProgress >= 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                height: 3
                sourceComponent: Rectangle {
                radius: 1.5
                color: "#990c0c0d"
                Rectangle {
                    width: parent.width * Math.max(0.04, Math.min(1, card.shownProgress))
                    height: parent.height
                    radius: 1.5
                    color: "#f2f2f3"
                }
                }
            }
        }

        Column {
            id: textColumn
            visible: !card.titleInside
            anchors.top: coverWrap.bottom
            anchors.topMargin: 9
            width: parent.width
            spacing: 2
            Text {
                width: parent.width
                text: card.title
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                wrapMode: card.titleLines > 1 ? Text.Wrap : Text.NoWrap
                maximumLineCount: card.titleLines
                elide: Text.ElideRight
                lineHeight: card.titleLines > 1 ? 1.1 : 1
            }
            Text {
                visible: text.length > 0
                width: parent.width
                text: card.subtitle
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
    }
}
