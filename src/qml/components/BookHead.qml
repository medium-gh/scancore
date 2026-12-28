import QtQuick
import QtQuick.Effects
import Scancore

// The top of a comic's or a novel's page, in the look the reader chose
// (Settings → Interface → Details page), and one row of what can be done.
// "corner": its cover in the corner, up under the status bar, its name beside
// it. "depth": the same places, the cover a card with its own colours behind.
// "middle": the whole cover in the middle, its name below. "cover": the cover
// across the page, its name at the foot of it. The button that reads is in
// the bar at the bottom, or here (`ownPlay`).
Item {
    id: head
    property var series: ({})
    property string referer: ""
    property string look: "corner"
    property var facts: []              // strings
    property bool saved: false
    property var library: ({})          // {id, media}
    property var quick: []
    property bool offersSummary: false  // something new: what it is about, in short
    property bool waiting: false        // more of it is still on its way
    property bool ownPlay: false
    property string iconName: "book-open"
    property string primaryText: ""
    property string primaryDetail: ""
    property real share: -1
    property bool busy: false
    // What the page around it is like.
    property real scrolled: 0
    property real inset: 0              // the status bar's
    property real barHeight: 52         // with the inset
    signal primary()
    signal toggled()
    signal more(Item anchor)

    readonly property bool soft: look === "depth" || look === "middle"
    readonly property bool middle: look === "middle"
    readonly property bool full: look === "cover"
    // Its name is beside the cover, not under or on it.
    readonly property bool beside: !middle && !full
    readonly property alias coverItem: cover
    readonly property real coverWidth: full ? width
        : middle ? Math.round(Math.max(150, Math.min(260, width * 0.476)))
        : look === "depth" ? Math.round(Math.max(140, Math.min(216, width * 0.417)))
        : Math.round(Math.max(150, Math.min(230, width * 0.447)))
    readonly property real coverHeight: Math.round(full ? Math.max(260, Math.min(inset + 408, width * 1.05)) : coverWidth * (soft ? 1.42 : 1.435))
    readonly property real coverTop: middle ? inset + 16 : soft ? Math.max(16, inset + 1) : 0
    // Where the cover ends, and the head with it.
    readonly property real foot: coverTop + coverHeight
    // The bar has its ground, then the name, as this goes under it.
    readonly property real groundAt: beside ? foot - barHeight : words.y - barHeight - 34
    readonly property real ground: Math.max(0, Math.min(1, (scrolled - groundAt) / 40))
    readonly property real named: Math.max(0, Math.min(1, (scrolled - groundAt - (beside ? 14 : 28)) / 40))
    readonly property bool tells: offersSummary && (said.visible || waiting)
    // On a picture, grey is hard to read.
    readonly property color quiet: look === "corner" ? Theme.textMuted : Theme.mix(Theme.text, Theme.textMuted, 0.36)

    width: parent ? parent.width : 400
    height: actions.y + actions.height + 8 + (tells ? 8 + (said.visible ? said.height : 2 * said.lineHeight) + 8 : 0)

    Loader {
        active: head.soft
        width: parent.width
        height: head.middle ? head.foot + 100 : head.foot + 66
        sourceComponent: SoftGround {
            from: head.middle ? 0.3 : 0.34
            source: head.series.cover || ""
            referer: head.referer
            opacity: head.shown
        }
    }
    Shadow { visible: head.soft && !Theme.retro; target: cover; lift: 1; opacity: head.shown * strength }
    Item {
        id: frame
        width: parent.width
        height: head.foot
        clip: head.full
        layer.enabled: head.full && (Theme.layered || Theme.glass)
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fades
            // A soft mask (by default MultiEffect cuts a mask to a hard edge).
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Cover {
            id: cover
            x: head.full ? 0 : head.middle ? Math.round((parent.width - width) / 2) : parent.width - width - (head.soft ? Theme.gutter : 0)
            // (Across the page it goes up slower than the page.)
            y: head.full ? Math.min(height, Math.max(0, head.scrolled)) * 0.35 : head.coverTop
            width: head.coverWidth
            height: head.coverHeight
            radius: head.full ? 0 : Math.round((head.soft ? 15 : 24) * Theme.roundness)
            square: head.look === "corner" ? Qt.vector4d(1, 1, 1, 0) : Qt.vector4d(0, 0, 0, 0)
            // Its top is what a cover is known by.
            eye: head.full ? 0 : 0.5
            keepWhileLoading: true
            source: head.series.cover || ""
            referer: head.referer
            title: head.full ? "" : head.series.title || ""
            // The clock and the battery keep a ground on a white cover.
            readonly property Component strip: Component {
                Item {
                    Rectangle {
                        width: parent.width
                        height: head.inset > 0 ? head.inset + 14 : 0
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.alpha(Theme.base, 0.5) }
                            GradientStop { position: 1; color: Theme.alpha(Theme.base, 0) }
                        }
                    }
                }
            }
            readonly property Component whole: Component { PictureShade { from: head.fadeFrom } }
            // (HeroLayer: the cover that flies here takes this on as it comes.)
            readonly property Component shade: head.full ? whole : head.look === "corner" ? strip : null
        }
        Loader {
            x: cover.x
            width: cover.width
            height: head.full ? parent.height : cover.height
            active: head.full || (head.look === "corner" && head.inset > 0)
            sourceComponent: cover.shade
        }
    }
    // (Higher under a long name.)
    readonly property real fadeFrom: Math.max(0.2, Math.min(0.42, (words.y - 96) / Math.max(1, foot)))
    Loader {
        id: fades
        width: frame.width
        height: frame.height
        visible: false
        active: frame.layer.enabled
        layer.enabled: active
        sourceComponent: Item {
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: "white" }
                    GradientStop { position: head.fadeFrom; color: "white" }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
    }

    // It comes once the cover has flown in, or at once.
    property real shown: 0
    SequentialAnimation {
        id: reveal
        PauseAnimation { id: wait }
        NumberAnimation { target: head; property: "shown"; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
    }
    Component.onCompleted: {
        wait.duration = Router.shell?.flying ? Motion.hero * 0.55 : 0
        reveal.start()
        Qt.callLater(() => { if (Router.shell && Router.shell.land) Router.shell.land(head.coverItem) })
    }

    Item {
        id: words
        x: Theme.gutter
        y: head.beside ? head.barHeight : head.middle ? head.foot + 18 : head.foot - 4 - height
        width: head.beside ? parent.width - head.coverWidth - 16 - x - (head.soft ? Theme.gutter : 0) : parent.width - 2 * x
        height: head.beside ? head.foot - head.barHeight : about.height + 8 + below.height
        // Each goes as it comes to the bar, not to be written across it.
        function under(top) { return 1 - Math.max(0, Math.min(1, (head.scrolled - (y + top - head.barHeight) + 8) / 36)) }
        opacity: head.shown
        transform: Translate { x: head.beside ? (1 - head.shown) * -10 : 0; y: head.beside ? 0 : (1 - head.shown) * 10 }
        Column {
            id: about
            anchors.bottom: parent.bottom
            width: parent.width
            opacity: words.under(y)
            component Line: Text {
                visible: text.length > 0
                width: parent.width
                textFormat: Text.PlainText
                horizontalAlignment: head.middle ? Text.AlignHCenter : Text.AlignLeft
                elide: Text.ElideRight
                color: head.quiet
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(20 * Theme.textScale)
            }
            Line {
                visible: head.beside && text.length > 0
                text: head.series.author || ""
            }
            Line {
                text: (head.beside ? [] : [head.series.author]).concat(head.facts).filter(f => !!f).join(" · ")
                wrapMode: Text.Wrap
                maximumLineCount: 2
            }
        }
        // Beside the cover it has the room there is and is written as large as
        // fits; under it, or on it, it takes its own.
        component Name: Text {
            width: parent.width
            text: head.series.title || ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.fontDisplay
            font.weight: Font.Bold
            font.letterSpacing: -0.5
            elide: Text.ElideRight
        }
        Name {
            id: name
            readonly property real room: parent.height - about.height - 10
            visible: head.beside
            height: Math.max(24, room)
            y: about.y - 10 - height - 2
            verticalAlignment: Text.AlignBottom
            opacity: words.under(y + height - contentHeight)
            font.pixelSize: Math.round(28 * Math.min(1.15, Theme.textScale))
            // As large as it can be: a long name, or a long word in it, is
            // written smaller before anything of it is cut.
            fontSizeMode: Text.Fit
            minimumPixelSize: 17
            wrapMode: Text.WordWrap
            lineHeight: 0.87
        }
        Name {
            id: below
            visible: !head.beside
            horizontalAlignment: head.middle ? Text.AlignHCenter : Text.AlignLeft
            opacity: words.under(0)
            font.pixelSize: Math.round(((head.full ? 34 : 28) - (text.length > 52 ? 10 : text.length > 26 ? 6 : 0)) * Math.min(1.15, Theme.textScale))
            wrapMode: Text.Wrap
            maximumLineCount: 5
            lineHeightMode: Text.FixedHeight
            lineHeight: Math.round(font.pixelSize * 1.12)
        }
    }

    PlayPill {
        id: play
        visible: head.ownPlay
        x: Theme.gutter
        y: actions.from
        width: Math.min(parent.width - 2 * x, 520)
        iconName: head.iconName
        text: head.primaryText
        detail: head.primaryDetail
        share: head.share
        busy: head.busy
        onClicked: head.primary()
    }
    BookActions {
        id: actions
        readonly property real from: (head.middle ? words.y + words.height : head.foot) + 16
        x: Theme.gutter
        y: from + (head.ownPlay ? play.height + 10 : 0)
        width: Math.min(parent.width - 2 * x, 520)
        opacity: head.shown
        library: head.library
        saved: head.saved
        quick: head.quick
        onToggled: head.toggled()
        onMore: (anchor) => head.more(anchor)
    }
    SummaryText {
        id: said
        series: head.offersSummary ? head.series : ({})
        lines: 2
        x: Theme.gutter
        y: actions.y + actions.height + 17
        width: Math.min(parent.width - 2 * x, 640)
        opacity: head.shown
    }
}
