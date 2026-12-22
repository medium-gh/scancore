import QtQuick
import Scancore

// Signing in on the TV with a phone: a code to scan and the letters the
// phone shows too, until it is done there.
TvStage {
    id: signIn
    anchors.fill: parent
    property var tv: null

    // "asking", "waiting", "done", "expired" or "failed".
    property string mode: "asking"
    property var task: null
    property string letters
    property string picture
    property string problem
    readonly property string host: String(Account.site).replace(/^https?:\/\//, "").replace(/\/+$/, "")

    function start() {
        if (task) return
        mode = "asking"
        letters = ""
        picture = ""
        problem = ""
        const now = Account.signInWithBrowser()
        task = now
        now.progressed.connect((r) => {
            if (!r || !r.url || signIn.task !== now) return
            signIn.letters = r.code
            signIn.picture = r.qr || Account.qr(r.url)
            signIn.mode = "waiting"
            signIn.focusIn()
        })
        now.finished.connect(() => {
            if (signIn.task !== now) return
            signIn.task = null
            signIn.mode = "done"
            signIn.focusIn()
        })
        now.failed.connect((e) => {
            if (signIn.task !== now) return
            signIn.task = null
            if (e === "Cancelled") return
            signIn.mode = now.status === 410 ? "expired" : "failed"
            signIn.problem = e
            signIn.focusIn()
        })
    }
    function leave() { if (task) { const t = task; task = null; t.cancel() } }
    function back() { leave(); return false }
    function focusIn() { (first.visible ? first : second).forceActiveFocus() }
    Component.onCompleted: { enter(0); start() }
    Component.onDestruction: leave()

    Keys.onPressed: (event) => {
        if (event.key === Qt.Key_Left && second.focused && first.visible) first.forceActiveFocus()
        else if (event.key === Qt.Key_Right && first.focused && second.visible) second.forceActiveFocus()
        else if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down].indexOf(event.key) < 0) return
        event.accepted = true
    }

    Rectangle { anchors.fill: parent; color: Tv.bg }

    Column {
        x: 120
        y: 240
        width: 800
        opacity: signIn.rise(0)
        transform: Translate { y: signIn.lift(0) }
        Text {
            text: signIn.host.toUpperCase()
            color: Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 18
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: 18 * 0.14
        }
        Item { width: 1; height: 14 }
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: signIn.mode === "done" ? qsTr("Signed in") : signIn.mode === "expired" ? qsTr("That code ran out") : signIn.mode === "failed" ? qsTr("That did not work") : qsTr("Sign in with your phone")
            color: Tv.text
            font.family: Tv.display
            font.pixelSize: 64
            font.weight: Font.DemiBold
            font.variableAxes: ({ "wght": 600 })
            font.letterSpacing: -64 * 0.02
        }
        Item { width: 1; height: 16 }
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: signIn.mode === "done" ? qsTr("Your library is on its way.") : signIn.mode === "failed" ? signIn.problem : signIn.mode === "expired" ? qsTr("Get a new one to go on.")
                : qsTr("Scan the code, then continue only if the letters match.")
            color: signIn.mode === "failed" ? Tv.danger : Tv.textMuted
            font.family: Tv.sans
            font.pixelSize: 24
        }
        Item { width: 1; height: 56 }
        // The letters, or who is in.
        Item {
            width: parent.width
            height: 120
            Row {
                spacing: 18
                opacity: signIn.mode === "done" ? 0 : signIn.mode === "expired" || signIn.mode === "failed" ? 0.35 : 1
                Behavior on opacity { NumberAnimation { duration: Tv.ms(100) } }
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: 92
                        height: 108
                        radius: 22
                        color: Tv.surface
                        border.width: 2
                        border.color: Tv.border
                        Text {
                            anchors.centerIn: parent
                            text: signIn.letters.charAt(parent.index)
                            color: Tv.text
                            font.family: Tv.display
                            font.pixelSize: 52
                            font.weight: Font.DemiBold
                            font.variableAxes: ({ "wght": 600 })
                        }
                    }
                }
                Row {
                    visible: signIn.mode === "waiting"
                    anchors.verticalCenter: parent.verticalCenter
                    leftPadding: 24
                    spacing: 14
                    Icon {
                        id: wheel
                        anchors.verticalCenter: parent.verticalCenter
                        name: "loader-circle"
                        size: 28
                        color: Tv.textMuted
                        RotationAnimator on rotation { running: wheel.visible && !Tv.still; loops: Animation.Infinite; from: 0; to: 360; duration: 900 }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("Waiting for your phone")
                        color: Tv.textMuted
                        font.family: Tv.sans
                        font.pixelSize: 24
                    }
                }
            }
            Row {
                id: person
                property real come: signIn.mode === "done" ? 1 : 0
                Behavior on come { NumberAnimation { duration: Tv.settle; easing.type: Easing.BezierSpline; easing.bezierCurve: Tv.arrive } }
                spacing: 28
                opacity: come
                transform: Translate { y: 12 * (1 - person.come) }
                TvAvatar { size: 112; scale: 0.92 + 0.08 * person.come; profile: ({ name: Account.user.displayName || Account.user.username || "?", color: "#6366f1" }) }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Account.user.displayName || Account.user.username || Account.user.email || ""
                    color: Tv.text
                    textFormat: Text.PlainText
                    font.family: Tv.display
                    font.pixelSize: 44
                    font.weight: Font.DemiBold
                    font.variableAxes: ({ "wght": 600 })
                }
            }
        }
    }

    Row {
        x: 120
        y: 768
        spacing: 18
        opacity: signIn.rise(120)
        transform: Translate { y: signIn.lift(120) }
        TvButton {
            id: first
            visible: signIn.mode === "done" || signIn.mode === "expired" || signIn.mode === "failed"
            kind: "primary"
            text: signIn.mode === "done" ? qsTr("Done") : signIn.mode === "expired" ? qsTr("New code") : qsTr("Try again")
            onActivated: signIn.mode === "done" ? signIn.tv.back() : signIn.start()
        }
        TvButton {
            id: second
            visible: signIn.mode !== "done"
            text: qsTr("Cancel")
            onActivated: signIn.tv.back()
        }
    }

    // The code itself, a little under white so the focus stays the
    // brightest thing.
    Rectangle {
        x: 1200
        y: 240
        width: 600
        height: 600
        radius: 24
        color: signIn.picture ? Tv.textSoft : Tv.surface
        opacity: (signIn.mode === "done" ? 0 : signIn.mode === "expired" || signIn.mode === "failed" ? 0.25 : 1) * signIn.rise(90)
        transform: Translate { y: signIn.lift(90) }
        Behavior on color { ColorAnimation { duration: Tv.quick } }
        Image {
            anchors.centerIn: parent
            width: 540
            height: 540
            smooth: false
            source: signIn.picture
        }
    }
}
