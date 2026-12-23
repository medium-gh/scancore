import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Along the top of a details page, over what scrolls: back, the title once
// its own has gone under it, and the rest of what the page offers. It has no
// ground until there is something under it to keep clear of.
Item {
    id: bar
    // Under the status bar too (the page's picture runs up there).
    property real inset: 0
    property string title: ""
    // The page's own logo: its picture again, small, in the title's place.
    property TitleLogo logo: null
    property real ground: 0      // 0..1
    property real named: 0       // 0..1
    // Its buttons are on a picture rather than on the page.
    property bool overArt: false
    // Nothing behind them until the ground comes (a wide page's own side).
    property bool plain: false
    // How far below their place in the bar they rest while it is bare.
    property real rests: 0
    property bool offersMore: true
    property real moreShown: 1
    readonly property alias moreButton: moreButton
    signal more(Item anchor)

    readonly property bool small: !!logo && logo.ready
    height: inset + (Theme.compact ? 52 : 60)
    width: parent ? parent.width : 400
    z: 6

    BarGround {
        anchors.fill: parent
        opacity: bar.ground
        visible: opacity > 0
    }
    // (What is under it takes no presses once it is covered.)
    MouseArea { anchors.fill: parent; enabled: bar.ground > 0.5 }

    component Round: AbstractButton {
        id: round
        property string iconName
        property string tip
        width: 44
        height: 44
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: tip
        readonly property color pale: "#ffffff"
        readonly property real bare: bar.overArt ? bar.ground : 1
        background: Rectangle {
            radius: height / 2
            readonly property color disc: bar.plain ? "transparent" : bar.overArt ? Theme.alpha("#0c0c0d", 0.62 * (1 - bar.ground)) : Theme.glass ? "transparent" : Theme.alpha(Theme.surface2, Theme.surface2.a * (1 - bar.ground))
            color: disc
            GlassControl { visible: Theme.glass && !bar.plain && !bar.overArt && bar.ground < 0.5; radius: parent.radius; pressed: round.pressed; hovered: round.hovered }
            Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: round.bare > 0.5 ? Theme.text : round.pale
                opacity: round.pressed ? 0.16 : round.hovered ? 0.08 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
            }
            border.width: round.visualFocus ? 2 : 0
            border.color: round.bare > 0.5 ? Theme.accent : round.pale
        }
        contentItem: Item {
            Icon {
                anchors.centerIn: parent
                name: round.iconName
                size: 20
                color: Theme.mix(round.pale, Theme.text, round.bare)
                scale: round.pressed ? 0.88 : 1
                Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
            }
        }
    }

    Round {
        id: back
        // Retro has its back button in the app bar.
        visible: !Theme.retro
        x: Theme.gutter
        // (Right under a status bar; in the middle of the bar without one.)
        y: bar.inset + (Theme.compact && bar.inset > 20 ? 1 : (parent.height - bar.inset - height) / 2) + bar.rests * (1 - bar.ground)
        iconName: "arrow-left"
        tip: qsTr("Back")
        onClicked: Router.back()
    }
    Item {
        id: name
        x: back.visible ? back.x + back.width + 12 : Theme.gutter
        y: back.visible ? back.y - (height - back.height) / 2 : bar.inset
        width: moreButton.x - x - 10
        height: parent.height - bar.inset
        opacity: bar.named
        visible: opacity > 0
        Item {
            visible: bar.small
            readonly property real shape: bar.logo && bar.logo.height > 0 ? bar.logo.width / bar.logo.height : 3
            height: Math.min(38, width / shape)
            width: Math.min(parent.width, 150, 38 * shape)
            anchors.verticalCenter: parent.verticalCenter
            LogoArt { found: bar.small ? bar.logo.found : ({}); across: parent.width }
        }
        Text {
            visible: !bar.small
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            text: bar.title
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round(17 * Theme.textScale)
            font.weight: Font.DemiBold
        }
    }
    Round {
        id: moreButton
        visible: bar.offersMore && bar.moreShown > 0.01
        enabled: bar.moreShown > 0.5
        opacity: bar.moreShown
        x: parent.width - width - Theme.gutter
        y: back.y
        iconName: "ellipsis"
        tip: qsTr("More")
        onClicked: bar.more(moreButton)
    }
}
