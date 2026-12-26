pragma Singleton
import QtQuick
QtObject {
    property bool available: false
    property bool connected: false
    function listen(song, playing, position, duration) {}
}
