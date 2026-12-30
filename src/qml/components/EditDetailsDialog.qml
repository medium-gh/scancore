import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Dialogs
import Scancore

// Changing a series' title, cover and details. The changes sync with the
// series' settings; a picture from this device stays on this device. An
// empty field shows the source's own again.
Dialog {
    id: dialog
    enter: Motion.popIn
    exit: Motion.popOut
    property var series: ({})
    property string seriesId: ""
    property string referer: ""
    // The source's own details, to show as hints and to go back to.
    property var original: ({ title: "", author: "", description: "", status: "", genres: [], cover: "" })
    property int coverRevision: 0

    function start(shownSeries, id, coverReferer) {
        series = shownSeries || {}
        seriesId = id
        referer = coverReferer || ""
        const own = Library.edits(id)
        const pick = (key) => series["original" + key.charAt(0).toUpperCase() + key.slice(1)] !== undefined
            ? series["original" + key.charAt(0).toUpperCase() + key.slice(1)] : series[key]
        original = { title: pick("title") || "", author: pick("author") || "", description: pick("description") || "",
                     status: pick("status") || "", genres: pick("genres") || [], cover: pick("cover") || "" }
        titleField.text = own.title || ""
        authorField.text = own.author || ""
        statusField.text = own.status || ""
        genresField.text = (own.genres || []).join(", ")
        descriptionBox.text = own.description || ""
        coverLink.text = own.cover || ""
        open()
        titleField.forceActiveFocus()
    }
    function save() {
        Library.setEdits(seriesId, { title: titleField.text, author: authorField.text, status: statusField.text,
                                     genres: genresField.text, description: descriptionBox.text, cover: coverLink.text })
        Router.toast(qsTr("Details saved"), "success")
        close()
    }
    readonly property string previewCover: {
        App.dependOn(Library.revision, coverRevision)
        const file = Library.hasCoverFile(seriesId) ? Library.shown({ id: seriesId }).cover : ""
        return file || coverLink.text.trim() || original.cover || ""
    }

    parent: Overlay.overlay
    // Centred; with the keyboard up, only as much higher as keeps it clear.
    x: Math.round(((parent ? parent.width : 0) - width) / 2)
    y: Keyboard.dialogY(parent, height)
    width: Math.min(560, (parent ? parent.width : 560) - 32)
    property EasedHeight grown: EasedHeight { of: dialog.implicitHeight; shown: dialog.visible }
    height: Math.min(grown.height, (parent ? parent.height : 800) - 48)
    modal: true
    focus: true
    padding: 24
    Overlay.modal: Rectangle { color: Theme.overlay }
    background: SurfacePanel {
        radius: Theme.radiusXl
        fill: Theme.surface
        border.width: 1
        border.color: Theme.borderStrong
    }

    contentItem: Flickable {
        implicitHeight: body.implicitHeight
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScScrollBar {}

        Column {
            id: body
            width: parent.width
            spacing: 14

            Text {
                width: parent.width
                text: qsTr("Edit details")
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textXl
                font.weight: Font.DemiBold
            }
            Text {
                width: parent.width
                text: qsTr("Empty fields keep the source's.")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                wrapMode: Text.Wrap
            }

            // Cover: a picture from this device, a link, or the source's.
            Row {
                width: parent.width
                spacing: 16
                Cover {
                    width: 96
                    height: 136
                    source: dialog.previewCover ? App.image(dialog.previewCover, dialog.referer) : ""
                    title: titleField.text || dialog.original.title
                }
                Column {
                    width: parent.width - 112
                    spacing: 8
                    ScButton {
                        compact: true
                        iconName: "image"
                        text: qsTr("Choose a picture…")
                        onClicked: coverFile.open()
                    }
                    InlineField {
                        id: coverLink
                        width: parent.width
                        placeholderText: qsTr("Or a link to a picture")
                        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                    }
                    ScButton {
                        compact: true
                        variant: "ghost"
                        visible: Library.hasCoverFile(dialog.seriesId) || coverLink.text.length > 0
                        text: qsTr("Use the source's cover")
                        onClicked: { coverLink.text = ""; Library.clearCoverFile(dialog.seriesId); dialog.coverRevision++ }
                    }
                }
            }

            FormField { id: titleField; label: qsTr("Title"); placeholder: dialog.original.title }
            FormField { id: authorField; label: qsTr("Author"); placeholder: dialog.original.author }
            FormField { id: statusField; label: qsTr("Status"); placeholder: dialog.original.status }
            FormField {
                id: genresField
                label: qsTr("Genres")
                placeholder: (dialog.original.genres || []).join(", ")
                hint: qsTr("Separated by commas")
            }
            Text {
                text: qsTr("Description")
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                font.weight: Font.Medium
            }
            ScTextArea {
                id: descriptionBox
                width: parent.width
                implicitHeight: Math.max(110, Math.min(260, contentHeight + 24))
                wrapMode: TextEdit.Wrap
                placeholderText: dialog.original.description ? String(dialog.original.description).slice(0, 220) : qsTr("No description")
                placeholderTextColor: Theme.textFaint
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                padding: 12
                selectByMouse: true
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: Theme.surface2
                    border.width: 1
                    border.color: descriptionBox.activeFocus ? Theme.alpha(Theme.accent, 0.7) : Theme.border
                }
            }

            DialogActions {
                ScButton {
                    text: qsTr("Reset all")
                    variant: "ghost"
                    onClicked: {
                        Library.setEdits(dialog.seriesId, {})
                        Library.clearCoverFile(dialog.seriesId)
                        Router.toast(qsTr("Back to the source's details"), "success")
                        dialog.close()
                    }
                }
                ScButton { text: qsTr("Cancel"); variant: "ghost"; onClicked: dialog.close() }
                ScButton { text: qsTr("Save"); variant: "primary"; onClicked: dialog.save() }
            }
        }
    }

    FileDialog {
        id: coverFile
        fileMode: FileDialog.OpenFile
        nameFilters: [qsTr("Pictures (*.jpg *.jpeg *.png *.webp *.gif *.avif *.bmp)")]
        onAccepted: {
            if (Library.setCoverFile(dialog.seriesId, String(selectedFile))) {
                coverLink.text = ""
                dialog.coverRevision++
            } else {
                Router.toast(qsTr("That picture could not be read"), "error")
            }
        }
    }
}
