import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The top of a tab's page: its name; beside it where the page comes from, a
// word that opens the choice; the search field where there is room for one;
// and what else the page can do, behind round buttons at the end. A phone
// searches from its bar: there the field has a row of its own only while it
// is in use.
Item {
    id: head
    property string title
    // Several titles instead, the page being one of them ({value, label}).
    property var words: []
    property string word: ""
    signal wordPicked(string value)
    // Where the page comes from, and what else it could be ({text, icon,
    // detail, checked, run}, a falsy one is a line): asked for as it opens.
    property string place: ""
    property var placesFor: null
    // A dot at it: something waits in there.
    property bool placeDot: false
    // Faint, after it.
    property string note: ""
    // What is behind ⋯, the same way; and how many wait there (-1: a dot).
    property var moreFor: null
    property int moreCount: 0
    // On a picture: light in every theme.
    property bool over: false
    // A page opened from another one. (Retro has its back button in the
    // app bar.)
    property bool showBack: false
    readonly property int lead: showBack && !big ? 36 : 0

    property bool searches: false
    property string hint: ""
    property int fieldWidth: 340
    // The page shows what was searched for: the field stays.
    property bool searchOpen: false
    property alias field: input
    // Its last searches, offered under the empty field (a setting's name).
    property string recentKey: ""
    signal submitted(string text)
    signal cleared()
    default property alias buttons: corner.data

    readonly property real by: Math.max(1, Theme.textScale)
    readonly property bool big: Theme.retro
    // Whether the bar of a phone searches this page.
    readonly property bool barSearches: Theme.compact && !Theme.retro
    readonly property bool worded: words.length > 0 && !big
    readonly property real titled: worded ? names.implicitWidth : name.implicitWidth
    readonly property real spare: width - 2 * Theme.gutter - lead - titled - (placeButton.visible ? placeButton.implicitWidth + 12 : 0)
        - (extra.visible ? extra.implicitWidth + 10 : 0) - 24 - tail.width - 8
    readonly property bool inLine: searches && !Theme.compact && !big && spare >= 200
    readonly property bool fieldRow: searches && !inLine && (!barSearches || searchOpen || input.text.length > 0 || input.activeFocus)

    width: parent ? parent.width : 400
    implicitHeight: line.height + (fieldRow ? 10 + input.height : 0)
    height: implicitHeight

    // Another list where the ⋯ menu was (one of its entries leads there).
    function openMore(list) {
        const at = moreButton.mapToItem(head, moreButton.width, moreButton.height + 6)
        Qt.callLater(() => more.openAt(head, at.x - more.implicitWidth, at.y, list))
    }
    function openMenu(menu, rows, from, right) {
        const list = rows()
        if (!list.length) return
        menu.openAt(head, right ? from.x + from.width - menu.implicitWidth : from, right ? line.y + line.height + 2 : line.height + 2, list)
    }

    Item {
        id: line
        width: parent.width
        height: head.big ? name.y + name.height + (placeButton.visible ? placeButton.height : 4) : Math.round(48 * head.by)

        // Retro: the app's name small above a big, thin title, as Windows
        // Phone's pages had.
        Text {
            id: brand
            visible: head.big
            x: Theme.gutter
            text: "SCANCORE"
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.weight: Font.DemiBold
        }
        AbstractButton {
            id: backButton
            visible: head.lead > 0
            x: Theme.gutter - 10
            width: 40
            height: parent.height
            hoverEnabled: !Theme.touch
            focusPolicy: Qt.TabFocus
            Accessible.name: qsTr("Back")
            onClicked: Router.back()
            contentItem: Item {
                Rectangle {
                    anchors.centerIn: parent
                    width: 38
                    height: 38
                    radius: Theme.pill(height)
                    color: Theme.alpha(head.over ? "#f2f2f3" : Theme.text, backButton.pressed ? 0.12 : backButton.hovered ? 0.07 : 0)
                    border.width: backButton.visualFocus ? 2 : 0
                    border.color: Theme.accent
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
                Icon {
                    anchors.centerIn: parent
                    name: "chevron-left"
                    size: 26
                    color: head.over ? "#f2f2f3" : Theme.text
                }
            }
        }
        TitleWords {
            id: names
            visible: head.worded
            x: Theme.gutter + head.lead
            width: Math.max(0, Math.min(implicitWidth, tail.x - x - (head.inLine ? head.fieldShown + 8 : 0) - 10))
            height: parent.height
            options: head.worded ? head.words : []
            value: head.word
            onPicked: (value) => head.wordPicked(value)
        }
        Text {
            id: name
            visible: !head.worded
            x: Theme.gutter + head.lead
            y: head.big ? brand.height + 2 : Math.round((parent.height - height) / 2)
            width: Math.min(implicitWidth, (head.big ? tail.x : placeButton.visible ? placeButton.x : tail.x - 8 - (extra.visible ? extra.implicitWidth + 10 : 0)) - x)
            text: head.title
            color: head.over ? "#f2f2f3" : Theme.text
            font.family: Theme.fontDisplay
            font.pixelSize: head.big ? Math.round(Theme.text3xl * 1.55) : Math.round(28 * Theme.textScale)
            font.weight: head.big ? Font.Light : Font.DemiBold
            font.letterSpacing: head.big ? -1 : -0.3
            font.capitalization: !head.big ? Font.MixedCase : Retro.upperCase ? Font.MixedCase : Font.AllLowercase
            elide: Text.ElideRight
        }
        AbstractButton {
            id: placeButton
            visible: head.place.length > 0
            x: head.big ? Theme.gutter : name.x + head.titled + 12
            y: head.big ? name.y + name.height : 0
            height: head.big ? 44 : parent.height
            implicitWidth: placeText.implicitWidth + 5 + 16 + (head.placeDot ? 11 : 0)
            width: Math.max(0, Math.min(implicitWidth, (head.big ? parent.width - Theme.gutter : fieldAt - 12) - x))
            // Where the next thing in the line begins.
            readonly property real fieldAt: head.inLine ? tail.x - head.fieldShown - 8 : tail.x
            hoverEnabled: !Theme.touch
            focusPolicy: Qt.TabFocus
            Accessible.name: head.place
            Accessible.role: Accessible.ButtonMenu
            onClicked: if (!places.popupWasUp()) head.openMenu(places, head.placesFor, Theme.compact || head.big ? Theme.gutter : x, false)
            onPressed: places.noteUp()
            contentItem: Item {
                Text {
                    id: placeText
                    anchors.verticalCenter: parent.verticalCenter
                    // (Its letters stand on the title's line.)
                    anchors.verticalCenterOffset: head.big ? 0 : 1
                    width: Math.min(implicitWidth, parent.width - 21 - (head.placeDot ? 11 : 0))
                    // (Its arrow alone, where a letter or two would be left of it.)
                    visible: width >= Math.min(implicitWidth, 40)
                    text: head.place
                    textFormat: Text.PlainText
                    color: head.over ? (placeButton.hovered || places.visible ? "#ffffff" : "#d6d6da")
                        : placeButton.hovered || places.visible ? Theme.text : Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Math.round(15 * Theme.textScale)
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
                Icon {
                    id: chevron
                    anchors.left: placeText.right
                    anchors.leftMargin: 5
                    anchors.verticalCenter: placeText.verticalCenter
                    name: "chevron-down"
                    size: 16
                    color: placeText.color
                    rotation: places.opened ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate } }
                }
                Rectangle {
                    visible: head.placeDot
                    anchors.left: chevron.right
                    anchors.leftMargin: 3
                    anchors.verticalCenter: placeText.verticalCenter
                    anchors.verticalCenterOffset: -5
                    width: 7
                    height: 7
                    radius: 3.5
                    color: head.over ? "#f2f2f3" : Theme.accent
                }
                Rectangle {
                    visible: placeButton.visualFocus
                    anchors.fill: parent
                    anchors.leftMargin: -8
                    anchors.rightMargin: -8
                    anchors.topMargin: 6
                    anchors.bottomMargin: 6
                    radius: Math.min(10, Theme.pill(height))
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.accent
                }
            }
        }
        Text {
            id: extra
            visible: head.note.length > 0
            x: (placeButton.visible ? placeButton.x + placeButton.width : name.x + (head.worded ? head.titled : name.width)) + 10
            anchors.verticalCenter: placeButton.visible ? placeButton.verticalCenter : name.verticalCenter
            anchors.verticalCenterOffset: 1
            text: head.note
            textFormat: Text.PlainText
            color: head.over ? "#a3a3ab" : Theme.textFaint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        Row {
            id: tail
            x: parent.width - width - Theme.gutter
            y: head.big ? Math.round(name.y + (name.height - height) / 2) : Math.round((parent.height - height) / 2)
            spacing: 8
            Row { id: corner; spacing: parent.spacing }
            Loader {
                id: moreButton
                active: head.moreFor !== null
                visible: active
                sourceComponent: RoundButton {
                    over: head.over
                    iconName: "ellipsis"
                    tip: qsTr("More")
                    active: more.opened
                    count: head.moreCount
                    togglesPopup: more
                    onClicked: {
                        if (popupWasUp) return
                        const list = head.moreFor()
                        const at = mapToItem(head, width, height + 6)
                        if (list.length) more.openAt(head, at.x - more.implicitWidth, at.y, list)
                    }
                }
            }
        }
    }

    ActionMenu {
        id: places
        roomy: true
        // A press on the word that opened it closes it (and must not open
        // it again).
        property real hidAt: 0
        property bool wasUp: false
        onAboutToHide: hidAt = Date.now()
        function noteUp() { wasUp = visible || Date.now() - hidAt < 150 }
        function popupWasUp() { return wasUp }
    }
    ActionMenu { id: more; roomy: true }

    // How wide the field is in the line.
    readonly property int fieldShown: Math.min(fieldWidth, spare)
    SearchField {
        id: input
        visible: head.inLine || head.fieldRow
        x: head.inLine ? tail.x - width - 8 : Theme.gutter
        y: head.inLine ? Math.round((line.height - height) / 2) : line.height + 10
        width: head.inLine ? head.fieldShown : Math.min(head.width - 2 * Theme.gutter, 760)
        height: head.inLine ? 44 : 48
        roomy: true
        placeholderText: head.hint
        onSubmitted: (text) => { if (head.recalling && head.at >= 0) head.recall(head.recents[head.at]); else head.submitted(text) }
        onTextChanged: if (text.length === 0) head.cleared()
    }

    // ------------------------------------------------ what was searched before
    readonly property var recents: recentKey && !App.settings.incognito ? Array.from(App.settings[recentKey] || []).map(String) : []
    readonly property bool recalling: input.visible && input.activeFocus && input.text.length === 0 && recents.length > 0 && !dismissed
    property bool dismissed: false
    property int at: -1
    onRecallingChanged: at = -1
    Connections {
        target: input
        function onActiveFocusChanged() { head.dismissed = false }
        function onTextChanged() { head.dismissed = false }
    }
    function recall(text) {
        input.text = text
        head.submitted(text)
        if (Theme.touch) Qt.inputMethod.hide()
    }
    Keys.onDownPressed: (event) => { event.accepted = recalling; if (recalling) at = Math.min(recents.length - 1, at + 1) }
    Keys.onUpPressed: (event) => { event.accepted = recalling; if (recalling) at = Math.max(-1, at - 1) }
    Popup {
        id: past
        x: input.x
        y: input.y + input.height + 8
        width: Math.max(280, input.width)
        padding: 6
        focus: false
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutsideParent
        visible: head.recalling
        onClosed: if (head.recalling) head.dismissed = true
        enter: Transition {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast }
        }
        exit: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }
        background: SurfacePanel {
            radius: Math.round(18 * Theme.roundness)
            fill: Theme.surface
            border.width: 1
            border.color: Theme.borderStrong
        }
        contentItem: Column {
            Repeater {
                model: head.recents
                AbstractButton {
                    id: old
                    required property int index
                    required property string modelData
                    width: past.availableWidth
                    height: 42
                    hoverEnabled: !Theme.touch
                    focusPolicy: Qt.NoFocus
                    Accessible.name: modelData
                    onClicked: head.recall(modelData)
                    background: Rectangle {
                        radius: Theme.radiusCover
                        color: old.hovered || old.pressed || old.index === head.at ? Theme.surface3 : "transparent"
                    }
                    contentItem: Item {
                        Icon { x: 12; anchors.verticalCenter: parent.verticalCenter; name: "history"; size: 17; color: Theme.textMuted }
                        Text {
                            x: 42
                            width: parent.width - 54
                            anchors.verticalCenter: parent.verticalCenter
                            text: old.modelData
                            textFormat: Text.PlainText
                            color: Theme.text
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            elide: Text.ElideRight
                        }
                    }
                }
            }
            AbstractButton {
                id: forget
                width: past.availableWidth
                height: 38
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.NoFocus
                Accessible.name: qsTr("Clear")
                onClicked: App.setSetting(head.recentKey, [])
                contentItem: Item {
                    Text {
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Clear")
                        color: forget.hovered || forget.pressed ? Theme.text : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }
}
