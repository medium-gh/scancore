import QtQuick
import QtWebEngine
import Scancore

// Google's sign-in in Qt WebEngine (Linux), with cookies of its own.
Item {
    id: view
    required property YtmSignIn signIn
    WebEngineProfile { id: own; offTheRecord: true }
    WebEngineView {
        id: web
        anchors.fill: parent
        visible: !view.signIn.working
        profile: own
        backgroundColor: "white"
        settings.javascriptCanOpenWindows: false
        onUrlChanged: view.signIn.visited(url.toString())
        onNewWindowRequested: (request) => { if (request.userInitiated) web.url = request.requestedUrl }
    }
    Connections {
        target: view.signIn
        function onAsk() { web.runJavaScript(view.signIn.script(), answer => view.signIn.page(String(answer || ""))) }
    }
    Component.onCompleted: {
        App.prepareWeb()
        signIn.use(own)
        web.url = signIn.startUrl()
    }
    function again() { web.url = signIn.startUrl() }
}
