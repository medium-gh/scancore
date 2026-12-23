import QtQuick
import QtQuick.Controls.Basic
import Scancore

// A comment and the replies under it, each with its own. The line beside
// the replies folds them away, as pressing the comment's head does.
Item {
    id: thread
    required property var talk          // the Discussion it is in
    required property var node          // {c, kids, all}
    property int depth: 0
    // Who it answers, where the replies no longer move in.
    property string to: ""

    readonly property var look: talk.look
    readonly property var c: node.c || talk.nothing
    readonly property var kids: node.kids || []
    readonly property bool root: depth === 0
    readonly property bool gone: c.gone === true
    readonly property bool own: talk.mine(c)
    readonly property var votes: talk.votes[c.id] || c
    readonly property int score: (votes.upvoteCount || 0) - (votes.downvoteCount || 0)
    readonly property bool folded: talk.folds[c.id] ?? score <= -5
    readonly property bool answering: talk.replyTo === c.id
    readonly property bool editing: talk.editing === c.id
    readonly property int face: root ? 28 : 22
    // How far its replies move in; past a depth they stay where they are.
    readonly property bool deep: depth >= (Theme.compact ? 5 : 8)
    readonly property real step: deep ? 0 : root ? 26 : 22
    readonly property int most: talk.more[c.id] || (root ? 6 : 4)
    readonly property int listed: kids.length > most + 1 ? most : kids.length

    implicitHeight: card.height
    height: implicitHeight

    // One just written shows itself.
    readonly property bool fresh: talk.fresh === c.id
    onFreshChanged: if (fresh) flash.restart()
    Component.onCompleted: if (fresh) flash.restart()

    property real open: folded ? 0 : 1
    Behavior on open { NumberAnimation { duration: Motion.normal; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized } }

    Rectangle {
        id: card
        width: parent.width
        height: column.height + (thread.root ? 28 : 0)
        radius: Theme.radiusLg
        color: thread.root ? thread.look.card : "transparent"
        border.width: thread.root ? thread.look.edge : 0
        border.color: Theme.border
        Rectangle {
            id: glow
            anchors.fill: parent
            anchors.margins: thread.root ? 0 : -8
            radius: Theme.radiusLg
            color: thread.look.ink
            opacity: 0
            NumberAnimation { id: flash; target: glow; property: "opacity"; from: 0.12; to: 0; duration: 1600; easing.type: Easing.InQuad }
        }

        Column {
            id: column
            x: thread.root ? 16 : 0
            y: thread.root ? 14 : 0
            width: parent.width - 2 * x

            // ------------------------------------------------- who and when
            Item {
                width: parent.width
                height: Math.max(thread.face, who.implicitHeight)
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -6
                    enabled: !thread.editing
                    cursorShape: Qt.PointingHandCursor
                    onClicked: thread.talk.fold(thread.c.id, !thread.folded)
                    onPressAndHold: thread.talk.openMenu(thread.c, menuAt)
                }
                ProfileAvatar {
                    id: avatar
                    anchors.verticalCenter: parent.verticalCenter
                    width: thread.face
                    height: thread.face
                    tint: thread.look.dark ? "#2a2a2e" : Theme.surface3
                    url: thread.gone ? "" : thread.c.user.avatarUrl || ""
                    name: thread.gone ? "–" : thread.c.user.username || ""
                    frame: thread.gone ? "" : thread.c.user.frame || ""
                    TapHandler { enabled: thread.talk.known(thread.c); onTapped: Router.openProfile(thread.c.user.username) }
                }
                Row {
                    id: who
                    anchors.left: avatar.right
                    anchors.leftMargin: 10
                    anchors.right: menuAt.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    clip: true
                    Text {
                        id: name
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, who.width * 0.6)
                        text: thread.gone ? qsTr("Deleted comment") : thread.c.user.username
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        activeFocusOnTab: thread.talk.known(thread.c)
                        Keys.onReturnPressed: Router.openProfile(thread.c.user.username)
                        TapHandler { enabled: thread.talk.known(thread.c); onTapped: Router.openProfile(thread.c.user.username) }
                        color: thread.gone ? thread.look.faint : thread.look.ink
                        font.family: Theme.fontSans
                        font.pixelSize: thread.root ? Theme.textMd : Theme.textSm
                        font.weight: thread.gone ? Font.Medium : Font.DemiBold
                    }
                    TitleChip {
                        anchors.verticalCenter: parent.verticalCenter
                        title: thread.gone ? "" : thread.c.user.title || ""
                        frame: thread.gone ? "" : thread.c.user.frame || ""
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: [thread.to ? qsTr("to %1").arg(thread.to) : "", thread.gone ? "" : App.relativeTime(thread.c.createdAt),
                               thread.c.editedAt ? qsTr("edited") : "", thread.c.pinnedAt ? qsTr("pinned") : "",
                               thread.folded && thread.node.all > 0 ? (thread.node.all === 1 ? qsTr("1 reply") : qsTr("%1 replies").arg(thread.node.all)) : ""].filter(Boolean).join(" · ")
                        color: thread.look.faint
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textSm
                    }
                }
                Item {
                    id: menuAt
                    anchors.right: parent.right
                    width: thread.folded ? 20 : 0
                    height: parent.height
                    Icon {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: thread.folded
                        name: "chevron-down"
                        size: 16
                        color: thread.look.faint
                    }
                }
            }

            // ------------------------------------- what, and all under it
            Item {
                width: parent.width
                height: inner.height * thread.open
                visible: thread.open > 0
                opacity: thread.open
                clip: thread.open < 1
                Column {
                    id: inner
                    width: parent.width
                    topPadding: 8
                    CommentText {
                        visible: !thread.editing && !thread.gone
                        width: parent.width
                        look: thread.look
                        body: thread.c.hidden ? qsTr("This comment is hidden.") : thread.c.body || ""
                        opacity: thread.c.hidden ? 0.6 : 1
                    }
                    Loader {
                        width: parent.width
                        active: thread.editing
                        visible: active
                        sourceComponent: CommentBox {
                            look: thread.look
                            action: qsTr("Save")
                            ready: true
                            closes: true
                            existing: thread.c
                            busy: thread.talk.posting
                            Component.onCompleted: text = thread.c.body
                            onClosed: thread.talk.editing = ""
                            onSent: (body) => thread.talk.save(thread.c, body)
                        }
                    }

                    // Votes, a reply, and the rest.
                    Row {
                        visible: !thread.gone && !thread.editing && !thread.c.hidden
                        x: -8
                        topPadding: 4
                        bottomPadding: thread.root ? (thread.listed || thread.answering ? 6 : 0) : 0
                        height: visible ? implicitHeight : 0
                        Vote { up: true }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.verticalCenterOffset: 2 - parent.bottomPadding / 2
                            width: Math.max(16, implicitWidth)
                            horizontalAlignment: Text.AlignHCenter
                            text: thread.score
                            color: thread.votes.viewerVote ? thread.look.ink : thread.look.soft
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                            font.weight: Font.DemiBold
                            font.features: { "tnum": 1 }
                        }
                        Vote { up: false }
                        TalkWord {
                            look: thread.look
                            iconName: "reply"
                            text: qsTr("Reply")
                            strong: thread.answering
                            onClicked: thread.talk.answer(thread.c)
                        }
                        IconButton {
                            id: moreButton
                            visible: Account.signedIn
                            diameter: 32
                            iconSize: 16
                            iconName: "ellipsis"
                            iconColor: hovered ? thread.look.ink : thread.look.faint
                            tip: qsTr("More")
                            onClicked: thread.talk.openMenu(thread.c, moreButton)
                        }
                    }

                    // ------------------------------------------- the replies
                    Item {
                        width: parent.width
                        height: under.height
                        visible: under.height > 0
                        // The line down their side.
                        Rectangle {
                            visible: thread.step > 0
                            x: Math.round(thread.face / 2) - 1
                            width: 2
                            height: parent.height
                            radius: 1
                            color: lineTouch.containsMouse || lineTouch.pressed ? thread.look.faint : thread.look.line
                            Behavior on color { ColorAnimation { duration: Motion.fast } }
                        }
                        MouseArea {
                            id: lineTouch
                            visible: thread.step > 0
                            width: thread.step
                            height: parent.height
                            hoverEnabled: !App.mobile
                            cursorShape: Qt.PointingHandCursor
                            Accessible.role: Accessible.Button
                            Accessible.name: qsTr("Fold the replies")
                            onClicked: thread.talk.fold(thread.c.id, true)
                        }
                        Column {
                            id: under
                            x: thread.step
                            width: parent.width - x
                            Reveal {
                                open: thread.answering
                                Loader {
                                    width: parent.width
                                    active: thread.answering || parent.parent.visible
                                    height: item ? item.implicitHeight + 8 : 0
                                    sourceComponent: CommentBox {
                                        look: thread.look
                                        hint: qsTr("Reply to %1").arg(thread.c.user.username)
                                        action: qsTr("Reply")
                                        ready: true
                                        closes: true
                                        busy: thread.talk.posting
                                        Component.onCompleted: text = thread.talk.drafts[thread.c.id] || ""
                                        onTextChanged: thread.talk.drafts[thread.c.id] = text
                                        onClosed: thread.talk.replyTo = ""
                                        onSent: (body, anonymous) => thread.talk.post(body, thread.c.id, anonymous)
                                    }
                                }
                            }
                            Repeater {
                                model: thread.listed
                                Loader {
                                    id: reply
                                    required property int index
                                    width: under.width
                                    asynchronous: thread.depth > 1
                                    height: item ? item.implicitHeight + (index < thread.listed - 1 ? 12 : 0) : 0
                                    Component.onCompleted: setSource("CommentThread.qml", {
                                        talk: thread.talk, depth: thread.depth + 1,
                                        node: Qt.binding(() => thread.kids[reply.index] || thread.talk.nobody),
                                        to: Qt.binding(() => thread.deep && !thread.gone ? thread.c.user.username : ""),
                                        width: Qt.binding(() => reply.width) })
                                }
                            }
                            TalkWord {
                                visible: thread.kids.length > thread.listed
                                x: -8
                                look: thread.look
                                text: qsTr("%1 more replies").arg(thread.kids.length - thread.listed)
                                onClicked: thread.talk.showMore(thread.c.id, thread.most + 20)
                            }
                        }
                    }
                }
            }
        }
    }

    component Vote: IconButton {
        id: vote
        property bool up: true
        readonly property string way: up ? "UP" : "DOWN"
        readonly property bool given: thread.votes.viewerVote === way
        diameter: 32
        iconSize: 17
        enabled: !thread.own
        iconName: (up ? "arrow-big-up" : "arrow-big-down") + (given ? "-filled" : "")
        iconColor: given || hovered ? thread.look.ink : thread.look.faint
        tip: up ? qsTr("Upvote") : qsTr("Downvote")
        onClicked: {
            thread.talk.vote(thread.c, way)
            if (given) jump.restart()
        }
        SequentialAnimation {
            id: jump
            NumberAnimation { target: vote.contentItem; property: "scale"; to: 1.28; duration: Motion.fast; easing.type: Easing.OutCubic }
            NumberAnimation { target: vote.contentItem; property: "scale"; to: 1; duration: Motion.normal; easing.type: Easing.OutBack }
        }
    }
}
