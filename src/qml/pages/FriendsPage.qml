import QtQuick
import Scancore

// Friends: who asks to be one, what they sent, who they are, and what they
// read and watched by day; and the lists shared from here.
Item {
    id: page
    objectName: "friendsPage"
    readonly property bool signedIn: Account.signedIn
    readonly property bool wide: width >= 880
    readonly property bool lonely: Social.loaded && !Social.friends.length && !(Social.people.received || []).length && !Social.gifts.length && !lists.length
    property var events: []
    property string older: ""
    property bool looked: false
    property var lists: []
    property bool more: false
    property string problem: ""

    // ------------------------------------------------ what they did
    // By person and day, a title once in each: [{key, person, at, did}].
    readonly property var days: {
        const order = [], found = {}
        for (const e of events) {
            const day = new Date(e.at).toDateString(), key = e.user.id + day, item = e.payload || {}
            let group = found[key]
            if (!group) { group = found[key] = { key: key, person: e.user, at: e.at, did: [], titles: {} }; order.push(group) }
            const title = [e.type, item.source, item.sourceUrl, item.title].join("|")
            let one = group.titles[title]
            if (!one) { one = group.titles[title] = { item: item, type: e.type, times: 0, last: e }; group.did.push(one) }
            one.times += Number(item.count || 1)
        }
        return order.map(g => ({ key: g.key, person: g.person, at: g.at, did: g.did.map(o => ({ item: o.item, last: o.last, what: said(o.type, o.item, o.times) })) }))
    }
    function said(type, item, times) {
        const unit = String(item.unit || "").replace(/^(Chapter|Episode|Volume|Season) /, w => w.toLowerCase())
        if (type === "shared") return unit === "1" ? qsTr("Shared a list, 1 title") : qsTr("Shared a list, %1 titles").arg(unit)
        if (times > 1) return type === "watched" ? qsTr("Watched %1 episodes").arg(times) : qsTr("Read %1 chapters").arg(times)
        return type === "watched" ? (unit ? qsTr("Watched %1").arg(unit) : qsTr("Watched")) : unit ? qsTr("Read %1").arg(unit) : qsTr("Read")
    }
    function when(iso) {
        const then = new Date(iso), days = Math.round((new Date(new Date().toDateString()) - new Date(then.toDateString())) / 86400000)
        return days > 0 ? Social.ago(iso) : (Date.now() - then.getTime()) < 6 * 3600000 ? Social.ago(iso) : qsTr("today")
    }
    function heart(event, on) {
        const put = (hearts, hearted) => { page.events = page.events.map(e => e.id === event.id ? Object.assign({}, e, { hearts, hearted }) : e) }
        put(Math.max(0, event.hearts + (on ? 1 : -1)), on)
        Social.ask(on ? "POST" : "DELETE", "/api/app/activity/" + event.id + "/heart", {}, r => put(r.hearts, r.hearted), e => { put(event.hearts, event.hearted); Router.toast(e, "error") })
    }
    function openTitle(item, cover) {
        if (item.code) Router.openSharedList(item.code)
        else if (item.source || item.sourceUrl || item.media) Social.open(item, cover)
    }

    // ------------------------------------------------ asked of the site
    function refresh() {
        if (!signedIn) return
        problem = ""
        Social.refresh()
        Social.ask("GET", "/api/app/activity", null, r => { page.events = r.events || []; page.older = page.last(); page.looked = true }, e => { page.looked = true; page.problem = e })
        loadLists()
    }
    function loadLists() { Social.ask("GET", "/api/app/lists", null, r => { page.lists = r.lists || [] }, () => {}) }
    function last() { return events.length ? events[events.length - 1].at : "" }
    function loadOlder() {
        if (!older || more) return
        more = true
        const from = older
        Social.ask("GET", "/api/app/activity?before=" + encodeURIComponent(from), null, r => {
            const had = {}
            for (const e of page.events) had[e.id] = true
            const come = (r.events || []).filter(e => !had[e.id])
            page.events = page.events.concat(come)
            page.older = come.length ? page.last() : ""
            page.more = false
        }, () => { page.more = false })
    }
    readonly property string who: Social.who
    onWhoChanged: { events = []; lists = []; older = ""; looked = false; more = false; Qt.callLater(refresh) }
    Component.onCompleted: refresh()
    // What friends sent has been seen once it was on the screen a moment.
    Timer { interval: 2500; running: page.visible && Social.unseen > 0 && Qt.application.state === Qt.ApplicationActive; onTriggered: Social.seeGifts() }

    // ------------------------------------------------ lists
    function linkFor(code) { return String(Account.site).replace(/\/$/, "") + "/lists/" + code }
    function copyLink(code) { App.copy(linkFor(code)); Router.toast(qsTr("Link copied"), "success") }
    property var entriesTask: null
    // A library list, as the site keeps it.
    function shareList(list, media) {
        const task = Library.entries(media, true)
        entriesTask = task
        task.finished.connect(entries => {
            const chosen = entries.filter(e => Router.onList(e, list.value))
            if (!chosen.length) { Router.toast(qsTr("That list is empty."), "info"); return }
            Social.ask("POST", "/api/app/lists", { title: list.label, items: chosen.slice(0, 500).map(e => ({ title: e.title, media: e.media, source: e.source || "",
                sourceUrl: e.sourceUrl || "", cover: e.cover || "", anilistId: Router.anilistIdOf(e) })) }, r => { page.copyLink(r.code); page.loadLists() })
        })
    }
    function listsToShare() {
        const names = { comic: qsTr("Comics"), novel: qsTr("Novels"), anime: qsTr("Shows") }
        const of = (media) => Router.libraryCategories(media).filter(c => c.value !== "all" && c.value !== "").map(c => ({ text: c.label, run: () => page.shareList(c, media) }))
        const shown = ["comic", "novel", "anime"].filter(m => Router.sectionShown({ comic: "comics", novel: "novels", anime: "anime" }[m]))
        return shown.length === 1 ? of(shown[0]) : shown.map(m => ({ text: names[m], icon: { comic: "image", novel: "book-open", anime: "tv" }[m], run: () => head.openMore(of(m)) }))
    }
    function listMenu(list, anchor, x, y) {
        menu.openAt(anchor, x, y, [{ text: qsTr("Copy link"), icon: "link", run: () => page.copyLink(list.code) },
            { text: qsTr("Stop sharing"), icon: "trash", danger: true, run: () => Social.ask("DELETE", "/api/app/lists?code=" + list.code, null, () => page.loadLists()) }])
    }
    ActionMenu { id: menu }
    ConfirmDialog {
        id: linkDialog
        heading: qsTr("Open a shared list")
        asksText: true
        placeholder: qsTr("Link")
        confirmText: qsTr("Open")
        onConfirmed: {
            const code = String(value).trim().replace(/^.*\/lists\//, "").replace(/[^a-zA-Z0-9]/g, "").toLowerCase()
            if (code) Router.openSharedList(code)
        }
    }
    function rows() {
        const p = Social.people, line = (kind, text, icon) => ({ text: text, icon: icon, detail: (p[kind] || []).length ? String(p[kind].length) : "", run: () => Router.showPeople(kind) })
        return [line("sent", qsTr("Requests you sent"), "send"), line("followers", qsTr("Followers"), "users"), line("following", qsTr("Following"), "user-check"),
                line("blocked", qsTr("Blocked"), "shield"), null,
                { text: qsTr("Share what I read"), checked: p.shareActivity === true, run: () => Social.ask("PATCH", "/api/app/friends", { shareActivity: p.shareActivity !== true }, () => Social.refresh()) },
                { text: qsTr("Open a shared list"), icon: "link", run: () => { linkDialog.value = ""; linkDialog.open() } },
                { text: qsTr("Refresh"), icon: "refresh-cw", run: () => page.refresh() }]
    }

    component Requests: Column {
        spacing: 8
        Repeater {
            model: Social.people.received || []
            Rectangle {
                id: ask
                required property var modelData
                width: parent.width
                height: Math.round(72 * Math.max(1, Theme.textScale))
                radius: Math.round(18 * Theme.roundness)
                color: Theme.glass ? "transparent" : Theme.surface
                GlassCard { radius: parent.radius }
                PersonRow {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 8
                    person: ask.modelData
                    detail: qsTr("wants to be friends")
                    background: null
                    ScButton { anchors.verticalCenter: parent.verticalCenter; height: 40; variant: "primary"; text: qsTr("Accept"); onClicked: Social.change(ask.modelData, "accept", () => page.refresh()) }
                    IconButton { anchors.verticalCenter: parent.verticalCenter; iconName: "x"; iconSize: 19; iconColor: Theme.textMuted; tip: qsTr("Decline"); onClicked: Social.change(ask.modelData, "decline") }
                }
            }
        }
    }
    component Lists: Item {
        id: shelf
        property bool stacked: false
        implicitHeight: listHead.height + (page.lists.length ? tiles.height : 0)
        ShelfHead {
            id: listHead
            title: qsTr("Shared lists")
            RoundButton {
                anchors.right: parent.right
                anchors.rightMargin: Theme.gutter - 8
                anchors.verticalCenter: parent.verticalCenter
                filled: false
                background: null
                iconColor: Theme.textMuted
                iconName: "plus"
                tip: qsTr("Share a list")
                onClicked: head.openMore(page.listsToShare())
            }
        }
        Flow {
            id: tiles
            y: listHead.height
            x: Theme.gutter
            width: parent.width - 2 * x
            spacing: 10
            Repeater {
                model: page.lists
                ListTile {
                    id: tile
                    required property var modelData
                    width: Math.floor((tiles.width - 10 * (columns - 1)) / columns)
                    readonly property int columns: Math.max(1, Math.floor((tiles.width + 10) / 190))
                    list: modelData
                    onClicked: Router.openSharedList(modelData.code)
                    onOptions: (x, y) => page.listMenu(modelData, tile, x, y)
                }
            }
        }
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 40
        onContentYChanged: if (page.older && contentY > contentHeight - height * 2) page.loadOlder()

        Column {
            id: column
            y: Theme.compact ? 0 : 20
            width: parent.width
            TabHead {
                id: head
                title: qsTr("Friends")
                showBack: true
                moreFor: page.signedIn ? page.rows : null
                RoundButton { visible: page.signedIn; iconName: "user-plus"; tip: qsTr("Add a friend"); onClicked: Router.showPeople("find") }
            }
            Item { width: 1; height: 12 }

            StateView {
                visible: !page.signedIn
                width: parent.width
                within: flick
                end: 40
                empty: !page.signedIn
                emptyTitle: qsTr("Friends are on your account")
                actionText: qsTr("Sign in")
                onActed: Router.openSettings("account")
            }
            StateView {
                visible: page.signedIn && (!Social.loaded || page.lonely)
                width: parent.width
                within: flick
                end: 40
                loading: !Social.loaded && !Social.problem
                error: Social.loaded ? "" : Social.problem
                empty: page.lonely
                emptyTitle: qsTr("No friends yet")
                actionText: qsTr("Add a friend")
                onActed: Router.showPeople("find")
                onRetry: page.refresh()
            }

            Item {
                id: body
                visible: page.signedIn && Social.loaded && !page.lonely
                width: parent.width
                height: visible ? Math.max(main.height, aside.visible ? aside.height : 0) : 0
                readonly property real beside: page.wide ? Math.max(372, Math.min(420, Math.round(width * 0.36))) : 0

                Column {
                    id: main
                    width: parent.width - body.beside
                    // (Its shelves run on under what is beside it.)
                    clip: page.wide
                    Requests { visible: !page.wide && (Social.people.received || []).length > 0; x: Theme.gutter; width: parent.width - 2 * x; bottomPadding: 20 }

                    ListView {
                        visible: Social.friends.length > 0
                        width: parent.width
                        height: 64 + 7 + Math.ceil(Theme.textSm * 1.45)
                        orientation: ListView.Horizontal
                        leftMargin: Theme.gutter - 4
                        rightMargin: Theme.gutter
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        maximumFlickVelocity: Motion.flickVelocity
                        flickDeceleration: Motion.flickDeceleration
                        model: Social.friends
                        delegate: FriendFace {
                            required property var modelData
                            person: modelData
                            onClicked: Router.openProfile(modelData.username)
                        }
                    }
                    Item { width: 1; height: 14 }

                    Column {
                        visible: Social.gifts.length > 0
                        width: parent.width
                        spacing: 4
                        bottomPadding: 14
                        ShelfHead { title: qsTr("Sent to you"); note: Social.gifts.length > 1 ? String(Social.gifts.length) : "" }
                        ListView {
                            id: gifts
                            width: parent.width
                            height: Math.round(112 * Math.max(1, Theme.textScale))
                            orientation: ListView.Horizontal
                            leftMargin: Theme.gutter
                            rightMargin: Theme.gutter
                            spacing: 10
                            boundsBehavior: Flickable.StopAtBounds
                            maximumFlickVelocity: Motion.flickVelocity
                            flickDeceleration: Motion.flickDeceleration
                            model: Social.gifts
                            delegate: GiftCard {
                                required property var modelData
                                width: Math.min(340, gifts.width - 2 * Theme.gutter - (Social.gifts.length > 1 ? 24 : 0))
                                height: gifts.height
                                gift: modelData
                                onOpened: (item, cover) => Social.open(item, cover)
                                onRemoved: Social.removeGift(modelData.id)
                            }
                        }
                    }

                    Repeater {
                        model: page.days
                        DidRow {
                            required property var modelData
                            width: main.width
                            person: modelData.person
                            at: page.when(modelData.at)
                            did: modelData.did
                            onHearted: (event, on) => page.heart(event, on)
                            onOpened: (item, cover) => page.openTitle(item, cover)
                        }
                    }
                    EmptyLine {
                        x: Theme.gutter
                        visible: page.looked && page.days.length === 0
                        text: page.problem || qsTr("Nothing from them yet")
                    }
                    Item { width: 1; height: 16 }
                    Lists { visible: !page.wide; width: parent.width }
                }
                Column {
                    id: aside
                    visible: page.wide
                    x: main.width
                    width: body.beside
                    spacing: 18
                    Requests { visible: (Social.people.received || []).length > 0; x: Theme.gutter; width: parent.width - 2 * x }
                    Lists { width: parent.width }
                }
            }
        }
    }
    BackToTop { flick: flick }
}
