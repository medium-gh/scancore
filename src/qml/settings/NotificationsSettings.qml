import QtQuick
import Scancore

SettingsPane {
    id: pane
    title: qsTr("Notifications")
    iconName: "bell"

    SettingsGroup {
        title: qsTr("Library alerts")
        SettingRow {
            readonly property bool blocked: {
                App.dependOn(Qt.application.state)
                return App.platform === "android" && App.settings.notifyUpdates !== false && !Notifications.systemAllowed()
            }
            visible: blocked
            iconName: "bell"
            iconTint: Theme.danger
            title: qsTr("Android is not showing SCANCORE's notifications")
            description: qsTr("Allow them in Android's settings")
            ScButton {
                text: qsTr("Allow")
                variant: "primary"
                compact: true
                onClicked: Notifications.askPermission()
            }
        }
        SettingRow {
            iconName: "bell"
            title: qsTr("Notify me about new chapters and episodes")
            Toggle {
                checked: App.settings.notifyUpdates !== false
                onToggled: {
                    App.setSetting("notifyUpdates", checked)
                    if (checked && !Notifications.systemAllowed()) Notifications.askPermission()
                }
            }
        }
        SettingRow {
            iconName: "list"
            title: qsTr("One notification per check")
            description: qsTr("Groups new chapters and episodes into a single digest.")
            Toggle { checked: App.settings.notifyDigest === true; onToggled: App.setSetting("notifyDigest", checked) }
        }
        SettingRow {
            iconName: "megaphone"
            title: qsTr("Announcements from SCANCORE")
            Toggle { checked: App.settings.announcements !== false; onToggled: App.setSetting("announcements", checked) }
        }
    }

    SettingsGroup {
        title: qsTr("Update checks")
        SettingRow {
            iconName: "refresh-cw"
            title: qsTr("Check for new chapters and episodes")
            Select {
                model: [{ value: 0, label: qsTr("Never") }, { value: 1, label: qsTr("Every hour") }, { value: 2, label: qsTr("Every 2 hours") },
                        { value: 6, label: qsTr("Every 6 hours") }, { value: 24, label: qsTr("Once a day") }]
                value: App.settings.libraryCheckHours
                onPicked: (v) => App.setSetting("libraryCheckHours", v)
            }
        }
        SettingRow {
            iconName: "wifi"
            title: qsTr("Only on unmetered connections")
            description: qsTr("Skips background checks on mobile data.")
            Toggle { checked: App.settings.updateOnlyUnmetered === true; onToggled: App.setSetting("updateOnlyUnmetered", checked) }
        }
        SettingRow {
            iconName: "battery"
            title: qsTr("Only while charging")
            description: qsTr("Saves battery during background library checks.")
            Toggle { checked: App.settings.updateOnlyCharging === true; onToggled: App.setSetting("updateOnlyCharging", checked) }
        }
    }
}
