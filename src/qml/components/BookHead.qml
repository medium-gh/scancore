import QtQuick
import Scancore

// The top of a comic's or a novel's page: its cover in the corner, up under
// the status bar, its name beside it, and one row of what can be done. The
// button that reads is in the bar at the bottom, or here (`ownPlay`).
Item {
    id: head
    property var series: ({})
    property string referer: ""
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

    readonly property alias coverItem: cover
    readonly property real coverWidth: Math.round(Math.max(150, Math.min(230, width * 0.447)))
    readonly property real coverHeight: Math.round(coverWidth * 1.435)
    readonly property real ground: Math.max(0, Math.min(1, (scrolled - (coverHeight - barHeight)) / 40))
    readonly property real named: Math.max(0, Math.min(1, (scrolled - (coverHeight - barHeight + 14)) / 40))
    readonly property bool tells: offersSummary && (said.visible || waiting)

    width: parent ? parent.width : 400
    height: actions.y + actions.height + 8 + (tells ? 8 + (said.visible ? said.height : 2 * said.lineHeight) + 8 : 0)

    Cover {
        id: cover
        anchors.right: parent.right
        width: head.coverWidth
        height: head.coverHeight
        radius: Math.round(24 * Theme.roundness)
        square: Qt.vector4d(1, 1, 1, 0)
        keepWhileLoading: true
        source: head.series.cover || ""
        referer: head.referer
        title: head.series.title || ""
        // The clock and the battery keep a ground on a white cover.
        readonly property Component shade: Component {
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
        Loader { anchors.fill: parent; active: head.inset > 0; sourceComponent: cover.shade }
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
        y: head.barHeight
        width: parent.width - head.coverWidth - 16 - x
        height: head.coverHeight - y
        // Each goes as it comes to the bar, not to be written across it.
        function under(top) { return 1 - Math.max(0, Math.min(1, (head.scrolled - (y + top - head.barHeight) + 8) / 36)) }
        opacity: head.shown
        transform: Translate { x: (1 - head.shown) * -10 }
        Column {
            id: about
            anchors.bottom: parent.bottom
            width: parent.width
            opacity: words.under(y)
            Text {
                visible: text.length > 0
                width: parent.width
                text: head.series.author || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(20 * Theme.textScale)
            }
            Text {
                visible: text.length > 0
                width: parent.width
                text: head.facts.filter(f => !!f).join(" · ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.round(20 * Theme.textScale)
            }
        }
        Text {
            id: name
            readonly property real room: parent.height - about.height - 10
            width: parent.width
            height: Math.max(24, room)
            y: about.y - 10 - height - 2
            verticalAlignment: Text.AlignBottom
            opacity: words.under(y + height - contentHeight)
            text: head.series.title || ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round(28 * Math.min(1.15, Theme.textScale))
            font.weight: Font.Bold
            font.letterSpacing: -0.5
            // As large as it can be: a long name, or a long word in it, is
            // written smaller before anything of it is cut.
            fontSizeMode: Text.Fit
            minimumPixelSize: 17
            wrapMode: Text.WordWrap
            elide: Text.ElideRight
            lineHeight: 0.87
        }
    }

    PlayPill {
        id: play
        visible: head.ownPlay
        x: Theme.gutter
        y: head.coverHeight + 16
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
        x: Theme.gutter
        y: head.coverHeight + 16 + (head.ownPlay ? play.height + 10 : 0)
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
