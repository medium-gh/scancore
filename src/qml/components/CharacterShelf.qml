import QtQuick
import Scancore

// Who is in a comic, novel or anime, the main ones first, as its catalogue
// has them (Comics.characters). Nothing while nobody is known. Held or
// clicked with the right button, one goes on the reader's profile.
Shelf {
    id: shelf
    property var task: null
    // The title they are from.
    property string from: ""
    title: qsTr("Characters")
    items: task && task.ok ? task.result : []
    cardWidth: Math.round((Theme.compact ? 92 : 112) * Theme.coverScale)
    subtitleFor: (it) => it.role === "main" ? qsTr("Main") : it.role === "supporting" ? qsTr("Supporting") : ""
    badgeFor: (it) => Social.starred(it) ? "♥" : ""
    onOpened: (it) => { if (it.link) App.openUrl(it.link) }

    readonly property string asker: items.length > 0 ? Social.who : ""
    onAskerChanged: if (asker) Social.needStars()
    hasMenu: Social.stars !== null
    menuFor: (it, anchor, x, y) => {
        const on = Social.starred(it)
        menu.openAt(anchor, x, y, [{ text: on ? qsTr("Remove from profile") : qsTr("Add to profile"), icon: on ? "x" : "heart", run: () => Social.star(it, shelf.from) }])
    }
    ActionMenu { id: menu }
}
