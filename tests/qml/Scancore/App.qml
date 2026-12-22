pragma Singleton
import QtQuick
QtObject {
    // run.cmake sets it to SCANCORE_LOOK_AS (the phone layout).
    property string platform: "linux"
    // Phones and TVs, as the app works them out from the platform.
    readonly property bool mobile: platform === "android" || platform === "ios"
    property bool tv: false
    property var settings: ({comicSource: "all", catalogComic: "comick", theme: "dark", reducedMotion: true})
    signal siteChecked(string url)
    function setSetting(key, value) { const copy = Object.assign({}, settings); copy[key] = value; settings = copy }
    function bundledFont(family) { return family }
    function dependOn() {}
    function icon(name) { return "" }
    function relativeTime(value) { return "" }
}
