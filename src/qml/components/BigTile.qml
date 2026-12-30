import QtQuick
import Scancore

// What was read or watched last, as the one large thing of a page: a show's
// own wide picture, or a comic's or novel's cover at the side of a soft copy
// of itself. Its logo or name, where you are in it, and the button that goes
// on. On a phone all of it goes on; with a mouse the picture is the way to
// its page.
TitleButton {
    id: stage
    // A computer's: the button says what it does, with its page's beside it.
    property bool desk: false
    signal goOn()

    readonly property bool show: item.media === "anime"
    readonly property real unit: Number(item.unitNumber)
    // A finished episode: the next one is what goes on.
    readonly property bool upNext: show && item.completed === true && unit > 0 && !VideoPrefs.isFilm(item)
    readonly property real part: upNext ? 0 : item.completed ? 1 : Number(item.percent) || 0
    readonly property string rest: upNext ? "" : Router.leftOf(item)
    readonly property string unitName: upNext ? qsTr("Episode %1").arg(Anime.episodeAfter(String(item.id || ""), Math.floor(unit))) : Router.unitShort(item)
    readonly property string unitText: {
        if (upNext) return ""
        const text = Router.unitDetail(item)
        return text.toLowerCase().startsWith(unitName.toLowerCase()) ? text.slice(unitName.length).replace(/^[\s:·\-–—|.]+/, "") : text
    }
    // How much larger than it was drawn.
    readonly property real by: Math.max(0.85, Math.min(1.3, height / (desk ? 384 : 236)))

    // Its colours are the picture's in every theme.
    readonly property color ground: "#151517"
    readonly property color dark: "#0c0c0d"
    readonly property color ink: "#f2f2f3"
    readonly property color soft: "#d6d6da"

    // ------------------------------------------------ which picture
    // A show's own (Shows.logo knows it with its logo), else AniList's
    // banner, else its cover at the side. Chosen once, soon: a picture that
    // comes later is for the next visit.
    property string wide
    property string chosenFor
    readonly property string subject: String(item.id || item.title || "")
    readonly property bool choosing: chosenFor !== subject
    readonly property bool pictured: !choosing && wide.length > 0 && !wideArt.failed
    // (Later: what hangs on the title has its new value then.)
    onSubjectChanged: Qt.callLater(choose, false)
    function choose(late) {
        if (chosenFor === subject) return
        const found = logo.found
        if (show && found.wide === undefined && !found.none && !late) { patience.restart(); return }
        patience.stop()
        wide = !show ? "" : found.wide || item.extra?.banner || ""
        chosenFor = subject
    }
    Timer { id: patience; interval: 700; onTriggered: stage.choose(true) }

    radius: desk ? Math.round(22 * Theme.roundness) : Theme.radiusXl
    picture: pictured ? null : side
    Accessible.name: qsTr("Continue") + ": " + [item.title, unitName, rest].filter(Boolean).join(", ")
    onOpened: if (!desk) goOn()

    // With a mouse it comes up as the page does.
    opacity: 0
    transform: Translate { id: rise; y: 14 }
    Component.onCompleted: {
        choose(false)
        if (Theme.touch || Motion.reduced) { opacity = 1; rise.y = 0 } else reveal.start()
    }
    ParallelAnimation {
        id: reveal
        NumberAnimation { target: stage; property: "opacity"; to: 1; duration: Motion.slow; easing.type: Easing.OutCubic }
        NumberAnimation { target: rise; property: "y"; to: 0; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    }
    scale: Motion.pulseScale(pressed && !desk, 0.985)
    Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }

    background: Rectangle { radius: stage.radius; color: stage.ground }
    contentItem: Item {
        id: face
        // The cover's colours, until the picture is there and beside a cover.
        Cover {
            anchors.fill: parent
            soft: true
            radius: stage.radius
            source: stage.item.cover || ""
            referer: stage.referer
            opacity: 0.42
            visible: !wideArt.painted
        }
        Cover {
            id: side
            visible: !stage.pictured && !stage.choosing
            anchors.right: parent.right
            width: Math.round(Math.min(parent.width * 0.463, parent.height * 0.8))
            height: parent.height
            radius: stage.radius
            square: Qt.vector4d(1, 0, 0, 1)
            opacity: ready ? 1 : 0
            eye: 0.12
            melt: 0.56
            source: visible ? stage.item.cover || "" : ""
            referer: stage.referer
            tint: "transparent"
        }
        Cover {
            id: wideArt
            anchors.fill: parent
            visible: stage.pictured
            radius: stage.radius
            eye: 0.3
            zoom: stage.desk && stage.hovered ? 1.03 : 1
            Behavior on zoom { NumberAnimation { duration: Motion.hero; easing.type: Easing.OutCubic } }
            // (A banner is much wider than this: enough of it for the height.)
            decodeWidth: Math.max(width, height * (stage.wide === logo.found.wide ? 16 / 9 : 4.75))
            source: stage.wide
            keepWhileLoading: true
            tint: "transparent"
        }
        Rectangle {
            anchors.fill: parent
            radius: stage.radius
            gradient: Gradient {
                GradientStop { position: stage.pictured ? 0.3 : 0.4; color: Theme.alpha(stage.dark, 0) }
                GradientStop { position: 1; color: Theme.alpha(stage.dark, stage.pictured ? 0.88 : 0.66) }
            }
        }

        // ------------------------------------------------ its name
        Item {
            id: words
            x: stage.desk ? 24 : 16
            width: (stage.pictured ? go.x - 12 : side.x + side.width * 0.16) - x
            anchors.bottom: parent.bottom
            anchors.bottomMargin: stage.desk ? 22 : 15
            height: line.height
            Row {
                id: line
                width: parent.width
                spacing: 8
                Text {
                    id: unitText
                    width: Math.min(implicitWidth, line.width)
                    text: [logo.rest, stage.unitName, stage.desk ? "" : stage.rest].filter(Boolean).join(" · ")
                    textFormat: Text.PlainText
                    color: stage.desk ? stage.ink : stage.soft
                    font.family: Theme.fontSans
                    font.pixelSize: stage.desk ? Math.round(15 * Theme.textScale) : Theme.textMd
                    font.weight: stage.desk ? Font.DemiBold : Font.Normal
                    elide: Text.ElideRight
                }
                Text {
                    visible: stage.desk && text.length > 0 && width > 40
                    width: Math.min(implicitWidth, Math.max(0, line.width - unitText.width - line.spacing))
                    text: stage.unitText
                    textFormat: Text.PlainText
                    color: stage.soft
                    font.family: Theme.fontSans
                    font.pixelSize: Math.round(15 * Theme.textScale)
                    elide: Text.ElideRight
                }
            }
            TitleLogo {
                id: logo
                of: stage.show ? VideoPrefs.logoOf(stage.item) : null
                mostWidth: Math.min(words.width, (stage.desk ? 340 : 210) * stage.by)
                mostHeight: (stage.desk ? 84 : 62) * stage.by
                area: (stage.desk ? 18300 : 9800) * stage.by * stage.by
                anchors.bottom: line.top
                anchors.bottomMargin: stage.desk ? 10 : 8
                onFoundChanged: Qt.callLater(stage.choose, false)
            }
            Text {
                width: parent.width
                anchors.bottom: line.top
                anchors.bottomMargin: 7
                visible: opacity > 0
                opacity: stage.show ? logo.titleShown : 1
                text: stage.item.title || ""
                textFormat: Text.PlainText
                color: stage.ink
                font.family: Theme.fontDisplay
                font.pixelSize: Math.round((stage.desk ? 34 : 24) * stage.by * Theme.textScale)
                font.weight: Font.DemiBold
                font.letterSpacing: -0.3
                wrapMode: Text.Wrap
                maximumLineCount: stage.pictured ? 2 : 3
                elide: Text.ElideRight
            }
        }

        // ------------------------------------------------ the way on
        Item {
            id: go
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: stage.desk ? 24 : 12
            anchors.bottomMargin: stage.desk ? 22 : 12
            width: stage.desk ? deskGo.width : 64
            height: stage.desk ? deskGo.height : 64
            Loader {
                active: !stage.desk
                anchors.fill: parent
                sourceComponent: Item {
                    ProgressRing {
                        anchors.fill: parent
                        visible: !Theme.retro
                        value: stage.part
                        lit: stage.ink
                    }
                    Rectangle {
                        anchors.centerIn: parent
                        width: 52
                        height: 52
                        radius: Theme.pill(height)
                        color: stage.ink
                        scale: Motion.pulseScale(stage.pressed, 0.92)
                        Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutBack } }
                        Icon {
                            anchors.centerIn: parent
                            name: stage.show ? "play-filled" : stage.item.media === "novel" ? "book-text" : "book-open"
                            size: 21
                            color: stage.dark
                        }
                    }
                }
            }
            Row {
                id: deskGo
                visible: stage.desk
                spacing: 10
                PlayPill {
                    text: qsTr("Continue")
                    detail: stage.rest
                    share: stage.part > 0.01 && stage.part < 1 ? stage.part : -1
                    iconName: stage.show ? "play-filled" : stage.item.media === "novel" ? "book-text" : "book-open"
                    onClicked: stage.goOn()
                }
                IconButton {
                    diameter: 52
                    iconSize: 20
                    iconName: "list"
                    iconColor: stage.ink
                    tip: stage.show ? qsTr("Episodes") : qsTr("Chapters")
                    background: Rectangle {
                        radius: Theme.pill(height)
                        color: parent.hovered ? "#3a3a40" : "#eb26262a"
                        border.width: parent.visualFocus ? 2 : 0
                        border.color: stage.ink
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                    }
                    onClicked: Router.openSeries(stage.item, stage.picture)
                }
            }
        }
    }
}
