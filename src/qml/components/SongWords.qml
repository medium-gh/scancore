import QtQuick
import Scancore

// A song's words and where it is in them, for the lyrics pages: the lines,
// the one being sung, how far into it (word by word where the times are
// known), and the same words in Latin letters or in your language.
Item {
    id: words
    property var song: null
    property real position: 0
    property real duration: 0
    // Off for a page that is not the one on the screen: nothing is asked.
    property bool wanted: true
    property bool moving: false

    property var task: null
    readonly property var result: task && task.ok ? task.result : null
    readonly property var lines: result && result.synced ? Array.from(result.synced) : []
    readonly property bool synced: lines.length > 0
    readonly property string plain: result && !synced && result.plain ? result.plain : ""
    readonly property bool looking: !!task && task.loading
    visible: false

    // Asked again for each song, and once its length is known, which picks
    // the right version.
    property bool withLength: false
    function load() {
        withLength = duration > 0
        task = song && wanted ? Music.lyrics(song, duration > 0 ? duration : 0) : null
    }
    onSongChanged: load()
    onWantedChanged: if (wanted && !task) load()
    onDurationChanged: if (song && wanted && duration > 0 && !withLength && !(result && result.found)) load()
    Component.onCompleted: if (!task) load()

    // The line at `position`: the last one starting at or before it.
    readonly property int current: {
        const list = lines
        if (!list.length || position + 0.15 < list[0].time) return -1
        let lo = 0, hi = list.length - 1
        while (lo < hi) {
            const mid = (lo + hi + 1) >> 1
            if (list[mid].time <= position + 0.15) lo = mid
            else hi = mid - 1
        }
        return lo
    }

    // The player tells its place a few times a second; the words need it
    // more often, so the time since is counted along.
    readonly property bool byWord: current >= 0 && !!lines[current].words
    property real clock: position
    property double told: 0
    onPositionChanged: { told = Date.now(); clock = position }
    Timer {
        interval: 33
        repeat: true
        running: words.moving && words.byWord && !Motion.reduced && Qt.application.state === Qt.ApplicationActive
        onTriggered: words.clock = words.position + Math.min(1, (Date.now() - words.told) / 1000)
    }
    // The line being sung, lit as far as the song is.
    function lit(line, ink) {
        const hex = (a) => "#" + Math.round(Math.max(0, Math.min(1, a)) * 255).toString(16).padStart(2, "0")
            + [ink.r, ink.g, ink.b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("")
        const plain = (t) => t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
        const now = clock + 0.05
        let out = "", run = "", tone = ""
        const close = () => { if (run) out += "<font color=\"" + tone + "\">" + run + "</font>"; run = "" }
        for (const w of line.words) {
            // Each word comes up over its own time, a long one slowly.
            const part = now <= w.at ? 0 : now >= w.end ? 1 : (now - w.at) / Math.max(0.08, w.end - w.at)
            const t = hex(0.42 + 0.58 * part)
            if (t !== tone) { close(); tone = t }
            run += plain(w.text)
        }
        close()
        return out
    }

    // In Latin letters, and in your language: kept as you last had them.
    readonly property bool canSpell: lines.some(l => !!l.latin)
    readonly property bool spelled: canSpell && App.settings.lyricsLatin === true
    function toggleSpelled() { App.setSetting("lyricsLatin", !(App.settings.lyricsLatin === true)) }

    readonly property bool canTranslate: Translator.textReady && (synced || plain.length > 0)
    readonly property bool translated: canTranslate && App.settings.lyricsTranslate === true
    function toggleTranslated() { App.setSetting("lyricsTranslate", !(App.settings.lyricsTranslate === true)) }
    readonly property var texts: synced ? lines.map(l => l.text) : plain.length ? plain.split("\n") : []
    property var saying: null
    readonly property string sayFor: translated ? Translator.target + "|" + (song ? song.id : "") + "|" + texts.length : ""
    onSayForChanged: saying = sayFor.length && texts.length
        ? Translator.texts(texts, "", { work: song.title || "", scope: "" }) : null
    readonly property var said: translated && saying && saying.ok ? saying.result : []
    // What line `i` is in your language; nothing where that is the same.
    function inYours(i) {
        const t = String(said[i] || "").trim()
        return t.length && t.toLowerCase() !== String(texts[i] || "").trim().toLowerCase() ? t : ""
    }
    readonly property string plainInYours: said.length && plain.length ? Array.from(said).join("\n") : ""
}
