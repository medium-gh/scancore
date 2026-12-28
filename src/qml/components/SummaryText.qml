import QtQuick
import Scancore

// What a title is about: a few lines until it is pressed.
Text {
    id: summary
    property var series: ({})
    property int lines: 4
    property bool expanded: false
    property real leading: 21
    readonly property bool cut: truncated && !expanded
    // (Files saved before 3.8 have their path for one.)
    readonly property string raw: {
        const said = series.description || series.overview || ""
        return String(series.sourceUrl || "").startsWith("file:") && /^(\/|[A-Za-z]:[\\/])/.test(said) ? "" : said
    }
    visible: raw.length > 0
    text: App.styled(raw)
    textFormat: Text.StyledText
    color: Theme.textMuted
    font.family: Theme.fontSans
    font.pixelSize: Theme.textMd
    lineHeightMode: Text.FixedHeight
    lineHeight: Math.round(leading * Theme.textScale)
    wrapMode: Text.Wrap
    maximumLineCount: expanded ? 400 : lines
    elide: Text.ElideRight
    MouseArea {
        anchors.fill: parent
        enabled: summary.truncated || summary.expanded
        cursorShape: Qt.PointingHandCursor
        onClicked: summary.expanded = !summary.expanded
    }
}
