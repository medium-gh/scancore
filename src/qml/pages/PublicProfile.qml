import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Someone's profile: who they are, their favourites, and by the word above
// it what is said on it, what they did, what they read and the lists they
// shared, as far as they show it.
Item {
    id: page
    objectName: "publicProfile"
    required property string username
    property var profile: null
    property var task: null
    property bool busy: false
    readonly property bool signedIn: Account.signedIn
    readonly property bool overTop: true
    readonly property real inset: Router.shell?.topInset ?? 0
    readonly property bool self: !!profile && profile.relationship === "self"
    readonly property bool wide: width >= 880
    readonly property string path: "/api/users/" + encodeURIComponent(username)

    // ------------------------------------------------ what it has
    property string tab: ""
    readonly property var tabs: {
        if (!profile) return []
        const all = { comments: qsTr("Comments"), activity: qsTr("Activity"), library: qsTr("Reading"), lists: qsTr("Lists") }
        return (wide ? ["library", "activity", "comments", "lists"] : ["comments", "activity", "library", "lists"])
            .filter(k => k === "comments" ? !!profile.profileComments : k === "lists" ? (profile.lists || []).length > 0 : profile[k] != null)
            .map(k => ({ value: k, label: all[k] }))
    }
    readonly property string selected: tabs.some(t => t.value === tab) ? tab : tabs[0]?.value || ""
    onSelectedChanged: if (selected === "comments" && !commentTask) loadComments()

    function load() {
        const request = Account.request("GET", path)
        task = request
        request.finished.connect(r => { if (task === request) profile = r })
        request.failed.connect(() => { if (task === request) profile = null })
    }
    readonly property string viewer: Account.user.username || ""
    property bool mounted: false
    onViewerChanged: {
        if (!mounted) return
        commentTask = null
        comments = []
        nextComment = ""
        profile = null
        load()
    }
    Component.onCompleted: { mounted = true; load() }

    function act(method, endpoint, data, done) {
        if (busy) return
        busy = true
        const action = Account.request(method, endpoint, data || {})
        action.finished.connect(() => {
            page.busy = false
            Social.refresh()
            if (done) done()
            else page.load()
        })
        action.failed.connect(e => { page.busy = false; Router.toast(e, "error") })
    }
    function relationship(action) {
        const base = "/api/app/friends/"
        if (action === "none") act("POST", base + "requests", { username })
        else if (action === "friends") act("DELETE", base + profile.id)
        else if (action === "requested") act("DELETE", base + "requests/" + profile.id)
        else act("POST", base + "requests/" + profile.id + "/" + action)
    }
    function follow() { act(profile.isFollowing ? "DELETE" : "POST", "/api/app/following/" + profile.id) }
    function share() { App.copy(Account.site + "/u/" + username); Router.toast(qsTr("Copied"), "success") }

    ActionMenu { id: menu }
    function openMore(anchor) {
        const rows = [{ text: qsTr("Copy link"), icon: "link", run: () => share() }]
        if (signedIn && profile && !self) {
            if (profile.relationship === "friends") rows.push({ text: qsTr("Unfriend"), icon: "user", run: () => relationship("friends") })
            rows.push(null, { text: qsTr("Report"), icon: "shield", run: () => Qt.callLater(() => menu.openAt(anchor, 0, anchor.height, [qsTr("Spam"), qsTr("Harassment"), qsTr("Inappropriate content")].map(reason =>
                          ({ text: reason, run: () => page.act("POST", page.path + "/report", { reason }, () => Router.toast(qsTr("Reported"), "success")) })))) },
                      { text: qsTr("Block"), icon: "x", danger: true, run: () => page.act("POST", "/api/app/friends/blocks/" + page.profile.id, {}, () => Router.back()) })
        }
        menu.openAt(anchor, anchor.width - menu.implicitWidth, anchor.height + 6, rows)
    }
    readonly property var socialIcons: ({
        "instagram.com": "social-instagram", "youtube.com": "social-youtube", "youtu.be": "social-youtube", "x.com": "social-x", "twitter.com": "social-x",
        "github.com": "social-github", "discord.com": "social-discord", "discord.gg": "social-discord", "tiktok.com": "social-tiktok",
        "twitch.tv": "social-twitch", "bsky.app": "social-bluesky", "reddit.com": "social-reddit" })
    function hostOf(url) { return String(url).split("/")[2]?.toLowerCase().replace(/^www\./, "") || "" }

    // ------------------------------------------------ what is said
    property var comments: []
    property string nextComment: ""
    property var commentTask: null
    property string commentError: ""
    function loadComments(cursor = "") {
        const request = Account.request("GET", path + "/comments" + (cursor ? "?before=" + cursor : ""))
        commentTask = request
        commentError = ""
        request.finished.connect(r => {
            if (page.commentTask !== request) return
            page.comments = cursor ? page.comments.concat(r.items) : r.items
            page.nextComment = r.next || ""
        })
        request.failed.connect(e => { if (page.commentTask === request) page.commentError = e })
    }
    function changeComment(method, suffix, body, done) {
        if (busy) return
        busy = true
        const request = Account.request(method, path + "/comments" + suffix, body)
        request.finished.connect(() => { page.busy = false; if (done) done(); page.loadComments() })
        request.failed.connect(e => { page.busy = false; page.commentError = e })
    }

    // ------------------------------------------------ what both read
    property var ownTitles: null
    property var ownTask: null
    function nameKey(title) { return String(title || "").toLowerCase().replace(/[\s\-–—:;,.!?'’"“”()\[\]]+/g, "") }
    readonly property bool compares: selected === "library" && !self && !!profile
    onComparesChanged: if (compares && !ownTask) {
        ownTask = Library.entries("", true)
        ownTask.finished.connect(rows => { const o = {}; for (const e of rows) o[page.nameKey(e.title)] = true; page.ownTitles = o })
    }
    readonly property var shelf: profile?.library || []
    readonly property var shared: ownTitles && !self ? shelf.filter(it => ownTitles[nameKey(it.title)]) : []
    readonly property var others: shared.length ? shelf.filter(it => !ownTitles[nameKey(it.title)]) : shelf
    function readOf(it) { return !it.read ? "" : it.media === "anime" ? qsTr("%1 watched").arg(it.read) : qsTr("%1 read").arg(it.read) }

    function didText(event) {
        const item = event.payload || {}, unit = String(item.unit || "").replace(/^(Chapter|Episode|Volume|Season) /, w => w.toLowerCase())
        if (event.eventType === "shared") return unit === "1" ? qsTr("Shared a list, 1 title") : qsTr("Shared a list, %1 titles").arg(unit)
        if (item.count > 1) return event.eventType === "watched" ? qsTr("Watched %1 episodes").arg(item.count) : qsTr("Read %1 chapters").arg(item.count)
        return event.eventType === "watched" ? (unit ? qsTr("Watched %1").arg(unit) : qsTr("Watched")) : unit ? qsTr("Read %1").arg(unit) : qsTr("Read")
    }
    function openEvent(event, cover) {
        const item = event.payload || {}
        if (item.code) Router.openSharedList(item.code)
        else if (event.eventType !== "shared") Social.open(item, cover)
    }
    function heart(event, on) {
        const put = (hearts, hearted) => { page.profile = Object.assign({}, page.profile, { activity: page.profile.activity.map(e => e.id === event.id ? Object.assign({}, e, { hearts, hearted }) : e) }) }
        put(event.hearts + (on ? 1 : -1), on)
        Social.ask(on ? "POST" : "DELETE", "/api/app/activity/" + event.id + "/heart", {}, r => put(r.hearts, r.hearted), e => { put(event.hearts, event.hearted); Router.toast(e, "error") })
    }

    LazyPanel { id: favourites; FavouritesSheet { onSaved: list => { page.profile = Object.assign({}, page.profile, { favourites: list }) } } }
    // One's own as they are changed anywhere (a character's sheet).
    Connections {
        target: Social
        function onStarsChanged() { if (page.self && page.profile && Social.stars) page.profile = Object.assign({}, page.profile, { characters: Social.stars }) }
    }
    LazyPanel { id: characters; CharactersSheet { onSaved: list => { page.profile = Object.assign({}, page.profile, { characters: list }) } } }

    component Figure: Column {
        property string value
        property string name
        Text { text: parent.value; color: Theme.text; font.family: Theme.fontDisplay; font.pixelSize: Math.round(20 * Theme.textScale); font.weight: Font.DemiBold }
        Text { text: parent.name; color: Theme.textMuted; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
    }
    component Figures: Flow {
        readonly property var stats: page.profile?.stats
        function big(n) { return Number(n || 0).toLocaleString(Router.locale, "f", 0) }
        spacing: page.wide ? 34 : 26
        Figure { visible: !!parent.stats; value: parent.big(parent.stats?.series); name: qsTr("Series") }
        Figure { visible: !!parent.stats; value: parent.big(parent.stats?.chapters); name: qsTr("Chapters") }
        Figure { visible: Number(parent.stats?.hours) > 0; value: qsTr("%1 h").arg(parent.big(parent.stats?.hours)); name: qsTr("This year") }
        Figure { visible: page.profile?.followerCount !== undefined; value: parent.big(page.profile?.followerCount); name: qsTr("Followers") }
        Figure { visible: !page.profile?.stats && page.profile?.followingCount !== undefined; value: parent.big(page.profile?.followingCount); name: qsTr("Following") }
    }
    component Links: Row {
        spacing: 8
        Repeater {
            model: page.profile?.links || []
            RoundButton {
                required property var modelData
                diameter: 48
                iconName: page.socialIcons[page.hostOf(modelData.url)] || "globe"
                tip: modelData.label || page.hostOf(modelData.url)
                onClicked: App.openUrl(modelData.url)
            }
        }
    }
    // What can be done with them. `across`: the buttons share the line.
    component Doing: Row {
        id: doing
        property bool across: false
        readonly property string rel: page.profile?.relationship || "none"
        readonly property bool asks: page.signedIn && !page.self && (rel !== "none" || !!page.profile?.canRequest)
        readonly property bool follows: page.signedIn && !page.self && page.profile?.isFollowing !== undefined
        readonly property int buttons: (asks ? 1 : 0) + (follows ? 1 : 0) + (page.self ? 1 : 0)
        readonly property real room: links.visible ? width - links.width - spacing : width
        readonly property real each: buttons ? (room - (buttons - 1) * spacing - (no.visible ? no.width + spacing : 0)) / buttons : 0
        spacing: 10
        enabled: !page.busy
        ScButton {
            visible: page.self
            height: 48
            width: doing.across ? doing.each : implicitWidth
            text: qsTr("Edit profile")
            variant: "primary"
            onClicked: Router.openSettings("account")
        }
        ScButton {
            visible: doing.asks
            height: 48
            width: doing.across ? doing.each : implicitWidth
            iconName: ({ none: "user-plus", incoming: "check", friends: "user-check" })[doing.rel] || ""
            text: ({ none: qsTr("Add friend"), requested: qsTr("Requested"), incoming: qsTr("Accept"), friends: qsTr("Friends") })[doing.rel] || ""
            variant: doing.rel === "incoming" || doing.rel === "none" ? "primary" : "secondary"
            onClicked: doing.rel === "friends" ? menu.openAt(this, 0, height + 6, [{ text: qsTr("Unfriend"), danger: true, run: () => page.relationship("friends") }])
                : page.relationship(doing.rel === "incoming" ? "accept" : doing.rel)
        }
        RoundButton { id: no; visible: doing.rel === "incoming" && doing.asks; diameter: 48; iconName: "x"; tip: qsTr("Decline"); onClicked: page.relationship("decline") }
        ScButton {
            visible: doing.follows
            height: 48
            width: doing.across ? doing.each : implicitWidth
            text: page.profile?.isFollowing ? qsTr("Following") : qsTr("Follow")
            onClicked: page.follow()
        }
        Links { id: links; visible: doing.across ? (page.profile?.links || []).length === 1 : (page.profile?.links || []).length > 0 }
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        anchors.topMargin: -page.inset
        contentHeight: column.height + 40

        Column {
            id: column
            width: parent.width
            visible: !!page.profile

            ProfileHeader {
                id: head
                width: parent.width
                full: true
                inset: page.inset
                user: page.profile || ({})
                beside: [Doing { visible: page.wide }]

                Item {
                    readonly property bool side: page.wide
                    width: parent.width
                    height: Math.max(bio.text ? bio.implicitHeight : 0, side ? beside.implicitHeight : 0)
                    visible: height > 0
                    Text {
                        id: bio
                        width: parent.side ? Math.min(620, parent.width - beside.width - 48) : parent.width
                        visible: text.length > 0
                        text: String(page.profile?.bio || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
                            .replace(/https:\/\/[^\s"'<>]+/g, u => '<a href="' + u + '">' + u + '</a>').replace(/\n/g, "<br>")
                        textFormat: Text.StyledText
                        onLinkActivated: url => App.openUrl(url)
                        wrapMode: Text.Wrap
                        color: Theme.mix(Theme.text, Theme.textMuted, 0.3)
                        linkColor: Theme.accent
                        font.family: Theme.fontSans
                        font.pixelSize: Math.round(15 * Theme.textScale)
                        lineHeight: 1.2
                        HoverHandler { enabled: !!bio.hoveredLink; cursorShape: Qt.PointingHandCursor }
                    }
                    // (In one row, as wide as it is.)
                    Figures { id: beside; visible: parent.side; anchors.right: parent.right; width: page.wide ? Array.from(children).reduce((w, f) => f.visible ? w + f.implicitWidth + (w ? spacing : 0) : w, 0) : parent.width }
                }
                Figures { visible: !page.wide; width: parent.width; topPadding: 2 }
                Doing { visible: !page.wide && buttons > 0; across: true; width: parent.width; topPadding: 4 }
                Links { visible: !page.wide && (page.profile?.links || []).length > 0 && ((page.profile?.links || []).length > 1 || !page.signedIn) }
            }

            // ------------------------------------------------ favourites
            Item { width: 1; height: picks.visible ? 20 : 0 }
            Column {
                id: picks
                readonly property var list: page.profile?.favourites || []
                visible: list.length > 0 || (page.self && page.profile?.favourites !== undefined)
                width: parent.width
                spacing: 6
                ShelfHead {
                    title: qsTr("Favourites")
                    quiet: page.self ? (picks.list.length ? qsTr("Change") : qsTr("Choose")) : ""
                    onQuietAction: favourites.get().show(picks.list)
                }
                ListView {
                    visible: picks.list.length > 0
                    width: parent.width
                    height: Math.round(cardWidth * 1.48)
                    readonly property real cardWidth: page.wide ? 118 : 96
                    orientation: ListView.Horizontal
                    leftMargin: Theme.gutter
                    rightMargin: Theme.gutter
                    spacing: 12
                    clip: false
                    boundsBehavior: Flickable.StopAtBounds
                    maximumFlickVelocity: Motion.flickVelocity
                    flickDeceleration: Motion.flickDeceleration
                    model: picks.list
                    delegate: TitleButton {
                        id: pick
                        required property var modelData
                        item: modelData
                        width: ListView.view.cardWidth
                        height: ListView.view.height
                        radius: Theme.radiusCover
                        picture: face
                        hasMenu: false
                        onOpened: (item, cover) => Social.open(item, cover)
                        background: null
                        contentItem: Cover {
                            id: face
                            radius: Theme.radiusCover
                            source: pick.modelData.cover || ""
                            referer: pick.referer
                            title: pick.modelData.title
                            titleSize: 11
                            titleMargin: 8
                            scale: pick.pressed ? 0.97 : 1
                            Behavior on scale { NumberAnimation { duration: Motion.fast; easing.type: Easing.OutQuad } }
                        }
                    }
                }
            }

            // ------------------------------------------------ characters
            Item { width: 1; height: cast.visible ? 20 : 0 }
            Column {
                id: cast
                // (A site that does not know them says nothing of them.)
                readonly property var list: page.profile?.characters || []
                visible: list.length > 0 || (page.self && page.profile?.characters !== undefined)
                width: parent.width
                spacing: 6
                ShelfHead {
                    title: qsTr("Favourite characters")
                    quiet: page.self ? (cast.list.length ? qsTr("Change") : qsTr("Choose")) : loved.more ? qsTr("See all") : ""
                    onQuietAction: characters.get().show(cast.list, page.self)
                }
                CharacterCard {
                    id: loved
                    visible: cast.list.length > 0
                    x: Theme.gutter
                    width: Math.min(880, parent.width - 2 * x)
                    people: cast.list
                }
            }

            // ------------------------------------------------ the words
            Item { width: 1; height: 20 }
            TitleWords {
                id: words
                x: Theme.gutter
                width: parent.width - 2 * x
                height: Math.round(40 * Math.max(1, Theme.textScale))
                size: Math.round((page.wide ? 22 : 20) * Theme.textScale)
                options: page.tabs
                value: page.selected
                onPicked: value => {
                    const order = page.tabs.map(t => t.value)
                    arrive.side(order.indexOf(value) > order.indexOf(page.selected) ? 1 : -1)
                    page.tab = value
                }
            }
            Item { width: 1; height: 6 }
            Arrive { id: arrive }

            Item {
                width: parent.width
                height: said.visible ? said.height : did.visible ? did.height : reads.visible ? reads.height : lists.visible ? lists.height : 0
                opacity: arrive.shown
                transform: Translate { x: arrive.dx; y: arrive.dy }

                Column {
                    id: said
                    visible: page.selected === "comments"
                    x: Theme.gutter
                    width: Math.min(720, parent.width - 2 * x)
                    spacing: 4
                    TextArea {
                        id: draft
                        visible: page.signedIn
                        width: parent.width
                        height: Math.max(48, contentHeight + topPadding + bottomPadding)
                        topPadding: 14
                        bottomPadding: 14
                        leftPadding: 18
                        rightPadding: 56
                        wrapMode: TextEdit.Wrap
                        placeholderText: qsTr("Say something")
                        placeholderTextColor: Theme.textMuted
                        color: Theme.text
                        selectionColor: Theme.alpha(Theme.accent, 0.35)
                        selectedTextColor: Theme.text
                        font.family: Theme.fontSans
                        font.pixelSize: Theme.textMd
                        selectByMouse: true
                        readonly property bool can: !page.busy && text.trim().length > 0 && text.trim().length <= 1000
                        function post() { if (can) page.changeComment("POST", "", { body: text.trim() }, () => { draft.text = ""; draft.focus = false }) }
                        Keys.onPressed: (event) => {
                            if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier))) { post(); event.accepted = true }
                        }
                        background: Rectangle {
                            radius: Math.min(height / 2, Math.round(24 * Theme.roundness))
                            color: Theme.glass ? "transparent" : Theme.surface2
                            border.width: draft.activeFocus ? 1 : 0
                            border.color: Theme.alpha(Theme.text, 0.34)
                            GlassCard { radius: parent.radius; tint: 0.3 }
                        }
                        IconButton {
                            anchors.right: parent.right
                            anchors.rightMargin: 4
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 4
                            diameter: 40
                            iconName: "send"
                            tip: qsTr("Post")
                            visible: draft.text.trim().length > 0
                            enabled: draft.can
                            onClicked: draft.post()
                        }
                    }
                    Text { width: parent.width; visible: !!page.commentError; topPadding: 8; wrapMode: Text.Wrap; text: page.commentError; textFormat: Text.PlainText; color: Theme.danger; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                    Item { width: 1; height: 4 }
                    Repeater {
                        model: page.comments
                        Item {
                            id: comment
                            required property var modelData
                            width: said.width
                            height: Math.max(34, words2.height) + 20
                            AbstractButton {
                                y: 10
                                width: 34
                                height: 34
                                Accessible.name: comment.modelData.username
                                onClicked: Router.openProfile(comment.modelData.username)
                                contentItem: ProfileAvatar { url: comment.modelData.avatarUrl || ""; name: Social.nameOf(comment.modelData) }
                            }
                            Column {
                                id: words2
                                x: 46
                                y: 10
                                width: parent.width - x - (drop.visible ? drop.width : 0)
                                spacing: 3
                                Row {
                                    width: parent.width
                                    spacing: 7
                                    Text {
                                        id: speaker
                                        width: Math.min(implicitWidth, parent.width - when.width - 7)
                                        text: Social.nameOf(comment.modelData)
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: Theme.text
                                        font.family: Theme.fontSans
                                        font.pixelSize: Theme.textMd
                                        font.weight: Font.DemiBold
                                        TapHandler { onTapped: Router.openProfile(comment.modelData.username) }
                                    }
                                    Text { id: when; anchors.baseline: speaker.baseline; text: Social.ago(comment.modelData.createdAt); color: Theme.textFaint; font.family: Theme.fontSans; font.pixelSize: Theme.textSm }
                                }
                                Text {
                                    width: parent.width
                                    text: comment.modelData.body
                                    textFormat: Text.PlainText
                                    wrapMode: Text.Wrap
                                    color: Theme.mix(Theme.text, Theme.textMuted, 0.3)
                                    font.family: Theme.fontSans
                                    font.pixelSize: Math.round(14.5 * Theme.textScale)
                                    lineHeight: 1.15
                                }
                            }
                            IconButton {
                                id: drop
                                visible: !!comment.modelData.canDelete
                                anchors.right: parent.right
                                y: 4
                                iconName: "ellipsis"
                                iconSize: 17
                                tip: qsTr("More")
                                onClicked: menu.openAt(drop, drop.width - menu.implicitWidth, drop.height, [{ text: qsTr("Remove"), icon: "trash", danger: true, run: () => page.changeComment("DELETE", "?id=" + comment.modelData.id, {}) }])
                            }
                        }
                    }
                    EmptyLine { visible: page.comments.length === 0 && !!page.commentTask && !page.commentTask.loading && !page.commentError; text: qsTr("Nothing said yet") }
                    ScButton {
                        visible: !!page.nextComment
                        text: qsTr("Older comments")
                        enabled: !page.commentTask?.loading
                        onClicked: page.loadComments(page.nextComment)
                    }
                }

                Grid {
                    id: did
                    visible: page.selected === "activity"
                    x: Theme.gutter
                    width: parent.width - 2 * x
                    columns: page.wide ? 2 : 1
                    columnSpacing: 32
                    Repeater {
                        model: page.selected === "activity" ? page.profile?.activity || [] : []
                        DayLine {
                            id: event
                            required property var modelData
                            width: (did.width - (did.columns - 1) * did.columnSpacing) / did.columns
                            item: modelData.payload || ({})
                            hasMenu: false
                            detail: page.didText(modelData)
                            tail: Social.ago(modelData.createdAt)
                            onOpened: (item, cover) => page.openEvent(modelData, cover)
                            HeartWord {
                                visible: event.modelData.hearts !== undefined && (!own || count > 0)
                                on: event.modelData.hearted === true
                                count: event.modelData.hearts || 0
                                own: page.self
                                onTurned: on => page.heart(event.modelData, on)
                            }
                        }
                    }
                    EmptyLine { visible: page.selected === "activity" && !(page.profile?.activity || []).length; text: qsTr("Nothing yet") }
                }

                Column {
                    id: reads
                    visible: page.selected === "library"
                    width: parent.width
                    spacing: 10
                    topPadding: 4
                    ShelfHead { visible: page.shared.length > 0; title: qsTr("In common"); note: String(page.shared.length) }
                    CoverGrid {
                        visible: page.shared.length > 0
                        items: page.selected === "library" ? page.shared : []
                        showStatus: false
                        subtitleFor: page.readOf
                        onOpened: (item, cover) => Social.open(item, cover)
                    }
                    ShelfHead { visible: page.shared.length > 0 && page.others.length > 0; title: qsTr("Everything else") }
                    CoverGrid {
                        items: page.selected === "library" ? page.others : []
                        showStatus: false
                        subtitleFor: page.readOf
                        onOpened: (item, cover) => Social.open(item, cover)
                    }
                    EmptyLine { visible: page.shelf.length === 0; text: qsTr("Nothing yet") }
                }

                Flow {
                    id: lists
                    visible: page.selected === "lists"
                    x: Theme.gutter
                    width: parent.width - 2 * x
                    spacing: 10
                    topPadding: 4
                    Repeater {
                        model: page.selected === "lists" ? page.profile?.lists || [] : []
                        ListTile {
                            required property var modelData
                            width: page.wide ? 240 : Math.floor((lists.width - 10) / 2)
                            list: modelData
                            onClicked: Router.openSharedList(modelData.code)
                        }
                    }
                }
            }
        }
        StateView {
            visible: !page.profile
            width: parent.width
            within: flick
            end: 40
            task: page.profile || page.task?.status === 404 ? null : page.task
            empty: !page.profile && !!page.task && !page.task.loading && page.task.status === 404
            emptyTitle: qsTr("Profile not found")
            onRetry: page.load()
        }
    }

    DetailsBar {
        id: bar
        y: -page.inset
        inset: page.inset
        title: page.profile ? page.profile.displayName || page.profile.username : ""
        overArt: !!page.profile
        ground: Math.max(0, Math.min(1, (flick.contentY - (head.bannerHeight - bar.height - 30)) / 40))
        named: page.profile ? Math.max(0, Math.min(1, (flick.contentY - (head.nameEnd - bar.height - 34)) / 30)) : 0
        offersMore: !!page.profile
        onMore: anchor => page.openMore(anchor)
    }
    BackToTop { flick: flick }
}
