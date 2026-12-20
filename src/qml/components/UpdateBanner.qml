import QtQuick
import Scancore

// Floating card that appears when a new version is downloaded (or can be),
// or when a newer SCANCORE is installed in another folder than this one
// (installed for everyone once and for this user once): updates go to this
// copy, so they never seem to take.
Rectangle {
    id: banner
    readonly property bool elsewhere: Updater.otherInstall !== ""
    readonly property bool shown: elsewhere || Updater.state === "ready" || (Updater.state === "available" && !Updater.canInstall)
    property bool dismissed: false

    readonly property bool android: Qt.platform.os === "android"
    width: Math.min(parent.width - 32, android && Updater.error ? 520 : 420)
    height: content.implicitHeight + 28
    radius: Theme.radiusLg
    color: Theme.surface
    border.width: 1
    border.color: Theme.borderStrong
    anchors.horizontalCenter: parent.horizontalCenter
    y: shown && !dismissed ? parent.height - height - 24 - (Theme.compact ? 70 : 0) : parent.height + 20
    opacity: shown && !dismissed ? 1 : 0
    visible: opacity > 0
    Behavior on y { NumberAnimation { duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
    Behavior on opacity { NumberAnimation { duration: Motion.normal } }

    Row {
        id: content
        x: 16
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 32
        spacing: 14
        Rectangle {
            width: 40; height: 40; radius: 12
            color: Theme.accent
            anchors.verticalCenter: parent.verticalCenter
            Icon { anchors.centerIn: parent; name: "download"; size: 18; color: Theme.accentInk }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 54 - actions.width - 14
            spacing: 2
            Text {
                width: parent.width
                text: banner.elsewhere ? qsTr("SCANCORE %1 is installed in another folder").arg(Updater.otherVersion)
                    : qsTr("SCANCORE ") + Updater.version + (Updater.state === "ready" ? qsTr(" is ready") : qsTr(" is out"))
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: banner.elsewhere ? qsTr("This copy is %1. Open the new one; you can uninstall this one after.").arg(App.version)
                    : banner.android && Updater.state === "ready" ? (Updater.error || qsTr("Ready to install."))
                    : Updater.state === "ready" ? (Updater.retrying ? qsTr("It did not install last time. The installer will open.")
                                                                    : qsTr("Restart to finish updating."))
                    : qsTr("Get it from the releases page.")
                wrapMode: banner.elsewhere || banner.android ? Text.Wrap : Text.NoWrap
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        Row {
            id: actions
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            ScButton {
                compact: true
                variant: "primary"
                text: banner.elsewhere ? qsTr("Open it") : Updater.state === "ready" ? (banner.android ? (Updater.error ? qsTr("Retry") : qsTr("Install")) : Updater.retrying ? qsTr("Install") : qsTr("Restart")) : qsTr("Open")
                onClicked: banner.elsewhere ? Updater.openOtherInstall()
                    : Updater.state === "ready" ? Updater.install() : App.openUrl(Updater.pageUrl)
            }
            IconButton { iconName: "x"; diameter: 30; iconSize: 14; tip: qsTr("Later"); onClicked: banner.dismissed = true }
        }
    }
}
