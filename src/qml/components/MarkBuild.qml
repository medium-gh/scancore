import QtQuick
import Scancore

// SCANCORE's mark putting itself together, from the shapes it is made of
// and nothing else: its thin bars shoot in along the middle from both
// sides, and where they meet the S and the C burst out of that line, the
// upper halves up and the lower halves down, and lock.
// Driven by `t` (ms); whole at `length`. The TV's opening and the welcome's.
Item {
    id: build
    property real t: 0
    property color color: Theme.text
    // How far to each side the bars come from (the window's edge).
    property real reach: width * 1.6
    // Screen pixels to one of its own (a TV's canvas is scaled).
    property real density: Screen.devicePixelRatio
    readonly property real length: 940
    readonly property bool whole: t >= length
    height: width * 740 / 1493

    // The mark is drawn 1493 units wide.
    readonly property real unit: width / 1493
    // How far a move that starts at `from` and takes `ms` is: fast, then easing in.
    function way(from, ms) {
        const x = Math.max(0, Math.min(1, (t - from) / ms))
        return x >= 1 ? 1 : 1 - Math.pow(2, -10 * x) * (1 - x)
    }

    component Part: Image {
        property string part
        width: build.width
        height: build.height
        source: App.icon("scancore-mark-" + part, build.color.toString())
        sourceSize: Qt.size(Math.ceil(build.width * build.density), Math.ceil(build.height * build.density))
        smooth: true
    }
    // A bar on its way: its nose is there first, its tail catches up.
    component Bar: Rectangle {
        property real begins
        property real ends
        property bool fromRight: false
        property real start: 0
        readonly property real nose: build.way(start, 300)
        readonly property real tail: build.way(start + 90, 420)
        readonly property real away: fromRight ? build.reach / build.unit : -build.reach / build.unit
        readonly property real x1: begins + away * (1 - (fromRight ? nose : tail))
        readonly property real x2: ends + away * (1 - (fromRight ? tail : nose))
        visible: build.t > start
        x: x1 * build.unit
        width: Math.max(0, x2 - x1) * build.unit
        radius: 5 * build.unit
        color: build.color
        antialiasing: true
    }

    Item {
        anchors.fill: parent
        visible: !build.whole && build.t > 0
        Bar { begins: 9; ends: 177.5; y: 366 * build.unit; height: 27.4 * build.unit }
        Bar { begins: 954.5; ends: 1424; y: 394 * build.unit; height: 36 * build.unit; fromRight: true; start: 30 }
        Bar { begins: 1330.5; ends: 1485; y: 454 * build.unit; height: 32 * build.unit; fromRight: true; start: 110 }
        // The upper halves, out of the line upwards; a little askew until
        // they lock.
        Item {
            x: -build.width
            y: -build.height
            width: build.width * 3
            height: build.height + 374 * build.unit
            clip: true
            Part {
                readonly property real gone: 1 - build.way(230, 640)
                part: "s-top"
                x: build.width - 70 * build.unit * gone
                y: build.height + 372 * build.unit * gone
            }
            Part {
                readonly property real gone: 1 - build.way(300, 640)
                part: "c-top"
                x: build.width - 70 * build.unit * gone
                y: build.height + 372 * build.unit * gone
            }
        }
        // The lower ones, down.
        Item {
            x: -build.width
            y: 393.5 * build.unit
            width: build.width * 3
            height: build.height * 2
            clip: true
            Part {
                readonly property real gone: 1 - build.way(230, 640)
                part: "s-bottom"
                x: build.width + 70 * build.unit * gone
                y: -parent.y - 345 * build.unit * gone
            }
            Part {
                readonly property real gone: 1 - build.way(300, 640)
                part: "c-bottom"
                x: build.width + 70 * build.unit * gone
                y: -parent.y - 345 * build.unit * gone
            }
        }
    }
    // Together: the mark itself.
    Image {
        visible: build.whole
        anchors.fill: parent
        source: App.icon("scancore-mark", build.color.toString())
        sourceSize: Qt.size(Math.ceil(build.width * build.density), Math.ceil(build.height * build.density))
        smooth: true
    }
}
