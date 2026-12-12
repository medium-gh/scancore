import QtQuick
import QtWebView

WebView {
    property string startUrl
    signal visited(string address)
    onStartUrlChanged: url = startUrl
    onUrlChanged: visited(url.toString())
}
