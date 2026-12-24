import QtQuick
import Scancore

// A song's video: an opening's own, or a YouTube Music song's, which is
// looked for the first time it is asked for.
QtObject {
    id: video
    property var song: null
    readonly property bool can: !!song && (!!song.video || song.source === ":ytm")
    readonly property string url: !song ? "" : song.video || (foundFor === song.id ? foundUrl : "")
    readonly property bool busy: !!task && task.loading
    property string foundFor: ""
    property string foundUrl: ""
    property var task: null
    onSongChanged: task = null

    // `then` runs once there is one, unless another song plays by now.
    function ask(then) {
        if (url) { then(); return }
        if (!can || busy) return
        const wanted = song.id, t = Music.ytmVideo(song)
        task = t
        t.finished.connect(r => {
            if (video.task !== t) return
            video.foundUrl = r.url
            video.foundFor = wanted
            then()
        })
        t.failed.connect(e => { if (video.task === t) Router.toast(e, "info") })
    }
}
