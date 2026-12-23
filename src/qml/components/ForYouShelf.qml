import QtQuick
import Scancore

// Picked for the reader from what was read lately (Comics.forYou): cards
// that tell about themselves, or plain covers; "Other picks" goes on to the
// ones after these.
Shelf {
    id: shelf
    property var picks: []
    property int from: 0
    onPicksChanged: from = 0

    title: qsTr("For you")
    items: from > 0 ? picks.slice(from).concat(picks.slice(0, from)) : picks
    subtitleFor: (it) => it.because ? qsTr("Like %1").arg(it.because) : ""
    refreshable: picks.length > 4
    refreshTip: qsTr("Other picks")
    onRetry: {
        fromStart = true
        from = (from + 4) % picks.length
        turn(1)
    }
    form: "deck"
    formWord: qsTr("Cards")
    formHeight: Math.round(204 * Math.max(1, Theme.textScale))
    formed: DeckRow {
        items: shelf.shownItems
        openTab: shelf.openTab
        onOpened: (it, cover) => shelf.opened(it, cover)
    }
}
