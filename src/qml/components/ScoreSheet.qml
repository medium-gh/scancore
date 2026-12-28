import QtQuick
import Scancore

// The reader's own score of a title; its trackers are told too.
SheetDialog {
    id: sheet
    property string seriesId
    // Asked at its end (a reader): it may go to the finished ones too.
    property var ended: null
    readonly property int score: { App.dependOn(Library.revision); return seriesId ? Number(Library.seriesSettings(seriesId).score) || 0 : 0 }
    heading: qsTr("Your score")
    panelWidth: 440

    ScoreRow {
        width: parent.width
        height: 44
        score: sheet.score
        onPicked: (score) => {
            if (sheet.ended) Router.scored(sheet.ended, score)
            else Trackers.rate(sheet.seriesId, score)
            sheet.close()
        }
    }
    ScButton {
        visible: sheet.score > 0
        text: qsTr("Remove")
        onClicked: { Trackers.rate(sheet.seriesId, 0); sheet.close() }
    }
}
