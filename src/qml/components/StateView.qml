import QtQuick
import Scancore

// Loading, error and empty states for a task-backed view. With `within` (the
// list or flickable of the page) it takes what is left of the page.
PageMiddle {
    id: root
    property var task: null
    property bool loading: task ? task.loading : false
    property string error: task && !task.loading && task.error !== "Cancelled" ? task.error : ""
    // Said in place of "Something went wrong" and what the error says.
    property string errorTitle: ""
    property string verifyUrl: task && !task.loading ? (task.verifyUrl || "") : ""
    property bool empty: false
    property string emptyTitle: qsTr("Nothing here yet")
    property string emptyText: ""
    property string emptyIcon: "sparkles"
    property bool compact: false
    // A page with nothing on it: a blank cover keeps it company, in place of
    // an icon, and a broken one when it failed. A strip inside a page
    // (compact) has no room for one.
    property bool blank: !compact
    readonly property bool blankShown: blank && !loading && (error.length > 0 || empty)
    // What fills it, right under the title.
    property string actionText: ""
    property string actionIcon: ""
    signal retry()
    signal acted()

    least: compact ? 120 : 320
    // For places that give it a height of their own.
    readonly property real needs: said.item ? said.item.needs + 24 : 0

    // Once the reader passed this site's check, try again by itself.
    Connections {
        target: App
        enabled: root.verifyUrl.length > 0
        function onSiteChecked(url) {
            const host = (u) => u.replace(/^https?:\/\//, "").replace(/[\/:].*$/, "")
            if (host(url) === host(root.verifyUrl)) root.retry()
        }
    }
    visible: loading || error.length > 0 || empty

    Spinner {
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.lean
        visible: root.loading
        size: 26
    }

    // Built when there is something to say: every list and row has one.
    Loader {
        id: said
        anchors.fill: parent
        active: !root.loading && (root.error.length > 0 || root.empty)
        sourceComponent: Item {
    readonly property real needs: words.implicitHeight
    Column {
        id: words
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.lean
        width: Math.min(parent.width - 40, 420)
        spacing: 12
        opacity: 0
        NumberAnimation on opacity { to: 1; duration: Motion.normal }

        Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            active: root.blankShown
            visible: active
            sourceComponent: BlankCover { broken: root.error.length > 0 && root.errorTitle.length === 0 }
        }
        Rectangle {
            visible: !root.compact && !root.blankShown
            anchors.horizontalCenter: parent.horizontalCenter
            width: 52
            height: 52
            radius: 26
            color: Theme.surface2
            Icon {
                anchors.centerIn: parent
                name: root.error.length > 0 ? "wifi-off" : root.emptyIcon
                size: 22
                color: Theme.textMuted
            }
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.error.length > 0 ? root.errorTitle || qsTr("Something went wrong") : root.emptyTitle
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: root.compact ? Theme.textMd : Theme.textLg
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            visible: text.length > 0
            text: root.error.length === 0 ? root.emptyText : root.errorTitle.length > 0 ? "" : root.error
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            wrapMode: Text.Wrap
        }
        Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            active: root.actionText.length > 0 && root.error.length === 0
            visible: active
            sourceComponent: ScButton {
                text: root.actionText
                iconName: root.actionIcon
                onClicked: root.acted()
            }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 8
            visible: root.error.length > 0
            ScButton {
                visible: root.verifyUrl.length > 0
                variant: "primary"
                text: qsTr("Open browser check")
                iconName: "globe"
                compact: true
                onClicked: Router.openSiteCheck(root.verifyUrl)
            }
            ScButton {
                text: qsTr("Try again")
                iconName: "refresh-cw"
                compact: true
                onClicked: root.retry()
            }
        }
    }
        }
    }
}
