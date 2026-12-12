import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Match visited chapters to known units only. Never persist query strings or fragments.
Rectangle {
    id: page
    required property string address
    property var series: ({})
    property var chapters: []
    property string current: ""
    readonly property int chapterIndex: current ? chapters.findIndex(c => c.url === current) : -1
    readonly property string titleUrl: current.replace(/\/(chapter-\d+|continue)\/?$/, "")
    function showBook() {
        const url = titleUrl
        Router.back()
        Router.openSeries({ media: "novel", source: "wtr-lab", sourceUrl: url }, null)
    }
    readonly property bool saved: !!current && App.settings.wtrBookmark === current
    color: Theme.base
    Shortcut { sequence: "Esc"; onActivated: Router.back() }

    function bookUrl(value) {
        const clean = String(value).split(/[?#]/)[0]
        return /^https:\/\/(www\.)?wtr-lab\.com\/([a-z-]+\/)?novel\/\d+\/[a-z0-9%._~/-]+$/i.test(clean) ? clean.replace(/^https:\/\/www\./i, "https://").replace(/\/$/, "") : ""
    }
    function visited(url) {
        const next = bookUrl(url)
        if (next === current) return
        current = next
        if (chapterIndex >= 0 && series.id && !App.settings.incognito) {
            const unit = chapters[chapterIndex]
            const previous = Library.lastProgress(series.id)
            if (previous.unitKey !== unit.key)
                Library.recordProgress(series, unit, {type: "web"}, 0, false)
        }
    }

    Row {
        id: bar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: 56
        spacing: 8
        IconButton {
            id: closeButton
            anchors.verticalCenter: parent.verticalCenter
            iconName: "arrow-left"
            tip: qsTr("Close")
            onClicked: Router.back()
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, bar.width - closeButton.width - mark.width - external.width - (details.visible ? details.width + bar.spacing : 0) - 3 * bar.spacing)
            text: web.item?.title || "WTR-LAB"
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        IconButton {
            id: details
            anchors.verticalCenter: parent.verticalCenter
            visible: !!page.titleUrl && page.titleUrl !== page.series.sourceUrl
            iconName: "book-text"
            tip: qsTr("Book details and library")
            onClicked: page.showBook()
        }
        IconButton {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            iconName: "bookmark"
            enabled: !!page.current && !App.settings.incognito
            active: page.saved
            tip: page.saved ? qsTr("Remove bookmark") : qsTr("Save as WTR-LAB resume page")
            onClicked: App.setSetting("wtrBookmark", page.saved ? "" : page.current)
        }
        IconButton {
            id: external
            anchors.verticalCenter: parent.verticalCenter
            iconName: "external-link"
            tip: qsTr("Open in browser for WebToEpub")
            onClicked: App.openUrl(page.current || page.address)
        }
    }
    Loader {
        id: web
        active: !!page.address
        anchors.top: bar.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        source: App.nativeBrowser ? "../components/NativeWebView.qml"
            : App.mobile ? "../components/BookWebView.qml" : "../components/SignInWebView.qml"
        onLoaded: {
            item.visited.connect(page.visited)
            item.startUrl = page.address
        }
    }
}
