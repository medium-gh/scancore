import QtQuick
import Scancore

// One title of the Spotlight: its logo or name, what it is, and its buttons.
Column {
    id: face
    property var title: ({})
    property bool here: true
    property bool desk: false
    readonly property alias found: logo.found

    // ------------------------------------------------ where you are in it
    readonly property string libraryId: title.id || ""
    readonly property var place: {
        App.dependOn(Library.revision)
        return libraryId ? Library.lastProgress(libraryId) : ({})
    }
    readonly property bool saved: { App.dependOn(Library.revision); return libraryId.length > 0 && Library.isSaved(libraryId) }
    readonly property real unit: Number(place.unitNumber) || 0
    readonly property bool begun: !!place.unitKey && !place.completed && (Number(place.percent) || 0) > 0.01
    readonly property bool next: !!place.unitKey && place.completed === true && !title.film && unit > 0
        && !(title.episodes > 0 && unit >= title.episodes)
    readonly property string action: begun ? (title.film || !unit ? qsTr("Continue") : qsTr("Continue episode %1").arg(unit))
        : next ? qsTr("Start episode %1").arg(Anime.episodeAfter(libraryId, Math.floor(unit))) : qsTr("Watch")

    spacing: 0

    Item {
        width: parent.width
        height: Math.max(logo.wanted ? logo.height : 0, logo.titleShown > 0 || !logo.wanted ? name.height : 0)
        TitleLogo {
            id: logo
            of: face.title.logo || null
            here: face.here
            overLight: !Theme.dark
            anchors.bottom: parent.bottom
            mostWidth: Math.min(parent.width, face.desk ? 340 : 270)
            mostHeight: face.desk ? 124 : 108
            area: face.desk ? 23000 : 16000
        }
        Text {
            id: name
            anchors.bottom: parent.bottom
            opacity: logo.titleShown
            width: parent.width
            text: face.title.title || ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round((text.length > 40 ? (face.desk ? 30 : 26) : face.desk ? 40 : 32) * Math.min(1.15, Theme.textScale))
            font.weight: Font.Bold
            font.letterSpacing: -0.6
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 0.96
        }
    }
    Item { width: 1; height: 10 }
    Text {
        width: parent.width
        text: [logo.rest].concat(face.title.facts || []).filter(f => !!f).join(" · ")
        textFormat: Text.PlainText
        color: Theme.mix(Theme.text, Theme.textMuted, 0.36)
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        elide: Text.ElideRight
    }
    Item { width: 1; height: 14 }
    Row {
        spacing: 10
        PlayPill {
            width: face.desk ? implicitWidth : face.width - 62
            iconName: "play-filled"
            text: face.action
            detail: face.begun ? Router.leftOf(Object.assign({ media: "anime" }, face.place)) : ""
            share: face.begun ? Number(face.place.percent) : -1
            onClicked: face.title.play()
        }
        RoundButton {
            diameter: 52
            iconName: !face.libraryId ? "list" : face.saved ? "check" : "bookmark-plus"
            tip: !face.libraryId ? qsTr("Details") : face.saved ? qsTr("In library") : qsTr("Add to library")
            Accessible.name: tip
            onClicked: !face.libraryId ? face.title.open() : face.saved ? Router.unsave(face.title.saves()) : Library.save(face.title.saves())
        }
    }
}
