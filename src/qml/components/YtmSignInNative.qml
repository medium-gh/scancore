import QtQuick
import Scancore

// Google's sign-in in the system's browser engine (Windows, macOS, iOS), with
// cookies of its own.
Item {
    id: view
    required property YtmSignIn signIn
    NativeBrowser {
        id: browser
        offTheRecord: true
        onVisited: (address) => view.signIn.visited(address)
    }
    Component.onCompleted: {
        signIn.use(browser)
        browser.load(signIn.startUrl())
    }
    function again() { browser.load(signIn.startUrl()) }
    Rectangle { anchors.fill: parent; color: "white"; visible: browser.error === "" }
    WindowContainer {
        anchors.fill: parent
        visible: browser.error === "" && !view.signIn.working
        window: browser.window
    }
    Text {
        anchors.centerIn: parent
        width: parent.width - 48
        visible: browser.error !== ""
        text: browser.error
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
}
