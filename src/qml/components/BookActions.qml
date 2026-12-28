import QtQuick
import Scancore

// What can be done with a comic or a novel, in one row: the list it is on
// (or adding it), favourites, what is used most of the rest, and the rest.
// A title without an id (on no source) cannot be kept: what is used most
// has the room, with its words.
Row {
    id: row
    property var library: ({})          // {id, media}
    property bool saved: false
    property var quick: []              // [{icon, text, run, visible}]: the first shows
    property int diameter: 44
    signal toggled()
    signal more(Item anchor)
    readonly property bool keeps: !!library.id
    readonly property var first: Array.from(quick).find(q => q && q.visible !== false) || null
    spacing: 8

    LibraryButton {
        visible: row.keeps
        named: true
        width: row.width - (row.first ? 3 : 2) * (row.diameter + row.spacing)
        diameter: row.diameter
        series: row.library
        saved: row.saved
        onFlipped: row.toggled()
    }
    ScButton {
        visible: !row.keeps && !!row.first
        width: row.width - row.diameter - row.spacing
        height: row.diameter
        text: row.first ? row.first.text : ""
        iconName: row.first ? row.first.icon : ""
        onClicked: row.first.run(this)
    }
    HeartButton {
        visible: row.keeps
        diameter: row.diameter
        series: row.library
        saved: row.saved
        onWanted: row.toggled()
    }
    IconButton {
        id: often
        visible: row.keeps && !!row.first
        diameter: row.diameter
        iconSize: 20
        filled: true
        iconColor: Theme.text
        iconName: row.first ? row.first.icon : ""
        tip: row.first ? row.first.text : ""
        onClicked: row.first.run(often)
    }
    IconButton {
        id: rest
        diameter: row.diameter
        iconSize: 20
        filled: true
        iconColor: Theme.text
        iconName: "ellipsis"
        tip: qsTr("More")
        onClicked: row.more(rest)
    }
}
