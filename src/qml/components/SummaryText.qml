import QtQuick
import Scancore

// What a title is about: a few lines until it is pressed, then all of it. It
// opens and closes softly, what is under it moves along.
Item {
    id: summary
    property var series: ({})
    property int lines: 4
    property bool expanded: false
    property real leading: 21
    property alias font: words.font
    property alias color: words.color
    property alias lineHeight: words.lineHeight
    property alias topPadding: words.topPadding
    readonly property alias text: words.text
    // (Files saved before 3.8 have their path for one.)
    readonly property string raw: {
        const said = series.description || series.overview || ""
        return String(series.sourceUrl || "").startsWith("file:") && /^(\/|[A-Za-z]:[\\/])/.test(said) ? "" : said
    }
    visible: raw.length > 0
    implicitWidth: words.implicitWidth
    implicitHeight: expanded && whole ? words.implicitHeight : Math.min(words.implicitHeight, words.topPadding + lines * words.lineHeight)
    height: grown.height
    clip: grown.moving
    property EasedHeight grown: EasedHeight { of: summary.implicitHeight; shown: summary.visible; onMovingChanged: if (!moving) summary.whole = summary.expanded }
    // All of it is laid out, also while it closes.
    property bool whole: false
    onExpandedChanged: { if (expanded || grown.moving) whole = true; Qt.callLater(() => { if (!grown.moving) whole = expanded }) }
    Text {
        id: words
        width: parent.width
        text: App.styled(summary.raw)
        textFormat: Text.StyledText
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        lineHeightMode: Text.FixedHeight
        lineHeight: Math.round(summary.leading * Theme.textScale)
        wrapMode: Text.Wrap
        maximumLineCount: summary.whole ? 400 : summary.lines
        elide: Text.ElideRight
    }
    MouseArea {
        anchors.fill: parent
        enabled: words.truncated || summary.expanded
        cursorShape: Qt.PointingHandCursor
        onClicked: summary.expanded = !summary.expanded
    }
}
