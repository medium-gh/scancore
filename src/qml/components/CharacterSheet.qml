import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One character: their picture, what they are from, what is said of them,
// and the way onto the reader's own profile.
SheetDialog {
    id: sheet
    // {title, cover, from, role, born ("07-07"), note, link}
    property var one: ({})
    property var task: null
    readonly property bool on: Social.starred(one)
    readonly property string about: task && task.ok ? String(task.result || "") : ""
    readonly property string birthday: Router.birthdayText(one.born)
    panelWidth: 500
    heading: one.title || ""

    function show(who, from) {
        one = Object.assign({}, who, { from: who.from || from || "" })
        task = one.link ? Comics.characterAbout(one.link) : null
        Social.needStars()
        open()
    }

    Row {
        width: parent.width
        spacing: 18
        Cover {
            id: picture
            width: Theme.compact ? 124 : 148
            height: Math.round(width * 1.5)
            radius: Math.round(14 * Theme.roundness)
            source: sheet.one.cover || ""
            title: sheet.one.title || ""
        }
        Column {
            width: parent.width - picture.width - parent.spacing
            spacing: 10
            Column {
                width: parent.width
                spacing: 3
                Repeater {
                    model: [sheet.one.from || "", sheet.one.role === "main" ? qsTranslate("CharacterShelf", "Main") : sheet.one.role === "supporting" ? qsTranslate("CharacterShelf", "Supporting") : "", sheet.birthday].filter(Boolean)
                    Text {
                        required property string modelData
                        required property int index
                        width: parent.width
                        text: modelData
                        textFormat: Text.PlainText
                        color: index === 0 && sheet.one.from ? Theme.text : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: index === 0 && sheet.one.from ? Theme.textMd : Theme.textSm
                        font.weight: index === 0 && sheet.one.from ? Font.DemiBold : Font.Normal
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                }
            }
            Rectangle {
                visible: said.text.length > 0
                width: Math.min(parent.width, said.implicitWidth + 28)
                height: said.height + 20
                radius: Math.min(height / 2, Math.round(18 * Math.max(0.5, Theme.roundness)))
                color: Theme.surface2
                Text {
                    id: said
                    x: 14
                    y: 10
                    width: Math.min(implicitWidth, picture.parent.width - picture.width - 46)
                    text: sheet.one.note || ""
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    wrapMode: Text.Wrap
                }
            }
        }
    }
    SummaryText {
        visible: sheet.about.length > 0
        width: parent.width
        series: ({ description: sheet.about })
        lines: 6
    }
    actions: ScButton {
        // (Nothing to add to on a site that knows no characters.)
        visible: !Social.signedIn || Social.stars !== null
        variant: sheet.on ? "secondary" : "primary"
        iconName: sheet.on ? "x" : "heart"
        text: sheet.on ? qsTranslate("CharacterShelf", "Remove from profile") : qsTranslate("CharacterShelf", "Add to profile")
        onClicked: {
            sheet.close()
            if (Social.signedIn) Social.star(sheet.one, sheet.one.from)
            else Router.openSettings("account")
        }
    }
}
