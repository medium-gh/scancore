import QtQuick
import Scancore

// Large page title with trailing controls. A count or a short state goes
// beside the title (note); a line of its own (subtitle) is for what a page
// cannot do without, such as a source's address. On
// phones, or whenever they would leave the title too little room, the
// controls go below the title, which would otherwise be squeezed to nothing
// beside them.
Item {
    id: header
    property string title
    property string subtitle
    property string note
    property bool showBack: false
    // Keep the controls beside the title on phones too (icon buttons).
    property bool keepBeside: false
    default property alias trailing: trailingRow.data

    readonly property real titleX: showBack && !Theme.retro ? Theme.gutter + 34 : Theme.gutter
    readonly property bool stacked: !keepBeside && trailingRow.width > 0
        && (Theme.compact || width - titleX - Theme.gutter - trailingRow.width - 12 < 240)
    width: parent ? parent.width : 800
    implicitHeight: column.implicitHeight + 28 + (stacked ? trailingRow.height + 14 : 0)

    IconButton {
        id: back
        // Retro has its back button in the app bar.
        visible: header.showBack && !Theme.retro
        x: Theme.gutter - 8
        y: 26
        glassOrb: true
        iconName: "arrow-left"
        tip: qsTr("Back")
        onClicked: Router.back()
    }

    Column {
        id: column
        x: header.titleX
        y: 24
        width: parent.width - x - Theme.gutter - (header.stacked ? 0 : trailingRow.width + 12)
        spacing: 4
        // Retro: the app's name small above a big, thin title, as Windows
        // Phone's pages had.
        Text {
            visible: Theme.retro
            text: "SCANCORE"
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
        }
        Item {
            id: titleLine
            width: parent.width
            height: titleText.height
            Text {
                visible: header.note.length > 0
                x: titleText.width + 10
                width: Math.max(0, parent.width - x)
                anchors.baseline: titleText.baseline
                text: header.note
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                elide: Text.ElideRight
            }
        Text {
            id: titleText
            width: Math.min(implicitWidth, parent.width)
            text: header.title
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.retro ? Math.round(Theme.text3xl * 1.55) : Theme.text3xl
            font.weight: Theme.retro ? Font.Light : Font.Bold
            font.letterSpacing: Theme.retro ? -1 : -0.6
            font.capitalization: Theme.retro ? (Retro.upperCase ? Font.MixedCase : Font.AllLowercase) : Font.MixedCase
            elide: Text.ElideRight
        }
        }
        Text {
            visible: text.length > 0
            width: parent.width
            text: header.subtitle
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            elide: Text.ElideRight
        }
    }

    Row {
        id: trailingRow
        x: header.stacked ? Theme.gutter : parent.width - width - Theme.gutter
        // Beside the title: centred on its line.
        y: header.stacked ? column.y + column.height + 14
            : Math.max(8, Math.round(column.y + titleLine.y + (titleLine.height - height) / 2))
        spacing: Theme.glass ? 10 : 8
        // Glass: icon buttons here are glass orbs as tall as the buttons
        // beside them (the drafts' header and filter buttons).
        onChildrenChanged: {
            for (const child of children) {
                if (child.glassOrb === undefined || child.headerOrb) continue
                child.headerOrb = true
                child.glassOrb = true
                // Phones: one look for all of them, large enough to hit.
                if (child.diameter === 34) {
                    child.diameter = Qt.binding(() => Theme.compact ? 40 : Theme.glass ? 38 : 34)
                    child.filled = Qt.binding(() => Theme.compact)
                }
            }
        }
    }
}
