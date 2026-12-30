import QtQuick
import Scancore

// A section the first time it is opened, for the moment it takes to build:
// its title where the page will have it, and the shapes of what comes under
// it.
Item {
    id: root
    property string section

    Rectangle {
        anchors.fill: parent
        visible: !Theme.layered && !Theme.glass && !Customize.translucentWindow
        color: Theme.base
    }

    readonly property string title: ({ comics: qsTr("Comics"), novels: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"),
        music: qsTr("Music"), library: qsTr("Library"), history: qsTr("History"), activity: qsTr("Activity"),
        feed: qsTr("Feed"), latest: qsTr("Latest"), downloads: qsTr("Downloads"), settings: qsTr("Settings") })[section] || ""
    // The tabs, whose heads are one row (TabHead).
    readonly property bool tab: ["home", "comics", "novels", "anime", "music", "library"].indexOf(section) >= 0 && !Theme.retro
    readonly property bool covers: ["feed", "latest"].indexOf(section) >= 0 || (Theme.retro && ["home", "comics", "novels", "anime", "music", "library"].indexOf(section) >= 0)
    readonly property real by: Math.max(1, Theme.textScale)
    readonly property real side: Theme.gutter
    readonly property real room: width - 2 * side
    readonly property int first: Theme.compact ? 8 : 20
    readonly property int after: Theme.compact ? 12 : 18

    component Shape: Rectangle { color: Theme.surface; radius: Theme.radiusLg }
    // Posters in a row, or as many rows as fill what is left.
    component Posters: Column {
        id: posters
        property real card: Math.round((Theme.compact ? 118 : 132) * Theme.coverScale)
        property real gap: Theme.compact ? 12 : 14
        property real ratio: 1.5
        property int lines: 1
        property int across: Math.ceil(root.width / (card + gap))
        spacing: 52
        Repeater {
            model: posters.lines
            Row {
                spacing: posters.gap
                Repeater {
                    model: posters.across
                    Shape { width: posters.card; height: width * posters.ratio; radius: Theme.radiusCover }
                }
            }
        }
    }
    component Tiles: Grid {
        id: grid
        columns: root.width < 600 ? 2 : root.width < 900 ? 3 : 4
        spacing: 10
        Repeater {
            model: grid.columns * 2
            Shape { width: (root.room - (grid.columns - 1) * 10) / grid.columns; height: Math.round(64 * root.by) }
        }
    }

    // ---------------------------------------------------------------- tabs
    Text {
        visible: root.tab && root.section !== "home" && root.section !== "anime" && root.section !== "library"
        x: root.side
        y: root.first + Math.round((Math.round(48 * root.by) - height) / 2)
        text: root.title
        color: Theme.text
        font.family: Theme.fontDisplay
        font.pixelSize: Math.round(28 * Theme.textScale)
        font.weight: Font.DemiBold
        font.letterSpacing: -0.3
    }
    // Gentle opacity breathing while loading on first visit (off when reduced or motion off).
    readonly property bool pulsing: root.visible && !Motion.reduced && Motion.motionIntensity !== "off"
    property real pulseOpacity: 0.55
    onPulsingChanged: if (!pulsing) pulseOpacity = 0.55
    SequentialAnimation {
        running: root.pulsing
        loops: Animation.Infinite
        NumberAnimation { target: root; property: "pulseOpacity"; from: 0.42; to: 0.65; duration: 950; easing.type: Easing.InOutSine }
        NumberAnimation { target: root; property: "pulseOpacity"; from: 0.65; to: 0.42; duration: 950; easing.type: Easing.InOutSine }
    }

    Loader {
        id: body
        active: root.tab
        opacity: root.pulseOpacity
        y: root.section === "anime" ? 0 : root.first + Math.round(48 * root.by) + root.after
        width: parent.width
        sourceComponent: ({ home: homeShapes, comics: comicShapes, novels: novelShapes, anime: showShapes, music: musicShapes, library: shelfShapes })[root.section] || null
    }
    Component {
        id: homeShapes
        Item {
            readonly property bool wide: root.width >= 900
            Shape {
                x: root.side
                y: 2
                width: parent.wide ? Math.round((root.room - 20) * 0.68) : root.room
                height: parent.wide ? Math.round(width * 0.571) : Math.round(width * 0.62)
                radius: Theme.radiusXl
                Column {
                    visible: parent.parent.wide
                    x: parent.width + 20
                    y: 44
                    spacing: 10
                    Repeater { model: 5; Shape { width: root.room - parent.parent.width - 20; height: 54 } }
                }
                Tiles { visible: !parent.parent.wide; y: parent.height + 10 }
            }
        }
    }
    Component {
        id: comicShapes
        Item {
            Tiles { id: tiles; x: root.side }
            Posters { x: root.side; y: tiles.height + Theme.sectionGap + 48; lines: 2 }
        }
    }
    Component {
        id: novelShapes
        Item {
            Shape { id: book; x: root.side; width: root.room; height: Math.round(156 * root.by) + 28; radius: Theme.radiusXl }
            Tiles { x: root.side; y: book.height + 10 }
        }
    }
    Component {
        id: showShapes
        Item {
            Shape {
                y: -(Router.shell ? Router.shell.topInset : 0)
                width: root.width
                height: Theme.compact ? Math.round(Math.min(root.height * 0.655, width * 1.6)) : Math.round(Math.min(640, root.height * 0.565))
                radius: 0
            }
        }
    }
    Component {
        id: musicShapes
        Item {
            Row {
                id: pills
                x: root.side
                spacing: 8
                Repeater { model: [62, 104, 86, 118]; Shape { required property int modelData; width: modelData; height: 40; radius: Theme.pill(40) } }
            }
            Tiles { id: tiles; x: root.side; y: 58 }
            Column {
                x: root.side
                y: tiles.y + tiles.height + Theme.sectionGap + 46
                spacing: 14
                Repeater { model: 4; Shape { width: 48; height: 48; radius: Theme.radiusMd } }
            }
        }
    }
    Component {
        id: shelfShapes
        Item {
            readonly property int count: Theme.compact ? 3 : Math.max(4, Math.round((root.room + 14) / 146))
            Row {
                x: root.side
                spacing: 8
                Repeater { model: [40, 72, 80, 118]; Shape { required property int modelData; width: modelData; height: 40; radius: Theme.pill(40) } }
            }
            Posters {
                x: root.side
                y: 58
                across: parent.count
                card: (root.room - (parent.count - 1) * gap) / parent.count
                lines: Math.max(1, Math.ceil(root.height / (card * 1.5 + 52)))
                spacing: 48
            }
        }
    }

    // ---------------------------------------------------------------- others
    Loader {
        active: !root.tab
        width: parent.width
        sourceComponent: PageHeader { title: root.title }
        id: head
    }
    Column {
        visible: root.covers
        x: root.side
        y: head.height + 12
        spacing: 34
        opacity: root.pulseOpacity
        Shape {
            width: Math.min(root.room, 760)
            height: 44
            radius: Theme.pill(height)
        }
        Posters { lines: root.covers ? Math.max(1, Math.ceil((root.height - 200) / (card * 1.5 + 52))) : 0 }
    }
}
