import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A favourite, or not. One not in the library yet goes there first.
AbstractButton {
    id: heart
    property var series: ({})
    property bool saved: false
    property int diameter: 44
    signal wanted()     // to be saved first
    readonly property bool on: { App.dependOn(Library.revision); return saved && !!series.id && Library.isFavourite(series.id) }
    readonly property string tip: on ? qsTr("Remove from favourites") : qsTr("Add to favourites")
    implicitWidth: diameter
    implicitHeight: diameter
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    Accessible.name: tip
    onClicked: {
        const like = !on
        if (like) beat.restart()
        if (!saved) wanted()
        if (series.id) Library.setFavourite(series.id, like)
    }
    background: Rectangle {
        // (Round in Retro too, as the buttons beside it.)
        radius: height / 2
        color: heart.on ? Theme.mix(Theme.accent, Theme.base, 0.18) : Theme.glass ? "transparent" : Theme.surface2
        Behavior on color { ColorAnimation { duration: Motion.normal; easing.type: Easing.OutCubic } }
        GlassControl { visible: Theme.glass && !heart.on; radius: parent.radius; pressed: heart.pressed; hovered: heart.hovered }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: heart.on ? Theme.accentInk : Theme.text
            opacity: heart.pressed ? 0.12 : heart.hovered ? 0.06 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
        border.width: heart.visualFocus ? 2 : 0
        border.color: Theme.accent
    }
    contentItem: Item {
        Icon {
            id: shape
            anchors.centerIn: parent
            name: "heart"
            size: 20
            color: heart.on ? Theme.accentInk : Theme.text
        }
    }
    // It beats once.
    SequentialAnimation {
        id: beat
        NumberAnimation { target: shape; property: "scale"; to: 0.72; duration: Motion.instant; easing.type: Easing.OutQuad }
        NumberAnimation { target: shape; property: "scale"; to: 1; duration: Motion.slow; easing.type: Easing.OutBack; easing.overshoot: 3.2 }
    }
    Loader {
        active: heart.hovered && !App.mobile
        sourceComponent: ToolTip { parent: heart; visible: true; delay: 600; text: heart.tip }
    }
}
