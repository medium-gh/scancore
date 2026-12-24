import QtQuick
import Scancore

// A shelf of covers standing in front of each other, the middle one in
// front: the reader's own picks first, then what is popular.
Item {
    id: deck
    property WelcomeCoverSource covers
    property var own: []            // cover addresses
    // They come out from behind the middle one.
    property bool open: true
    readonly property int count: width / height > 1.7 ? 7 : 5
    readonly property real tall: Math.min(height, width / (count > 5 ? 2.35 : 1.95))
    readonly property real cover: tall / 1.45

    Repeater {
        model: deck.count
        Item {
            id: place
            required property int index
            // From the front: 0, then one to each side in turn.
            readonly property int back: Math.ceil(index / 2)
            readonly property int side: index % 2 ? -1 : 1
            readonly property real share: Math.pow(0.84, back)
            // How far its middle is from the deck's.
            readonly property real off: { let x = 0; for (let i = 1; i <= back; ++i) x += deck.cover * 0.62 * Math.pow(0.84, i - 1); return x * side }
            property real out: deck.open ? 1 : 0
            Behavior on out { enabled: !Motion.reduced; NumberAnimation { duration: 620; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }
            width: deck.cover * share
            height: deck.tall * share
            x: (deck.width - width) / 2 + off * out
            y: (deck.height - height) / 2
            z: -back
            // The page shows between two covers as a line.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -4
                radius: Theme.retro ? 0 : 18
                color: Theme.base
            }
            WelcomeArt {
                anchors.fill: parent
                corner: Theme.retro ? 0 : 14
                seed: 11 + place.index
                source: deck.own[place.index] || (deck.covers ? deck.covers.pick(11 + place.index) : "")
            }
            Rectangle {
                anchors.fill: parent
                radius: Theme.retro ? 0 : 14
                color: Theme.alpha(Theme.base, 0.24 * place.back)
            }
        }
    }
}
