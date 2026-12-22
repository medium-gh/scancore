import QtQuick
import QtQuick.Controls.Basic
import Scancore

Item {
    id: page
    objectName: "friendsPage"
    property bool signedIn: Account.signedIn
    readonly property bool followTab: tab === "followers" || tab === "following"
    property string tab: "received"
    property var people: ({friends: [], received: [], sent: []})
    property var events: []
    property var myLists: []
    property var matches: []
    property var pending: []
    property var opened: null
    property string listCodeToOpen: ""
    property string filter: ""
    property string query: ""
    property string problem: ""
    property bool searching: false
    property int generation: 0
    property int revision: 0
    readonly property var displayed: tab === "find" ? matches : tab === "friends"
        ? people.friends.filter(p => [p.username, p.displayName].join(" ").toLowerCase().includes(filter.toLowerCase()))
        : people[tab] || []
    readonly property var rows: {
        const result = displayed.map(person => ({kind:"person", person}))
        if (!displayed.length) result.push({kind:"empty"})
        if (followTab) return result
        result.push({kind:"activity"})
        const days = new Map()
        for (const event of events) {
            const day = new Date(event.at).toLocaleDateString(Qt.locale(), Locale.ShortFormat)
            const key = event.user.id + day
            if (!days.has(key)) days.set(key, {person:event.user, day, series:new Map()})
            const group = days.get(key)
            const item = event.payload || {}
            const series = JSON.stringify([event.type, item.source, item.sourceUrl, item.title])
            if (!group.series.has(series)) group.series.set(series, {kind:"event", person:event.user, type:event.type, item, count:0})
            group.series.get(series).count += Number(item.count || 1)
        }
        for (const group of days.values()) {
            result.push({kind:"day", person:group.person, day:group.day})
            for (const event of group.series.values()) result.push(event)
        }
        if (!days.size) result.push({kind:"quiet"})
        result.push({kind:"lists"})
        for (const list of myLists) result.push({kind:"list", list})
        return result
    }
    Component.onCompleted: {
        mounted = true
        reload()
        if (listCodeToOpen) openList(listCodeToOpen)
    }
    function fetchData(method, path, body, done) {
        const task = Account.request(method, path, body || {})
        pending = pending.concat([task])
        task.finished.connect(r => { pending = pending.filter(t => t !== task); done(r) })
        task.failed.connect(e => { pending = pending.filter(t => t !== task); page.problem = e })
    }
    function reload() {
        if (!signedIn) return
        problem = ""
        const version = ++revision
        fetchData("GET", "/api/app/friends", {}, r => { if (signedIn && version === revision) { people = r; Router.friendRequests = r.received.length } })
        fetchData("GET", "/api/app/activity", {}, r => { if (version === revision) events = r.events })
        fetchData("GET", "/api/app/lists", {}, r => { if (version === revision) myLists = r.lists })
        if (tab === "find") search()
    }
    function send(method,path,body,done) {
        fetchData(method,path,body,r => { if (done) done(r); reload() })
    }
    function search() {
        const text = query.trim()
        const version = ++generation
        searching = false
        if (text.length < 2) { matches = []; return }
        searching = true
        const task = Account.request("GET", "/api/app/friends/search?q=" + encodeURIComponent(text))
        task.finished.connect(r => { if (version === generation) { matches = r.people; searching = false } })
        task.failed.connect(e => { if (version === generation) { problem = e; searching = false } })
    }
    property bool mounted: false
    onSignedInChanged: {
        if (!mounted) return
        if (signedIn) Qt.callLater(reload)
        else {
            ++generation
            ++revision
            Router.friendRequests = 0
            people = {friends:[], received:[], sent:[]}
            events = []; matches = []; myLists = []; opened = null
        }
    }
    onQueryChanged: { ++generation; matches = []; debounce.restart() }
    Timer { id: debounce; interval: 350; onTriggered: page.search() }
    function relation(person) {
        return tab === "received" ? "incoming" : tab === "sent" ? "requested" : tab === "friends" ? "friends" : person.relationship || ""
    }
    function act(person, action) {
        const base = "/api/app/friends/"
        if (action === "none") send("POST", base + "requests", {username:person.username})
        else if (action === "friends") send("DELETE", base + person.id)
        else if (action === "requested") send("DELETE", base + "requests/" + person.id)
        else send("POST", base + "requests/" + person.id + "/" + action)
    }
    function linkFor(code) { return String(Account.site).replace(/\/$/, "") + "/lists/" + code }

    function when(iso) {
        const minutes = Math.round((Date.now() - new Date(iso).getTime()) / 60000)
        if (minutes < 60) return minutes <= 1 ? qsTr("just now") : qsTr("%1 min ago").arg(minutes)
        if (minutes < 1440) return qsTr("%1 h ago").arg(Math.round(minutes / 60))
        return qsTr("%1 days ago").arg(Math.round(minutes / 1440))
    }
    // A library list, as the site keeps it.
    function shareList(category) {
        const task = Library.entries("", true)
        pending = pending.concat([task])
        task.finished.connect((entries) => {
            page.pending = page.pending.filter(t => t !== task)
            const chosen = entries.filter(e => (e.category || "reading") === category.value)
            if (chosen.length === 0) { Router.toast(qsTr("That list is empty."), "info"); return }
            const items = chosen.slice(0, 500).map(e => ({ title: e.title, media: e.media, source: e.source || "",
                                                           sourceUrl: e.sourceUrl || "", cover: e.cover || "",
                                                           anilistId: Router.anilistIdOf(e) }))
            page.send("POST", "/api/app/lists", { title: category.label, items: items }, (result) => {
                App.copy(page.linkFor(result.code))
                Router.toast(qsTr("Shared. The link is copied: %1").arg(page.linkFor(result.code)), "success")
            })
        })
    }
    function openList(text) {
        const code = String(text).trim().replace(/^.*\/lists\//, "").replace(/[^a-zA-Z0-9]/g, "").toLowerCase()
        if (!code) return
        send("GET", "/api/app/lists/" + code, null, (result) => page.opened = result)
    }
    // Every series of the opened list that has an address goes into the
    // library (Reading); the rest are named.
    function addAll() {
        let added = 0, skipped = 0
        for (const item of opened.items) {
            let id = ""
            if (item.media === "anime" && item.anilistId) id = Anime.seriesId(item.anilistId)
            else if (item.media === "novel" && item.sourceUrl) id = Novels.seriesId(item.sourceUrl)
            else if (item.sourceUrl) id = Comics.seriesId(item.sourceUrl)
            // Ids are "<media>:<source>:<address>": a series on none of
            // this app's sources has no source and cannot be added.
            const source = String(id).split(":")[1] || ""
            if (!id || !source) { ++skipped; continue }
            if (!Library.isSaved(id)) {
                Library.save({ id: id, media: item.media, title: item.title, cover: item.cover || "", sourceUrl: item.sourceUrl || "",
                               source: source, extra: item.anilistId ? { anilistId: item.anilistId } : {} })
                if (Library.isSaved(id)) ++added
                else ++skipped
            }
        }
        Router.toast(skipped > 0 ? qsTr("%1 added to your library; %2 could not be found on your sources.").arg(added).arg(skipped)
                     : added === 0 ? qsTr("All of it is in your library already.")
                     : qsTr("%1 added to your library.").arg(added), "success")
    }


    PageHeader {
        id: heading
        title: qsTr("Friends")
        showBack: true
        keepBeside: true
        Loader {
            active: page.signedIn
            sourceComponent: IconButton { iconName: "refresh-cw"; tip: qsTr("Refresh"); onClicked: page.reload() }
        }
    }
    Loader {
        active: !page.signedIn && !page.opened
        anchors.top: heading.bottom
        anchors.bottom: parent.bottom
        width: parent.width
        sourceComponent: StateView {
            empty: true
            emptyTitle: qsTr("Friends are on your account")
            actionText: qsTr("Sign in")
            onActed: Router.openSettings("account")
        }
    }
    Loader {
        active: page.signedIn || !!page.opened
        anchors.top: heading.bottom
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(800, parent.width - Theme.gutter * 2)
        sourceComponent: Item {
            Column {
                id: filters
                width: parent.width
                spacing: 12
                Segmented {
                    width: parent.width
                    fill: true
                    options: [{value:"received",label:qsTr("Requests")}, {value:"friends",label:qsTr("Friends")}, {value:"sent",label:qsTr("Sent")}, {value:"find",label:qsTr("Find")}].concat(page.people.followers !== undefined ? [{value:"followers",label:qsTr("Followers")}, {value:"following",label:qsTr("Following")}] : [])
                    value: page.tab
                    onPicked: v => page.tab = v
                }
                Loader {
                    width: parent.width
                    active: page.tab === "friends" || page.tab === "find"
                    visible: active
                    sourceComponent: SearchField {
                        text: page.tab === "friends" ? page.filter : page.query
                        placeholderText: page.tab === "find" ? qsTr("Username") : qsTr("Search")
                        onTextEdited: if (page.tab === "friends") page.filter = text; else page.query = text
                        onSubmitted: if (page.tab === "find") { debounce.stop(); page.search() }
                    }
                }
                Loader {
                    active: !!page.problem
                    visible: active
                    width: parent.width
                    sourceComponent: SettingRow { title: page.problem; clickable: true; onClicked: page.reload() }
                }
            }
            ListView {
            anchors.top: filters.bottom
            anchors.topMargin: 6
            anchors.bottom: parent.bottom
            width: parent.width
            id: list
            clip: true
            spacing: 6
            bottomMargin: GlassScene.clearance + 36
            model: page.signedIn ? page.rows : [{kind:"lists"}]
            property bool pulled: false
            boundsBehavior: Theme.touch ? Flickable.DragAndOvershootBounds : Flickable.StopAtBounds
            onContentYChanged: if (dragging && contentY < originY - 55) pulled = true
            onDraggingChanged: if (!dragging && pulled) { pulled = false; page.reload() }
            delegate: Loader {
                id: row
                required property var modelData
                width: list.width
                sourceComponent: ({person:personRow, empty:emptyRow, activity:sectionTitle, quiet:emptyRow, day:dayRow, event:eventRow, lists:listsGroup, list:listRow})[modelData.kind]
                Component {
                    id: personRow
                    SettingRow {
                        id: card
                        readonly property var person: row.modelData.person
                        readonly property string rel: page.relation(person)
                        title: person.displayName || person.username
                        description: "@" + person.username + (person.bio ? " · " + person.bio : "")
                        clickable: true
                        onClicked: Router.openProfile(person.username)
                        Row {
                            spacing: 6
                            ProfileAvatar { width: 32; height: width; url: card.person.avatarUrl || ""; name: card.person.username }
                            Loader {
                                active: !page.followTab && card.rel !== "friends" && (card.rel !== "none" || card.person.canRequest !== false)
                                sourceComponent: ScButton {
                                    compact: true
                                    text: card.rel === "incoming" ? qsTr("Accept") : card.rel === "requested" ? qsTr("Cancel") : qsTr("Add friend")
                                    onClicked: page.act(card.person,card.rel === "incoming" ? "accept" : card.rel)
                                }
                            }
                            Loader {
                                active: page.tab === "following"
                                sourceComponent: ScButton {
                                    compact: true
                                    text: qsTr("Unfollow")
                                    onClicked: page.send("DELETE", "/api/app/following/" + card.person.id, {})
                                }
                            }
                            Loader { active: card.rel === "incoming"; sourceComponent: ScButton { compact: true; text: qsTr("Decline"); onClicked: page.act(card.person,"decline") } }
                            Loader { active: card.rel === "friends"; sourceComponent: IconButton {
                                iconName: "ellipsis"; tip: qsTr("More")
                                onClicked: { menu.active = true; menu.item.openAt(this,0,height,[{text:qsTr("Unfriend"),danger:true,run:()=>page.act(card.person,"friends")}]) }
                            } }
                        }
                    }
                }
                Component {
                    id: sectionTitle
                    Text { text: qsTr("Activity"); topPadding: 18; bottomPadding: 4; color: Theme.text; font.family: Theme.fontDisplay; font.pixelSize: Theme.textXl; font.bold: true }
                }
                Component {
                    id: emptyRow
                    StateView {
                        // Under "Activity" a line is enough: the page has more.
                        compact: row.modelData.kind !== "empty"
                        implicitHeight: compact ? 72 : 240
                        loading: !compact && page.searching && page.tab === "find"
                        empty: true
                        emptyTitle: !compact && page.tab === "find" ? (page.query ? qsTr("Nobody by that name") : qsTr("Search by username")) : qsTr("Nothing yet")
                    }
                }
                Component {
                    id: dayRow
                    ScButton {
                        text: (row.modelData.person.displayName || row.modelData.person.username) + " · " + row.modelData.day
                        variant: "plain"; compact: true
                        onClicked: Router.openProfile(row.modelData.person.username)
                    }
                }
                Component {
                    id: eventRow
                    SettingRow {
                        title: row.modelData.item.title || ""
                        description: row.modelData.type === "read" ? qsTr("%1 chapters read").arg(row.modelData.count)
                            : row.modelData.type === "watched" ? qsTr("%1 episodes watched").arg(row.modelData.count) : qsTr("Shared lists")
                        clickable: true
                        onClicked: row.modelData.item.sourceUrl ? Router.openSeries(row.modelData.item) : Router.openProfile(row.modelData.person.username)
                        Loader { active: !!row.modelData.item.cover; sourceComponent: Cover { width: 42; height: 58; source: row.modelData.item.cover } }
                    }
                }
                Component {
                    id: listsGroup
                    SettingsGroup {
                        title: qsTr("Shared lists")
                SettingRow {
                    iconName: "share-2"
                    title: qsTr("Share a list from your library")
                    description: qsTr("Anyone with the link sees it, and can add it all to their library in SCANCORE.")
                    Row {
                        spacing: 8
                        Select {
                            id: listPick
                            model: Router.libraryCategories(App.settings.libraryMedia || "comic")
                            value: "reading"
                        }
                        ScButton {
                            text: qsTr("Share")
                            onClicked: page.shareList(Router.libraryCategories(App.settings.libraryMedia || "comic").find(c => c.value === listPick.value)
                                                      || { value: listPick.value, label: listPick.value })
                        }
                    }
                }
                SettingRow {
                    iconName: "link"
                    title: qsTr("Open a shared list")
                    description: qsTr("Its link or code.")
                    Row {
                        spacing: 8
                        InlineField { id: listCode; width: 200; placeholderText: qsTr("link or code"); onAccepted: page.openList(text) }
                        ScButton { text: qsTr("Open"); enabled: listCode.text.trim().length > 0; onClicked: page.openList(listCode.text) }
                    }
                }
                SettingRow {
                    visible: page.opened !== null
                    iconName: "library"
                    title: page.opened ? page.opened.title : ""
                    description: page.opened ? qsTr("%1 series from @%2: %3").arg(page.opened.items.length).arg(page.opened.owner.username)
                                                   .arg(page.opened.items.slice(0, 4).map(i => i.title).join(", ") + (page.opened.items.length > 4 ? "…" : "")) : ""
                    ScButton { text: qsTr("Add all to my library"); variant: "primary"; onClicked: page.addAll() }
                }

                    }
                }
                Component {
                    id: listRow
                    SettingRow {
                        title: row.modelData.list.title
                        description: qsTr("%1 series · shared %2").arg(row.modelData.list.count).arg(page.when(row.modelData.list.at))
                        Row {
                            spacing: 6
                            ScButton { compact: true; text: qsTr("Copy link"); onClicked: { App.copy(page.linkFor(row.modelData.list.code)); Router.toast(qsTr("Link copied"),"success") } }
                            ScButton { compact: true; text: qsTr("Stop sharing"); onClicked: page.send("DELETE","/api/app/lists?code=" + row.modelData.list.code) }
                        }
                    }
                }
            }
            }
        }
    }
    Loader { id: menu; active: false; sourceComponent: ActionMenu { onClosed: menu.active = false } }
}
