import QtQuick
import Scancore

// The top of a comic's or a novel's page in a wide window, with the whole
// cover on its own colours, and its name, what it is about and what can be
// done beside it ("middle" and "cover" of Settings → Details page: across a
// wide page a cover would only show a strip of itself).
Item {
    id: banner
    property var series: ({})
    property string referer: ""
    property var facts: []              // strings
    property bool saved: false
    property var library: ({})          // {id, media}
    property var quick: []
    property string iconName: "book-open"
    property string primaryText: ""
    property string primaryDetail: ""
    property real share: -1
    property bool busy: false
    // What the page around it is like.
    property real scrolled: 0
    property real inset: 0              // the status bar's
    property real barHeight: 60         // with the inset
    signal primary()
    signal toggled()
    signal more(Item anchor)

    readonly property alias coverItem: cover
    // (Not before the page moves: a long name begins high up.)
    readonly property real groundAt: Math.max(0, words.y - barHeight - 26)
    readonly property real ground: Math.max(0, Math.min(1, (scrolled - groundAt) / 40))
    readonly property real named: Math.max(0, Math.min(1, (scrolled - groundAt - 28) / 40))
    readonly property color quiet: Theme.mix(Theme.text, Theme.textMuted, 0.36)
    readonly property real foot: Math.max(cover.y + cover.height, words.y + words.height)

    width: parent ? parent.width : 1000
    height: foot + 26

    SoftGround {
        width: parent.width
        height: banner.height
        from: 0.3
        source: banner.series.cover || ""
        referer: banner.referer
        opacity: banner.shown
    }
    Shadow { visible: !Theme.retro; target: cover; lift: 1; opacity: banner.shown * strength }
    Cover {
        id: cover
        // (Past the button that goes back; Retro has it in the app bar.)
        x: Theme.gutter + (Theme.retro ? 0 : 44 + 20)
        y: banner.inset + 36
        width: 226
        height: 322
        radius: Math.round(16 * Theme.roundness)
        keepWhileLoading: true
        source: banner.series.cover || ""
        referer: banner.referer
        title: banner.series.title || ""
    }

    // It comes once the cover has flown in, or at once.
    property real shown: 0
    SequentialAnimation {
        id: reveal
        PauseAnimation { id: wait }
        NumberAnimation { target: banner; property: "shown"; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
    }
    Component.onCompleted: {
        wait.duration = Router.shell?.flying ? Motion.hero * 0.55 : 0
        reveal.start()
        Qt.callLater(() => { if (Router.shell && Router.shell.land) Router.shell.land(banner.coverItem) })
    }

    Column {
        id: words
        x: cover.x + cover.width + 36
        width: parent.width - x - Theme.gutter
        // At the foot of the cover, or higher where there is more of it.
        y: Math.max(cover.y, cover.y + cover.height - height)
        opacity: banner.shown
        transform: Translate { x: (1 - banner.shown) * 12 }
        Text {
            id: name
            width: parent.width
            text: banner.series.title || ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round((text.length > 60 ? 28 : text.length > 32 ? 34 : 44) * Math.min(1.15, Theme.textScale))
            font.weight: Font.Bold
            font.letterSpacing: -0.9
            lineHeightMode: Text.FixedHeight
            lineHeight: Math.round(font.pixelSize * 1.1)
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }
        Text {
            visible: text.length > 0
            topPadding: 8
            width: parent.width
            text: [banner.series.author].concat(banner.facts).filter(f => !!f).join(" · ")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: banner.quiet
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        SummaryText {
            series: banner.series
            topPadding: 10
            width: Math.min(parent.width, 620)
            lines: 3
            leading: 23
            color: banner.quiet
            font.pixelSize: Math.round(15 * Theme.textScale)
        }
        Item { width: 1; height: 18 }
        Row {
            id: row
            width: Math.min(parent.width, 600)
            spacing: 8
            PlayPill {
                height: 52
                width: Math.max(180, Math.min(250, row.width * 0.42))
                twoLines: true
                iconName: banner.iconName
                text: banner.primaryText
                detail: banner.primaryDetail
                share: banner.share
                busy: banner.busy
                onClicked: banner.primary()
            }
            BookActions {
                diameter: 52
                width: Math.min(row.width - x, 340)
                library: banner.library
                saved: banner.saved
                quick: banner.quick
                onToggled: banner.toggled()
                onMore: (anchor) => banner.more(anchor)
            }
        }
    }
}
