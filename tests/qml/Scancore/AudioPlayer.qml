pragma Singleton
import QtQuick
QtObject {
    property bool loading: false
    property bool paused: false
    property bool playing: true
    property real position: 20
    property real duration: 200
    property string device: ""
    property int toggles: 0
    property var seeks: []
    function toggle() { toggles++ }
    function seek(to) { seeks = seeks.concat([to]) }
    function load(url, at) {}
    function stop() {}
    function showControls() {}
    function playOn() {}
}
