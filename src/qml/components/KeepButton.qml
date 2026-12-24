import QtQuick
import Scancore

// Downloads the songs of a list to play offline; once they are here it
// takes them off again.
IconButton {
    id: keep
    property var songs: []
    // "kept", "running" or "".
    readonly property string kept: { App.dependOn(KeptSongs.revision); return KeptSongs.stateOfAll(songs) }
    visible: { App.dependOn(KeptSongs.revision); return songs.some(s => KeptSongs.can(s)) }
    diameter: 40
    filled: true
    active: kept === "kept"
    iconName: kept === "running" ? "" : kept === "kept" ? "check" : "download"
    tip: kept === "kept" ? qsTr("Remove downloads") : kept === "running" ? qsTr("Stop downloading") : qsTr("Download")
    Accessible.name: tip
    onClicked: kept ? KeptSongs.drop(kept === "kept" ? songs.map(s => s.id) : songs.filter(s => KeptSongs.stateOf(s.id) !== "kept").map(s => s.id)) : KeptSongs.keep(songs)
    Spinner { anchors.centerIn: parent; size: 18; visible: keep.kept === "running" }
}
