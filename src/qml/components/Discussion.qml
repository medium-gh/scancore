import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Comments of a series, or of one of its chapters or episodes, from the
// account's site (scancore.onl): the same threads as the website. Anyone can
// read them; signed-in accounts can post, reply to any of them and vote.
Column {
    id: discussion
    // "comic" | "novel" | "anime"
    property string media: "comic"
    property string title
    // Catalogue ids that tie the thread to the series on the website.
    property string comickHid
    property int anilistId: 0
    property string url
    // A chapter or episode number; empty for the series discussion.
    property string unit
    property bool active: true
    // What stands over it, and what it is on.
    property string heading: qsTr("Discussion")
    property string about: ""
    property bool dark: false
    property bool raised: false
    readonly property TalkLook look: TalkLook { dark: discussion.dark; raised: discussion.raised }

    property var thread: null
    property var comments: []
    readonly property int count: comments.length
    property string phase: "loading"     // loading | ready | error | unavailable
    property string problem
    property string sort: "TOP"
    // A request older than the last one asked for is not listened to.
    property int asked: 0
    property var postTask: null
    readonly property bool posting: !!postTask && postTask.loading

    // What is open: a comment being answered or changed (its id), the
    // threads folded, how many replies show, what was typed.
    property string replyTo
    property string editing
    property var folds: ({})
    property var more: ({})
    property var drafts: ({})
    // Votes given here show at once.
    property var votes: ({})
    // Written here since it opened: first among theirs.
    property var wrote: []
    property string fresh: ""
    readonly property var nothing: ({ id: "", gone: true, user: { username: "" } })
    readonly property var nobody: ({ c: nothing, kids: [], all: 0 })

    spacing: 10

    function query(params) {
        return Object.keys(params).filter(k => params[k] !== undefined && params[k] !== null && params[k] !== "")
            .map(k => encodeURIComponent(k) + "=" + encodeURIComponent(params[k])).join("&")
    }

    // Only the website keeps comments; a SCANCORE sync server does not.
    function load() {
        thread = null
        comments = []
        votes = ({})
        shownRoots = 12
        replyTo = editing = fresh = ""
        phase = "loading"
        const mine = ++asked
        if (!active || !title) return
        if (Account.customSite) {
            const check = Account.request("GET", "/api/capabilities")
            check.finished.connect((caps) => { if (mine === asked) caps.discussions ? discussion.resolve(mine) : discussion.phase = "unavailable" })
            check.failed.connect(() => { if (mine === asked) discussion.phase = "unavailable" })
            return
        }
        resolve(mine)
    }

    function resolve(mine) {
        const task = Account.request("GET", "/api/discussions/resolve?" + query({
            media: media, title: title.slice(0, 200), comickHid: comickHid,
            anilistId: anilistId > 0 ? anilistId : "", url: /^https?:/.test(url) ? url : "", unit: unit
        }))
        task.finished.connect((found) => {
            if (mine !== asked) return
            discussion.thread = found
            discussion.refresh()
        })
        task.failed.connect((message) => { if (mine === asked) failedWith(message) })
    }
    function failedWith(message) {
        phase = "error"
        problem = message
    }

    function refresh() {
        if (!thread) return load()
        const mine = ++asked
        const task = Account.request("GET", "/api/comments?" + query({
            seriesName: thread.seriesName, chapterName: thread.chapterName, seriesId: thread.seriesId,
            unitId: thread.unitId, mediaType: thread.mediaType, thread: thread.unitId || (!thread.seriesId && unit) ? "chapter" : "series",
            sort: sort
        }))
        task.finished.connect((result) => {
            if (mine !== asked) return
            discussion.comments = result.comments || []
            discussion.votes = ({})
            discussion.phase = "ready"
        })
        task.failed.connect((message) => {
            if (mine !== asked) return
            // (What is there stays.)
            if (discussion.comments.length) Router.toast(message, "error")
            else failedWith(message)
        })
    }

    function post(body, parentId, anonymous) {
        if (!thread || !body.trim() || posting) return null
        const input = {
            seriesName: thread.seriesName, chapterName: thread.chapterName, mediaType: thread.mediaType,
            body: body.trim(), parentId: parentId || null, submissionId: uuid(),
            thread: thread.unitId || (!thread.seriesId && unit) ? "chapter" : "series"
        }
        if (thread.seriesId) input.seriesId = thread.seriesId
        if (thread.unitId) input.unitId = thread.unitId
        postTask = Account.request("POST", anonymous ? "/api/comments/anonymous" : "/api/comments", input)
        postTask.finished.connect((done) => {
            delete discussion.drafts[parentId || ""]
            discussion.replyTo = ""
            if (done && done.commentId) {
                discussion.wrote = [done.commentId].concat(discussion.wrote)
                discussion.fresh = done.commentId
            }
            discussion.refresh()
        })
        postTask.failed.connect((message) => Router.toast(message, "error"))
        return postTask
    }

    // Lets the site recognise a post sent twice (a retry) as one.
    function uuid() {
        return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx".replace(/[xy]/g, (ch) => {
            const r = Math.random() * 16 | 0
            return (ch === "x" ? r : (r & 3 | 8)).toString(16)
        })
    }

    // It counts at once; the site's no takes it back.
    function vote(comment, direction) {
        if (!Account.signedIn) return Router.toast(qsTr("Sign in to vote"))
        const now = votes[comment.id] || comment, was = now.viewerVote || null, next = was === direction ? null : direction
        const given = (v) => { discussion.votes = Object.assign({}, discussion.votes, { [comment.id]: v }) }
        given({ viewerVote: next,
                upvoteCount: (now.upvoteCount || 0) + (next === "UP" ? 1 : 0) - (was === "UP" ? 1 : 0),
                downvoteCount: (now.downvoteCount || 0) + (next === "DOWN" ? 1 : 0) - (was === "DOWN" ? 1 : 0) })
        const task = Account.request("POST", "/api/comments/vote", { commentId: comment.id, direction: next, action: "set" })
        task.failed.connect((message) => { given(now); Router.toast(message, "error") })
    }

    function answer(c) {
        if (!Account.signedIn) return Router.toast(qsTr("Sign in to reply"))
        editing = ""
        replyTo = replyTo === c.id ? "" : c.id
        if (replyTo) fold(c.id, false)
    }
    function fold(id, on) { folds = Object.assign({}, folds, { [id]: on }) }
    function showMore(id, n) { more = Object.assign({}, more, { [id]: n }) }

    // The site's owner (their own comments say so) can give others a title
    // and a frame, on the website.
    readonly property bool ownerHere: Account.signedIn && comments.some(c => mine(c) && c.user.isOwner === true)

    // The reader's own comments can be edited and deleted; others' reported.
    function mine(c) { return Account.signedIn && !c.gone && !!c.user && (c.mine ?? (!c.anonymous && c.user.username === Account.user.username)) }
    // Someone with a page of their own.
    function known(c) { return !c.gone && !c.anonymous && !!c.user && c.user.username !== "[deleted]" }
    function save(c, body) {
        if (!body.trim() || posting) return null
        postTask = Account.request("PATCH", "/api/comments", { commentId: c.id, body: body.trim() })
        postTask.finished.connect(() => { discussion.editing = ""; discussion.refresh() })
        postTask.failed.connect((message) => Router.toast(message, "error"))
        return postTask
    }
    function remove(c) {
        const task = Account.request("DELETE", "/api/comments?commentId=" + encodeURIComponent(c.id))
        task.finished.connect(() => { Router.toast(qsTr("Comment deleted"), "success"); discussion.refresh() })
        task.failed.connect((message) => Router.toast(message, "error"))
    }
    function report(c, reason) {
        const task = Account.request("PATCH", "/api/comments", { commentId: c.id, reason: reason })
        task.finished.connect(() => { Router.toast(qsTr("Reported. Thank you."), "success"); discussion.refresh() })
        task.failed.connect((message) => Router.toast(message, "error"))
    }
    property var pendingDelete: null
    ActionMenu { id: commentMenu }
    LazyPanel {
        id: deleteConfirm
        ConfirmDialog {
            heading: qsTr("Delete this comment?")
            message: qsTr("It shows as deleted for everyone; replies to it stay.")
            confirmText: qsTr("Delete")
            destructive: true
            onConfirmed: if (discussion.pendingDelete) discussion.remove(discussion.pendingDelete)
        }
    }
    function openMenu(c, anchor) {
        if (!Account.signedIn || c.gone || c.hidden) return
        if (mine(c)) {
            commentMenu.openAt(anchor, 0, anchor.height, [
                { text: qsTr("Edit"), icon: "pencil", run: () => { discussion.replyTo = ""; discussion.editing = c.id } },
                { text: qsTr("Delete"), icon: "trash", danger: true, run: () => { discussion.pendingDelete = c; deleteConfirm.open() } }
            ])
        } else {
            // Shown in the reader's language; the site keeps the English.
            const reasons = [[qsTr("Spam"), "Spam"], [qsTr("Abuse or harassment"), "Abuse or harassment"],
                             [qsTr("Unmarked spoilers"), "Spoilers without a warning"], [qsTr("Piracy links"), "Links to pirated copies"]]
            const items = [{ text: qsTr("Report this comment for"), icon: "triangle-alert", enabled: false }]
                .concat(reasons.map(r => ({ text: r[0], run: () => discussion.report(c, r[1]) })))
            if (discussion.ownerHere && c.user.id)
                items.unshift({ text: qsTr("Give a title or frame…"), icon: "sparkles",
                                run: () => Qt.openUrlExternally(Account.site + "/owner/users/" + c.user.id) })
            commentMenu.openAt(anchor, 0, anchor.height, items)
        }
    }

    // Each comment with its replies. The site leaves out deleted ones: what
    // was said under one is kept under a mark where it was.
    readonly property var roots: {
        const under = {}, there = {}, lost = []
        for (const c of comments) there[c.id] = true
        for (const c of comments) {
            const parent = c.parentId || ""
            if (parent && !there[parent] && !under[parent]) lost.push(parent)
            ;(under[parent] = under[parent] || []).push(c)
        }
        const mineFirst = (list) => wrote.length ? list.filter(c => wrote.includes(c.id)).concat(list.filter(c => !wrote.includes(c.id))) : list
        const grow = (c) => {
            const kids = mineFirst(under[c.id] || []).map(grow)
            return { c: c, kids: kids, all: kids.reduce((n, kid) => n + 1 + kid.all, 0) }
        }
        return mineFirst(under[""] || []).map(grow).concat(lost.map(id => grow({ id: id, gone: true, user: { username: "" } })))
    }

    // What it is of has changed: asked for again, once it is in sight.
    readonly property string subject: [media, title, comickHid, anilistId, unit].join("\n")
    property string askedFor: ""
    function follow() {
        if (!active || !title || askedFor === subject) return
        askedFor = subject
        load()
    }
    onSubjectChanged: Qt.callLater(follow)
    onActiveChanged: follow()
    Component.onCompleted: follow()

    // ------------------------------------------------------------ heading
    Item {
        width: parent.width
        height: 40
        visible: headingText.text.length > 0
        Text {
            id: headingText
            anchors.verticalCenter: parent.verticalCenter
            // (In a panel with a title of its own: how many there are.)
            text: discussion.heading || (discussion.count > 1 ? qsTr("%1 comments").arg(discussion.count) : "")
            color: discussion.look.ink
            font.family: Theme.fontDisplay
            font.pixelSize: Math.round(18 * Theme.textScale)
            font.weight: Font.DemiBold
        }
        Text {
            anchors.left: headingText.right
            anchors.leftMargin: 8
            anchors.baseline: headingText.baseline
            text: discussion.about
            color: discussion.look.faint
            font.family: Theme.fontSans
            font.pixelSize: Theme.textSm
        }
        ToolWord {
            id: order
            visible: discussion.comments.length > 1
            anchors.right: parent.right
            anchors.rightMargin: -6
            ink: discussion.look.soft
            lit: discussion.look.ink
            readonly property var ways: [{ id: "TOP", text: qsTr("Top") }, { id: "NEW", text: qsTr("New") }, { id: "CONTROVERSIAL", text: qsTr("Controversial") }]
            text: (ways.find(w => w.id === discussion.sort) || ways[0]).text
            onClicked: commentMenu.openAt(order, 0, order.height, ways.map(w => ({ text: w.text, checked: w.id === discussion.sort, run: () => {
                discussion.sort = w.id
                discussion.wrote = []
                discussion.refresh()
            } })))
        }
    }

    Loader {
        width: parent.width
        active: Account.signedIn && discussion.phase === "ready"
        visible: active
        sourceComponent: CommentBox {
            id: composer
            look: discussion.look
            hint: discussion.comments.length ? qsTr("Add a comment") : qsTr("Be the first to comment")
            busy: discussion.posting && !discussion.replyTo && !discussion.editing
            onSent: (body, anonymous) => {
                const task = discussion.post(body, "", anonymous)
                if (task) task.finished.connect(() => composer.clear())
            }
        }
    }
    AbstractButton {
        id: signIn
        visible: !Account.signedIn && discussion.phase === "ready"
        width: parent.width
        height: 44
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        text: qsTr("Sign in to comment")
        background: Rectangle {
            radius: Theme.roundness > 0 ? 12 : 0
            color: discussion.look.field
            opacity: signIn.pressed ? 0.7 : 1
            border.width: signIn.visualFocus || Theme.eink ? 1 : 0
            border.color: discussion.look.ink
        }
        contentItem: Item {
            Text {
                x: 14
                anchors.verticalCenter: parent.verticalCenter
                text: signIn.text
                color: signIn.hovered ? discussion.look.ink : discussion.look.soft
                font.family: Theme.fontSans
                font.pixelSize: Theme.textMd
            }
            Icon {
                anchors.right: parent.right
                anchors.rightMargin: 14
                anchors.verticalCenter: parent.verticalCenter
                name: "chevron-right"
                size: 16
                color: discussion.look.faint
            }
        }
        onClicked: Router.openSettings("account")
    }

    Repeater {
        model: discussion.phase === "loading" ? 3 : 0
        Shimmer {
            width: discussion.width
            height: 85
            radius: Theme.radiusLg
            color: discussion.look.card
        }
    }
    Text {
        visible: discussion.phase === "error" || discussion.phase === "unavailable"
        width: parent.width
        wrapMode: Text.Wrap
        text: discussion.phase === "unavailable" ? qsTr("This server has no comments. They are on scancore.onl.")
                                                 : qsTr("Comments could not be loaded. ") + discussion.problem
        color: discussion.look.soft
        font.family: Theme.fontSans
        font.pixelSize: Theme.textMd
    }
    TalkWord {
        visible: discussion.phase === "error"
        x: -8
        look: discussion.look
        strong: true
        text: qsTr("Try again")
        onClicked: discussion.load()
    }

    // The first ones until more are asked for (there can be 200).
    property int shownRoots: 12
    Repeater {
        model: discussion.phase === "ready" ? Math.min(discussion.roots.length, discussion.shownRoots) : 0
        CommentThread {
            required property int index
            talk: discussion
            node: discussion.roots[index] || discussion.nobody
            width: discussion.width
        }
    }
    TalkWord {
        visible: discussion.phase === "ready" && discussion.roots.length > discussion.shownRoots
        x: -8
        look: discussion.look
        text: qsTr("Show more comments (%1)").arg(discussion.roots.length - discussion.shownRoots)
        onClicked: discussion.shownRoots += 20
    }
}
