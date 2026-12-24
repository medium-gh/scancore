import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The welcome's library step: what comes over from another app at the top
// (a backup or an exported list, an AniList name, a repository's link), and
// under it covers to start with, picked with a tap.
Item {
    id: step
    // The welcome (Onboarding).
    required property var intro
    property string way: ""        // "anilist" | "link"
    property bool looking: false   // the search is open
    readonly property bool wide: intro.wide
    readonly property bool low: intro.low
    // The ways in stand in one row, icon over name.
    readonly property bool inRow: !wide || low
    readonly property int gutter: intro.gutter
    readonly property real beside: Math.min(380, width * 0.32)

    WelcomeTitles {
        id: titles
        covers: step.intro.covers
        kinds: step.intro.media
        active: true
        query: step.looking ? search.text : ""
    }

    component Way: AbstractButton {
        id: tile
        property string iconName
        property bool on: false
        property bool busy: false
        focusPolicy: Qt.TabFocus
        hoverEnabled: true
        implicitHeight: step.low ? 62 : step.inRow ? 76 : 60
        background: Rectangle {
            radius: Theme.retro ? 0 : 18
            color: tile.on ? step.intro.strong : tile.hovered || tile.pressed ? Theme.surface2 : Theme.surface
            border.width: Theme.retro || tile.on ? 0 : 1
            border.color: Theme.border
            scale: tile.pressed ? 0.97 : 1
            Behavior on scale { NumberAnimation { duration: Motion.fast } }
            Rectangle { anchors.fill: parent; anchors.margins: 2; radius: parent.radius; color: "transparent"; border.width: 1.5; border.color: Theme.alpha(Theme.text, 0.55); visible: tile.visualFocus }
        }
        readonly property color ink: on ? step.intro.strongInk : Theme.text
        contentItem: Item {
            Grid {
                anchors.centerIn: parent
                columns: step.inRow ? 1 : 2
                spacing: step.low ? 4 : step.inRow ? 7 : 10
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter
                Item {
                    width: 20; height: 20
                    Icon { anchors.centerIn: parent; visible: !tile.busy; name: tile.iconName; size: 20; color: tile.ink }
                    Spinner { anchors.centerIn: parent; visible: tile.busy; size: 18; color: tile.ink }
                }
                Text {
                    text: tile.text
                    color: tile.ink
                    width: Math.min(implicitWidth, tile.width - (step.inRow ? 12 : 46))
                    elide: Text.ElideRight
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                    font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
                }
            }
        }
    }

    // The words, the ways in and what they need: over the covers on phones,
    // beside them on wide screens.
    Column {
        id: head
        parent: step.wide ? side : grid.contentItem
        x: step.wide ? 0 : step.gutter - grid.x
        y: step.wide ? Math.max(4, (side.height - height) / 2 - 12) : -height
        width: step.wide ? side.width : step.width - 2 * step.gutter
        spacing: step.low ? 10 : 14
        bottomPadding: step.wide ? 0 : 14
        topPadding: step.wide ? 0 : 8
        Item {
            width: parent.width
            height: step.wide ? title.height : Math.max(title.height, 44)
            Text {
                id: title
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - (step.wide ? 0 : 56)
                text: qsTranslate("Onboarding", "Bring your library.")
                color: Theme.text
                font.family: Theme.fontDisplay
                readonly property int big: step.low ? 26 : step.wide ? 44 : 32
                font.pixelSize: big
                font.weight: Theme.retro ? Font.Light : Font.Bold
                font.letterSpacing: Theme.retro ? 0 : -big / 30
                font.capitalization: Theme.retro ? Font.AllLowercase : Font.MixedCase
                wrapMode: Text.Wrap
                lineHeight: 0.95
                Accessible.role: Accessible.Heading
            }
            IconButton {
                visible: !step.wide
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                diameter: 44
                iconSize: 20
                filled: true
                iconName: step.looking ? "x" : "search"
                iconColor: Theme.text
                tip: step.looking ? qsTr("Close") : qsTr("Search")
                onClicked: step.look(!step.looking)
            }
        }
        SearchField {
            id: search
            visible: step.wide || step.looking
            width: parent.width
            roomy: true
            placeholderText: qsTr("Search titles")
            onTextChanged: if (step.wide) step.looking = text.length > 0
        }
        Grid {
            width: parent.width
            columns: step.inRow ? 3 : 1
            spacing: 8
            readonly property real cell: (width - (columns - 1) * spacing) / columns
            Way {
                width: parent.cell
                iconName: "folder-open"
                text: qsTr("Backup file")
                busy: step.intro.previewing || (step.intro.importing && step.way === "")
                on: step.intro.backup
                enabled: !busy
                onClicked: { step.way = ""; step.intro.chooseBackup() }
            }
            Way {
                width: parent.cell
                iconName: "list"
                text: "AniList"
                on: step.way === "anilist"
                onClicked: { step.way = on ? "" : "anilist"; if (on) name.forceActiveFocus() }
            }
            Way {
                width: parent.cell
                iconName: "link"
                text: qsTr("Repository")
                on: step.way === "link"
                onClicked: { step.way = on ? "" : "link"; if (on) name.forceActiveFocus() }
            }
        }
        Row {
            visible: step.way.length > 0
            width: parent.width
            spacing: 8
            InlineField {
                id: name
                width: parent.width - go.width - 8
                implicitHeight: 44
                placeholderText: step.way === "anilist" ? qsTr("AniList user name") : qsTr("Repository link")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText | (step.way === "link" ? Qt.ImhUrlCharactersOnly : Qt.ImhNone)
                onAccepted: go.clicked()
            }
            ScButton {
                id: go
                anchors.verticalCenter: parent.verticalCenter
                variant: "primary"
                text: step.way === "anilist" ? qsTr("Import") : qsTr("Add")
                loading: step.way === "anilist" && step.intro.importing
                enabled: name.text.trim().length > 0 && !loading
                onClicked: {
                    if (step.way === "anilist") step.intro.importAniList(name.text.trim())
                    else Router.addRepository(name.text.trim())
                    Qt.inputMethod.hide()
                }
            }
        }
        // How it is going, and what came.
        Row {
            visible: step.intro.importing || step.intro.previewing || !!step.intro.importResult
            width: parent.width
            spacing: 10
            Item {
                width: 20; height: 20
                Spinner { anchors.centerIn: parent; size: 18; visible: !step.intro.importResult }
                Icon { anchors.centerIn: parent; name: "check"; size: 18; color: Theme.success; visible: !!step.intro.importResult }
            }
            Text {
                width: parent.width - 30
                text: step.intro.importStatus
                wrapMode: Text.Wrap
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
        // The other app's downloads, read where they are.
        Row {
            visible: step.intro.from === "mihon" && !!step.intro.importResult
            width: parent.width
            spacing: 10
            Text {
                width: parent.width - folder.width - 10
                anchors.verticalCenter: parent.verticalCenter
                text: step.intro.downloads.linked ? step.intro.downloads.summary : qsTranslate("Onboarding", "Downloads folder")
                elide: Text.ElideRight
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
            ScButton {
                id: folder
                anchors.verticalCenter: parent.verticalCenter
                variant: "ghost"
                compact: true
                loading: step.intro.downloads.linking
                text: step.intro.downloads.linked ? qsTranslate("Onboarding", "Change") : qsTranslate("Onboarding", "Choose")
                onClicked: step.intro.downloads.open()
            }
        }
        Text {
            visible: !step.looking || step.wide
            width: parent.width
            text: step.intro.pickCount > 0 ? qsTr("%1 picked").arg(step.intro.pickCount) : qsTr("Or tap a few you know")
            elide: Text.ElideRight
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.DemiBold
        }
    }
    Item {
        id: side
        visible: step.wide
        x: step.gutter
        width: step.beside
        height: step.height
    }

    function look(on) {
        looking = on
        if (on) search.forceActiveFocus()
        else { search.text = ""; Qt.inputMethod.hide() }
    }

    GridView {
        id: grid
        readonly property int space: step.wide ? 14 : 10
        readonly property real room: step.wide ? step.width - side.x - side.width - Math.min(56, step.width * 0.045) - step.gutter : step.width - 2 * step.gutter
        readonly property int across: Math.max(3, Math.floor((room + space) / ((step.wide ? 132 : 108) + space)))
        x: step.wide ? step.width - step.gutter - room : step.gutter
        width: room + space
        height: step.height
        topMargin: step.wide ? 8 : head.height
        bottomMargin: 12
        cellWidth: Math.floor((room + space) / across)
        cellHeight: Math.round((cellWidth - space) * 1.45) + 30
        cacheBuffer: 600
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        maximumFlickVelocity: Motion.flickVelocity
        flickDeceleration: Motion.flickDeceleration
        WheelScroll {}
        Glide {}
        // The covers start under the words, whatever those take.
        onTopMarginChanged: if (!moving && (contentY <= -topMargin + 60 || contentY <= 0)) contentY = -topMargin
        model: titles.found
        delegate: AbstractButton {
            id: pick
            required property var modelData
            readonly property bool on: step.intro.picks[modelData.key] !== undefined
            width: grid.cellWidth - grid.space
            height: grid.cellHeight - 8
            focusPolicy: Qt.TabFocus
            Accessible.role: Accessible.CheckBox
            Accessible.checked: on
            Accessible.name: modelData.title
            onClicked: step.intro.togglePick(modelData)
            background: null
            contentItem: Item {
                Item {
                    id: frame
                    width: pick.width
                    height: Math.round(pick.width * 1.45)
                    scale: pick.pressed ? 0.95 : pick.on ? 0.93 : 1
                    Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                    WelcomeArt {
                        id: art
                        anchors.fill: parent
                        corner: Theme.retro ? 0 : 12
                        source: pick.modelData.cover
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: -5
                        radius: Theme.retro ? 0 : 17
                        color: "transparent"
                        border.width: 3
                        border.color: step.intro.mark
                        visible: pick.on || pick.visualFocus
                        opacity: pick.on ? 1 : 0.5
                    }
                    Rectangle {
                        anchors { right: parent.right; top: parent.top; margins: 6 }
                        width: 26; height: 26
                        radius: Theme.retro ? 0 : 13
                        color: step.intro.mark
                        scale: pick.on ? 1 : 0
                        visible: scale > 0
                        Behavior on scale { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutBack } }
                        Icon { anchors.centerIn: parent; name: "check"; size: 15; color: Theme.retro ? Theme.tileInk : Theme.accentInk }
                    }
                }
                Text {
                    y: frame.height + 6
                    width: parent.width
                    text: pick.modelData.title
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: pick.on ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textXs
                    font.weight: pick.on ? Font.DemiBold : Font.Normal
                }
            }
        }
        Spinner { anchors.horizontalCenter: parent.horizontalCenter; y: grid.height * 0.55; size: 24; visible: titles.loading && grid.count === 0 }
        Text {
            visible: !titles.loading && grid.count === 0
            anchors.horizontalCenter: parent.horizontalCenter
            y: grid.height * 0.55
            text: titles.searching ? qsTr("Nothing matches") : qsTr("No connection")
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
    }
}
