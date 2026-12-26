pragma Singleton
import QtQuick
QtObject {
    property var heard: []
    function listened(song, seconds, at) { heard = heard.concat([{ song: song, seconds: seconds, at: at }]) }
}
