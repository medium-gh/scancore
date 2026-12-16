import QtQuick
import Scancore

SettingsGroup {
    title: qsTr("Privacy on this device")
    note: qsTr("These choices apply to every account on this device. Trackers and Discord have separate settings.")
    SettingRow {
        title: qsTr("Local-only library")
        description: Sync.kind !== "" ? qsTr("Disconnect folder or WebDAV sync first.")
            : qsTr("Stop syncing your library, history, progress and settings. Existing cloud copies stay online. You can still post.")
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
        title: qsTr("Post as Anonymous by default")
        description: qsTr("Hide your name and avatar on new comments, replies and reviews. The server keeps your account linked for moderation. Existing posts stay as they are.")
        Toggle {
            Accessible.name: qsTr("Post as Anonymous by default")
            checked: App.settings.anonymousPosts === true
            onToggled: App.setSetting("anonymousPosts", checked)
        }
    }
}
