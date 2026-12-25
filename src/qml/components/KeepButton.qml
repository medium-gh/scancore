import QtQuick
import Scancore

// Downloads the songs of a list to play offline; once they are here it
// takes them off again.
IconButton {
    id: keep
    property var songs: []
    // (Their ids: long lists would be handed over whole at each step.)
    readonly property var ids: KeptSongs.idsOf(songs)
    // "kept", "running" or "".
    readonly property string kept: { App.dependOn(KeptSongs.revision); return KeptSongs.stateOfAll(ids) }
    visible: ids.length > 0
    diameter: 40
    filled: true
    active: kept === "kept"
    iconName: kept === "running" ? "" : kept === "kept" ? "check" : "download"
    tip: kept === "kept" ? qsTr("Remove downloads") : kept === "running" ? qsTr("Stop downloading") : qsTr("Download")
    Accessible.name: tip
    onClicked: kept ? KeptSongs.drop(kept === "kept" ? ids : ids.filter(id => KeptSongs.stateOf(id) !== "kept")) : KeptSongs.keep(songs)
    Spinner { anchors.centerIn: parent; size: 18; visible: keep.kept === "running" }
}
