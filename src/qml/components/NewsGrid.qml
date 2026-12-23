import QtQuick
import Scancore

// What came out of the titles in the library, on a wide page: a heading and
// rows side by side.
Column {
    id: news
    property var items: []
    readonly property bool hasContent: items.length > 0
    readonly property real room: width - 2 * Theme.gutter
    readonly property int gap: 20
    readonly property int across: Math.max(1, Math.min(4, Math.floor((room + gap) / (300 + gap))))
    readonly property int most: across * 2
    width: parent ? parent.width : 800
    visible: hasContent
    ShelfHead {
        title: qsTr("New for you")
        note: news.items.length > news.most ? qsTr("%1 more").arg(news.items.length - news.most) : ""
        quiet: qsTr("Clear")
        more: qsTr("Updates")
        onQuietAction: Library.markAllSeen()
        onAction: Router.openUpdates()
    }
    Grid {
        x: Theme.gutter
        columns: news.across
        columnSpacing: news.gap
        Repeater {
            model: news.most
            NewsRow {
                required property int index
                visible: index < news.items.length
                item: news.items[index] || ({})
                width: (news.room - (news.across - 1) * news.gap) / news.across
            }
        }
    }
}
