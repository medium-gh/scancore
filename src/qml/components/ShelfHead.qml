import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The heading of a row: its name, or the names of the rows that take turns
// in its place (`run`: {keys, words}), and the way to all of it.
Item {
    id: head
    property string title
    // Faint, after the name.
    property string note
    property var run: null
    property string runKey
    // What the arrow at the end leads to; "" for none.
    property string more
    // Something else to do with the row, in its own quiet word ("Clear").
    property string quiet
    property bool refreshable: false
    property bool refreshing: false
    // Said of the refresh button, which then always shows ("Other picks").
    property string refreshTip: ""
    property string refreshIcon: "refresh-cw"
    // (keyed: from the keyboard, which goes on in the heading that comes.)
    signal picked(string key, real scroll, bool keyed)
    signal action()
    signal quietAction()
    signal refresh()

    readonly property bool worded: !!run && run.words.length > 1
    // The word lit: the row's own, once it has taken over from the last.
    property string lit: runKey
    width: parent ? parent.width : 800
    implicitHeight: Math.round(44 * Math.max(1, Theme.textScale))
    height: implicitHeight

    // It takes the place of `before`: the light goes from one word to the
    // other, where the words had been scrolled to.
    property bool still: false
    function arrive(before, scroll, keyed) {
        still = true
        lit = before
        still = false
        words.contentX = Math.max(0, Math.min(scroll, words.contentWidth - words.width))
        Qt.callLater(() => {
            if (!head) return
            head.lit = Qt.binding(() => head.runKey)
            head.show(head.runKey)
            const at = keyed && head.run ? head.run.keys.indexOf(head.runKey) : -1
            if (at >= 0) list.itemAt(at)?.forceActiveFocus(Qt.TabFocusReason)
        })
    }
    // Scrolled so that the word (and the one after it) is in sight.
    function show(key) {
        const at = run ? run.keys.indexOf(key) : -1, item = at >= 0 ? list.itemAt(at) : null
        if (!item || words.contentWidth <= words.width) return
        slide.to = Math.max(0, Math.min(words.contentWidth - words.width, item.x - words.width * 0.2))
        slide.restart()
    }

    component Name: Text {
        textFormat: Text.PlainText
        font.family: Theme.fontDisplay
        font.pixelSize: Theme.textXl
        font.weight: Font.DemiBold
        font.letterSpacing: -0.1
        elide: Text.ElideRight
    }

    // ------------------------------------------------ one name
    Row {
        visible: !head.worded
        x: Theme.gutter
        width: Math.max(0, tail.x - x - 8)
        height: parent.height
        spacing: 10
        Name {
            id: name
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width)
            text: head.title
            color: Theme.text
            TapHandler { enabled: head.more.length > 0; onTapped: head.action() }
            HoverHandler { enabled: head.more.length > 0; cursorShape: Qt.PointingHandCursor }
        }
        Text {
            visible: text.length > 0 && width > 30
            anchors.baseline: name.baseline
            width: Math.max(0, Math.min(implicitWidth, parent.width - name.width - parent.spacing))
            text: head.note
            textFormat: Text.PlainText
            color: Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            elide: Text.ElideRight
        }
    }

    // ------------------------------------------------ or several
    Flickable {
        id: words
        visible: head.worded
        // (A word's focus ring stands out from it.)
        x: Theme.gutter - 6
        width: Math.max(0, tail.x - x)
        height: parent.height
        contentWidth: strip.width + 12
        contentHeight: height
        clip: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        flickableDirection: Flickable.HorizontalFlick
        interactive: contentWidth > width
        flickDeceleration: Motion.flickDeceleration
        maximumFlickVelocity: Motion.flickVelocity
        NumberAnimation { id: slide; target: words; property: "contentX"; duration: Motion.normal; easing.type: Easing.OutCubic }
        WheelHandler {
            enabled: words.interactive
            acceptedDevices: PointerDevice.Mouse
            orientation: Qt.Horizontal
            onWheel: (event) => words.contentX = Math.max(0, Math.min(words.contentWidth - words.width, words.contentX - event.angleDelta.x))
        }
        Row {
            id: strip
            x: 6
            height: parent.height
            spacing: 18
            Repeater {
                id: list
                model: head.worded ? head.run.keys : []
                AbstractButton {
                    id: word
                    required property int index
                    required property string modelData
                    readonly property bool isHeadWord: true
                    readonly property Item headOf: head
                    readonly property bool on: modelData === head.lit
                    height: strip.height
                    width: label.implicitWidth
                    hoverEnabled: !Theme.touch
                    focusPolicy: Qt.TabFocus
                    Accessible.role: Accessible.PageTab
                    Accessible.name: label.text
                    Accessible.selected: on
                    // The one already chosen leads to all of it.
                    onClicked: {
                        if (modelData !== head.runKey) head.picked(modelData, words.contentX, visualFocus)
                        else if (head.more.length > 0) head.action()
                    }
                    Keys.onLeftPressed: (event) => { event.accepted = index > 0; if (index > 0) list.itemAt(index - 1).forceActiveFocus(Qt.TabFocusReason) }
                    Keys.onRightPressed: (event) => { event.accepted = index < list.count - 1; if (event.accepted) list.itemAt(index + 1).forceActiveFocus(Qt.TabFocusReason) }
                    onActiveFocusChanged: if (activeFocus) head.show(modelData)
                    contentItem: Item {
                        Name {
                            id: label
                            anchors.verticalCenter: parent.verticalCenter
                            text: head.run ? head.run.words[word.index] || "" : ""
                            color: word.on ? Theme.text : word.hovered || word.pressed ? Theme.textMuted : Theme.textFaint
                            Behavior on color { enabled: !head.still; ColorAnimation { duration: Motion.fast } }
                        }
                        Rectangle {
                            visible: word.visualFocus
                            anchors.centerIn: label
                            width: label.width + 12
                            height: label.height + 8
                            radius: 8
                            color: "transparent"
                            border.width: 2
                            border.color: Theme.accent
                        }
                    }
                }
            }
        }
    }

    HoverHandler { id: over; enabled: !Theme.touch }
    Row {
        id: tail
        anchors.right: parent.right
        anchors.rightMargin: Theme.gutter - 12
        height: parent.height
        // Pages are made of rows: each builds only what it shows.
        Loader {
            active: head.refreshable && (!Theme.touch || head.refreshTip.length > 0)
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: IconButton {
                id: again
                diameter: head.refreshTip ? 44 : 40
                enabled: !head.refreshing
                tip: head.refreshTip || qsTr("Refresh")
                iconName: head.refreshIcon
                iconSize: head.refreshTip ? 18 : 16
                opacity: head.refreshTip || over.hovered || visualFocus || head.refreshing ? (enabled ? 1 : 0.35) : 0
                Behavior on opacity { NumberAnimation { duration: Motion.fast } }
                onClicked: {
                    if (head.refreshTip && head.refreshIcon === "refresh-cw" && !Motion.reduced) turnAgain.restart()
                    head.refresh()
                }
                RotationAnimation { id: turnAgain; target: again.contentItem; from: 0; to: 180; duration: Motion.page; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate; onStopped: again.contentItem.rotation = 0 }
            }
        }
        Loader {
            active: head.quiet.length > 0
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: AbstractButton {
                id: quietButton
                implicitHeight: 44
                implicitWidth: quietText.implicitWidth + 24
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.TabFocus
                Accessible.name: head.quiet
                onClicked: head.quietAction()
                background: Rectangle {
                    visible: quietButton.visualFocus
                    anchors.fill: parent
                    anchors.margins: 6
                    radius: 8
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accent
                }
                contentItem: Item {
                    Text {
                        id: quietText
                        anchors.centerIn: parent
                        text: head.quiet
                        color: quietButton.hovered || quietButton.pressed ? Theme.text : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.weight: Font.DemiBold
                        Behavior on color { ColorAnimation { duration: Motion.fast } }
                    }
                }
            }
        }
        Loader {
            active: head.more.length > 0
            visible: active
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: IconButton {
                diameter: 44
                iconSize: 20
                iconName: "chevron-right"
                tip: head.more
                onClicked: head.action()
            }
        }
    }
}
