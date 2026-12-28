pragma Singleton
import QtQuick
QtObject {
    // run.cmake sets it to SCANCORE_LOOK_AS (the phone layout).
    property string platform: "linux"
    // Phones and TVs, as the app works them out from the platform.
    readonly property bool mobile: platform === "android" || platform === "ios"
    property bool tv: false
    property var settings: ({comicSource: "all", catalogComic: "comick", theme: "dark", reducedMotion: true})
    readonly property string monoFont: "monospace"
    property bool keyboardVisible: false
    property rect keyboardRect
    signal siteChecked(string url)
    // What was sent on or copied last.
    property string sentOn: ""
    function styled(text) { return String(text || "") }
    function copy(text) { sentOn = text }
    function shareText(text, title) { sentOn = text; return true }
    function trackName(track) { return ({ en: "English", es: "Spanish", ar: "Arabic" })[track.lang] || track.title || track.lang || "" }
    function setSetting(key, value) { const copy = Object.assign({}, settings); copy[key] = value; settings = copy }
    function bundledFont(family) { return family }
    function dependOn() {}
    function icon(name) { return "" }
    function relativeTime(value) { return "" }
    // The phone's own brightness and volume (PlayerGestures), 0 to 1.
    property int ticks: 0
    property real brightness: 0.5
    property real loudness: 0.5
    function tick() { ticks++ }
    function screenBrightness() { return brightness }
    function setScreenBrightness(level) { brightness = level }
    function mediaVolume() { return loudness }
    function setMediaVolume(level) { loudness = level }
}
