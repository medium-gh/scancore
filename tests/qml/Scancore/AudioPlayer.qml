pragma Singleton
import QtQuick
QtObject {
    property bool loading: false
    property bool paused: false
    property bool playing: true
    property real position: 20
    property real duration: 200
    property string device: ""
    property string deviceName: ""
    property string source: ""
    property string error: ""
    property real fade: 0
    signal finished()
    signal failed(bool started)
    signal advanced()
    signal wanted()
    signal nextRequested()
    signal previousRequested()
    signal deviceRefused(string name)
    signal deviceLost(string name)
    property int toggles: 0
    property var seeks: []
    function toggle() { toggles++ }
    function seek(to) { seeks = seeks.concat([to]) }
    function load(url, at) {}
    function stop() {}
    function showControls() {}
    function playOn() {}
    function play() { playing = true; paused = false }
    function pause() { playing = false; paused = true }
    function waitAt(at, length) {}
    function lineUp(url) {}
    function setEven(even) {}
    function setGain(gain) {}
    function setSound(sound) {}
}
