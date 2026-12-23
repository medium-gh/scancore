import QtQuick
import Scancore

// A section the first time it is opened, for the moment it takes to build:
// its title where the page will have it, and the shapes of covers under it.
Item {
    id: root
    property string section

    readonly property string title: ({ comics: qsTr("Comics"), novels: qsTr("Novels"), anime: qsTranslate("ShowsPage", "Shows"),
        music: qsTr("Music"), library: qsTr("Library"), history: qsTr("History"), activity: qsTr("Activity"),
        feed: qsTr("Feed"), latest: qsTr("Latest"), downloads: qsTr("Downloads"), settings: qsTr("Settings") })[section] || ""
    readonly property bool covers: ["home", "comics", "novels", "anime", "music", "library", "feed", "latest"].indexOf(section) >= 0
    readonly property real cardWidth: Theme.compact ? (width - 2 * Theme.gutter - 28) / 3 : 150

    PageHeader { id: head; title: root.title }
    Column {
        visible: root.covers
        x: Theme.gutter
        y: head.height + 12
        spacing: 34
        opacity: 0.55
        Rectangle {
            width: Math.min(root.width - 2 * Theme.gutter, 760)
            height: 44
            radius: Theme.pill(height)
            color: Theme.surface
        }
        Repeater {
            model: Math.max(1, Math.ceil((root.height - 200) / (root.cardWidth * 1.5 + 34)))
            Row {
                spacing: 14
                Repeater {
                    model: Math.max(3, Math.ceil(root.width / (root.cardWidth + 14)))
                    Rectangle {
                        width: root.cardWidth
                        height: width * 1.5
                        radius: Theme.radiusMd
                        color: Theme.surface
                    }
                }
            }
        }
    }
}
