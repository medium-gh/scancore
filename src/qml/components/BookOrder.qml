import QtQuick
import Scancore

// The order to read a comic's or a novel's family in, for its page. Nobody
// has said whether there is one when the page opens: what is kept here tells
// at once, else AniList is asked a little later, and again when it did not
// answer (it does so only so often).
WatchOrder {
    id: book
    media: "comic"
    // While the page is in sight and has what its source says of it.
    property bool asks: true
    // Nothing here says so either way.
    property bool unsaid: false
    property int tries: 0
    property int soon: 1200
    property int later: 45000

    property string seriesId
    property var known: ({})
    property var placeTask: null
    property var askTask: null
    // (Again whenever something may have brought it.)
    function find(id, series) {
        if (id !== seriesId) { askTask = null; unsaid = false; tries = 0 }
        seriesId = id
        known = { media: media, title: series.title || "", extra: series.extra || {}, ids: series.ids || {},
                  catalog: series.catalog || "", catalogId: series.catalogId || "" }
        placeTask = Story.orderOf(id, known, false)
    }
    function place(found) {
        // (One that is known is not forgotten.)
        if (found.unsure && likely && found.anilistId === anilistId) return
        likely = found.likely
        anilistId = found.anilistId
        unsaid = found.unsure
    }
    Connections { target: book.placeTask; function onFinished(found) { book.place(found) } }
    Connections { target: book.askTask; function onFinished(found) { book.place(found) } }
    Timer {
        interval: book.tries ? book.later : book.soon
        running: book.asks && book.unsaid && !(book.askTask && book.askTask.loading) && book.tries < 5
        onTriggered: { ++book.tries; book.askTask = Story.orderOf(book.seriesId, book.known, true) }
    }
}
