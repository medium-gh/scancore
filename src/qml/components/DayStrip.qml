import QtQuick
import Scancore

// What comes out, on a line, by the hour: today's with how long until then,
// the days after with their name. items: [{media, title, cover, at, unit,
// seriesId, anilistId, guess}], by `at`.
Item {
    id: strip
    property var items: []
    property bool loading: false
    // It starts at what comes next, with the one before in sight.
    property bool fromNow: false
    signal opened(var item, Item picture)
    readonly property int cardWidth: Theme.compact ? 148 : 200
    readonly property int gap: 12
    readonly property real by: Math.max(1, Theme.textScale)
    readonly property real pictureHeight: Math.round(cardWidth * 0.6)
    readonly property real timeHeight: Math.round(22 * by)
    // Counted again every half minute, while it shows.
    property double now: Date.now() / 1000
    Timer { interval: 30000; running: strip.visible && Qt.application.active; repeat: true; triggeredOnStart: true; onTriggered: strip.now = Date.now() / 1000 }

    width: parent ? parent.width : 800
    implicitHeight: timeHeight + 17 + pictureHeight + 8 + Math.ceil(39 * by)
    height: implicitHeight

    function clock(at) { return Qt.formatTime(new Date(at * 1000), Qt.locale().timeFormat(Locale.ShortFormat)) }
    function dayOf(at) { const d = new Date(at * 1000); d.setHours(0, 0, 0, 0); return d.getTime() }
    // [large, small]: "18:30 in 40 min", "Thu 19:00"; a guess has no hour.
    function when(it) {
        const today = dayOf(now), day = dayOf(it.at), days = Math.round((day - today) / 86400000)
        if (days <= 0 && !it.guess) return [clock(it.at), it.at > now ? Router.untilText(it.at, now) : qsTr("out")]
        const name = days <= 0 ? qsTr("Today") : days === 1 ? qsTr("Tomorrow") : days < 7 ? Qt.formatDate(new Date(it.at * 1000), "ddd") : Qt.formatDate(new Date(it.at * 1000), "d MMM")
        return [name, it.guess ? "" : clock(it.at)]
    }

    ListView {
        id: list
        anchors.fill: parent
        orientation: ListView.Horizontal
        leftMargin: Theme.gutter
        rightMargin: Theme.gutter
        spacing: strip.gap
        boundsBehavior: Flickable.StopAtBounds
        flickDeceleration: Motion.flickDeceleration
        maximumFlickVelocity: Motion.flickVelocity
        cacheBuffer: Theme.touch ? strip.cardWidth : 600
        Glide { flick: list }
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse
            orientation: Qt.Horizontal
            onWheel: (event) => arrows.go(event.angleDelta.x < 0 ? 1 : -1)
        }
        model: strip.items
        property bool begun: false
        onCountChanged: if (strip.fromNow && !begun && count > 0) Qt.callLater(list.begin)
        function begin() {
            if (begun || count === 0) return
            begun = true
            const coming = strip.items.findIndex(it => it.at > strip.now), at = (coming < 0 ? count : coming) - 1
            if (at <= 0) return
            forceLayout()
            contentX = originX - leftMargin + Math.max(0, Math.min(at * (strip.cardWidth + strip.gap), count * (strip.cardWidth + strip.gap) - strip.gap + leftMargin + rightMargin - width))
        }
        delegate: TitleButton {
            id: card
            required property var modelData
            required property int index
            readonly property bool past: modelData.at <= strip.now
            readonly property var told: strip.when(modelData)
            item: modelData
            width: strip.cardWidth
            height: list.height
            radius: Theme.radiusCover
            // (An entry that is not in the library has no options yet.)
            hasMenu: !!modelData.seriesId
            picture: cover
            onOpened: (it, picture) => strip.opened(it, picture)
            background: null
            contentItem: Item {
                Row {
                    id: times
                    height: strip.timeHeight
                    spacing: 7
                    Text {
                        id: large
                        anchors.baseline: parent.top
                        anchors.baselineOffset: Math.round(17 * strip.by)
                        text: card.told[0]
                        color: card.past ? Theme.textFaint : Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Math.round(17 * Theme.textScale)
                        font.weight: Font.DemiBold
                    }
                    Text {
                        anchors.baseline: large.baseline
                        width: Math.min(implicitWidth, card.width - large.width - 7)
                        text: card.told[1]
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        elide: Text.ElideRight
                    }
                }
                Rectangle {
                    y: strip.timeHeight + 8
                    width: parent.width + strip.gap
                    height: 1
                    color: card.past ? Theme.textFaint : Theme.borderStrong
                    visible: card.index < list.count - 1
                }
                Rectangle {
                    y: strip.timeHeight + 5
                    width: 7
                    height: 7
                    radius: Theme.pill(height)
                    color: card.past ? Theme.textFaint : Theme.accent
                }
                Cover {
                    id: cover
                    y: strip.timeHeight + 17
                    width: parent.width
                    height: strip.pictureHeight
                    radius: Theme.radiusCover
                    eye: 0.22
                    opacity: card.past ? 0.5 : 1
                    source: card.item.cover || ""
                    referer: card.referer
                    title: card.item.title || ""
                    scale: card.pressed ? 0.98 : 1
                    Behavior on scale { NumberAnimation { duration: Motion.fast } }
                    zoom: card.hovered ? 1.05 : 1
                    Behavior on zoom { NumberAnimation { duration: Motion.slow; easing.type: Easing.OutCubic } }
                }
                Column {
                    anchors.top: cover.bottom
                    anchors.topMargin: 8
                    width: parent.width
                    spacing: 1
                    Text {
                        width: parent.width
                        text: card.item.title || ""
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: !card.item.unit ? "" : card.item.media === "anime" ? qsTr("Episode %1").arg(card.item.unit) : qsTr("Chapter %1").arg(card.item.unit)
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
    RowArrows { id: arrows; visible: !Theme.touch; row: list; middle: strip.timeHeight + 17 + strip.pictureHeight / 2; stride: strip.cardWidth + strip.gap }

    Row {
        visible: strip.loading && strip.items.length === 0
        x: Theme.gutter
        spacing: strip.gap
        Repeater {
            model: parent.visible ? Math.ceil(strip.width / (strip.cardWidth + strip.gap)) : 0
            Column {
                spacing: 8
                Item { width: 1; height: strip.timeHeight + 9 }
                Shimmer { width: strip.cardWidth; height: strip.pictureHeight; radius: Theme.radiusCover }
                Shimmer { width: strip.cardWidth * 0.7; height: 12; radius: 6 }
            }
        }
    }
}
