import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// The audiobooks in the listener's own folders, those begun first. One
// opened goes on where it was left.
Item {
    id: page
    readonly property Flickable scroller: flick
    readonly property var folders: Array.from(App.settings.audiobookFolders || [])
    readonly property var books: Array.from(Audiobooks.books)

    Component.onCompleted: Audiobooks.refresh()
    onFoldersChanged: Audiobooks.refresh()

    FolderDialog {
        id: folderDialog
        onAccepted: {
            const path = App.localPath(selectedFolder)
            if (page.folders.indexOf(path) < 0) App.setSetting("audiobookFolders", page.folders.concat([path]))
        }
    }
    ActionMenu { id: menu; roomy: true }
    // The folders, each taken off again by a press.
    function openMenu(button) {
        menu.openAt(button, button.width - menu.implicitWidth, button.height + 6, [
            { text: qsTranslate("MusicPage", "Add a folder"), icon: "plus", run: () => folderDialog.open() },
            { text: qsTranslate("MusicPage", "Look again"), icon: "refresh-cw", enabled: !Audiobooks.looking, run: () => Audiobooks.refresh() },
            null
        ].concat(folders.map(f => ({ text: Router.folderName(f), icon: "folder-open", run: () => Qt.callLater(openFolder, button, f) }))))
    }
    function openFolder(button, folder) {
        menu.openAt(button, button.width - menu.implicitWidth, button.height + 6, [
            { text: qsTranslate("MusicPage", "Stop listing this folder"), icon: "x",
              run: () => App.setSetting("audiobookFolders", page.folders.filter(o => o !== folder)) }])
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60
        Column {
            id: column
            width: parent.width
            topPadding: Theme.compact ? 8 : 20
            PageHeader {
                title: qsTr("Audiobooks")
                note: page.books.length > 0 ? page.books.length : ""
                showBack: true
                keepBeside: true
                IconButton {
                    id: more
                    visible: page.folders.length > 0 || page.books.length > 0
                    iconName: "folder-open"
                    tip: qsTranslate("MusicFeed", "Folders")
                    togglesPopup: menu
                    onClicked: if (!popupWasUp) page.openMenu(more)
                }
            }
            Item { width: 1; height: Theme.compact ? 12 : 18 }
            CoverGrid {
                items: page.books
                coverRatio: 1
                subtitleFor: (it) => it.author || ""
                progressFor: (it) => it.state === "finished" ? 1 : it.state === "current" ? it.part : -1
                onOpened: (it, cover) => Router.openAudiobook(it.id)
            }
            StateView {
                width: parent.width
                within: page.books.length > 0 ? null : flick
                loading: Audiobooks.looking && page.books.length === 0 && page.folders.length > 0
                empty: page.books.length === 0
                actionText: qsTranslate("MusicPage", "Add a folder")
                actionIcon: "folder-open"
                onActed: folderDialog.open()
            }
        }
    }
}
