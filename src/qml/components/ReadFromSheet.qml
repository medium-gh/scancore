import QtQuick
import QtQuick.Controls.Basic
import Scancore

// "Read from" (ReadFromDialog) on phones and computers.
Dialog {
    id: dialog
    required property var core
    readonly property bool sheet: Theme.compact

    readonly property real safeBottom: sheet && parent ? parent.SafeArea.margins.bottom : 0
    parent: Overlay.overlay
    width: sheet ? (parent ? parent.width : 400) : Math.min(460, (parent ? parent.width : 460) - 32)
    property EasedHeight grown: EasedHeight { of: dialog.implicitHeight; shown: dialog.visible }
    height: Math.min(grown.height, parent ? (sheet ? parent.height * 0.85 : parent.height - 48) : 640)
    x: parent ? (parent.width - width) / 2 : 0
    readonly property real restY: parent ? (sheet ? parent.height - height : (parent.height - height) / 2) : 0
    // 0 at rest, 1 below the screen: what the slides move, so a sheet that
    // grows or shrinks on its way still ends on the bottom edge.
    property real slide: 0
    y: sheet && parent ? restY + slide * (parent.height - restY) : restY
    modal: true
    focus: true
    padding: sheet ? 18 : 24
    topPadding: sheet ? 30 : 24
    bottomPadding: (sheet ? 14 : 24) + safeBottom
    title: ""

    Overlay.modal: Rectangle { color: Theme.overlay }

    enter: dialog.sheet ? riseIn : popIn
    exit: dialog.sheet ? riseOut : popOut
    property Transition popIn: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; from: 0; to: 1; duration: Motion.normal; easing.type: Easing.OutCubic }
            NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.spring }
        }
    }
    property Transition popOut: Transition {
        ParallelAnimation {
            NumberAnimation { property: "opacity"; to: 0; duration: Motion.fast }
            NumberAnimation { property: "scale"; to: 0.97; duration: Motion.fast }
        }
    }
    property Transition riseIn: Transition {
        NumberAnimation { target: dialog; property: "slide"; from: 1; to: 0; duration: Motion.slow; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.decelerate }
    }
    property Transition riseOut: Transition {
        NumberAnimation { target: dialog; property: "slide"; to: 1; duration: Motion.normal; easing.type: Easing.InCubic }
    }

    background: SurfacePanel {
        radius: Theme.radiusXl
        bottomLeftRadius: dialog.sheet ? 0 : Theme.radiusXl
        bottomRightRadius: dialog.sheet ? 0 : Theme.radiusXl
        fill: Theme.surface
        border.width: dialog.sheet ? 0 : 1
        border.color: Theme.borderStrong
        Rectangle {
            visible: dialog.sheet
            anchors.horizontalCenter: parent.horizontalCenter
            y: 10
            width: 36; height: 4; radius: 2
            color: Theme.alpha(Theme.text, 0.2)
        }
    }

    component Option: AbstractButton {
        id: option
        property string label
        property string detail
        property bool first: false
        property string iconSource
        width: ListView.view ? ListView.view.width : 300
        height: 54
        hoverEnabled: true
        background: Rectangle {
            radius: Theme.radiusMd
            color: option.hovered || option.pressed ? Theme.surface3 : Theme.surface2
            border.width: 1
            border.color: option.first ? Theme.alpha(Theme.accent, 0.4) : Theme.border
        }
        contentItem: Item {
            Cover {
                id: optionIcon
                visible: option.iconSource.length > 0
                x: 12
                width: 30
                height: 30
                radius: 8
                anchors.verticalCenter: parent.verticalCenter
                tint: Theme.surface3
                source: option.iconSource
            }
            Column {
                x: optionIcon.visible ? 54 : 14
                width: parent.width - x - 38
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    width: parent.width
                    text: option.label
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
                name: "chevron-right"
                size: 16
                color: Theme.textFaint
            }
        }
    }

    contentItem: Item {
        id: body
        // The header and the buttons stay put; the list between them
        // scrolls once the dialog reaches the window's height.
        implicitHeight: header.height + 16 + list.wanted + 16 + footer.height

        Column {
            id: header
            width: parent.width
            spacing: 12

            Row {
                width: parent.width
                spacing: 14
                Cover {
                    width: 54
                    height: 78
                    radius: 8
                    source: core.item.cover || ""
                }
                Column {
                    width: parent.width - 68
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Text {
                        width: parent.width
                        text: core.item.title || ""
                        color: Theme.text
                        font.family: Theme.fontDisplay
                        font.pixelSize: Theme.textLg
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: core.mode === "pick" ? (core.extensionList.length ? qsTr("Pick an extension to look in") : qsTr("No extension for this is installed and on."))
                            : !core.task || core.task.loading ? (core.mode === "extension" ? qsTr("Looking for it on %1…").arg(core.picked.name || "")
                                                                                                 : qsTr("Looking for it on your sources…"))
                            : !core.task.ok ? core.task.error
                            : core.matches.length === 0 && core.mode === "extension" ? qsTr("%1 does not have it.").arg(core.picked.name || "")
                            : core.matches.length === 0 && core.language ? qsTr("No source in that language has it either.")
                            : core.matches.length === 0 ? qsTr("None of your sources has it yet.")
                            : core.mode === "extension" ? qsTr("Read it from %1").arg(core.picked.name || "")
                            : qsTr("Read it from")
                        color: core.task && !core.task.loading && !core.task.ok ? Theme.danger : Theme.textMuted
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                        wrapMode: Text.Wrap
                    }
                }
            }

            SearchField {
                visible: core.mode === "pick" && core.extensionList.length > 6
                width: parent.width
                placeholderText: qsTr("Find an extension")
                text: core.query
                onTextChanged: core.query = text
            }

            Spinner {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: core.mode !== "pick" && !!core.task && core.task.loading
            }
        }

        ListView {
            id: list
            maximumFlickVelocity: Motion.flickVelocity
            flickDeceleration: Motion.flickDeceleration
            // Its whole height when it fits.
            readonly property real wanted: contentHeight
            y: header.height + 16
            width: parent.width
            height: Math.max(0, parent.height - y - 16 - footer.height)
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            model: core.mode === "pick" ? core.shownExtensions : core.matches
            WheelScroll {}
            ScrollBar.vertical: ScScrollBar {}
            delegate: Option {
                required property var modelData
                required property int index
                first: index === 0 && core.mode !== "pick"
                label: core.mode === "pick" ? modelData.name
                    : core.named(modelData)
                detail: core.mode === "pick" ? modelData.languageName : (modelData.title || "")
                iconSource: core.mode === "pick" ? modelData.icon : ""
                onClicked: core.mode === "pick" ? core.lookOn(modelData) : core.show(modelData)
            }

            // Other languages to look in.
            footer: Column {
                width: ListView.view ? ListView.view.width : 0
                visible: core.showLanguages
                height: visible ? implicitHeight : 0
                topPadding: core.matches.length ? 10 : 0
                spacing: 10
                Text {
                    width: parent.width
                    text: qsTr("Look for it in another language:")
                    color: Theme.textMuted
                    font.family: Theme.fontSans
                    font.pixelSize: Theme.textSm
                    wrapMode: Text.Wrap
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: core.showLanguages ? core.otherLanguages : []
                        Chip {
                            required property var modelData
                            text: modelData.label
                            onClicked: core.lookIn(modelData.value)
                        }
                    }
                }
            }
        }

        Flow {
            id: footer
            anchors.bottom: parent.bottom
            width: parent.width
            layoutDirection: Qt.RightToLeft
            spacing: 8
            ScButton {
                text: qsTr("Close")
                onClicked: dialog.close()
            }
            ScButton {
                visible: core.mode === "extension" || (core.mode === "pick" && !!core.sourcesTask)
                text: qsTr("Back")
                iconName: "arrow-left"
                variant: "ghost"
                onClicked: core.back()
            }
            ScButton {
                visible: core.mode === "sources" && !core.fromPage
                text: qsTr("Details")
                iconName: "info"
                variant: "ghost"
                onClicked: core.details("")
            }
            // Nothing to look on: where sources come from.
            ScButton {
                visible: core.mode === "sources" && !core.hasExtensions
                text: qsTranslate("FeedPage", "Open Extensions")
                iconName: "puzzle"
                variant: "ghost"
                onClicked: { core.close(); Router.openExtensions() }
            }
            ScButton {
                visible: core.mode === "sources" && core.hasExtensions
                text: qsTr("My extensions")
                iconName: "puzzle"
                variant: "ghost"
                onClicked: core.pickExtension()
            }
            ScButton {
                visible: core.mode === "sources" && !core.novel && !!core.task && core.task.ok && core.matches.length > 0
                         && !core.choosing && core.otherLanguages.length > 0
                text: qsTr("Other languages")
                iconName: "languages"
                variant: "ghost"
                onClicked: core.choosing = true
            }
            ScButton {
                visible: core.mode === "sources" && !!core.item.catalogUrl
                text: core.item.catalog === "novelupdates" ? "Novel Updates" : core.item.catalog === "anilist" ? "AniList"
                    : core.item.catalog === "mal" ? "MyAnimeList" : qsTr("Comick")
                iconName: "external-link"
                variant: "ghost"
                onClicked: App.openUrl(core.item.catalogUrl)
            }
        }
    }
}
