import QtQuick
import Scancore

// The top of a page opened from another one: its name in a line with its
// buttons, as the tabs have it (TabHead). A count or a short state goes
// beside the title (note); a line of its own (subtitle) is for what a page
// cannot do without, such as a source's address. On phones, or whenever they
// would leave the title too little room, wide controls go below the title.
Item {
    id: header
    property string title
    property string subtitle
    property string note
    property bool showBack: false
    // Keep the controls beside the title on phones too (icon buttons).
    property bool keepBeside: false
    default property alias trailing: trailingRow.data

    readonly property bool big: Theme.retro
    readonly property int above: big ? 8 : Theme.compact ? 0 : 20
    readonly property int line: big ? titleText.height + brand.height + 2 : Math.round(48 * Math.max(1, Theme.textScale))
    readonly property real titleX: Theme.gutter + (showBack && !big ? 36 : 0)
    readonly property bool stacked: !keepBeside && trailingRow.width > 0
        && (Theme.compact || width - titleX - Theme.gutter - trailingRow.width - 12 < 240)
    width: parent ? parent.width : 800
    implicitHeight: above + line + (words.visible ? words.height : 0) + (stacked ? trailingRow.height + 10 : 0) + 6

    IconButton {
        // Retro has its back button in the app bar.
        visible: header.showBack && !header.big
        x: Theme.gutter - 10
        y: header.above + (header.line - height) / 2
        diameter: 40
        iconName: "chevron-left"
        iconSize: 26
        iconColor: Theme.text
        tip: qsTr("Back")
        onClicked: Router.back()
    }
    // Retro: the app's name small above a big, thin title, as Windows
    // Phone's pages had.
    Text {
        id: brand
        visible: header.big
        x: Theme.gutter
        y: header.above
        text: "SCANCORE"
        color: Theme.text
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
        font.weight: Font.DemiBold
    }
    Text {
        id: titleText
        x: header.titleX
        y: header.big ? brand.y + brand.height + 2 : header.above + Math.round((header.line - height) / 2)
        width: Math.min(implicitWidth, header.width - x - Theme.gutter - (header.stacked || !trailingRow.width ? 0 : trailingRow.width + 12))
        text: header.title
        color: Theme.text
        font.family: Theme.fontDisplay
        font.pixelSize: header.big ? Math.round(Theme.text3xl * 1.55) : Math.round(28 * Theme.textScale)
        font.weight: header.big ? Font.Light : Font.DemiBold
        font.letterSpacing: header.big ? -1 : -0.3
        font.capitalization: !header.big ? Font.MixedCase : Retro.upperCase ? Font.MixedCase : Font.AllLowercase
        elide: Text.ElideRight
    }
    Text {
        visible: header.note.length > 0 && width > 20
        x: titleText.x + titleText.width + 10
        width: Math.max(0, (header.stacked || !trailingRow.width ? header.width - Theme.gutter : trailingRow.x - 12) - x)
        anchors.baseline: titleText.baseline
        text: header.note
        color: Theme.textFaint
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        elide: Text.ElideRight
    }
    Text {
        id: words
        visible: text.length > 0
        x: header.titleX
        y: header.above + header.line
        width: parent.width - x - Theme.gutter
        text: header.subtitle
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        elide: Text.ElideRight
    }
    Row {
        id: trailingRow
        x: header.stacked ? Theme.gutter : parent.width - width - Theme.gutter
        // Beside the title: centred on its line.
        y: header.stacked ? header.above + header.line + (words.visible ? words.height : 0) + 8
            : Math.round(header.big ? titleText.y + (titleText.height - height) / 2 : header.above + (header.line - height) / 2)
        spacing: 8
        // Icon buttons here are the round ones of the tabs' heads.
        onChildrenChanged: {
            for (const child of children) {
                if (child.glassOrb === undefined || child.headerOrb) continue
                child.headerOrb = true
                child.glassOrb = true
                if (child.diameter === 34) {
                    child.diameter = 44
                    child.filled = true
                }
            }
        }
    }
}
