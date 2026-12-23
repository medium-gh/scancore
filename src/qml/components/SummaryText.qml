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
    // Some sources write markdown (Atsumaru: "**Rating**: 8.53/10"): its
    // bold and italics as styled text, which still clamps with an ellipsis.
    // Anything else as it comes. (Files saved before 3.8 have their path
    // for one.)
    readonly property string raw: {
        const said = series.description || series.overview || ""
        return String(series.sourceUrl || "").startsWith("file:") && /^(\/|[A-Za-z]:[\\/])/.test(said) ? "" : said
    }
    readonly property bool markdown: raw.indexOf("<") < 0 && /(\*\*|__)\S/.test(raw)
    visible: raw.length > 0
    text: markdown ? raw.replace(/&/g, "&amp;").replace(/>/g, "&gt;")
                        .replace(/(\*\*|__)(?=\S)([\s\S]*?\S)\1/g, "<b>$2</b>")
                        .replace(/(^|[^*\w])[*_](?=\S)([^*_\n]*?\S)[*_](?![*\w])/g, "$1<i>$2</i>")
                        .replace(/\n/g, "<br>")
                   : raw
    textFormat: markdown ? Text.StyledText : Text.AutoText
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
