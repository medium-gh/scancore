import QtQuick
import QtQuick.Effects
import Scancore

// The top of the Shows tab: a few titles in turn, each its own picture
// across the page with its logo, what it is, and the button that plays it.
// Swipe for another, or press its line at the foot; resting the mouse on it
// (or scrolling past) holds it. What is declared inside lies over it: the
// tab's head.
// items: [{key, title, cover, wide, referer, logo (VideoPrefs.logoOf), facts,
// film, id (its library id, "": it can't be kept), saves(), play(), open()}]
Item {
    id: spot
    property var items: []
    property bool loading: false
    // Whether a picture has been there: until then what stands on it is on
    // the page's own colour.
    property bool lit: false
    // The page is in sight.
    property bool here: true
    // The status bar's height, how far the page is scrolled, and its height
    // with that bar.
    property real inset: 0
    property real scrolled: 0
    property real pageHeight: 800
    // It is the first thing on the page (the tab's head lies on it).
    property bool first: true
    property int index: 0
    default property alias over: above.data

    readonly property bool desk: !Theme.compact
    readonly property var current: items.length ? items[Math.min(index, items.length - 1)] : null
    readonly property bool seen: here && visible && scrolled < height - inset - 20
    // The page's own colour is under a phone's clock once this has gone up.
    readonly property real gone: Math.max(0, Math.min(1, (scrolled - (height - inset - 120)) / 60))
    // From one to the next: which way it goes.
    property int way: 1

    width: parent ? parent.width : 800
    implicitHeight: desk ? Math.round(Math.max(300, Math.min(640, pageHeight * 0.565, width * 0.62)))
                         : Math.round(Math.max(380, Math.min(pageHeight * 0.655, width * 1.6)))
    height: implicitHeight

    function show(i, side) {
        const n = items.length
        if (n < 2) return
        const next = (i + n) % n
        way = side || (next === (index + 1) % n ? 1 : -1)
        index = next
        timer.restart()
    }
    onItemsChanged: if (index >= items.length) index = 0
    // Every one's logo and pictures, there before its turn.
    Timer {
        interval: 200
        running: spot.here && spot.items.length > 0
        onTriggered: Shows.keepLogos(spot.items.map(i => i.logo).filter(Boolean))
    }
    property real shown: 0
    NumberAnimation {
        id: timer
        target: spot
        property: "shown"
        from: 0
        to: 1
        duration: 8000
        running: spot.items.length > 1 && spot.seen && !Motion.reduced && Qt.application.active
        paused: running && (hover.hovered || swipe.active)
        onFinished: spot.show(spot.index + 1, 1)
    }
    HoverHandler { id: hover; enabled: !Theme.touch }

    // It follows the finger: a long pull or a quick flick changes it, and a
    // sideways one wins over the page's scrolling even when it drifts.
    property real pull: 0
    NumberAnimation { id: settle; target: spot; property: "pull"; to: 0; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    DragHandler {
        id: swipe
        enabled: spot.items.length > 1
        target: null
        yAxis.enabled: false
        dragThreshold: 12
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        // The last pull while the finger was down, and its speed: Qt has
        // reset translation by the time it is let go.
        property real lastX: 0
        property double lastTime: 0
        property double startTime: 0
        property real speed: 0
        onTranslationChanged: {
            if (!active) return
            settle.stop()
            spot.pull = translation.x
            const now = Date.now()
            if (lastTime > 0) speed = (translation.x - lastX) * 1000 / Math.max(1, now - lastTime)
            lastX = translation.x
            lastTime = now
        }
        onActiveChanged: {
            if (active) { lastX = 0; lastTime = 0; speed = 0; startTime = Date.now(); return }
            const quick = Math.abs(lastX) >= 30 && Date.now() - startTime < 250
            const thrown = quick || (Math.abs(lastX) > 20 && Math.abs(speed) > 500 && (speed < 0) === (lastX < 0))
            if (Math.abs(lastX) >= 60 || thrown) {
                spot.show(spot.index + (lastX < 0 ? 1 : -1), lastX < 0 ? 1 : -1)
                // (The one that goes stays where it was pulled to.)
                spot.pull = 0
            } else settle.restart()
        }
    }
    TapHandler {
        enabled: !!spot.current
        gesturePolicy: TapHandler.DragThreshold
        onTapped: spot.current.open()
    }

    // ------------------------------------------------------- the pictures
    Item {
        id: pictures
        anchors.fill: parent
        clip: true
        // Over a wallpaper there is no page colour to go into: they are
        // faded out themselves.
        layer.enabled: Theme.layered || Theme.glass
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: fades
            // A soft mask (by default MultiEffect cuts a mask to a hard edge).
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
        Rectangle { anchors.fill: parent; color: Theme.surface; opacity: spot.current ? 0 : 0.5 }
        Repeater {
            id: slides
            model: spot.items
            Item {
                id: slide
                required property var modelData
                required property int index
                readonly property bool current: index === spot.index
                // This one and the next; the others as their turn comes.
                readonly property bool near: current || index === (spot.index + 1) % spot.items.length
                property bool wanted: false
                onNearChanged: if (near) wanted = true
                Component.onCompleted: { wanted = near; choose(false) }
                onWantedChanged: choose(false)

                // Its own wide picture, or on a phone its upright one. Which
                // is settled once: one that comes later is for another day.
                readonly property var face: faces.count > index ? faces.itemAt(index) : null
                readonly property var found: face ? face.found : ({})
                property bool chosen: false
                property string picture
                property bool across: false
                onFoundChanged: Qt.callLater(slide.choose, false)
                function choose(late) {
                    if (chosen || !wanted) return
                    if (spot.desk && !late && found.wide === undefined && !found.none && modelData.logo) { patience.start(); return }
                    patience.stop()
                    const wide = found.wide || modelData.wide || "", tall = found.tall || modelData.cover || ""
                    picture = spot.desk ? wide || tall : tall || wide
                    across = picture === wide && wide.length > 0
                    chosen = true
                }
                Timer { id: patience; interval: slide.current ? 700 : 5000; onTriggered: slide.choose(true) }
                Connections {
                    target: spot
                    function onDeskChanged() { slide.chosen = false; slide.choose(true) }
                }

                property real kept: 0
                onCurrentChanged: if (!current) kept = spot.pull
                anchors.fill: parent
                opacity: current ? 1 : 0
                visible: opacity > 0
                z: current ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: Motion.ms(500); easing.type: Easing.InOutQuad } }
                Cover {
                    id: art
                    onReadyChanged: if (ready) spot.lit = true
                    Component.onCompleted: if (ready) spot.lit = true
                    // It goes up slower than the page, and to the side slower
                    // than the finger (a little larger then: no edge shows).
                    readonly property real aside: (slide.current ? spot.pull : slide.kept) * 0.3
                    x: aside
                    y: Math.max(0, Math.min(height, spot.scrolled)) * 0.35
                    width: parent.width
                    height: parent.height
                    scale: 1 + 2 * Math.abs(aside) / Math.max(1, width)
                    radius: 0
                    tint: "transparent"
                    eye: slide.across ? 0.36 : 0.3
                    keepWhileLoading: true
                    referer: VideoPrefs.refererOf(source, slide.modelData.referer || "")
                    source: slide.picture
                    // (A wide one is cut at its sides, an upright one at its
                    // ends: enough of it for the longer way.)
                    decodeWidth: Math.max(width, slide.across ? height * 16 / 9 : height / 1.5)
                }
            }
        }
        // (Over the picture in front, which is over the one before it.)
        Rectangle {
            z: 2
            visible: spot.first && opacity > 0
            opacity: spot.lit ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.normal } }
            width: parent.width
            height: Math.min(parent.height, (spot.desk ? 140 : 80 + Math.max(24, spot.inset)))
            gradient: Gradient {
                GradientStop { position: 0; color: spot.desk ? "#c70c0c0d" : "#9e0c0c0d" }
                GradientStop { position: 1; color: "#000c0c0d" }
            }
        }
        Rectangle {
            z: 2
            visible: !Theme.layered && !Theme.glass
            y: Math.floor(parent.height * (spot.desk ? 0.42 : 0.497))
            width: parent.width
            // (A pixel more than the pictures: no line of them is left.)
            height: parent.height - y + 1
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(Theme.base, 0) }
                GradientStop { position: spot.desk ? 0.65 : 0.612; color: Theme.alpha(Theme.base, spot.desk ? 0.84 : 0.86) }
                GradientStop { position: 1; color: Theme.base }
            }
        }
    }
    Item {
        id: fades
        anchors.fill: parent
        visible: false
        layer.enabled: Theme.layered || Theme.glass
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: "white" }
                GradientStop { position: 0.45; color: "white" }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }

    // ------------------------------------------------------- what they are
    Repeater {
        id: faces
        model: spot.items
        Item {
            id: face
            required property var modelData
            required property int index
            readonly property bool current: index === spot.index
            property bool wanted: false
            readonly property var found: inner.item ? inner.item.found : ({})
            Component.onCompleted: wanted = current || index === (spot.index + 1) % spot.items.length
            Connections {
                target: spot
                function onIndexChanged() { if (face.index === spot.index || face.index === (spot.index + 1) % spot.items.length) face.wanted = true }
            }

            x: Theme.gutter
            width: spot.desk ? Math.min(560, spot.width - 2 * Theme.gutter - marks.width - 24) : spot.width - 2 * Theme.gutter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: spot.desk ? 6 : marks.visible ? marks.height + 10 : 12
            height: inner.item ? inner.item.height : 0
            visible: opacity > 0
            enabled: current
            opacity: 0
            transform: Translate { id: slip; x: (face.current ? spot.pull : face.kept) * 0.8 + face.aside }
            property real aside: 0
            property real kept: 0
            onCurrentChanged: if (!current) kept = spot.pull
            // Come in from the side it is on; the one before is gone at once.
            readonly property bool out: current && inner.status === Loader.Ready
            onOutChanged: {
                leave.stop()
                come.stop()
                if (!out) { leave.start(); return }
                if (Motion.reduced) { aside = 0; opacity = 1; return }
                aside = 14 * spot.way
                come.start()
            }
            ParallelAnimation {
                id: come
                NumberAnimation { target: face; property: "opacity"; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
                NumberAnimation { target: face; property: "aside"; to: 0; duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
            }
            NumberAnimation { id: leave; target: face; property: "opacity"; to: 0; duration: Motion.instant }

            Loader {
                id: inner
                active: face.wanted
                width: parent.width
                sourceComponent: SpotlightFace {
                    title: face.modelData
                    here: spot.seen && face.current
                    desk: spot.desk
                    width: inner.width
                }
            }
        }
    }

    // How many there are, and how far along this one's time is.
    Row {
        id: marks
        visible: spot.items.length > 1
        anchors.right: spot.desk ? parent.right : undefined
        anchors.rightMargin: Theme.gutter
        x: Theme.gutter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: spot.desk ? 6 : 0
        spacing: 6
        Repeater {
            model: spot.items.length
            Item {
                id: mark
                required property int index
                readonly property bool on: index === spot.index
                width: spot.desk ? 44 : 34
                height: 24
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Number %1").arg(index + 1)
                Accessible.onPressAction: spot.show(index)
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    height: 3
                    radius: Math.min(1.5, Theme.pill(height))
                    color: Theme.alpha(Theme.text, press.containsMouse && !mark.on ? 0.5 : 0.3)
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                    Rectangle {
                        visible: mark.on
                        width: timer.running ? parent.width * spot.shown : parent.width
                        height: parent.height
                        radius: parent.radius
                        color: Theme.text
                    }
                }
                MouseArea {
                    id: press
                    anchors.fill: parent
                    anchors.leftMargin: -3
                    anchors.rightMargin: -3
                    hoverEnabled: !Theme.touch
                    cursorShape: Qt.PointingHandCursor
                    onClicked: spot.show(mark.index, mark.index > spot.index ? 1 : -1)
                }
            }
        }
    }

    Item {
        id: above
        width: parent.width
        height: childrenRect.height
        y: spot.desk ? 20 : spot.inset + 8
    }
}
