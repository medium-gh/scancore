import QtQuick
import QtQuick.Controls.Basic
import Scancore

// "Watch from" (WatchFromDialog) on phones and computers.
SheetDialog {
    id: dialog
    required property var core
    onAboutToHide: core.leaving()
    onClosed: core.wentAway()
    heading: core.seasonsOf ? qsTr("Which season?") : qsTr("Watch from")
    panelWidth: 480

    component Option: AbstractButton {
        id: option
        property string heading
        property string detail
        property bool highlighted: false
        width: parent ? parent.width : 300
        height: 54
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.radiusMd
            color: option.hovered ? Theme.surface3 : Theme.surface2
            border.width: 1
            border.color: option.highlighted ? Theme.alpha(Theme.accent, 0.5) : Theme.border
        }
        contentItem: Item {
            Column {
                x: 14
                width: parent.width - 52
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    width: parent.width
                    text: option.heading
                    color: Theme.text
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textMd
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    width: parent.width
                    visible: text.length > 0
                    text: option.detail
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    elide: Text.ElideRight
                }
            }
            Icon {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                name: option.highlighted ? "check" : "chevron-right"
                size: 16
                color: option.highlighted ? Theme.accent : Theme.textFaint
            }
        }
    }

    Text {
        width: parent.width
        text: core.seasonsOf ? core.seasonsOf.sourceLabel + " · " + core.seasonsOf.title
            : !core.task || core.task.loading ? qsTr("Looking for %1 on your show sources…").arg(core.media.title || "")
            : !core.task.ok ? core.task.error
            : core.matches.length === 0 ? qsTr("None of your show sources has %1 yet.").arg(core.media.title || "")
            : core.media.title || ""
        color: core.task && !core.task.loading && !core.task.ok ? Theme.danger : Theme.textMuted
        font.family: Theme.fontSans
        font.pixelSize: Theme.textSm
        wrapMode: Text.Wrap
    }

    // Which extensions to look in.
    SourceChips {
        visible: !core.seasonsOf && core.extensionSources.length > 1
        width: parent.width
        sources: core.extensionSources
        ticked: core.ticked
        allLabel: qsTr("All extensions")
        inset: 0
        showLanguage: true
        onPicked: (key) => core.tick(key)
    }

    Spinner {
        anchors.horizontalCenter: parent.horizontalCenter
        visible: (!!core.task && core.task.loading && !core.seasonsOf) || (!!core.seasonsTask && core.seasonsTask.loading)
    }

    // The show's seasons on the source picked.
    Column {
        width: parent.width
        spacing: 6
        visible: !!core.seasonsOf && core.seasons.length > 0
        Repeater {
            model: core.seasons
            Option {
                required property var modelData
                heading: modelData.title
                detail: modelData.season >= 0 ? qsTr("Season %1").arg(modelData.season) : ""
                onClicked: core.choose(Object.assign({}, core.seasonsOf, modelData, { seasons: false, sourceLabel: core.seasonsOf.sourceLabel }))
            }
        }
    }

    Column {
        width: parent.width
        spacing: 6
        visible: !core.seasonsOf && core.matches.length > 0
        Repeater {
            model: core.matches
            Option {
                required property var modelData
                heading: core.named(modelData)
                detail: modelData.title + (modelData.seasons ? " · " + qsTr("in seasons") : "")
                highlighted: core.current.source === modelData.source
                onClicked: core.choose(modelData)
            }
        }
    }

    actions: ScButton {
        visible: !!core.seasonsOf
        text: qsTr("Back")
        iconName: "arrow-left"
        variant: "ghost"
        onClicked: {
            core.seasonsOf = null
            core.seasonsTask = null
        }
    }
}
