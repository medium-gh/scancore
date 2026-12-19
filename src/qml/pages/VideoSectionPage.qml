import QtQuick
import Scancore

// The Shows section: one page for films, series and anime (ShowsPage), or
// the anime home when the section is set to anime.
Item {
    id: page
    readonly property bool shows: App.settings.videoSection === "shows"
    function search(text) { view.item?.search(text) }
    Loader {
        id: view
        anchors.fill: parent
        source: page.shows ? "ShowsPage.qml" : "AnimePage.qml"
    }
}
