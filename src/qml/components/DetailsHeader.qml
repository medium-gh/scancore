import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic
import Scancore

// Top of a details page: blurred cover backdrop, cover (hero target), title,
// metadata, description and primary actions.
Item {
    id: header
    property var series: ({})
    property string kicker: ""
    // VideoPrefs.logoOf(), for a show's own logo in its title's place.
    property var logoOf: null
    property var meta: []              // strings
    property string primaryText: qsTr("Start reading")
    property string primaryDetail: ""
    // Time spent, under it ("Read for 3 h · about 6 min a chapter").
    property string timeDetail: ""
    property bool saved: false
    property bool busy: false
    property string coverReferer: ""
    // Cover above the text (phones, and a details column beside episodes).
    property bool stacked: Theme.compact || width < 600
    readonly property alias coverItem: cover
    // What else can be done: [{icon, text, run, quick, busy, visible}]. The
    // quick ones have a button while there is room; the rest are in one menu,
    // with their names (nine icons without one were a guessing game).
    property var actions: []
    readonly property var present: Array.from(actions).filter(a => a && a.visible !== false)
    // Phones, and a narrow column: one row, the main button filling it.
    readonly property bool tight: stacked || info.width < 560
    readonly property var quickOnes: present.filter(a => a.quick).slice(0, tight ? 1 : 2)
    readonly property var otherOnes: present.filter(a => quickOnes.indexOf(a) < 0)
    // Names in the author line that open something (an anime's studios),
    // and whether its genres do.
    property var authorLinks: []
    property bool genreLinks: false
    signal primary()
    signal toggleSaved()
    signal authorClicked(string name)
    signal genreClicked(string genre)

    width: parent ? parent.width : 900
    implicitHeight: Math.max(info.y + info.height, coverBox.y + coverBox.height) + (Theme.compact ? 12 : 24)

    // Backdrop. Over a background picture or a see-through window the page
    // has no colour to fade into, so the backdrop fades out itself.
    Item {
        anchors.left: parent.left
        anchors.right: parent.right
        height: 420
        clip: true
        layer.enabled: Theme.layered || Theme.glass
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: backdropFade
            // A soft mask (by default MultiEffect cuts a mask to a hard edge).
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Cover {
            anchors.fill: parent
            soft: true
            keepWhileLoading: true
            radius: 0
            source: header.series.banner || header.series.cover || ""
            referer: header.series.banner ? "" : header.coverReferer
            opacity: Theme.dark ? 0.42 : 0.3
        }
        Rectangle {
            anchors.fill: parent
            // Phones: it comes up out of the page's colour, or the status bar
            // cuts it off in a line.
            gradient: Gradient {
                GradientStop { position: 0.0; color: Theme.alpha(Theme.bg, Theme.compact ? 1 : 0.15) }
                GradientStop { position: 0.07; color: Theme.alpha(Theme.bg, Theme.compact ? 0.55 : 0.21) }
                GradientStop { position: 0.16; color: Theme.alpha(Theme.bg, 0.3) }
                GradientStop { position: 0.6; color: Theme.alpha(Theme.bg, 0.8) }
                GradientStop { position: 1.0; color: Theme.bg }
            }
        }
    }

    Rectangle {
        id: backdropFade
        width: parent.width
        height: 420
        visible: false
        layer.enabled: true
        gradient: Gradient {
            GradientStop { position: 0.0; color: Theme.compact ? "transparent" : "white" }
            GradientStop { position: 0.14; color: Qt.rgba(1, 1, 1, 0.92) }
            GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.7) }
            GradientStop { position: 1.0; color: "transparent" }
        }
    }

    IconButton {
        x: Theme.gutter - 8
        y: 20
        iconName: "arrow-left"
        filled: true
        tip: qsTr("Back")
        onClicked: Router.back()
    }

    Item {
        id: coverBox
        x: header.stacked ? (header.width - width) / 2 : Theme.gutter
        y: header.stacked ? 64 : 76
        width: Theme.compact ? 150 : header.stacked ? 190 : header.width > 1100 ? 230 : 190
        height: width * 1.5
        Shadow { target: cover; lift: 1; strength: Theme.dark ? 0.9 : 0.3 }
        Cover {
            id: cover
            anchors.fill: parent
            keepWhileLoading: true
            radius: Theme.radiusLg
            source: header.series.cover || ""
            referer: header.coverReferer
            title: header.series.title || ""
        }
    }

    Column {
        id: info
        x: header.stacked ? Theme.gutter : coverBox.x + coverBox.width + 36
        width: header.width - x - Theme.gutter
        y: header.stacked ? coverBox.y + coverBox.height + 22 : coverBox.y + 14
        spacing: 14

        opacity: 0
        transform: Translate { id: infoRise; y: 16 }
        Component.onCompleted: {
            // The cover is flying in: that is movement enough.
            rise.duration = Router.shell?.flying ? 0 : Motion.page
            if (rise.duration === 0) infoRise.y = 0
            reveal.start()
        }
        ParallelAnimation {
            id: reveal
            NumberAnimation { target: info; property: "opacity"; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
            NumberAnimation { id: rise; target: infoRise; property: "y"; to: 0; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
        }

        Text {
            visible: text.length > 0
            text: header.kicker
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textXs
            font.weight: Font.DemiBold
            font.capitalization: Font.AllUppercase
            font.letterSpacing: 1.4
        }
        Item {
            width: parent.width
            height: art.wanted ? art.height + 6 : name.height
            Behavior on height { enabled: info.opacity === 1; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        TitleLogo {
            id: art
            of: header.logoOf
            overLight: !Theme.dark
            mostWidth: Math.min(parent.width, 420)
            mostHeight: Theme.compact ? 96 : 124
            area: Theme.compact ? 21000 : 34000
        }
        Text {
            id: name
            opacity: art.titleShown
            width: parent.width
            text: header.series.title || ""
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.compact ? 26 : header.stacked ? 30 : header.width > 1100 ? 40 : 32
            font.weight: Font.Bold
            font.letterSpacing: -0.8
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            lineHeight: 1.05
        }
        }
        Flow {
            width: parent.width
            spacing: 8
            Repeater {
                model: [art.rest].concat(header.meta).filter(m => !!m)
                Rectangle {
                    required property var modelData
                    height: 26
                    width: metaText.implicitWidth + 18
                    radius: 13
                    color: Theme.alpha(Theme.text, 0.07)
                    border.width: 1
                    border.color: Theme.alpha(Theme.text, 0.06)
                    Text {
                        id: metaText
                        anchors.centerIn: parent
                        text: modelData
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs + 1
                        font.weight: Font.Medium
                    }
                }
            }
        }
        Text {
            visible: !!header.series.author && header.authorLinks.length === 0
            text: header.series.author || ""
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        Flow {
            visible: header.authorLinks.length > 0
            width: parent.width
            Repeater {
                model: header.authorLinks
                Text {
                    id: authorLink
                    required property string modelData
                    required property int index
                    text: modelData + (index < header.authorLinks.length - 1 ? ", " : "")
                    color: authorHover.hovered ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.underline: authorHover.hovered
                    HoverHandler { id: authorHover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: header.authorClicked(authorLink.modelData) }
                }
            }
        }

        Row {
            id: actionsRow
            width: parent.width
            spacing: header.tight ? 8 : 10
            readonly property real tall: Theme.touch ? 44 : 38
            // Large text or a long language: "Add" gives way to the words of
            // the button that plays.
            readonly property bool addNamed: !header.tight || width - playButton.implicitWidth - addWords.advanceWidth - 58
                                             >= (header.quickOnes.length + (header.otherOnes.length > 0 ? 1 : 0)) * (tall + spacing) + spacing
            TextMetrics { id: addWords; text: qsTr("Add"); font: libraryButton.font }
            ScButton {
                id: playButton
                variant: "primary"
                text: header.primaryText
                iconName: "play"
                loading: header.busy
                height: actionsRow.tall
                width: header.tight ? Math.max(96, actionsRow.width - others.width - actionsRow.spacing) : implicitWidth
                // A TV's remote lands here when the page opens.
                readonly property bool remoteFirst: true
                onClicked: header.primary()
            }
            Row {
                id: others
                spacing: actionsRow.spacing
                // Not saved: adds it. Saved: the list it is on, favourites and
                // the way out of the library.
                ScButton {
                    id: libraryButton
                    readonly property bool sorted: header.saved && !!header.series.id
                    // Visible lists, and the one the series is on even if hidden.
                    readonly property string at: { App.dependOn(Library.revision); return sorted ? (Library.category(header.series.id) || "reading") : "reading" }
                    readonly property var lists: sorted ? Router.libraryCategories(header.series.media, false, at) : []
                    readonly property string listName: (lists.find(l => l.value === at) || { label: qsTr("In library") }).label
                    height: actionsRow.tall
                    text: !header.saved ? (header.tight ? (actionsRow.addNamed ? qsTr("Add") : "") : qsTr("Add to library")) : header.tight ? "" : listName
                    Accessible.name: header.saved ? qsTr("In library") + ", " + listName : qsTr("Add to library")
                    iconName: header.saved ? "bookmark-check" : "bookmark"
                    onClicked: {
                        if (!sorted) return header.toggleSaved()
                        const id = header.series.id, liked = Library.isFavourite(id)
                        headerMenu.openAt(libraryButton, 0, height + 6, lists.map(l => ({
                            text: l.label, checked: l.value === at, run: () => Library.setCategory(id, l.value)
                        })).concat([null,
                            { text: liked ? qsTr("Remove from favourites") : qsTr("Add to favourites"), icon: "heart", run: () => Library.setFavourite(id, !liked) },
                            { text: qsTr("Remove from library"), icon: "trash", danger: true, run: () => header.toggleSaved() }]))
                    }
                }
                IconButton {
                    visible: header.saved && !!header.series.id && !header.tight
                    readonly property bool on: { App.dependOn(Library.revision); return header.saved && Library.isFavourite(header.series.id) }
                    diameter: actionsRow.tall
                    filled: true
                    iconName: "heart"
                    iconColor: on ? Theme.danger : Theme.textMuted
                    tip: on ? qsTr("Remove from favourites") : qsTr("Add to favourites")
                    onClicked: Library.setFavourite(header.series.id, !on)
                }
                Repeater {
                    model: header.quickOnes
                    IconButton {
                        id: quickButton
                        required property var modelData
                        diameter: actionsRow.tall
                        filled: true
                        iconName: modelData.icon
                        tip: modelData.text
                        onClicked: modelData.run(quickButton)
                    }
                }
                IconButton {
                    id: moreButton
                    visible: header.otherOnes.length > 0
                    diameter: actionsRow.tall
                    filled: true
                    iconName: "ellipsis"
                    tip: qsTr("More")
                    togglesPopup: headerMenu
                    onClicked: if (!popupWasUp) headerMenu.openAt(moreButton, 0, height + 6, header.otherOnes.map(a => ({
                        text: a.text, icon: a.icon, run: () => a.run(moreButton) })))
                }
            }
            ActionMenu { id: headerMenu }
        }
        Text {
            visible: header.primaryDetail.length > 0
            text: header.primaryDetail
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
        Row {
            visible: header.timeDetail.length > 0
            spacing: 6
            Icon { anchors.verticalCenter: parent.verticalCenter; name: "clock"; size: 13; color: Theme.textFaint }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: header.timeDetail
                color: Theme.textFaint
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }

        Text {
            id: description
            property bool expanded: false
            width: Math.min(parent.width, 820)
            visible: text.length > 0
            // Some sources write markdown (Atsumaru: "**Rating**: 8.53/10"):
            // its bold and italics as styled text, which still clamps to
            // four lines with an ellipsis. Anything else as it comes.
            // (Files saved before 3.8 have their path for one.)
            readonly property string raw: {
                const text = header.series.description || ""
                return String(header.series.sourceUrl || "").startsWith("file:") && /^(\/|[A-Za-z]:[\\/])/.test(text) ? "" : text
            }
            readonly property bool markdown: raw.indexOf("<") < 0 && /(\*\*|__)\S/.test(raw)
            text: markdown ? raw.replace(/&/g, "&amp;").replace(/>/g, "&gt;")
                                .replace(/(\*\*|__)(?=\S)([\s\S]*?\S)\1/g, "<b>$2</b>")
                                .replace(/(^|[^*\w])[*_](?=\S)([^*_\n]*?\S)[*_](?![*\w])/g, "$1<i>$2</i>")
                                .replace(/\n/g, "<br>")
                           : raw
            textFormat: markdown ? Text.StyledText : Text.AutoText
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            lineHeight: 1.45
            wrapMode: Text.Wrap
            maximumLineCount: expanded ? 400 : 4
            elide: Text.ElideRight
            MouseArea {
                anchors.fill: parent
                cursorShape: description.truncated || description.expanded ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: description.expanded = !description.expanded
            }
        }
        Flow {
            width: Math.min(parent.width, 820)
            spacing: 6
            Repeater {
                model: (header.series.genres || []).slice(0, 14)
                Text {
                    id: genreTag
                    required property var modelData
                    text: "#" + String(modelData).toLowerCase().replace(/\s+/g, "-")
                    color: header.genreLinks && genreHover.hovered ? Theme.text : Theme.textFaint
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    rightPadding: 6
                    HoverHandler { id: genreHover; enabled: header.genreLinks; cursorShape: Qt.PointingHandCursor }
                    TapHandler { enabled: header.genreLinks; onTapped: header.genreClicked(String(genreTag.modelData)) }
                }
            }
        }
    }
}
