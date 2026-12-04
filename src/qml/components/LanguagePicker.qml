import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The language pages and chapters are translated into: every one the
// translator knows (Translator.targets), with a search over their own and
// English names. Opens below a point on a computer, as a sheet from the
// bottom on a phone (above the keyboard while searching). `original` adds
// "Show the original" at the top, for a reader that is translating.
Popup {
    id: picker
    property string value: Translator.target
    property bool original: false
    signal picked(string code)
    signal originalPicked()

    readonly property bool sheet: Theme.compact
    readonly property real keyboard: sheet && parent && App.keyboardVisible && App.keyboardRect.height > 0
                                     ? Math.max(0, parent.height - App.keyboardRect.y / Screen.devicePixelRatio) : 0
    readonly property real safeTop: parent ? parent.SafeArea.margins.top : 0
    readonly property real safeBottom: sheet && parent ? parent.SafeArea.margins.bottom : 0
    property point at: Qt.point(0, 0)

    function openAt(item, px, py) {
        const p = item.mapToItem(Overlay.overlay, px, py)
        at = p
        search.text = ""
        open()
    }

    readonly property var shown: {
        const q = search.text.trim().toLowerCase()
        const all = Translator.targets
        if (!q) return all
        return all.filter(l => l.label.toLowerCase().indexOf(q) >= 0 || l.english.toLowerCase().indexOf(q) >= 0
                               || String(l.value).toLowerCase() === q)
    }

    parent: Overlay.overlay
    modal: sheet
    dim: sheet
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    Overlay.modal: Rectangle { color: Theme.overlay }

    width: sheet ? (parent ? parent.width : 400) : 300
    height: {
        const room = parent ? parent.height : 800
        if (sheet) return Math.min(room * 0.8, room - keyboard - safeTop - 16)
        return Math.min(460, room - 16)
    }
    x: sheet ? 0 : Math.max(8, Math.min(at.x - width, (parent ? parent.width : 800) - width - 8))
    // Where it rests. Its slides write y; tied to this again on every opening,
    // or it would rise from below the screen to below the screen (a dimmed
    // screen and no sheet) once it had slid out.
    readonly property real restY: sheet ? (parent ? parent.height - height - keyboard : 0) : Math.max(8, Math.min(at.y, (parent ? parent.height : 600) - height - 8))
    y: restY
    onAboutToShow: y = Qt.binding(() => picker.restY)
    Behavior on y { enabled: picker.sheet && picker.opened; NumberAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }

    padding: sheet ? 12 : 6
    topPadding: sheet ? 26 : 6
    bottomPadding: sheet ? 10 + (keyboard > 0 ? 0 : safeBottom) : 6

    onOpened: {
        const i = shown.findIndex(l => l.value === value)
        if (i >= 0) list.positionViewAtIndex(i, ListView.Center)
        // A computer types straight into the search; a phone opens its
        // keyboard only when the field is tapped.
        if (!Theme.touch) search.forceActiveFocus()
    }

    enter: sheet ? riseIn : dropIn
    exit: sheet ? riseOut : dropOut
    property Transition dropIn: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.fast }
            NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
        }
    }
    property Transition dropOut: Transition { NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast } }
    property Transition riseIn: Transition {
        NumberAnimation { property: "y"; from: picker.parent ? picker.parent.height : 800; to: picker.restY; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    }
    property Transition riseOut: Transition {
        NumberAnimation { property: "y"; to: picker.parent ? picker.parent.height : 800; duration: Motion.normal; easing.type: Easing.InCubic }
    }

    background: SurfacePanel {
        radius: picker.sheet ? Theme.radiusXl : Theme.radiusLg
        origin: picker.sheet ? Qt.point(width / 2, height) : Qt.point(width, 0)
        topLeftRadius: picker.sheet ? Theme.radiusXl : Theme.radiusLg
        topRightRadius: picker.sheet ? Theme.radiusXl : Theme.radiusLg
        bottomLeftRadius: picker.sheet ? 0 : Theme.radiusLg
        bottomRightRadius: picker.sheet ? 0 : Theme.radiusLg
        fill: Theme.surface
        border.width: picker.sheet ? 0 : 1
        border.color: Theme.borderStrong
        Rectangle {
            visible: picker.sheet
            anchors.horizontalCenter: parent.horizontalCenter
            y: 10
            width: 36; height: 4; radius: 2
            color: Theme.alpha(Theme.text, 0.2)
        }
    }

    contentItem: Column {
        spacing: 6
        SearchField {
            id: search
            width: parent.width
            placeholderText: qsTr("Search languages")
            Keys.onDownPressed: list.forceActiveFocus()
            onAccepted: if (picker.shown.length > 0) { picker.picked(picker.shown[0].value); picker.close() }
        }
        AbstractButton {
            id: row
            visible: picker.original && search.text.length === 0
            width: parent.width
            height: visible ? (picker.sheet ? 48 : 40) : 0
            hoverEnabled: true
            onClicked: { picker.close(); picker.originalPicked() }
            background: Rectangle { radius: Theme.radiusMd; color: row.hovered || row.pressed ? Theme.surface3 : "transparent" }
            contentItem: Row {
                leftPadding: 10
                spacing: 10
                Icon { anchors.verticalCenter: parent.verticalCenter; name: "eye"; size: 16; color: Theme.textMuted }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: qsTr("Show the original")
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: picker.sheet ? Theme.textMd : Theme.textSm
                    font.weight: Font.DemiBold
                }
            }
        }
        Rectangle { visible: row.visible; width: parent.width; height: 1; color: Theme.border }
        ListView {
            id: list
            width: parent.width
            height: parent.height - search.height - parent.spacing - (row.visible ? row.height + 1 + 2 * parent.spacing : 0)
            clip: true
            model: picker.shown
            boundsBehavior: Flickable.StopAtBounds
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            keyNavigationEnabled: true
            ScrollBar.vertical: ScScrollBar {}
            WheelScroll {}
            delegate: AbstractButton {
                id: option
                required property var modelData
                readonly property bool chosen: modelData.value === picker.value
                width: list.width
                height: picker.sheet ? 48 : 38
                hoverEnabled: true
                onClicked: { picker.picked(modelData.value); picker.close() }
                background: Rectangle {
                    radius: Theme.radiusMd
                    color: option.pressed || option.hovered || option.ListView.isCurrentItem && list.activeFocus ? Theme.surface3
                         : option.chosen ? Theme.surface2 : "transparent"
                }
                contentItem: Item {
                    Text {
                        id: own
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - 46 - (english.visible ? english.implicitWidth + 12 : 0))
                        text: option.modelData.label
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: picker.sheet ? Theme.textMd : Theme.textSm
                        font.weight: option.chosen ? Font.DemiBold : Font.Normal
                        elide: Text.ElideRight
                    }
                    Text {
                        id: english
                        visible: option.modelData.english !== option.modelData.label
                        anchors.left: own.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - own.width - 56)
                        text: option.modelData.english
                        color: Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textXs
                        elide: Text.ElideRight
                    }
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        visible: option.chosen
                        name: "check"
                        size: 16
                        color: Theme.accent
                    }
                }
                Keys.onReturnPressed: clicked()
            }
            Text {
                anchors.centerIn: parent
                visible: picker.shown.length === 0
                text: qsTr("No language called “%1”").arg(search.text.trim())
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textSm
            }
        }
    }
}
