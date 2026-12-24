import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A title in the library, or not: adds it, then names the list it is on (and
// how many more) and opens the lists, favourites and the way out. `named`:
// with its words.
AbstractButton {
    id: button
    property var series: ({})
    property bool saved: false
    property bool named: false
    property int diameter: 44
    signal flipped()        // added, or taken out

    readonly property bool sorted: saved && !!series.id
    // The lists it is on, the one it stands on first.
    readonly property var on: { App.dependOn(Library.revision); return sorted ? Array.from(Library.lists(series.id)) : [] }
    readonly property var lists: sorted ? Router.libraryCategories(series.media, false, on).filter(l => on.indexOf(l.value) >= 0) : []
    readonly property string listName: (lists.find(l => l.value === on[0]) || lists[0] || { label: qsTr("In library") }).label
    readonly property int more: Math.max(0, lists.length - 1)
    // In as many words as there is room for.
    TextMetrics { id: full; font: words.font; text: qsTr("Add to library") }
    text: !named ? "" : saved ? listName : width > 0 && full.advanceWidth > width - 50 ? qsTr("Add") : full.text
    Accessible.name: saved ? [qsTr("In library")].concat(lists.map(l => l.label)).join(", ") : qsTr("Add to library")

    implicitHeight: diameter
    implicitWidth: named ? (saved ? words.implicitWidth : Math.ceil(full.advanceWidth)) + others.room + 18 + 9 + (chevron.visible ? 22 : 0) + 36 : diameter
    hoverEnabled: true
    onClicked: {
        if (!sorted) {
            turn.restart()
            return flipped()
        }
        const id = series.id, liked = Library.isFavourite(id)
        Router.listMenu([id], series.media, button, 0, height + 6, [
            { text: liked ? qsTr("Remove from favourites") : qsTr("Add to favourites"), icon: "heart", run: () => Library.setFavourite(id, !liked) },
            { text: qsTr("Remove from library"), icon: "trash", danger: true, run: () => button.flipped() }])
    }
    // The mark turns over as it is saved.
    SequentialAnimation {
        id: turn
        NumberAnimation { target: mark; property: "scale"; to: 0.7; duration: Motion.instant; easing.type: Easing.OutQuad }
        NumberAnimation { target: mark; property: "scale"; to: 1; duration: Motion.slow; easing.type: Easing.OutBack; easing.overshoot: 2.6 }
    }

    background: Rectangle {
        radius: button.named ? Theme.pill(height) : height / 2
        color: Theme.glass ? "transparent" : Theme.surface2
        GlassControl { visible: Theme.glass; radius: parent.radius; pressed: button.pressed; hovered: button.hovered }
        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.text
            opacity: button.pressed ? 0.12 : button.hovered ? 0.06 : 0
            Behavior on opacity { NumberAnimation { duration: Motion.fast } }
        }
        border.width: button.visualFocus ? 2 : 0
        border.color: Theme.accent
    }
    contentItem: Item {
        Row {
            anchors.centerIn: parent
            spacing: 9
            Icon {
                id: mark
                anchors.verticalCenter: parent.verticalCenter
                name: button.saved ? "bookmark-check" : "bookmark-plus"
                size: button.named ? 18 : 20
                color: Theme.text
            }
            Text {
                id: words
                visible: button.named
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, button.width - 27 - others.room - (chevron.visible ? 22 : 0) - 20)
                text: button.text
                elide: Text.ElideRight
                color: Theme.text
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
                font.weight: Font.DemiBold
            }
            // On so many more lists.
            Text {
                id: others
                readonly property real room: visible ? implicitWidth + 9 : 0
                visible: button.named && button.saved && button.more > 0
                anchors.verticalCenter: parent.verticalCenter
                text: "+" + button.more
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
            }
            Icon {
                id: chevron
                visible: button.named && button.sorted
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-down"
                size: 16
                color: Theme.textMuted
            }
        }
    }
}
