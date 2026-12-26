pragma Singleton
import QtQuick
QtObject {
    property bool active: false
    function playing(song, length) {}
    function heard(song, length, from) {}
}
