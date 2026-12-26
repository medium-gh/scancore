import QtQuick
import Scancore

// The picture of a video at a moment, while somebody seeks: from the small
// ones its source has, which are asked for with the first look. One is
// fetched at a time and the next as soon as it is there, so they pass by
// under a moving finger. Without any, or when one does not come, `picture`
// is empty and the player shows the time alone.
Item {
    id: pictures
    property string sourceKey
    property string videoId
    // Somebody is seeking, and where to (seconds).
    property bool on: false
    property real at: 0
    property string picture: ""

    readonly property string handle: sourceKey.startsWith("aniyomi:") && videoId ? sourceKey + "/" + videoId : ""
    property var list: null
    property var request: null
    property int asked: -1
    readonly property var tiles: list?.result || []
    // The last one that starts before it.
    readonly property int tile: {
        const ms = at * 1000
        let lo = 0, hi = tiles.length
        while (lo < hi) {
            const mid = (lo + hi) >> 1
            if (tiles[mid].ms <= ms) lo = mid + 1
            else hi = mid
        }
        return lo - 1
    }

    function forget() {
        if (request?.loading) request.cancel()
        request = null
        asked = -1
        picture = ""
    }
    function next() {
        if (!on || !handle || request?.loading) return
        if (!list) { list = Anime.videoThumbnails(sourceKey, videoId); return }
        if (list.loading || tile === asked) return
        asked = tile
        if (tile < 0) { picture = ""; return }
        request = Anime.previewTile(sourceKey, tiles[tile])
    }
    function got(address) {
        picture = address
        if (!soon.running) soon.start()
    }
    onHandleChanged: {
        if (list?.loading) list.cancel()
        list = null
        forget()
        if (on) soon.restart()
    }
    // (As it ends the last one stays: the player may fade it out.)
    onOnChanged: {
        if (on) { forget(); soon.restart() }
        else if (request?.loading) request.cancel()
    }
    onTileChanged: if (!soon.running) soon.start()
    // Not for a pointer that only passes by.
    Timer { id: soon; interval: 100; onTriggered: pictures.next() }
    Connections {
        target: pictures.list
        function onFinished() { pictures.next() }
    }
    Connections {
        target: pictures.request
        function onFinished(address) { pictures.got(address || "") }
        function onFailed() { pictures.got("") }
    }
    Component.onDestruction: {
        if (list?.loading) list.cancel()
        if (request?.loading) request.cancel()
    }
}
