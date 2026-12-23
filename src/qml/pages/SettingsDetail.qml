import QtQuick
import QtQuick.Controls.Basic
import Scancore

// One Settings category on its own page (phones): its heading, a live
// preview for the theme, the readers and the player, and chips for its
// sections that follow the scroll.
Item {
    id: page
    property var section: ({})
    property color tint: Theme.textMuted
    // A section to land on (a search result's).
    property string focusGroup: ""
    readonly property Flickable scroller: flick

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 120

        Column {
            id: column
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(720 + 2 * Theme.gutter, parent.width)
            spacing: 0

            Item { width: 1; height: Theme.compact ? 12 : 24 }

            IconButton {
                x: Theme.gutter
                visible: !Theme.retro
                diameter: 44
                filled: true
                iconName: "chevron-left"
                tip: qsTr("Back")
                Accessible.name: tip
                onClicked: Router.back()
            }

            Row {
                x: Theme.gutter
                width: column.width - 2 * Theme.gutter
                topPadding: 16
                bottomPadding: 14
                spacing: 14
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 48
                    height: 48
                    radius: 15
                    color: Theme.alpha(page.tint, 0.14)
                    Icon { anchors.centerIn: parent; name: page.section.icon || ""; size: 24; color: page.tint }
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 62
                    spacing: 2
                    Text {
                        width: parent.width
                        text: page.section.title || ""
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.text2xl + 2
                        font.weight: Font.DemiBold
                        font.letterSpacing: -0.4
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: page.section.subtitle || ""
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        elide: Text.ElideRight
                    }
                }
            }

            SettingsPreview {
                x: Theme.gutter
                width: column.width - 2 * Theme.gutter
                category: page.section.key || ""
                tint: page.tint
            }

            // Where the chips sit before they stick to the top.
            Item {
                id: chipSlot
                width: column.width
                height: chips.implicitHeight
            }

            Loader {
                id: pane
                x: Theme.gutter
                width: column.width - 2 * Theme.gutter
                // Built in between the frames: made at once, it held up the
                // tile that grows into this page.
                asynchronous: true
                opacity: status === Loader.Ready ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                Component.onCompleted: setSource(Qt.resolvedUrl("../settings/" + page.section.file), { showHeader: false, tint: page.tint })
                onLoaded: if (page.focusGroup) landing.start()
            }
        }
    }

    Timer {
        id: landing
        interval: 260
        onTriggered: chips.show(page.focusGroup)
    }

    SettingsChips {
        id: chips
        x: column.x
        width: column.width
        height: implicitHeight
        y: Math.max(0, chipSlot.y - flick.contentY)
        inset: Theme.gutter
        pane: pane.item
        flick: flick
    }
}
