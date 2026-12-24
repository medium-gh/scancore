import QtQuick
import Scancore

// The top of a profile: its picture banner, the face over the foot of it,
// the name. On a page of its own (`full`) the banner goes from edge to edge,
// up under a phone's status bar, and into the page; a wide page has the name
// beside the face and `beside` at the end of that line.
Item {
    id: header
    required property var user
    property bool full: false
    property real inset: 0
    default property alias actions: under.data
    property alias beside: end.data
    readonly property bool wide: full && width >= 880
    readonly property int side: full ? Theme.gutter : 0
    readonly property color shade: Theme.accents[user.bannerGradient]?.[Theme.dark ? "dark" : "light"] || Theme.accent
    readonly property int face: wide ? 116 : 88
    readonly property real bannerHeight: wide ? 252 : full ? 156 + inset : Math.round(Math.min(200, Math.max(110, width / 3)))
    // The name's foot: a page's bar takes the name from there.
    readonly property real nameEnd: names.y + names.height
    implicitHeight: under.y + under.height

    component ProfileImage: Item {
        id: picture
        required property string path
        required property real radius
        property real melt: 0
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
            melt: picture.melt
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
            property vector4d square: Qt.vector4d(0, 0, 0, 0)
            property real eye: 0.5
            property real melt: parent.melt
            fragmentShader: "qrc:/shaders/cover.frag.qsb"
        }
    }

    Item {
        id: banner
        width: parent.width
        height: header.bannerHeight
        Rectangle {
            anchors.fill: parent
            visible: !art.item?.ready
            radius: header.full ? 0 : Theme.radiusLg
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(header.shade, header.full ? 0.46 : 0.42) }
                GradientStop { position: 1; color: Theme.alpha(header.shade, header.full ? 0 : 0.12) }
            }
        }
        Loader {
            id: art
            anchors.fill: parent
            active: !!header.user.plus && !!(header.user.banner || header.user.bannerUrl)
            sourceComponent: ProfileImage {
                path: header.user.banner || header.user.bannerUrl || ""
                radius: header.full ? 0 : Theme.radiusLg
                melt: header.full && (Theme.glass || Theme.layered) ? 0.5 : 0
            }
        }
        PictureShade { anchors.fill: parent; visible: header.full && !!art.item?.ready; from: 0.4 }
    }
    Rectangle {
        id: ring
        x: header.side - 4 + (header.full ? 0 : 16)
        y: banner.height - Math.round(header.face * (header.wide ? 0.5 : 0.52)) - 4
        width: header.face + 8
        height: width
        radius: width / 2
        color: Theme.glass || Theme.layered ? "transparent" : header.full ? Theme.base : Theme.surface
        ProfileAvatar {
            anchors.centerIn: parent
            width: header.face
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
    Column {
        id: names
        x: header.wide ? ring.x + ring.width + 18 : header.side
        y: header.wide ? ring.y + ring.height - height - 10 : ring.y + ring.height + 8
        width: (header.wide ? end.x - 20 : header.width - header.side) - x
        spacing: 2
        Row {
            width: parent.width
            spacing: 9
            Text {
                width: Math.min(implicitWidth, parent.width - (plus.visible ? plus.width + parent.spacing : 0) - (chip.active ? chip.width + parent.spacing : 0))
                text: header.user.displayName || header.user.username || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: Theme.fontDisplay
                font.pixelSize: Math.round((header.wide ? 30 : 26) * Theme.textScale)
                font.weight: Font.DemiBold
                font.letterSpacing: -0.3
                color: Theme.text
            }
            PlusMark { id: plus; visible: !!header.user.plus; anchors.verticalCenter: parent.verticalCenter }
            Loader {
                id: chip
                active: !!header.user.title
                visible: active
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: TitleChip { title: header.user.title || ""; frame: header.user.frame || "galaxy" }
            }
        }
        Text {
            width: parent.width
            text: ["@" + (header.user.username || ""), header.user.pronouns, header.joined].filter(Boolean).join(" · ")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
    }
    // "2026-03": since March 2026.
    readonly property string joined: {
        const m = /^(\d{4})-(\d{2})$/.exec(user.joined || "")
        return m ? qsTr("joined %1").arg(Router.locale.standaloneMonthName(Number(m[2]) - 1) + " " + m[1]) : ""
    }
    Row {
        id: end
        visible: header.wide
        anchors.right: parent.right
        anchors.rightMargin: header.side
        y: ring.y + ring.height - height - 10
        spacing: 10
    }
    Column {
        id: under
        x: header.side
        y: (header.wide ? ring.y + ring.height + 16 : names.y + names.height) + (children.length ? 12 : 0)
        width: parent.width - 2 * x
        spacing: 12
    }
}
