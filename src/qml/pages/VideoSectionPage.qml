import QtQuick
import Scancore

// The Shows section: one page for films, series and anime (ShowsPage), or
// the anime home when the section is set to anime.
Item {
    id: page
    readonly property bool shows: App.settings.videoSection === "shows"
    function search(text) { view.item?.search(text) }
    // For the shell letting this tab go (Main.qml).
    readonly property bool inUse: view.item?.inUse ?? true
    readonly property Flickable scroller: view.item?.scroller ?? null
    // What the page inside keeps, as one value.
    property var inner: null
    function gather() { return view.item ? Array.from(view.item.keeps || []).map(name => [name, view.item[name]]) : null }
    onInnerChanged: if (inner && view.item) for (const [name, value] of inner) view.item[name] = value
    Loader {
        id: view
        anchors.fill: parent
        source: page.shows ? "ShowsPage.qml" : "AnimePage.qml"
    }
}
