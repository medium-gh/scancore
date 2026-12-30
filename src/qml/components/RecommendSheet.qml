import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Sends a title to friends, with a word about it.
SheetDialog {
    id: sheet
    property var item: ({})
    property var picked: ({})
    property bool sending: false
    property string filter: ""
    readonly property var ids: Object.keys(picked).filter(id => picked[id])
    readonly property var shown: Social.friends.filter(p => !filter || (p.username + " " + (p.displayName || "")).toLowerCase().includes(filter.toLowerCase()))
    panelWidth: 460
    gap: 18
    heading: qsTr("Recommend")
    function show(series) {
        item = series
        picked = ({})
        filter = ""
        note.text = ""
        sending = false
        open()
        Social.refresh()
    }
    function send() {
        const to = ids, first = Social.friends.find(p => p.id === to[0])
        sending = true
        Social.send(to, item, note.text.trim(), (r) => {
            sheet.sending = false
            sheet.close()
            Router.toast(to.length === 1 && first ? qsTr("Sent to %1").arg(Social.nameOf(first)) : qsTr("Sent to %1 friends").arg(r.sent || to.length), "success")
        }, (e) => { sheet.sending = false; Router.toast(e, "error") })
    }

    Item {
        width: parent.width
        height: 76
        Cover {
            id: art
            width: 52
            height: 76
            radius: Math.round(10 * Theme.roundness)
            source: sheet.item.cover || ""
            referer: Router.refererOf(sheet.item)
            title: sheet.item.title || ""
            titleSize: 9
            titleMargin: 5
        }
        Text {
            anchors.left: art.right
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: sheet.item.title || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.fontSans
            font.pixelSize: Theme.textLg
            font.weight: Font.DemiBold
        }
    }
    SearchField {
        visible: Social.friends.length > 12
        width: parent.width
        text: sheet.filter
        placeholderText: qsTr("Search friends")
        onTextEdited: sheet.filter = text
    }
    Grid {
        id: faces
        visible: Social.friends.length > 0
        width: parent.width
        columns: Math.max(3, Math.floor((width + 8) / 84))
        columnSpacing: 8
        rowSpacing: 16
        topPadding: 4
        Repeater {
            model: sheet.shown
            FriendFace {
                required property var modelData
                width: (faces.width - (faces.columns - 1) * faces.columnSpacing) / faces.columns
                size: 58
                picks: true
                person: modelData
                on: sheet.picked[modelData.id] === true
                onClicked: sheet.picked = Object.assign({}, sheet.picked, { [modelData.id]: !on })
            }
        }
    }
    Column {
        visible: Social.friends.length === 0
        width: parent.width
        spacing: 12
        EmptyLine { text: Social.loaded ? qsTr("No friends yet") : "…"; bottomPadding: 4 }
        ScButton {
            visible: Social.loaded
            anchors.horizontalCenter: parent.horizontalCenter
            iconName: "user-plus"
            text: qsTr("Add a friend")
            onClicked: { sheet.close(); Router.showPeople("find") }
        }
    }
    ScTextField {
        id: note
        visible: Social.friends.length > 0
        width: parent.width
        implicitHeight: 48
        leftPadding: 18
        rightPadding: 18
        maximumLength: 200
        placeholderText: qsTr("Say something")
        color: Theme.text
        placeholderTextColor: Theme.textFaint
        selectionColor: Theme.alpha(Theme.accent, 0.35)
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
        selectByMouse: true
        onAccepted: if (sheet.ids.length && !sheet.sending) sheet.send()
        background: Rectangle {
            radius: Theme.pill(height)
            color: Theme.glass ? "transparent" : Theme.surface2
            border.width: note.activeFocus ? 1.5 : 0
            border.color: Theme.alpha(Theme.text, 0.5)
            GlassCard { radius: parent.radius; tint: 0.3 }
        }
    }
    actions: ScButton {
        visible: Social.friends.length > 0
        variant: "primary"
        iconName: "send"
        loading: sheet.sending
        enabled: sheet.ids.length > 0 && sheet.ids.length <= 20 && !sheet.sending
        text: sheet.ids.length > 1 ? qsTr("Send to %1").arg(sheet.ids.length) : qsTr("Send")
        onClicked: sheet.send()
    }
}
