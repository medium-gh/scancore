import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Signing in to YouTube Music: Google's own page, inside SCANCORE. It closes
// by itself once YouTube Music knows who it is.
Rectangle {
    id: page
    color: Theme.base
    focus: true
    Shortcut { sequence: "Esc"; onActivated: Router.back() }

    YtmSignIn {
        id: signIn
        onDone: (name) => {
            Router.toast(qsTr("Signed in as %1").arg(name), "success")
            Router.back()
        }
        onFailed: (error) => {
            Router.toast(error, "error")
            if (view.item) view.item.again()
            else Router.back()
        }
        onClosed: Router.back()
    }

    Rectangle {
        id: bar
        width: parent.width
        height: 56
        color: Theme.surface
        z: 1
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.border }
        IconButton {
            id: close
            x: 10
            anchors.verticalCenter: parent.verticalCenter
            iconName: "arrow-left"
            tip: qsTr("Close")
            onClicked: Router.back()
        }
        Text {
            anchors.left: close.right
            anchors.leftMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: "YouTube Music"
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.DemiBold
        }
    }
    Loader {
        id: view
        anchors.top: bar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        Component.onCompleted: if (!signIn.openWindow(qsTr("Close"))) setSource(App.nativeBrowser ? "../components/YtmSignInNative.qml" : "../components/YtmSignInEngine.qml", { signIn: signIn })
    }
    Rectangle {
        anchors.fill: view
        visible: signIn.working
        color: Theme.base
        Spinner { anchors.centerIn: parent; visible: parent.visible }
    }
}
