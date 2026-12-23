import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Reviews of a series from the account's site (scancore.onl), the same as
// on the website: the average, everyone's reviews and your own.
Column {
    id: reviews
    property string media: "comic"
    property string title
    property string comickHid
    property int anilistId: 0
    property string url
    property bool active: true
    property bool dark: false
    property bool raised: false
    readonly property TalkLook look: TalkLook { dark: reviews.dark; raised: reviews.raised }

    property var thread: null
    property var items: []
    property real average: 0
    property int total: 0
    property string phase: "loading"
    property string problem
    property int asked: 0
    property int rating: 0
    // The star under the pointer while choosing (0: none), shown as the
    // rating it would give.
    property int hoveredStar: 0
    property var saveTask: null
    property bool writing: false
    // One review per person per title: yours, when you wrote one, is
    // edited rather than added to.
    readonly property var mine: items.find(own) || null
    function own(r) {
        const name = Account.user ? Account.user.username : ""
        return !!name && !!r.user && (r.mine ?? (!r.anonymous && r.user.username === name))
    }

    spacing: 10

    function query(params) {
        return Object.keys(params).filter(k => params[k] !== undefined && params[k] !== null && params[k] !== "")
            .map(k => encodeURIComponent(k) + "=" + encodeURIComponent(params[k])).join("&")
    }

    function load() {
        thread = null
        items = []
        shownItems = 2
        writing = false
        phase = "loading"
        const now = ++asked
        if (!active || !title) return
        if (Account.customSite) {
            const check = Account.request("GET", "/api/capabilities")
            check.finished.connect((caps) => { if (now === asked) caps.discussions ? reviews.resolve(now) : reviews.phase = "unavailable" })
            check.failed.connect(() => { if (now === asked) reviews.phase = "unavailable" })
            return
        }
        resolve(now)
    }

    function resolve(now) {
        const task = Account.request("GET", "/api/discussions/resolve?" + query({
            media: media, title: title.slice(0, 200), comickHid: comickHid,
            anilistId: anilistId > 0 ? anilistId : "", url: /^https?:/.test(url) ? url : ""
        }))
        task.finished.connect((found) => { if (now === asked) { reviews.thread = found; reviews.refresh() } })
        task.failed.connect((message) => { if (now === asked) { reviews.phase = "error"; reviews.problem = message } })
    }

    function refresh() {
        const now = ++asked
        const task = Account.request("GET", "/api/reviews?" + query({
            seriesName: thread.seriesName, seriesId: thread.seriesId, mediaType: thread.mediaType
        }))
        task.finished.connect((result) => {
            if (now !== asked) return
            // (Yours is the first.)
            const all = Array.from(result.reviews || []), at = all.findIndex(own)
            if (at > 0) all.unshift(all.splice(at, 1)[0])
            reviews.items = all
            reviews.average = Number(result.averageRating || 0)
            reviews.total = Number(result.totalRatings || 0)
            reviews.phase = "ready"
        })
        task.failed.connect((message) => { if (now === asked) { reviews.phase = "error"; reviews.problem = message } })
    }

    function save(body, anonymous) {
        const input = { seriesName: thread.seriesName, mediaType: thread.mediaType, rating: rating, body: body.trim() }
        if (thread.seriesId) input.seriesId = thread.seriesId
        saveTask = Account.request("POST", anonymous ? "/api/reviews/anonymous" : "/api/reviews", input)
        saveTask.finished.connect(() => {
            Router.toast(reviews.mine ? qsTr("Review updated") : qsTr("Review saved"), "success")
            reviews.writing = false
            reviews.refresh()
        })
        saveTask.failed.connect((message) => Router.toast(message, "error"))
    }
    function write() {
        if (!Account.signedIn) return Router.openSettings("account")
        if (writing) return writing = false
        rating = mine ? mine.rating : 0
        writing = true
    }

    readonly property string subject: [media, title, comickHid, anilistId].join("\n")
    property string askedFor: ""
    function follow() {
        if (!active || !title || askedFor === subject) return
        askedFor = subject
        load()
    }
    onSubjectChanged: Qt.callLater(follow)
    onActiveChanged: follow()
    Component.onCompleted: follow()

    Item {
        width: parent.width
        height: 40
        Text {
            id: headingText
            anchors.verticalCenter: parent.verticalCenter
            text: qsTr("Reviews")
            color: reviews.look.ink
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round(18 * Theme.textScale)
            font.weight: Font.DemiBold
        }
        Text {
            visible: reviews.total > 0
            anchors.left: headingText.right
            anchors.leftMargin: 8
            anchors.baseline: headingText.baseline
            text: "★ " + reviews.average.toFixed(1) + " · " + reviews.total
            color: reviews.look.faint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
            font.features: { "tnum": 1 }
        }
        TalkWord {
            visible: reviews.phase === "ready"
            anchors.right: parent.right
            anchors.rightMargin: -8
            anchors.verticalCenter: parent.verticalCenter
            look: reviews.look
            ink: hovered ? reviews.look.ink : reviews.look.soft
            text: !Account.signedIn ? qsTr("Sign in to write one") : reviews.writing ? qsTr("Close") : reviews.mine ? qsTr("Edit yours") : qsTr("Write one")
            onClicked: reviews.write()
        }
    }

    Reveal {
        open: reviews.writing
        visible: open || height > 0
        Loader {
            width: parent.width
            active: reviews.writing || parent.parent.height > 0
            sourceComponent: Column {
                bottomPadding: 6
                spacing: 6
                Row {
                    x: -6
                    Repeater {
                        model: 5
                        IconButton {
                            id: starButton
                            required property int index
                            readonly property bool lit: index < (reviews.hoveredStar || reviews.rating)
                            diameter: 38
                            iconSize: 22
                            iconName: lit ? "star-filled" : "star"
                            iconColor: lit ? reviews.look.star : reviews.look.faint
                            tip: index === 0 ? qsTr("1 star") : qsTr("%1 stars").arg(index + 1)
                            onHoveredChanged: if (!Theme.touch) reviews.hoveredStar = hovered ? index + 1 : (reviews.hoveredStar === index + 1 ? 0 : reviews.hoveredStar)
                            onClicked: reviews.rating = index + 1
                            Accessible.checked: index < reviews.rating
                        }
                    }
                }
                CommentBox {
                    width: parent.width
                    look: reviews.look
                    hint: qsTr("What did you think?")
                    action: reviews.mine ? qsTr("Save") : qsTr("Post")
                    ready: true
                    // (The site wants a few words and a rating.)
                    least: reviews.rating > 0 ? 10 : 4001
                    existing: reviews.mine
                    busy: !!reviews.saveTask && reviews.saveTask.loading
                    Component.onCompleted: if (reviews.mine) text = reviews.mine.body
                    onSent: (body, anonymous) => reviews.save(body, anonymous)
                }
            }
        }
    }

    Shimmer {
        visible: reviews.phase === "loading"
        width: parent.width
        height: 85
        radius: Theme.radiusLg
        color: reviews.look.card
    }
    Text {
        visible: reviews.phase === "error" || reviews.phase === "unavailable" || (reviews.phase === "ready" && reviews.items.length === 0 && !reviews.writing)
        width: parent.width
        bottomPadding: 6
        wrapMode: Text.Wrap
        text: reviews.phase === "unavailable" ? qsTr("This server has no reviews. They are on scancore.onl.")
            : reviews.phase === "error" ? qsTr("Reviews could not be loaded. ") + reviews.problem
            : qsTr("No reviews yet")
        color: reviews.look.faint
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }

    // Two of them until all are asked for (up to 100 load).
    property int shownItems: 2
    Repeater {
        model: reviews.phase === "ready" ? Math.min(reviews.items.length, reviews.shownItems) : 0
        Rectangle {
            id: card
            required property int index
            readonly property var of: reviews.items[index] || ({ user: {}, body: "", rating: 0 })
            width: reviews.width
            height: words.height + 28
            radius: Theme.radiusLg
            color: reviews.look.card
            border.width: reviews.look.edge
            border.color: Theme.border
            Column {
                id: words
                x: 16
                y: 14
                width: parent.width - 32
                spacing: 8
                Item {
                    width: parent.width
                    height: 28
                    ProfileAvatar {
                        id: avatar
                        width: 28
                        height: 28
                        tint: reviews.dark ? "#2a2a2e" : Theme.surface3
                        url: card.of.user.avatarUrl || ""
                        name: card.of.user.username || ""
                    }
                    Row {
                        anchors.left: avatar.right
                        anchors.leftMargin: 10
                        anchors.right: stars.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        clip: true
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, parent.width * 0.65)
                            text: card.of.user.username || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: reviews.look.ink
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                            font.weight: Font.DemiBold
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: App.relativeTime(card.of.createdAt || "")
                            color: reviews.look.faint
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textSm
                        }
                    }
                    Text {
                        id: stars
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "★ " + card.of.rating
                        Accessible.name: qsTr("%1 stars").arg(card.of.rating)
                        color: reviews.look.soft
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        font.features: { "tnum": 1 }
                    }
                    TapHandler { enabled: !card.of.anonymous && !!card.of.user.username; onTapped: Router.openProfile(card.of.user.username) }
                }
                CommentText {
                    width: parent.width
                    look: reviews.look
                    body: card.of.body
                    lines: 6
                }
            }
        }
    }
    TalkWord {
        visible: reviews.phase === "ready" && reviews.items.length > reviews.shownItems
        x: -8
        look: reviews.look
        text: reviews.shownItems < 3 ? qsTr("All %1 reviews").arg(reviews.items.length) : qsTr("Show more reviews (%1)").arg(reviews.items.length - reviews.shownItems)
        onClicked: reviews.shownItems += 20
    }
}
