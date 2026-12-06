import QtQuick
import Scancore

Item {
    id: page
    readonly property bool shows: App.settings.videoSection === "shows"
    property bool animeSelected: false
    property bool animeCreated: false
    onShowsChanged: animeSelected = false
    function search(text) {
        if (shows && !animeSelected) catalogue.item?.search(text)
        else anime.item?.search(text)
    }
    Loader {
        id: catalogue
        anchors.fill: parent
        active: page.shows && !page.animeSelected
        sourceComponent: ShowsPage { onAnimePicked: page.animeSelected = true }
    }
    Loader {
        id: anime
        anchors.fill: parent
        anchors.topMargin: returnButton.visible ? returnButton.implicitHeight + 8 : 0
        visible: !page.shows || page.animeSelected
        active: visible || page.animeCreated
        sourceComponent: AnimePage {}
        onLoaded: page.animeCreated = true
    }
    ScButton {
        id: returnButton
        x: Theme.gutter
        visible: page.shows && page.animeSelected
        text: qsTranslate("ShowsPage", "Shows")
        iconName: "arrow-left"
        onClicked: page.animeSelected = false
    }
}
