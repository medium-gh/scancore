import QtQuick
import Scancore

// How far through a chapter: the comic reader's progress bar, and its
// previews in Settings → Reading and the welcome screens. Three looks:
//   "segments": one flat piece per page, flush with the edge (tap a page)
//   "line":     one continuous line that fills as you read
//   "floating": a rounded bar off the edge, with the page number
// on the left, right or bottom edge. Drawn with a handful of rectangles
// (segments: one per page, reused), no layers or effects, so it costs
// nothing while scrolling.
Item {
    id: bar
    property int count: 0
    property int current: 0
    property bool finished: false
    property string look: "segments"
    property string edge: "left"
    // Right-to-left reading fills a bottom bar from the right.
    property bool reversed: false
    property int thickness: 3
    property color unread: "#e4e4e7"
    property color read: "#8b8b94"
    property color currentColor: "#000000"
    // How see-through the whole bar is (1 = solid).
    property real strength: 0.85
    property bool interactive: true
    // Pages with reactions (PageReactions): a dot beside the bar at each.
    property var marks: []
    property color markColor: "#f59e0b"
    // Free space between the bar and the window's edge (status bar).
    property real inset: 0
    property real insetBottom: 0
    // A page tapped or dragged to.
    signal picked(int index)
    // A finger moves it at once (the controls are up), or only after a short
    // hold: it lies where thumbs scroll.
    property bool ready: true
    readonly property alias held: hold.held

    readonly property bool horizontal: edge === "bottom"
    readonly property bool floating: look === "floating"
    // Along the bar, and across it (the part that is drawn).
    readonly property real length: horizontal ? width - (floating ? 2 * margin : 0) : height - inset - insetBottom - (floating ? 2 * margin : 0)
    readonly property real margin: floating ? Math.max(24, (horizontal ? width : height) * 0.2) : 0
    readonly property real drawn: floating ? Math.max(6, thickness + 3) : thickness
    property int preview: -1
    // The page a pointer rests over, before it is pressed.
    property int hovered: -1
    // A picture of the page is shown beside it (PagePeek), number included.
    property bool peeked: false
    // Where a page is along the bar, and how far the bar reaches off its edge.
    function placeOf(index) {
        const at = (index + 0.5) / Math.max(1, count) * length
        return horizontal ? track.x + (reversed ? length - at : at) : track.y + at
    }
    readonly property real reachOut: track.off + track.across
    readonly property int displayed: preview >= 0 ? preview : current
    readonly property bool atEnd: preview < 0 && finished
    readonly property real done: count > 0 ? (atEnd ? 1 : (displayed + 1) / count) : 0
    onCountChanged: { preview = -1; hovered = -1 }
    onInteractiveChanged: if (!interactive) { preview = -1; hovered = -1 }

    activeFocusOnTab: interactive && count > 1
    Accessible.ignored: !interactive || count < 2
    Accessible.role: Accessible.Slider
    Accessible.name: qsTr("Chapter page")
    Accessible.description: qsTr("Page %1 of %2").arg(displayed + 1).arg(count)
    Accessible.onIncreaseAction: step(1)
    Accessible.onDecreaseAction: step(-1)
    function step(delta) {
        if (!interactive || count < 2 || preview >= 0) return
        const index = Math.max(0, Math.min(count - 1, current + delta))
        if (index !== current) picked(index)
    }
    // A television's remote: never the first stop (the buttons are), and
    // the arrows across it lead away.
    readonly property bool remoteLast: true
    Keys.onPressed: (event) => {
        const along = horizontal ? { [Qt.Key_Left]: reversed ? 1 : -1, [Qt.Key_Right]: reversed ? -1 : 1 }
                                 : { [Qt.Key_Up]: -1, [Qt.Key_Down]: 1 }
        const by = along[event.key]
        if (!by) return
        event.accepted = true
        step(by)
    }

    opacity: activeFocus ? 1 : strength

    // The bar's box in the item: an edge strip, or a floating pill.
    Item {
        id: track
        readonly property real across: bar.drawn
        readonly property real off: bar.floating ? (bar.horizontal ? 18 : 10) : 0
        x: bar.horizontal ? bar.margin : bar.edge === "right" ? bar.width - across - off : off
        y: bar.horizontal ? bar.height - bar.insetBottom - across - off : bar.inset + bar.margin
        width: bar.horizontal ? bar.length : across
        height: bar.horizontal ? across : bar.length

        Rectangle {
            visible: bar.activeFocus
            anchors.fill: parent
            color: "transparent"
            border.color: bar.markColor
            border.width: 2
            z: 2
        }
        // ------------------------------------------------ segments
        Repeater {
            model: bar.look === "segments" ? bar.count : 0
            Rectangle {
                required property int index
                readonly property real gap: bar.count > 0 && (bar.length - (bar.count - 1)) / bar.count >= 3 ? 1 : 0
                readonly property real segment: bar.count > 0 ? (bar.length - (bar.count - 1) * gap) / bar.count : 0
                readonly property int at: bar.reversed && bar.horizontal ? bar.count - 1 - index : index
                // Whole pixels, so the 1 px gaps stay visible.
                readonly property int start: Math.round(at * (segment + gap))
                readonly property int end: Math.round((at + 1) * (segment + gap))
                x: bar.horizontal ? start : 0
                y: bar.horizontal ? 0 : start
                width: bar.horizontal ? Math.max(1, end - start - gap) : track.width
                height: bar.horizontal ? track.height : Math.max(1, end - start - gap)
                color: index === bar.displayed && !bar.atEnd ? bar.currentColor
                     : index < bar.displayed || bar.atEnd ? bar.read : bar.unread
            }
        }

        // ------------------------------------------------ line and floating
        Rectangle {
            visible: bar.look !== "segments"
            anchors.fill: parent
            radius: bar.floating ? width / 2 > height / 2 ? height / 2 : width / 2 : 0
            color: bar.unread
            Rectangle {
                readonly property real fill: Math.max(bar.floating ? Math.min(parent.width, parent.height) : 0,
                                                      (bar.horizontal ? parent.width : parent.height) * bar.done)
                x: bar.horizontal && bar.reversed ? parent.width - width : 0
                width: bar.horizontal ? fill : parent.width
                height: bar.horizontal ? parent.height : fill
                radius: parent.radius
                color: bar.read
                Behavior on width { enabled: bar.horizontal; NumberAnimation { duration: Motion.fast } }
                Behavior on height { enabled: !bar.horizontal; NumberAnimation { duration: Motion.fast } }
                // Where you are: the end of the fill.
                Rectangle {
                    visible: !bar.atEnd
                    readonly property real size: Math.max(bar.drawn, 4)
                    width: bar.horizontal ? Math.min(size, parent.width) : parent.width
                    height: bar.horizontal ? parent.height : Math.min(size, parent.height)
                    x: bar.horizontal ? (bar.reversed ? 0 : parent.width - width) : 0
                    y: bar.horizontal ? 0 : parent.height - height
                    radius: parent.radius
                    color: bar.currentColor
                }
            }
        }
    }

    // Pages with reactions: dots just inside the bar's edge.
    Repeater {
        model: bar.count > 0 ? bar.marks.filter(m => m >= 0 && m < bar.count) : []
        Rectangle {
            required property int modelData
            readonly property real along: (modelData + 0.5) / bar.count * bar.length
            readonly property real pos: bar.horizontal && bar.reversed ? bar.length - along : along
            width: 5
            height: 5
            radius: 2.5
            color: bar.markColor
            border.width: 1
            border.color: Qt.rgba(0, 0, 0, 0.5)
            x: bar.horizontal ? track.x + pos - width / 2
                              : bar.edge === "right" ? track.x - width - 3 : track.x + track.width + 3
            y: bar.horizontal ? track.y - height - 3 : track.y + pos - height / 2
        }
    }

    // The floating bar's page number, beside it.
    Text {
        visible: (bar.floating || (bar.preview >= 0 && !bar.peeked)) && bar.count > 0
        text: (bar.displayed + 1) + " / " + bar.count
        color: "white"
        style: Text.Outline
        styleColor: Qt.rgba(0, 0, 0, 0.6)
        font.family: Theme.fontSans
        font.pixelSize: Theme.textXs
        font.weight: Font.DemiBold
        font.features: { "tnum": 1 }
        x: bar.horizontal ? (bar.width - implicitWidth) / 2 : bar.edge === "right" ? track.x - implicitWidth - 6 : track.x + track.width + 6
        y: bar.horizontal ? track.y - implicitHeight - 4 : track.y + track.height * bar.done - implicitHeight / 2
    }

    HoldSlide {
        id: hold
        enabled: bar.interactive && bar.count > 0 && !bar.ready
        anchors.fill: area
        onGrabbed: (x, y) => area.pick(bar.horizontal ? x : y)
        onSlid: (x, y) => area.pick(bar.horizontal ? x : y)
        onDropped: (kept) => {
            const index = bar.preview
            bar.preview = -1
            if (kept && index >= 0) bar.picked(index)
        }
    }
    MouseArea {
        id: area
        enabled: bar.interactive && bar.count > 0
        // Wider than what it paints, so it is easy to hit.
        readonly property real reach: track.across + track.off + bar.thickness + 6
        x: bar.horizontal ? track.x : bar.edge === "right" ? bar.width - reach : 0
        y: bar.horizontal ? bar.height - bar.insetBottom - reach : track.y
        width: bar.horizontal ? track.width : reach
        height: bar.horizontal ? reach : track.height
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: !App.mobile
        onExited: bar.hovered = -1
        // A finger that goes sideways off an upright bar is turning the page
        // (or going back): the bar lets go of it, and jumps nowhere.
        property bool settled: false
        property bool aside: false
        property point from
        preventStealing: !aside
        // Preview without loading intermediate pages or writing history.
        function pageAt(pos) {
            const along = bar.horizontal ? (bar.reversed ? track.width - pos : pos) : pos
            return Math.max(0, Math.min(bar.count - 1, Math.floor(along / Math.max(1, bar.length) * bar.count)))
        }
        function pick(pos) { bar.preview = pageAt(pos) }
        onPressed: (mouse) => {
            if (!bar.ready && mouse.source !== Qt.MouseEventNotSynthesized) {
                mouse.accepted = false
                return
            }
            settled = bar.horizontal || mouse.source === Qt.MouseEventNotSynthesized
            aside = false
            from = Qt.point(mouse.x, mouse.y)
            pick(bar.horizontal ? mouse.x : mouse.y)
        }
        onPositionChanged: (mouse) => {
            if (!pressed) {
                if (containsMouse && mouse.source === Qt.MouseEventNotSynthesized) bar.hovered = pageAt(bar.horizontal ? mouse.x : mouse.y)
                return
            }
            if (bar.preview < 0) return
            if (!settled) {
                const dx = Math.abs(mouse.x - from.x), dy = Math.abs(mouse.y - from.y)
                if (Math.max(dx, dy) < 5) return
                settled = true
                if (dx > dy) { aside = true; bar.preview = -1; return }
            }
            pick(bar.horizontal ? mouse.x : mouse.y)
        }
        onCanceled: bar.preview = -1
        onReleased: (mouse) => {
            if (bar.preview < 0) return
            pick(bar.horizontal ? mouse.x : mouse.y)
            const index = bar.preview
            bar.preview = -1
            bar.picked(index)
        }
    }
}
