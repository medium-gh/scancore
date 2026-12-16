import QtQuick
import Scancore

SettingRow {
    id: identity
    property var existing: null
    property var choice: null
    readonly property bool anonymous: existing?.anonymous === true || (choice ?? (existing ? false : App.settings.anonymousPosts === true))
    function reset() { choice = null }
    title: anonymous ? qsTr("Post as Anonymous") : qsTr("Post as %1").arg(Account.user?.username || "")
    description: existing?.anonymous ? qsTr("This review stays anonymous when edited.")
        : anonymous && existing ? qsTr("Past copies may still show your name. This review will stay anonymous after future edits.")
        : anonymous ? qsTr("Your account stays linked privately. Comments won't send reply or mention alerts.")
        : qsTr("Your profile name will be public.")
    Toggle {
        Accessible.name: qsTr("Post as Anonymous")
        checked: identity.anonymous
        enabled: !identity.existing?.anonymous
        onToggled: identity.choice = checked
    }
}
