import QtQuick
import Scancore

// What the reader wrote about a comic or a novel, and the places marked in
// its chapters.
Item {
    id: page
    property string seriesId: ""
    property string media: "comic"
    property var series: ({})
    property var chapters: []
    readonly property Flickable scroller: flick

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 40
        Column {
            id: column
            width: parent.width
            PageHeader {
                showBack: true
                title: qsTranslate("SeriesNotes", "Your notes")
                subtitle: page.series.title || ""
            }
            SeriesNotes {
                x: Theme.gutter
                width: Math.min(parent.width - 2 * x, 720)
                seriesId: page.seriesId
                media: page.media
                series: page.series
                chapters: page.chapters
                headed: false
            }
        }
    }
    BackToTop { flick: flick }
}
