import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// Where a song goes: the user's playlists, a tick on those that have it,
// and a new one. Without songs it makes an empty playlist, or one from a
// file; with `renaming` it gives a playlist another name.
SheetDialog {
    id: picker
    property var songs: []
    property string renaming: ""
    property bool naming: false
    readonly property var lists: { App.dependOn(Playlists.revision); return visible ? Playlists.all() : [] }
    readonly property var lone: songs.length === 1 ? songs[0] : null

    function show(these) {
        songs = these || []
        renaming = ""
        name.text = ""
        naming = songs.length === 0 || Playlists.all().length === 0
        open()
        if (naming && !Theme.touch) name.forceActiveFocus()
    }
    function rename(playlist) {
        songs = []
        renaming = playlist.id
        name.text = playlist.title
        naming = true
        open()
        if (!Theme.touch) name.forceActiveFocus()
    }
    function put(playlist) {
        if (lone && Playlists.has(playlist.id, lone.id)) {
            Playlists.remove(playlist.id, lone.id)
            return
        }
        const n = Playlists.add(playlist.id, songs)
        close()
        Router.toast(n > 0 ? qsTr("Added to %1").arg(playlist.title) : qsTr("In %1 already").arg(playlist.title), n > 0 ? "success" : "info")
    }
    // A playlist elsewhere, from its link.
    readonly property bool linked: naming && !renaming && /^https?:\/\/\S+$/i.test(name.text.trim())
    function read(task) {
        reading = task
        task.finished.connect(r => {
            picker.close()
            if (songs.length) Playlists.add(r.id, songs)
            Router.openPlaylist(r)
            if (r.cut) Router.toast(qsTr("Its page shows the first 100 songs only"), "info")
        })
        task.failed.connect(e => { if (e !== "Cancelled") Router.toast(e, "error") })
    }
    function done() {
        const title = name.text.trim()
        if (!title) return
        if (linked) { read(Music.playlistFrom(title)); return }
        if (renaming) { Playlists.rename(renaming, title); close(); return }
        const id = Playlists.make(title, songs)
        close()
        if (songs.length) Router.toast(qsTr("Added to %1").arg(title), "success")
        else Router.openPlaylist({ id: id, title: title })
    }

    heading: renaming ? qsTr("Rename playlist") : naming ? qsTr("New playlist") : qsTr("Add to playlist")

    FormField {
        id: name
        visible: picker.naming
        width: parent.width
        placeholder: picker.renaming ? qsTr("Name") : qsTr("Name, or a playlist's link")
        onAccepted: picker.done()
    }
    Column {
        visible: !picker.naming
        width: parent.width
        Repeater {
            model: picker.naming ? [] : [{ id: "", title: qsTr("New playlist") }].concat(picker.lists)
            AbstractButton {
                id: row
                required property var modelData
                readonly property bool fresh: modelData.id === ""
                readonly property bool has: { App.dependOn(Playlists.revision); return !fresh && !!picker.lone && Playlists.has(modelData.id, picker.lone.id) }
                width: parent.width
                height: 64
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.TabFocus
                Accessible.name: modelData.title
                Accessible.checkable: !fresh
                Accessible.checked: has
                onClicked: {
                    if (!fresh) { picker.put(modelData); return }
                    picker.naming = true
                    name.forceActiveFocus()
                }
                background: Rectangle {
                    x: -8
                    width: parent.width + 16
                    radius: Theme.radiusMd
                    color: row.hovered || row.pressed || row.activeFocus ? Theme.surface2 : "transparent"
                }
                contentItem: Item {
                    PlaylistArt {
                        visible: !row.fresh
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        radius: Theme.radiusSm
                        covers: row.modelData.covers || []
                    }
                    Rectangle {
                        visible: row.fresh
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        radius: Theme.radiusSm
                        color: "transparent"
                        border.width: 1
                        border.color: Theme.borderStrong
                        Icon { anchors.centerIn: parent; name: "plus"; size: 18; color: Theme.textMuted }
                    }
                    Column {
                        x: 62
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - 34
                        spacing: 2
                        Text {
                            width: parent.width
                            text: row.modelData.title
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Text {
                            visible: !row.fresh
                            text: row.modelData.count === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(row.modelData.count || 0)
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                    Icon {
                        visible: row.has
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: 18
                        color: Theme.accent
                    }
                }
            }
        }
    }
    Loader {
        id: files
        active: false
        sourceComponent: FileDialog {
            fileMode: FileDialog.OpenFile
            nameFilters: [qsTr("Playlists") + " (*.csv *.m3u *.m3u8 *.txt)", qsTr("All files") + " (*)"]
            onAccepted: {
                picker.read(Playlists.openFile(selectedFile))
            }
        }
    }
    property var reading: null

    actions: [
        ScButton {
            visible: picker.naming && !picker.renaming && picker.songs.length === 0
            variant: "ghost"
            iconName: "file-text"
            text: qsTr("From a file")
            enabled: !(picker.reading && picker.reading.loading)
            onClicked: { files.active = true; files.item.open() }
        },
        ScButton {
            visible: picker.naming
            variant: "primary"
            enabled: name.text.trim().length > 0 && !(picker.reading && picker.reading.loading)
            text: picker.renaming ? qsTr("Rename") : picker.reading && picker.reading.loading ? qsTr("Reading…") : picker.linked ? qsTr("Import") : qsTr("Create")
            onClicked: picker.done()
        }
    ]
}
