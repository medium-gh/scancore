import QtQuick
import QtQuick.Dialogs
import Scancore

// Saves everything the account's devices synced as one file, which
// Settings → Storage takes back in.
FileDialog {
    id: dialog
    property bool saving: false
    property string version: ""
    fileMode: FileDialog.SaveFile
    defaultSuffix: "json"
    nameFilters: [qsTr("Synced data (*.json)")]
    selectedFile: "scancore-sync-" + Qt.formatDate(new Date(), "yyyy-MM-dd") + ".json"
    onAccepted: {
        saving = true
        const task = Account.saveSynced(selectedFile, version)
        task.finished.connect(bytes => { dialog.saving = false; Router.toast(qsTr("Saved · %1").arg(App.formatBytes(bytes)), "success") })
        task.failed.connect(e => { dialog.saving = false; Router.toast(e, "error") })
    }
}
