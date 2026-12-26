pragma Singleton
import QtQuick
QtObject {
    property bool available: true
    property var books: []
    property bool looking: false
    property bool active: false
    property string bookId: ""
    property string title: ""
    property string author: ""
    property string cover: ""
    property bool playing: false
    property bool loading: false
    property string error: ""
    property var chapters: []
    property int chapter: 0
    property string chapterTitle: ""
    property real chapterLength: 0
    property real chapterAt: 0
    property real part: 0
    property real chapterLeft: -1
    property real bookLeft: -1
    property real speed: 1
    property string sleepMode: "off"
    property real sleepLeft: 0
    // What the pages asked for: [name, …].
    property var asked: []
    function note(...what) { asked = asked.concat([what]) }
    function refresh() { note("refresh") }
    function open(id) { note("open", id) }
    function play() { playing = true; note("play") }
    function pause() { playing = false; note("pause") }
    function toggle() { playing = !playing; note("toggle") }
    function jump(seconds) { note("jump", seconds) }
    function goToChapter(index) { note("goToChapter", index) }
    function seekInChapter(seconds) { note("seekInChapter", seconds) }
    function setSleep(minutes) { note("setSleep", minutes) }
    function close() { active = false; note("close") }
    function split(id) { note("split", id) }
    function join(id) { note("join", id) }
    function mark(id, state) { note("mark", id, state) }
    function clock(seconds) { const s = Math.max(0, Math.round(seconds)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
    function save() { note("save") }
}
