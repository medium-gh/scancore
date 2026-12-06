import QtQuick
import Scancore

Column {
    id: header
    required property var user
    default property alias actions: actions.data
    readonly property color shade: Theme.accents[user.bannerGradient]?.[Theme.dark ? "dark" : "light"] || Theme.accent
    spacing: 12

    Item {
        width: parent.width
        height: banner.height + 42
        Rectangle {
            id: banner
            width: parent.width
            height: Math.round(width / 3)
            radius: Theme.radiusLg
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.alpha(header.shade, 0.42) }
                GradientStop { position: 1; color: Theme.alpha(header.shade, 0.09) }
            }
            Loader {
                anchors.fill: parent
                active: !!header.user.plus && !!(header.user.banner || header.user.bannerUrl)
                sourceComponent: Cover {
                    readonly property string path: header.user.banner || header.user.bannerUrl || ""
                    source: path.startsWith("/") ? Account.site + path : path
                    radius: Theme.radiusLg
                }
            }
        }
        Rectangle {
            x: 16
            y: banner.height - 50
            width: 92
            height: width
            radius: width / 2
            color: Theme.surface
            ProfileAvatar {
                anchors.centerIn: parent
                width: 84
                height: width
                name: header.user.displayName || header.user.username || ""
                url: header.user.avatar || header.user.avatarUrl || ""
                frame: header.user.frame || ""
            }
        }
    }
    Column {
        width: parent.width
        spacing: 5
        Text {
            width: parent.width
            text: header.user.displayName || header.user.username || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: Theme.fontDisplay
            font.pixelSize: Theme.textXl + 3
            font.weight: Font.Bold
            color: Theme.text
        }
        Flow {
            width: parent.width
            spacing: 9
            Text {
                text: "@" + (header.user.username || "")
                textFormat: Text.PlainText
                color: Theme.textMuted
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
            }
            Loader { active: !!header.user.title; sourceComponent: TitleChip { title: header.user.title || ""; frame: header.user.frame || "galaxy" } }
            Loader { active: !!header.user.plus; sourceComponent: TitleChip { title: qsTr("Plus"); frame: "galaxy" } }
        }
    }
    Column { id: actions; width: parent.width; spacing: 10 }
}
