import QtQuick
import Scancore

// A live picture of a category's choices at the top of its page: the theme
// (colours and the bar), the comic reader (strip or pages) and the player
// (skipping). Empty for other categories.
Item {
    id: root
    property string category: ""
    // The category's colour (the readers and the player).
    property color tint: Theme.accent
    readonly property bool shown: category === "theme" || category === "reading" || category === "anime"
    implicitHeight: shown ? 150 : 0
    visible: shown

    readonly property bool paged: App.settings.readerMode === "paged"
    readonly property bool rtl: App.settings.readerDirection === "rtl"
    readonly property bool autoSkip: App.settings.autoSkip === true

    Rectangle {
        anchors.fill: parent
        radius: Theme.radiusXl + 2
        color: root.category === "anime" ? "#07070a" : root.category === "reading" ? Theme.alpha(Theme.text, 0.04) : Theme.base
        border.width: 1
        border.color: Theme.border
        clip: true
        Behavior on color { ColorAnimation { duration: Motion.normal } }

        // Theme: a page in the chosen colours, with the bar.
        Item {
            visible: root.category === "theme"
            anchors.fill: parent
            anchors.margins: 14
            Column {
                spacing: 8
                Rectangle {
                    width: 150; height: 12; radius: Theme.radiusSm; color: Theme.text
                    Behavior on radius { NumberAnimation { duration: Motion.normal } }
                    Behavior on color { ColorAnimation { duration: Motion.normal } }
                }
                Rectangle {
                    width: 100; height: 8; radius: Theme.radiusSm; color: Theme.textFaint
                    Behavior on radius { NumberAnimation { duration: Motion.normal } }
                }
                Item { width: 1; height: 2 }
                Row {
                    spacing: 6
                    Repeater {
                        model: 3
                        Rectangle {
                            width: 40; height: 56
                            radius: Theme.radiusMd
                            color: Theme.tonalCard
                            border.width: 1
                            border.color: Theme.tonalBorder
                            Behavior on radius { NumberAnimation { duration: Motion.normal } }
                            Behavior on color { ColorAnimation { duration: Motion.normal } }
                            Behavior on border.color { ColorAnimation { duration: Motion.normal } }
                            Rectangle {
                                visible: index === 0
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 5
                                width: 7; height: 7; radius: 3.5
                                color: Theme.ratingGold
                            }
                        }
                    }
                }
            }
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: barRow.width + 10
                height: 36
                radius: Theme.pill(36)
                color: Theme.glass ? Theme.alpha(Theme.surface2, Theme.glassOpacity) : Theme.surface2
                border.width: 1
                border.color: Theme.glass ? Theme.alpha(Theme.text, 0.14 * (0.3 + 0.7 * Theme.glassRim)) : Theme.border
                Behavior on radius { NumberAnimation { duration: Motion.normal } }
                Behavior on color { ColorAnimation { duration: Motion.normal } }
                Row {
                    id: barRow
                    anchors.centerIn: parent
                    spacing: 6
                    Rectangle {
                        width: 44; height: 26
                        radius: Theme.pill(26)
                        color: Theme.guardedAccent(Theme.accent, Theme.surface2)
                        anchors.verticalCenter: parent.verticalCenter
                        Behavior on radius { NumberAnimation { duration: Motion.normal } }
                        Behavior on color { ColorAnimation { duration: Motion.normal } }
                    }
                    Rectangle { width: 8; height: 8; radius: 4; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                    Rectangle { width: 8; height: 8; radius: 4; color: Theme.textFaint; anchors.verticalCenter: parent.verticalCenter }
                }
            }
        }

        // Reading: a strip, or two pages and the way they turn.
        Column {
            visible: root.category === "reading" && !root.paged
            anchors.centerIn: parent
            spacing: 4
            Rectangle { width: 90; height: 46; radius: 6; color: Theme.alpha(root.tint, 0.4) }
            Rectangle { width: 90; height: 26; radius: 6; color: Theme.alpha(root.tint, 0.22) }
            Rectangle { width: 90; height: 40; radius: 6; color: Theme.alpha(root.tint, 0.4) }
        }
        Row {
            visible: root.category === "reading" && root.paged
            anchors.centerIn: parent
            spacing: 6
            layoutDirection: root.rtl ? Qt.RightToLeft : Qt.LeftToRight
            Rectangle { width: 70; height: 104; radius: 6; color: Theme.alpha(root.tint, 0.22) }
            Rectangle { width: 70; height: 104; radius: 6; color: Theme.alpha(root.tint, 0.45) }
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: root.rtl ? "arrow-left" : "arrow-right"
                size: 22
                color: root.tint
            }
        }

        // Shows: a paused episode with the skip button as it will act.
        Item {
            visible: root.category === "anime"
            anchors.fill: parent
            Text {
                x: 14
                y: 14
                text: qsTr("Episode 4 · 1:12")
                color: Qt.rgba(1, 1, 1, 0.7)
                font.family: Theme.fontSans
                font.pixelSize: Theme.textXs + 1
            }
            Rectangle {
                x: 14
                width: parent.width - 28
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 14
                height: 4
                radius: 2
                color: Qt.rgba(1, 1, 1, 0.18)
                Rectangle { width: parent.width * 0.18; height: parent.height; radius: 2; color: root.tint }
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 30
                width: skipText.implicitWidth + 28
                height: 34
                radius: 17
                color: root.autoSkip ? Qt.rgba(1, 1, 1, 0.14) : "#ffffff"
                Behavior on color { ColorAnimation { duration: Motion.normal } }
                Text {
                    id: skipText
                    anchors.centerIn: parent
                    text: root.autoSkip ? qsTr("Skipping intro…") : qsTr("Skip intro")
                    color: root.autoSkip ? "#ffffff" : "#0c0c0d"
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    font.weight: Font.DemiBold
                }
            }
        }
    }
}
