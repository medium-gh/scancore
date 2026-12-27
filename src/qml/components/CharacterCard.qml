import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import Scancore

// Somebody's favourite characters as a row of slim portraits. One stands
// open, with what it is from and, in a speech bubble, what the reader says
// of it (under the row where it is narrow). A press on another opens that
// one, a press on the open one its page.
Item {
    id: card
    // [{title, from, cover, link, note, born ("07-07")}], the best liked first.
    property var people: []
    property bool wide: width >= 560
    property int at: 0
    onPeopleChanged: at = 0
    // Only a press makes the widths glide, not a window changing its size.
    property bool turning: false
    function show(index) {
        turning = true
        at = index
        turned.restart()
        if (!wide && !Motion.reduced) say.restart()
    }
    Timer { id: turned; interval: Motion.hero + 50; onTriggered: card.turning = false }
    readonly property var one: people[at] || ({})
    readonly property real gap: wide ? 7 : 6
    readonly property real grow: Math.max(1, Theme.textScale)
    readonly property real tall: Math.round((wide ? 176 : 150) * (wide ? grow : 1))
    readonly property real face: Math.round(tall / 1.5)
    readonly property real openWide: Math.min(width, wide ? Math.round(face + 224 * grow) : face)
    // As many beside the open one as leave each wide enough to know it.
    readonly property int slots: Math.max(0, Math.min(people.length - 1, Math.floor((width - openWide) / ((wide ? 38 : 30) + gap))))
    readonly property real slim: slots > 0 ? Math.min(face, (width - openWide - slots * gap) / slots) : 0
    // Some are not to be seen here.
    readonly property bool more: people.length > slots + 1
    readonly property string birthday: {
        const day = /^(\d\d)-(\d\d)$/.exec(one.born || "")
        // (Of this year, or its year would be said.)
        return day ? qsTr("Birthday: %1").arg(Router.dayText(new Date(new Date().getFullYear(), Number(day[1]) - 1, Number(day[2]), 12))) : ""
    }
    implicitHeight: tall + (wide ? 0 : under.height + 12)
    height: implicitHeight

    component Said: Item {
        id: said
        property string text: ""
        property color paper: "white"
        property color ink: "#111111"
        // Where it comes from: a point at its left, or `from` along its top.
        property real from: -1
        visible: text.length > 0
        implicitHeight: words.implicitHeight + 20
        transformOrigin: Item.Left
        Shape {
            preferredRendererType: Shape.CurveRenderer
            x: said.from < 0 ? -11 : Math.max(8, Math.min(said.width - 30, said.from - 10))
            y: said.from < 0 ? said.height - 27 : -11
            width: 22
            height: 18
            ShapePath {
                strokeWidth: -1
                fillColor: said.paper
                PathSvg { path: said.from < 0 ? "M22 0 C16 9 9 14 0 16 C9 19 17 18 22 14 Z" : "M0 14 C5 9 7 5 8 0 C13 5 17 10 21 14 Z" }
            }
        }
        Rectangle {
            anchors.fill: parent
            radius: Math.min(height / 2, Math.round(18 * Math.max(0.5, Theme.roundness)))
            color: said.paper
        }
        Text {
            id: words
            x: 14
            y: 10
            width: parent.width - 28
            text: said.text
            textFormat: Text.PlainText
            color: said.ink
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
            font.weight: Font.Medium
            lineHeight: 1.15
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }
    }

    Row {
        spacing: card.gap
        Repeater {
            model: Math.min(card.people.length, card.slots + 1)
            AbstractButton {
                id: slice
                required property int index
                // (The open one is always among them.)
                readonly property var who: card.people[index] || ({})
                readonly property bool on: index === card.at
                width: on ? card.openWide : card.slim
                height: card.tall
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.TabFocus
                Accessible.name: on ? [who.title, who.from, who.note].filter(Boolean).join(", ") : who.title || ""
                onClicked: {
                    if (!on) card.show(index)
                    else if (who.link) App.openUrl(who.link)
                }
                // The one that opens takes just what the other gives.
                Behavior on width { enabled: card.turning; NumberAnimation { duration: Motion.hero; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring } }

                transform: Translate { id: lift }
                SequentialAnimation {
                    running: !Motion.reduced
                    PropertyAction { target: slice; property: "opacity"; value: 0 }
                    PropertyAction { target: lift; property: "y"; value: 22 }
                    PauseAnimation { duration: Motion.stagger(slice.index) }
                    ParallelAnimation {
                        NumberAnimation { target: slice; property: "opacity"; to: 1; duration: Motion.normal }
                        NumberAnimation { target: lift; property: "y"; to: 0; duration: Motion.hero; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                    }
                }
                background: null
                contentItem: Item {
                    // The ground of the open one is its picture's colours.
                    Cover {
                        anchors.fill: parent
                        visible: card.wide && slice.on
                        soft: true
                        source: visible ? slice.who.cover || "" : ""
                        radius: picture.radius
                        Rectangle {
                            anchors.fill: parent
                            radius: picture.radius
                            color: slice.who.cover ? "#8c000000" : "#3a3a42"
                        }
                    }
                    Cover {
                        id: picture
                        width: Math.min(parent.width, card.face)
                        height: parent.height
                        // One picture for both of its widths.
                        decodeWidth: card.face
                        radius: Math.round(14 * Theme.roundness)
                        square: card.wide && slice.on ? Qt.vector4d(0, 1, 1, 0) : Qt.vector4d(0, 0, 0, 0)
                        source: slice.who.cover || ""
                        title: slice.on ? slice.who.title || "" : ""
                        titleSize: 11
                        titleMargin: 8
                        zoom: slice.pressed ? 1.08 : slice.hovered && !slice.on ? 1.05 : 1
                        Behavior on zoom { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
                    }
                    Rectangle {
                        anchors.fill: picture
                        radius: picture.radius
                        color: "black"
                        opacity: slice.on || slice.hovered ? 0 : 0.18
                        Behavior on opacity { NumberAnimation { duration: Motion.normal } }
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: slice.visualFocus
                        radius: picture.radius
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.accent
                    }
                    Loader {
                        x: card.face
                        width: Math.max(0, parent.width - x)
                        height: parent.height
                        clip: width < card.openWide - card.face - 1
                        active: card.wide && slice.on
                        sourceComponent: Item {
                            id: beside
                            // (Laid out for its full width from the start.)
                            readonly property real room: card.openWide - card.face - 32
                            Column {
                                id: naming
                                x: 16
                                y: 14
                                width: beside.room
                                spacing: 2
                                Text {
                                    width: parent.width
                                    text: slice.who.title || ""
                                    textFormat: Text.PlainText
                                    color: "white"
                                    font.family: Theme.fontDisplay
                                    font.pixelSize: Theme.textLg
                                    font.weight: Font.DemiBold
                                    elide: Text.ElideRight
                                }
                                Text {
                                    visible: text.length > 0
                                    width: parent.width
                                    text: slice.who.from || ""
                                    textFormat: Text.PlainText
                                    color: "#c4ffffff"
                                    font.family: Theme.fontSans
                                    font.pixelSize: Theme.textSm
                                    elide: Text.ElideRight
                                }
                            }
                            Said {
                                id: line
                                x: 16
                                y: naming.y + naming.height + 10
                                width: beside.room
                                text: slice.who.note || ""
                            }
                            Text {
                                x: 16
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 12
                                width: beside.room
                                visible: text.length > 0 && (!line.visible || y > line.y + line.height + 2)
                                text: card.birthday
                                color: "#b0ffffff"
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                elide: Text.ElideRight
                            }
                            ParallelAnimation {
                                running: !Motion.reduced
                                NumberAnimation { target: naming; property: "opacity"; from: 0; to: 1; duration: Motion.slow }
                                NumberAnimation { target: naming; property: "x"; from: 30; to: 16; duration: Motion.slow; easing.type: Easing.OutCubic }
                                SequentialAnimation {
                                    PropertyAction { target: line; property: "scale"; value: 0 }
                                    PauseAnimation { duration: Motion.fast }
                                    NumberAnimation { target: line; property: "scale"; from: 0.2; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    Item {
        id: under
        visible: !card.wide
        y: card.tall + 12
        width: card.width
        height: bubble.visible ? tag.y + tag.height : tag.height
        Behavior on height { NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        Said {
            id: bubble
            width: parent.width
            paper: Theme.text
            // (Not `bg`: Glass has none of its own.)
            ink: Theme.base
            // The middle of the open one.
            from: card.at * (card.slim + card.gap) + card.face / 2
            text: card.wide ? "" : card.one.note || ""
            transformOrigin: Item.Top
        }
        Column {
            id: tag
            y: bubble.visible ? bubble.height + 10 : 0
            width: parent.width
            spacing: 1
            Text {
                width: parent.width
                text: card.one.title || ""
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.fontDisplay
                font.pixelSize: Theme.textLg
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Text {
                visible: text.length > 0
                width: parent.width
                text: [card.one.from, card.birthday].filter(Boolean).join(" · ")
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
                elide: Text.ElideRight
            }
        }
        ParallelAnimation {
            id: say
            NumberAnimation { target: bubble; property: "scale"; from: 0.6; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
            NumberAnimation { target: under; property: "opacity"; from: 0; to: 1; duration: Motion.normal }
        }
    }
}
