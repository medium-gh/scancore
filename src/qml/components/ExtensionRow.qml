import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A line of the Extensions page: a group's name, or the extensions side by
// side there is room for.
Item {
    id: line
    required property var row
    property Item owner
    property Arrive arrive: null
    readonly property var cells: row.cells || []
    readonly property string group: row.group || ""
    implicitHeight: row.heading ? (row.first ? 0 : Theme.compact ? 16 : 20) + Math.max(name.implicitHeight, 34) + 4 : tile
    height: implicitHeight
    readonly property int tile: Math.round(64 * Math.max(1, Theme.textScale))
    opacity: arrive ? arrive.shown : 1
    transform: Translate { x: line.arrive ? line.arrive.dx : 0; y: line.arrive ? line.arrive.dy : 0 }

    Text {
        id: name
        visible: line.row.heading === true
        x: Theme.gutter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        text: line.group === "updates" ? qsTr("Updates") : line.group === "trust" ? qsTr("Not trusted") : line.group === "errors" ? qsTr("Errors")
            : line.group === "installed" ? qsTr("Installed") : line.group === "kind" ? line.owner.kindLook[line.row.label][0]
            : line.row.label === "Multi" ? qsTr("Several languages") : line.row.label || ""
        color: Theme.text
        font.family: Theme.fontDisplay
        font.pixelSize: Math.round(17 * Theme.textScale)
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Heading
    }
    Text {
        visible: name.visible
        anchors.left: name.right
        anchors.leftMargin: 8
        anchors.baseline: name.baseline
        text: line.row.count || ""
        color: Theme.textFaint
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
    ScButton {
        visible: name.visible && line.group === "updates"
        anchors.right: parent.right
        anchors.rightMargin: Theme.gutter
        anchors.verticalCenter: name.verticalCenter
        compact: true
        variant: "primary"
        text: qsTr("Update all")
        loading: !!line.owner.updateTask && line.owner.updateTask.loading
        onClicked: line.owner.updateAll()
    }

    Row {
        x: Theme.gutter
        spacing: line.owner.across
        Repeater {
            // (By place: a tile stays what it is while its extension changes.)
            model: line.cells.length
            AbstractButton {
                id: cell
                required property int index
                readonly property var item: line.cells[index] || ({})
                readonly property bool here: item.trusted !== undefined
                readonly property bool busy: line.owner.installing(item.id)
                readonly property bool waits: here && !item.trusted
                readonly property bool newer: here && item.trusted && !!item.update
                readonly property string trouble: item.problem || item.errorText || ""
                width: line.owner.cellWidth
                height: line.tile
                hoverEnabled: !Theme.touch
                focusPolicy: Qt.TabFocus
                Accessible.name: [item.name, detail.text].filter(Boolean).join(", ")
                onClicked: line.owner.openExtension(item)
                background: Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: -10
                    anchors.rightMargin: -10
                    radius: Theme.radiusLg
                    color: cell.pressed || cell.hovered ? Theme.surface2 : "transparent"
                    border.width: cell.visualFocus ? 2 : 0
                    border.color: Theme.accent
                    Behavior on color { ColorAnimation { duration: Motion.fast } }
                }
                contentItem: Item {
                    Cover {
                        id: icon
                        anchors.verticalCenter: parent.verticalCenter
                        width: 44
                        height: 44
                        radius: Math.round(11 * Theme.roundness)
                        tint: Theme.surface2
                        source: cell.item.icon || ""
                        title: (cell.item.name || "?").slice(0, 1)
                    }
                    Column {
                        anchors.left: icon.right
                        anchors.leftMargin: 14
                        anchors.right: tail.left
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Row {
                            width: parent.width
                            spacing: 7
                            Text {
                                text: cell.item.name || ""
                                textFormat: Text.PlainText
                                width: Math.min(implicitWidth, parent.width - (adult.visible ? adult.width + 7 : 0) - (pinned.visible ? 21 : 0))
                                elide: Text.ElideRight
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Math.round(15 * Theme.textScale)
                                font.weight: Font.DemiBold
                            }
                            Icon {
                                id: pinned
                                visible: cell.item.pinned === true
                                anchors.verticalCenter: parent.verticalCenter
                                name: "pin"
                                size: 14
                                color: Theme.textFaint
                            }
                            Text {
                                id: adult
                                visible: cell.item.nsfw === true
                                anchors.verticalCenter: parent.verticalCenter
                                text: "18+"
                                color: Theme.danger
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textXs
                                font.weight: Font.Bold
                            }
                        }
                        Text {
                            id: detail
                            width: parent.width
                            readonly property string many: (cell.item.sourceCount || 0) > 1 ? qsTr("%1 sources").arg(cell.item.sourceCount) : cell.item.site || ""
                            text: cell.trouble ? cell.trouble
                                : cell.newer ? cell.item.version + " → " + cell.item.update
                                : cell.here ? [cell.item.languageName === "Multi" ? "" : cell.item.languageName, many].filter(Boolean).join(" · ")
                                : [!line.owner.media && line.owner.kinds.length > 1 ? line.owner.kindLook[cell.item.media]?.[0] : "", cell.item.site || cell.item.version].filter(Boolean).join(" · ")
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: cell.trouble ? Theme.danger : Theme.textMuted
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                    Row {
                        id: tail
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Item {
                            visible: cell.busy
                            width: 40
                            height: 40
                            Spinner { anchors.centerIn: parent; size: 18 }
                        }
                        ScButton {
                            visible: !cell.busy && (cell.waits || cell.newer)
                            compact: true
                            text: cell.waits ? qsTr("Trust") : qsTr("Update")
                            onClicked: cell.waits ? line.owner.askTrust(cell.item) : line.owner.install(cell.item)
                        }
                        IconButton {
                            visible: !cell.busy && !cell.here
                            diameter: 40
                            iconSize: 19
                            iconName: "download"
                            tip: qsTr("Install")
                            enabled: !cell.item.problem
                            onClicked: line.owner.install(cell.item)
                        }
                    }
                }
            }
        }
    }
}
