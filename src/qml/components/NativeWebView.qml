import QtQuick
import Scancore

// A site's browser check or a sign-in page in the system's browser engine
// (WebView2 on Windows, WKWebView on macOS; NativeBrowser). Set `check`
// before `startUrl` for a check: the page stays on its site, ads are
// blocked, and the cookies it gets go to SCANCORE's own requests. A native
// view: it is drawn over anything else in its area.
Item {
    id: view
    property string startUrl
    property bool check: false
    readonly property string title: browser.title
    readonly property bool loading: browser.loading
    signal visited(string address)
    function back() { return browser.back() }
    function reload() { browser.reload() }

    NativeBrowser {
        id: browser
        siteCheck: view.check
        onVisited: (address) => view.visited(address)
    }
    // The user agent the extension met the check with, so the clearance
    // works for it.
    onStartUrlChanged: {
        if (check && startUrl !== "https://www.novellist.co/sign-in") browser.userAgent = App.siteAgent(startUrl)
        browser.load(startUrl)
    }

    Rectangle { anchors.fill: parent; color: "white"; visible: browser.error === "" }
    WindowContainer {
        anchors.fill: parent
        visible: browser.error === ""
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
