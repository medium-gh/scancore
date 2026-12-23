import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The About tab of a details page: what it says of the title, in short, what
// else belongs to it, and more of the kind under that, or beside it where
// there is room.
Item {
    id: about
    property var series: ({})
    // The whole description (a page whose top has it leaves it out).
    property bool summary: true
    property var facts: []
    property var rows: []
    property bool genreLinks: false
    default property alias more: rest.data
    signal genreClicked(string genre)

    readonly property bool wide: width >= 880 && rest.height > 40
    readonly property real half: Math.floor((width - 2 * Theme.gutter - 32) / 2)
    width: parent ? parent.width : 400
    implicitHeight: said.y + (wide ? Math.max(said.height, rest.height) : said.height + (rest.height > 0 ? 24 + rest.height : 0)) + 12

    Column {
        id: said
        x: Theme.gutter
        y: 18
        width: about.wide ? about.half : Math.min(about.width - 2 * x, 640)
        spacing: 20
        SummaryText {
            visible: about.summary && raw.length > 0
            width: parent.width
            series: about.series
            lines: 14
            leading: 23
            font.pixelSize: Math.round(15 * Theme.textScale)
            color: Theme.mix(Theme.text, Theme.textMuted, 0.36)
        }
        FactGrid { width: parent.width; facts: about.facts }
        Flow {
            visible: (about.series.genres || []).length > 0
            width: parent.width
            spacing: 8
            Repeater {
                model: (about.series.genres || []).slice(0, 14)
                AbstractButton {
                    id: genre
                    required property var modelData
                    implicitHeight: Math.round(32 * Math.max(1, Theme.textScale))
                    implicitWidth: word.implicitWidth + 26
                    hoverEnabled: about.genreLinks
                    focusPolicy: about.genreLinks ? Qt.TabFocus : Qt.NoFocus
                    Accessible.name: String(modelData)
                    onClicked: if (about.genreLinks) about.genreClicked(String(modelData))
                    background: Rectangle {
                        radius: Theme.pill(height)
                        color: Theme.glass ? "transparent" : genre.hovered || (genre.pressed && about.genreLinks) ? Theme.surface3 : Theme.surface2
                        scale: genre.pressed && about.genreLinks ? 0.95 : 1
                        border.width: genre.visualFocus ? 2 : 0
                        border.color: Theme.accent
                        GlassControl { visible: Theme.glass; radius: parent.radius; pressed: genre.pressed && about.genreLinks; hovered: genre.hovered }
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                    }
                    contentItem: Item {
                        Text {
                            id: word
                            anchors.centerIn: parent
                            text: String(genre.modelData)
                            color: Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                }
            }
        }
        DetailsRows {
            visible: present.length > 0
            width: parent.width
            height: implicitHeight
            rows: about.rows
        }
    }
    Column {
        id: rest
        // (Its shelves run from edge to edge, with the gutters inside them.)
        x: about.wide ? about.half + 32 : 0
        y: about.wide ? said.y : said.y + said.height + (height > 0 ? 24 : 0)
        width: parent.width - x
        spacing: 24
    }
}
