import QtQuick
import QtWebEngine
import Scancore

// A plain browser view for passing a site's browser check. Cookies it
// receives are shared with SCANCORE's own requests (see WebBridge).
WebEngineView {
    id: view
    property string startUrl
    backgroundColor: "white"
    // The user agent the extension met the check with, so the clearance
    // works for it; SCANCORE's again once the window closes.
    onStartUrlChanged: {
        if (!Trackers.signsInTo(startUrl)) profile.httpUserAgent = App.siteAgent(startUrl)
        url = startUrl
    }
    Component.onDestruction: {
        profile.httpUserAgent = App.defaultAgent()
        App.setSiteCheckOpen(false)
    }
    readonly property bool signingIn: Trackers.signsInTo(startUrl) !== ""
    // (A sign-in without it ends after two days.)
    onLoadingChanged: (info) => {
        if (signingIn && info.status === WebEngineView.LoadSucceededStatus && String(info.url) === startUrl)
            runJavaScript("(() => { const box = document.getElementById('rememberme'); if (box) box.checked = true })()")
    }
    settings.javascriptCanOpenWindows: signingIn
    onNewWindowRequested: (request) => {
        if (signingIn && request.userInitiated && String(request.requestedUrl).startsWith("https://"))
            view.url = request.requestedUrl
    }
    // The check stays on its site: an ad that sends the page elsewhere on a
    // tap or by itself goes nowhere (ad networks are blocked meanwhile).
    onNavigationRequested: (request) => {
        if (request.isMainFrame && startUrl && (signingIn ? !String(request.url).startsWith("https://") : !App.sameSite(startUrl, String(request.url)))) request.reject()
    }
    // Before startUrl is set: shares cookies and the user agent.
    Component.onCompleted: {
        App.prepareWeb()
        App.setSiteCheckOpen(true)
    }
}
