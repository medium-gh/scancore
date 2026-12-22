import QtQuick
import Scancore

// What stands in for a page with nothing on it: a cover that has no title
// yet, up to something small. One of a few at random each time; a tap makes
// it hop. Plain rectangles, and still between blinks, so it costs nothing.
Item {
    id: root
    width: 150
    height: 126

    readonly property var moods: ["peek", "nap", "look", "headstand", "pair"]
    property string mood: moods[Math.floor(Math.random() * moods.length)]
    readonly property bool lively: visible && !Motion.reduced
    property bool shut: false       // the eyes, mid-blink
    property real glance: 0         // -1 left, 1 right

    component Card: Rectangle {
        width: 66
        height: 96
        radius: Math.min(12, Theme.radiusMd)
        color: Theme.surface2
        border.width: 1.5
        border.color: Theme.borderStrong
        antialiasing: true
    }
    component Eye: Rectangle {
        property bool closed: false
        width: 8
        height: 8
        radius: 4
        color: Theme.text
        transform: Scale { origin.x: 4; origin.y: 4; yScale: closed ? 0.18 : 1; Behavior on yScale { NumberAnimation { duration: Motion.ms(70) } } }
    }

    // The other one: hidden behind (peek), or leaned on (pair).
    Card {
        id: other
        visible: root.mood === "peek" || root.mood === "pair"
        x: root.mood === "pair" ? 18 : (root.width - width) / 2 - 16
        y: root.height - height
        z: root.mood === "peek" ? 1 : 0
        rotation: root.mood === "pair" ? -7 : 0
        transformOrigin: Item.Bottom
        Row {
            visible: root.mood === "pair"
            x: 27
            y: 36
            spacing: 10
            Eye { closed: root.shut }
            Eye { closed: root.shut }
        }
    }

    Card {
        id: hero
        readonly property real restY: root.height - height - (root.mood === "peek" ? 12 : 0)
        x: root.mood === "pair" ? root.width - width - 18 : (root.width - width) / 2 + (root.mood === "peek" ? 20 : 0)
        y: restY
        rotation: root.mood === "nap" ? 11 : root.mood === "headstand" ? 180 : root.mood === "pair" ? 7 : root.mood === "peek" ? 5 : 0
        transformOrigin: root.mood === "headstand" ? Item.Center : Item.Bottom

        Row {
            id: eyes
            x: (parent.width - width) / 2 + (root.mood === "pair" ? -9 : root.mood === "peek" ? 8 : 6 * root.glance)
            y: root.mood === "peek" ? 20 : 36
            spacing: 12
            Behavior on x { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
            Eye { closed: root.shut || root.mood === "nap" }
            Eye { closed: root.shut || root.mood === "nap" }
        }
        // A small mouth, open a little while asleep.
        Rectangle {
            anchors.horizontalCenter: eyes.horizontalCenter
            y: eyes.y + 17
            width: root.mood === "nap" ? 6 : 10
            height: root.mood === "nap" ? 6 : 2.5
            radius: height / 2
            color: root.mood === "nap" ? "transparent" : Theme.textMuted
            border.width: root.mood === "nap" ? 1.5 : 0
            border.color: Theme.textMuted
        }
    }

    Repeater {
        model: root.mood === "nap" ? 2 : 0
        Text {
            required property int index
            x: 114 + 12 * index
            y: 18 - 14 * index
            text: "z"
            color: index ? Theme.textFaint : Theme.textMuted
            font.family: Theme.fontDisplay
            font.pixelSize: 15 + 4 * index
        }
    }

    // A blink now and then, and a look around.
    Timer {
        running: root.lively && root.mood !== "nap"
        repeat: true
        interval: 2600
        onTriggered: {
            interval = 2200 + Math.random() * 3200
            root.shut = true
            open.restart()
            if (root.mood === "look") root.glance = [-1, 0, 1][Math.floor(Math.random() * 3)]
        }
    }
    Timer { id: open; interval: 130; onTriggered: root.shut = false }

    // Up from below as the page opens.
    transform: Translate { id: rise; y: 0 }
    opacity: 0
    Component.onCompleted: arrive.start()
    ParallelAnimation {
        id: arrive
        NumberAnimation { target: root; property: "opacity"; to: 1; duration: Motion.normal }
        NumberAnimation { target: rise; property: "y"; from: Motion.reduced ? 0 : 14; to: 0; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    }
    SequentialAnimation {
        id: hop
        NumberAnimation { target: rise; property: "y"; to: -14; duration: Motion.ms(130); easing.type: Easing.OutQuad }
        NumberAnimation { target: rise; property: "y"; to: 0; duration: Motion.ms(170); easing.type: Easing.InQuad }
    }
    TapHandler { onTapped: { root.shut = true; open.restart(); if (!Motion.reduced) hop.restart() } }
}
