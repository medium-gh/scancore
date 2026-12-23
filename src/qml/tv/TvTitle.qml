import QtQuick
import Scancore

// A title over a TV screen's picture: a small line and the name, or the
// show's own logo in their place. As tall either way, so what is under it
// stays where it is.
Item {
    id: title
    property string kicker
    property string text
    // VideoPrefs.logoOf(), for a show's logo.
    property var of: null
    property alias here: art.here
    property alias logo: art
    // The screen it rises in with (TvStage).
    property Item stage: null
    function rise(ms) { return stage ? stage.rise(ms) : 1 }
    function lift(ms) { return stage ? stage.lift(ms) : 0 }
    implicitHeight: words.height

    Column {
        id: words
        width: parent.width
        opacity: art.titleShown
        Text {
            text: title.kicker.toUpperCase()
            visible: text.length > 0
            bottomPadding: 16
            color: Tv.textSoft
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
            opacity: title.rise(0)
            transform: Translate { y: title.lift(0) }
        }
        Text {
            width: parent.width
            text: title.text
            color: Tv.text
            font.family: Tv.display
            // One line, or two smaller ones for a long name.
            readonly property bool twoLines: text.length > 28
            font.pixelSize: twoLines ? 60 : 84
            wrapMode: twoLines ? Text.Wrap : Text.NoWrap
            maximumLineCount: twoLines ? 2 : 1
            lineHeight: twoLines ? 0.94 : 1
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -84 * 0.025
            elide: Text.ElideRight
            opacity: title.rise(60)
            transform: Translate { y: title.lift(60) }
        }
    }
    TitleLogo {
        id: art
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        of: title.of
        mostHeight: Math.max(168, words.height)
        transform: Translate { y: art.travelling ? 0 : title.lift(0) }
    }
}
