import QtQuick
import Scancore

// What can be done with a comic or a novel, in one row: the list it is on
// (or adding it), favourites, what is used most of the rest, and the rest.
Row {
    id: row
    property var library: ({})          // {id, media}
    property bool saved: false
    property var quick: []              // [{icon, text, run, visible}]: the first shows
    signal toggled()
    signal more(Item anchor)
    readonly property var first: Array.from(quick).find(q => q && q.visible !== false) || null
    spacing: 8

    LibraryButton {
        named: true
        width: row.width - (row.first ? 3 : 2) * (44 + row.spacing)
        diameter: 44
        series: row.library
        saved: row.saved
        onFlipped: row.toggled()
    }
    HeartButton {
        diameter: 44
        series: row.library
        saved: row.saved
        onWanted: row.toggled()
    }
    IconButton {
        id: often
        visible: !!row.first
        diameter: 44
        iconSize: 20
        filled: true
        iconColor: Theme.text
        iconName: row.first ? row.first.icon : ""
        tip: row.first ? row.first.text : ""
        onClicked: row.first.run(often)
    }
    IconButton {
        id: rest
        diameter: 44
        iconSize: 20
        filled: true
        iconColor: Theme.text
        iconName: "ellipsis"
        tip: qsTr("More")
        onClicked: row.more(rest)
    }
}
