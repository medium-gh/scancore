import QtQuick
import QtQuick.Controls.Basic
import Scancore

// The repositories the reader added: each leads to what it offers.
SheetDialog {
    id: sheet
    // The Extensions page.
    property Item owner
    heading: qsTr("Repositories")
    panelWidth: 520
    gap: 4

    Text {
        visible: sheet.owner.repositories.length === 0
        width: parent.width
        text: qsTr("No repositories yet")
        color: Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
    Repeater {
        model: sheet.owner.repositories
        AbstractButton {
            id: row
            required property var modelData
            width: parent.width
            height: Math.round(64 * Math.max(1, Theme.textScale))
            hoverEnabled: !Theme.touch
            Accessible.name: modelData.name
            onClicked: { sheet.close(); sheet.owner.openRepository(modelData.url) }
            background: Rectangle {
                anchors.fill: parent
                anchors.leftMargin: -10
                anchors.rightMargin: -10
                radius: Theme.radiusLg
                color: Theme.alpha(Theme.text, row.pressed ? 0.08 : row.hovered || row.visualFocus ? 0.05 : 0)
            }
            contentItem: Item {
                Rectangle {
                    id: badge
                    anchors.verticalCenter: parent.verticalCenter
                    width: 44
                    height: 44
                    radius: Math.round(11 * Theme.roundness)
                    color: Theme.surface2
                    Icon { anchors.centerIn: parent; name: sheet.owner.kindLook[row.modelData.media]?.[1] || "puzzle"; size: 20; color: Theme.text }
                }
                Column {
                    anchors.left: badge.right
                    anchors.leftMargin: 14
                    anchors.right: tools.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        width: parent.width
                        text: row.modelData.name
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(15 * Theme.textScale)
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.error ? row.modelData.error : row.modelData.count === 1 ? qsTr("1 extension") : qsTr("%1 extensions").arg(row.modelData.count)
                        textFormat: Text.PlainText
                        color: row.modelData.error ? Theme.danger : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        elide: Text.ElideRight
                    }
                }
                Row {
                    id: tools
                    anchors.right: parent.right
                    anchors.rightMargin: -8
                    anchors.verticalCenter: parent.verticalCenter
                    IconButton {
                        visible: !!row.modelData.error
                        diameter: 40
                        iconName: "refresh-cw"
                        tip: qsTr("Retry")
                        enabled: !sheet.owner.checking
                        onClicked: sheet.owner.check()
                    }
                    IconButton {
                        diameter: 40
                        iconName: "copy"
                        tip: qsTr("Copy link")
                        onClicked: { App.copy(row.modelData.url); Router.toast(qsTr("Link copied"), "success") }
                    }
                    IconButton {
                        diameter: 40
                        iconName: "trash"
                        tip: qsTr("Remove")
                        onClicked: { const d = ask.get(); d.repo = row.modelData; d.open() }
                    }
                }
            }
        }
    }
    LazyPanel {
        id: ask
        ConfirmDialog {
            property var repo: null
            heading: repo ? qsTr("Remove “%1”?").arg(repo.name) : ""
            message: qsTr("Its extensions stay but stop updating.")
            confirmText: qsTr("Remove")
            destructive: true
            onConfirmed: Extensions.removeRepository(repo.url)
        }
    }
    actions: Row {
        spacing: 8
        ScButton {
            visible: sheet.owner.repositories.length > 0
            text: qsTr("Refresh all")
            iconName: "refresh-cw"
            variant: "secondary"
            loading: sheet.owner.checking
            onClicked: sheet.owner.check()
        }
        ScButton {
            text: qsTr("Add repository")
            iconName: "plus"
            variant: "primary"
            onClicked: { sheet.close(); Router.addRepository("") }
        }
    }
}
