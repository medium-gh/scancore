pragma Singleton
import QtQml

QtObject {
    property var devices: []
    property var speakers: []
    property bool searching: false
    property bool active: false
    property int volume: -1
    property string state: ""
    property string probeError: ""
    function search() {}
}
