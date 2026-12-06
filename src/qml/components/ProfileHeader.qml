import QtQuick
import Scancore

Column {
    id: header
    required property var user
    default property alias actions: actions.data
    readonly property color shade: Theme.accents[user.bannerGradient]?.[Theme.dark ? "dark" : "light"] || Theme.accent
    spacing: 12

    component ProfileImage: Item {
        id: picture
        required property string path
        required property real radius
        readonly property string address: path.startsWith("/") ? Account.site + path : path
        readonly property bool ready: still.ready
        readonly property bool playAnimation: ready && visible && !Motion.reduced
        property var animationTask: playAnimation ? App.cachedAnimation(address) : null

        // The first frame uses the same disk cache as the homepage avatar.
        // The animation reads that file once it is available.
        Cover {
            id: still
            anchors.fill: parent
            source: picture.address
            radius: picture.radius
            visible: ready && movie.status !== AnimatedImage.Ready
            retryOnError: true
        }
        AnimatedImage {
            id: movie
            visible: false
            source: picture.animationTask && picture.animationTask.ok ? picture.animationTask.result : ""
            cache: false
            paused: !parent.visible || Qt.application.state !== Qt.ApplicationActive
        }
        ShaderEffect {
            anchors.fill: parent
            visible: movie.status === AnimatedImage.Ready
            readonly property real aspect: movie.implicitWidth / Math.max(movie.implicitHeight, 1)
            readonly property real target: width / Math.max(height, 1)
            property variant source: movie
            property size size: Qt.size(width, height)
            property size crop: aspect > target ? Qt.size(target / aspect, 1) : Qt.size(1, aspect / target)
            property real radius: parent.radius
            property real zoom: 1
            fragmentShader: "qrc:/shaders/cover.frag.qsb"
        }
    }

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
                sourceComponent: ProfileImage {
                    path: header.user.banner || header.user.bannerUrl || ""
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
                customPicture: header.user.plus ? plusPicture : null
                Component {
                    id: plusPicture
                    ProfileImage { path: header.user.avatar || header.user.avatarUrl || ""; radius: width / 2 }
                }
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
