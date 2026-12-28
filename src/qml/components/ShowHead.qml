import QtQuick
import QtQuick.Effects
import Scancore

// The top of a show's or a film's page: its picture across the page, its
// name or logo at the foot of it, and the button that plays. Wide windows
// have the picture to the right, and what is said of it on the left.
Item {
    id: head
    property var show: ({})             // title, cover, coverLarge, banner, description
    property string referer: ""         // of its source's own pictures
    property var logoOf: null           // VideoPrefs.logoOf()
    property bool here: true
    property var facts: []              // strings
    property string primaryText: ""
    property string primaryDetail: ""
    property string primaryName: ""      // said in full, for a screen reader
    property real share: -1
    property bool busy: false
    property bool playable: true
    property bool saved: false
    property bool keepable: true        // can be in the library
    property bool waiting: false        // more about it is on its way
    property var library: ({})          // {id, media}
    // Wide windows have room for these: [{icon, text, run, visible}].
    property var extra: []
    // What the page around it is like.
    property real scrolled: 0
    property real inset: 0              // the status bar's
    property real pageHeight: 800
    property real barHeight: 52
    signal primary()
    signal toggled()

    readonly property bool tall: width < 640
    readonly property alias coverItem: art
    readonly property alias logo: logo
    // The page's bar has its ground, then the name, as this goes under it.
    readonly property real ground: Math.max(0, Math.min(1, (scrolled - (frame.height - barHeight - 118)) / 40))
    readonly property real named: Math.max(0, Math.min(1, (scrolled - (frame.height - barHeight - 90)) / 40))

    width: parent ? parent.width : 400
    height: tall ? frame.height + (said.visible ? 26 + said.height : 14 + room) : frame.height
    // The place of what it is about, kept until that is here: what is under
    // it does not move.
    property real room: said.visible ? 0 : waiting ? 12 + said.lines * said.lineHeight : 0
    Behavior on room { enabled: !head.waiting && !said.visible; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }

    Item {
        id: frame
        width: parent.width
        height: head.tall ? Math.round(Math.min(head.inset + 432, head.width * 1.14, Math.max(300, head.pageHeight * 0.56)))
                          : Math.round(Math.max(head.inset + 92 + title.height + 14 + line.height + 14 + (said.visible ? said.height + 18 : 0) + 46 + 22,
                                                Math.min(404, head.pageHeight * 0.52)))
        clip: true
        layer.enabled: Theme.layered || Theme.glass
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fades
            // A soft mask (by default MultiEffect cuts a mask to a hard edge).
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Cover {
            id: art
            readonly property bool wideArt: !head.tall && !!head.show.banner
            // It goes up slower than the page.
            y: Math.min(height, Math.max(0, head.scrolled)) * 0.35
            anchors.right: parent.right
            width: head.tall ? parent.width : wideArt ? Math.round(parent.width * 0.76) : Math.round(Math.min(parent.width * 0.5, parent.height * 0.9))
            height: parent.height
            radius: 0
            tint: Theme.surface
            keepWhileLoading: true
            referer: VideoPrefs.refererOf(source, head.referer)
            source: (head.tall ? head.show.coverLarge || head.show.cover || head.show.banner : head.show.banner || head.show.coverLarge || head.show.cover) || ""
            // (HeroLayer: the cover that flies here takes this on as it comes.)
            readonly property Component shade: Component { PictureShade { from: head.fadeFrom; aside: !head.tall } }
        }
        PictureShade {
            x: art.x
            width: art.width
            height: parent.height
            from: head.fadeFrom
            aside: !head.tall
        }
    }
    // (Higher under a long name.)
    readonly property real fadeFrom: !tall ? 0.66 : Math.max(0.2, Math.min(0.42, (title.y - 96) / Math.max(1, frame.height)))
    Item {
        id: fades
        width: frame.width
        height: frame.height
        visible: false
        layer.enabled: Theme.layered || Theme.glass
        Rectangle {
            x: art.x
            width: art.width
            height: parent.height
            gradient: Gradient {
                GradientStop { position: 0; color: "white" }
                GradientStop { position: head.fadeFrom; color: "white" }
                GradientStop { position: 1; color: "transparent" }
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
        wait.duration = Router.shell?.flying ? Motion.hero * 0.7 : 0
        reveal.start()
        Qt.callLater(() => { if (Router.shell && Router.shell.land) Router.shell.land(head.coverItem) })
    }

    // The name goes before it would be under the bar's buttons.
    readonly property real leaving: 1 - Math.max(0, Math.min(1, (scrolled - (title.y - barHeight - 6)) / 60))

    Item {
        id: title
        x: Theme.gutter
        width: head.tall ? parent.width - 2 * x : Math.min(520, parent.width * 0.44)
        height: Math.max(logo.wanted ? logo.height : 0, logo.titleShown > 0 || !logo.wanted ? name.height : 0)
        y: line.y - height - (head.tall ? 12 : 14)
        opacity: head.shown * head.leaving
        TitleLogo {
            id: logo
            of: head.logoOf
            here: head.here
            overLight: !Theme.dark
            anchors.bottom: parent.bottom
            mostWidth: head.tall ? Math.min(parent.width * 0.74, 300) : 340
            mostHeight: head.tall ? 96 : 124
            area: head.tall ? 21000 : 36000
        }
        Text {
            id: name
            anchors.bottom: parent.bottom
            opacity: logo.titleShown
            width: parent.width
            text: head.show.title || ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round((head.tall ? (text.length > 52 ? 24 : text.length > 32 ? 28 : 34) : text.length > 44 ? 30 : 40) * Math.min(1.15, Theme.textScale))
            font.weight: Font.Bold
            font.letterSpacing: -0.6
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            lineHeightMode: Text.FixedHeight
            lineHeight: Math.round(font.pixelSize * 1.12)
            // (Lines closer than the font's own: the letters stay in their middle.)
            transform: Translate { y: (name.lineHeight - tallness.height) / 2 }
            FontMetrics { id: tallness; font: name.font }
        }
    }
    Text {
        id: line
        x: Theme.gutter
        width: title.width
        y: (head.tall ? buttons.y : said.visible ? said.y : buttons.y) - height - (head.tall ? 16 : 14)
        opacity: head.shown * head.leaving
        text: [logo.rest].concat(head.facts).filter(f => !!f).join(" · ")
        textFormat: Text.PlainText
        color: Theme.mix(Theme.text, Theme.textMuted, 0.36)
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }
    SummaryText {
        id: said
        series: head.show
        lines: head.tall ? 2 : 3
        leading: head.tall ? 21 : 22
        x: Theme.gutter
        y: head.tall ? frame.height + 17 : buttons.y - height - 18
        width: head.tall ? parent.width - 2 * x : Math.min(460, parent.width * 0.36)
        opacity: head.shown
    }
    Row {
        id: buttons
        x: Theme.gutter
        y: frame.height - (head.tall ? 0 : 22) - height
        opacity: head.shown
        spacing: 8
        readonly property int tall: head.tall ? 52 : 46
        PlayPill {
            id: play
            visible: head.playable
            height: buttons.tall
            width: head.tall ? head.width - 2 * Theme.gutter - rest.width - buttons.spacing : Math.max(224, implicitWidth)
            iconName: "play-filled"
            text: head.primaryText
            detail: head.primaryDetail
            Accessible.name: (head.primaryName || text) + (detail ? ", " + detail : "")
            share: head.share
            busy: head.busy
            onClicked: head.primary()
        }
        Row {
            id: rest
            spacing: 8
            LibraryButton {
                visible: head.keepable
                diameter: buttons.tall
                series: head.library
                saved: head.saved
                onFlipped: head.toggled()
            }
            HeartButton {
                visible: head.keepable
                diameter: buttons.tall
                series: head.library
                saved: head.saved
                onWanted: head.toggled()
            }
            Repeater {
                model: head.extra.filter(e => e && e.visible !== false)
                IconButton {
                    id: also
                    required property var modelData
                    diameter: buttons.tall
                    iconSize: 20
                    filled: true
                    iconColor: Theme.text
                    iconName: modelData.icon
                    tip: modelData.text
                    onClicked: modelData.run(also)
                }
            }
        }
    }
}
