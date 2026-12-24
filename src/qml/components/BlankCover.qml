import QtQuick
import QtQuick.Shapes
import Scancore

// What stands in for a page with nothing on it: a cover that has no title
// yet, up to something small. One of a few at random each time; a tap makes
// it hop. Still between blinks, so it costs nothing. A page that failed has
// one that things went wrong for (`broken`).
Item {
    id: root
    width: 150
    height: 126

    property bool broken: false
    readonly property var moods: broken ? ["torn", "unplugged", "fallen"] : ["peek", "nap", "look", "headstand", "pair"]
    property string mood: moods[Math.floor(Math.random() * moods.length)]
    readonly property bool lively: visible && !Motion.reduced
    property bool shut: false       // the eyes, mid-blink
    property real glance: 0         // -1 left, 1 right
    property real slip: 0           // the torn half, off its place for a moment
    readonly property bool torn: mood === "torn"
    readonly property bool out: broken && mood !== "unplugged"  // crossed-out eyes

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

    // Crossed out, or shut for a moment.
    component Cross: Item {
        id: cross
        property bool closed: false
        width: 10
        height: 10
        Repeater {
            model: 2
            Rectangle {
                required property int index
                anchors.centerIn: parent
                width: 12
                height: 2.6
                radius: 1.3
                antialiasing: true
                color: Theme.text
                rotation: cross.closed ? 0 : index ? 45 : -45
                Behavior on rotation { NumberAnimation { duration: Motion.ms(70) } }
            }
        }
    }
    // Half of a cover, torn across: `d` is its outline.
    component Half: Shape {
        property alias d: outline.path
        width: 66
        height: 96
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Theme.surface2
            strokeColor: Theme.borderStrong
            strokeWidth: 1.5
            joinStyle: ShapePath.RoundJoin
            PathSvg { id: outline }
        }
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

    // Torn in two: the upper half slips now and then, and is put back.
    Loader {
        active: root.torn
        anchors.fill: parent
        sourceComponent: Item {
            Half {
                x: (root.width - width) / 2 + 3
                y: root.height - height
                d: "M0,50 L9,59 L20,49 L32,60 L43,50 L54,59 L66,48 L66,84 A12,12 0 0 1 54,96 L12,96 A12,12 0 0 1 0,84 Z"
                // What it makes of it.
                Shape {
                    x: 21
                    y: 74
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: Theme.textMuted
                        strokeWidth: 2.5
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        PathSvg { path: "M0,4 Q3,-2 6,2 T12,2 T18,2 T24,0" }
                    }
                }
            }
            Half {
                x: (root.width - width) / 2 - 4 + root.slip
                y: root.height - height - 9
                rotation: -7
                transformOrigin: Item.Left
                d: "M12,0 L54,0 A12,12 0 0 1 66,12 L66,42 L54,53 L43,44 L32,54 L20,43 L9,53 L0,44 L0,12 A12,12 0 0 1 12,0 Z"
                Row {
                    x: 17
                    y: 22
                    spacing: 13
                    Cross { closed: root.shut }
                    Cross { closed: root.shut }
                }
            }
            // The scraps.
            Repeater {
                model: [{ x: 27, y: 112, s: 7, r: 20 }, { x: 116, y: 104, s: 9, r: 50 }, { x: 124, y: 118, s: 5, r: 10 }]
                Rectangle {
                    required property var modelData
                    x: modelData.x
                    y: modelData.y
                    width: modelData.s
                    height: modelData.s
                    radius: 1.5
                    rotation: modelData.r
                    antialiasing: true
                    color: Theme.surface2
                    border.width: 1.2
                    border.color: Theme.borderStrong
                }
            }
        }
    }

    // Pulled out: its cable on the floor, the plug a little further.
    Loader {
        active: root.mood === "unplugged"
        anchors.fill: parent
        sourceComponent: Item {
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: Theme.borderStrong
                    strokeWidth: 3
                    capStyle: ShapePath.RoundCap
                    PathSvg { path: "M80,102 C94,102 92,122 104,122 S112,104 121,107" }
                }
            }
            Item {
                x: 118
                y: 100
                width: 24
                height: 14
                rotation: 14
                Rectangle { x: 0; width: 13; height: 14; radius: 3.5; color: Theme.textMuted; antialiasing: true }
                Rectangle { x: 13; y: 2.5; width: 7; height: 2.6; radius: 1; color: Theme.textMuted; antialiasing: true }
                Rectangle { x: 13; y: 9; width: 7; height: 2.6; radius: 1; color: Theme.textMuted; antialiasing: true }
            }
        }
    }

    Card {
        id: hero
        visible: !root.torn
        // On its side it lies on the floor.
        readonly property real restY: root.height - height - (root.mood === "peek" ? 12 : 0) + (root.mood === "fallen" ? (height - width) / 2 - 4 : 0)
        x: root.mood === "pair" ? root.width - width - 18 : (root.width - width) / 2 + (root.mood === "peek" ? 20 : root.mood === "unplugged" ? -28 : 0)
        y: restY
        rotation: root.mood === "nap" ? 11 : root.mood === "headstand" ? 180 : root.mood === "pair" ? 7 : root.mood === "peek" ? 5 : root.mood === "fallen" ? 83 : root.mood === "unplugged" ? -3 : 0
        transformOrigin: root.mood === "headstand" || root.mood === "fallen" ? Item.Center : Item.Bottom

        Row {
            visible: root.out
            anchors.horizontalCenter: parent.horizontalCenter
            y: 34
            spacing: 12
            Cross { closed: root.shut }
            Cross { closed: root.shut }
        }
        Row {
            id: eyes
            visible: !root.out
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
            readonly property bool round: root.mood === "nap" || root.broken
            width: round ? 6 : 10
            height: round ? 6 : 2.5
            radius: height / 2
            color: round ? "transparent" : Theme.textMuted
            border.width: round ? 1.5 : 0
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

    // What it sees after the fall.
    Repeater {
        model: root.mood === "fallen" ? 3 : 0
        Rectangle {
            required property int index
            x: 92 + [0, 17, 32][index]
            y: 36 + [0, -13, 1][index]
            width: [6, 8, 5][index]
            height: width
            radius: 1.5
            rotation: 45
            antialiasing: true
            color: index === 1 ? Theme.textMuted : Theme.textFaint
        }
    }

    SequentialAnimation {
        id: slipping
        NumberAnimation { target: root; property: "slip"; to: 5; duration: 50 }
        NumberAnimation { target: root; property: "slip"; to: -4; duration: 60 }
        NumberAnimation { target: root; property: "slip"; to: 0; duration: 90 }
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
            if (root.torn) slipping.restart()
            // Down at the plug, and back at you.
            if (root.mood === "unplugged") root.glance = root.glance ? 0 : 1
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
