import QtQuick
import Scancore

SettingsGroup {
    title: qsTr("Privacy on this device")
    note: qsTr("All accounts on this device. Trackers and Discord are separate.")
    SettingRow {
        title: qsTr("Local-only library")
        description: Sync.kind !== "" ? qsTr("Disconnect folder or WebDAV sync first.")
            : qsTr("Pause sync. Existing cloud data stays online.")
        Toggle {
            Accessible.name: qsTr("Local-only library")
            enabled: Sync.kind === "" && !Sync.syncing
            checked: Account.localOnly
            onToggled: {
                if (checked) Account.setLocalOnly(true)
                else {
                    checked = Qt.binding(() => Account.localOnly)
                    resume.open()
                }
            }
            ConfirmDialog {
                id: resume
                heading: qsTr("Allow sync again?")
                message: qsTr("When signed in, this device can upload local changes and merge them with your cloud library, including activity saved while sync was off.")
                confirmText: qsTr("Allow sync")
                onConfirmed: Account.setLocalOnly(false)
            }
        }
    }
    SettingRow {
        title: qsTr("Anonymous by default")
        description: qsTr("Hide your name on new posts. Moderators can identify you.")
        Toggle {
            Accessible.name: qsTr("Anonymous by default")
            checked: App.settings.anonymousPosts === true
            onToggled: App.setSetting("anonymousPosts", checked)
        }
    }
}
