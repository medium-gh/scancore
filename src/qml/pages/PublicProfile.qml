import QtQuick
import QtQuick.Controls.Basic
import Scancore

Item {
    id: page
    objectName: "publicProfile"
    required property string username
    property var profile: null
    property var task: null
    property bool signedIn: Account.signedIn
    property bool busy: false
    property string tab: ""
    readonly property string path: "/api/users/" + encodeURIComponent(username)
    readonly property var tabs: [
        {value:"activity", label:qsTr("Activity")},
        {value:"lists", label:qsTr("Lists")},
        {value:"library", label:qsTr("Reading")}
    ].filter(t => profile?.[t.value] != null)
    readonly property string selected: tabs.some(t => t.value === tab) ? tab : tabs[0]?.value || ""
    property bool mounted: false
    function load() {
        const request = Account.request("GET", path)
        task = request
        request.finished.connect(r => { if (task === request) profile = r })
        request.failed.connect(() => { if (task === request) profile = null })
    }
    readonly property string viewer: Account.user.username || ""
    onViewerChanged: {
        if (!mounted) return
        profile = null
        load()
    }
    Component.onCompleted: { mounted = true; load() }
    function act(method, endpoint, data) {
        if (busy) return
        busy = true
        const action = Account.request(method, endpoint, data || {})
        action.finished.connect(() => {
            page.busy = false
            if (endpoint.includes("/blocks/")) Router.back()
            else if (endpoint.endsWith("/report")) Router.toast(qsTr("Reported"), "success")
            else page.load()
        })
        action.failed.connect(e => { page.busy = false; Router.toast(e, "error") })
    }
    function relationship(action) {
        const base = "/api/app/friends/"
        if (action === "none") act("POST", base + "requests", {username})
        else if (action === "friends") act("DELETE", base + profile.id)
        else if (action === "requested") act("DELETE", base + "requests/" + profile.id)
        else act("POST", base + "requests/" + profile.id + "/" + action)
    }
    function menu(anchor, reporting) {
        const items = [{text:qsTr("Share profile"), icon:"share-2", run:() => {
            App.copy(Account.site + "/u/" + username)
            Router.toast(qsTr("Copied"), "success")
        }}]
        if (signedIn && profile.relationship !== "self") {
            if (profile.relationship === "friends") items.push({text:qsTr("Unfriend"), run:() => relationship("friends")})
            items.push({text:qsTr("Block"), danger:true, run:() => act("POST", "/api/app/friends/blocks/" + profile.id)})
            items.push({text:qsTr("Report"), run:() => Qt.callLater(() => menu(anchor,true))})
        }
        const reasons = [qsTr("Spam"), qsTr("Harassment"), qsTr("Inappropriate content")]
        actions.active = true
        actions.item.openAt(anchor, 0, anchor.height, reporting ? reasons.map(reason => ({text:reason, run:() => act("POST", path + "/report", {reason})})) : items)
    }
    Loader {
        id: actions
        active: false
        sourceComponent: ActionMenu { onClosed: Qt.callLater(() => { if (actions.item && !actions.item.visible) actions.active = false }) }
    }
    PageHeader {
        id: heading
        title: qsTr("Profile")
        showBack: true
        keepBeside: true
        Loader {
            active: !!page.profile
            sourceComponent: IconButton { iconName: "ellipsis"; tip: qsTr("More"); onClicked: page.menu(this, false) }
        }
    }
    Loader {
        anchors.top: heading.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 2 * Theme.gutter, 790)
        active: !page.profile
        sourceComponent: Column {
            spacing: 14
            Loader {
                width: parent.width
                visible: active
                active: !!page.task?.loading
                sourceComponent: Column {
                    spacing: 14
                    Rectangle { width: parent.width; height: width / 3; radius: Theme.radiusLg; color: Theme.surface2 }
                    Rectangle { width: parent.width * 0.5; height: 26; radius: 8; color: Theme.surface2 }
                    Rectangle { width: parent.width * 0.8; height: 16; radius: 6; color: Theme.surface2 }
                }
            }
            Loader {
                active: !!page.task && !page.task.loading
                width: parent.width
                sourceComponent: Column {
                    spacing: 14
                    Text { width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: page.task.status === 404 ? qsTr("Profile not found") : page.task.error; color: Theme.text; font.family: Theme.fontSans }
                    ScButton { text: qsTr("Retry"); onClicked: page.load() }
                }
            }
        }
    }
    Loader {
        active: !!page.profile
        anchors.top: heading.bottom
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width - 2 * Theme.gutter, 790)
        sourceComponent: ListView {
            id: list
            readonly property var person: page.profile || ({})
            model: person[page.selected] || []
            clip: true
            spacing: 8
            bottomMargin: GlassScene.clearance + 32
            header: Column {
                width: list.width
                spacing: 14
                ProfileHeader {
                    width: parent.width
                    user: list.person
                    Text {
                        width: parent.width
                        text: [list.person.pronouns, qsTr("Joined %1").arg(list.person.joined || "")].filter(Boolean).join(" · ")
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        font.family: Theme.fontSans
                        color: Theme.textMuted
                    }
                    Loader {
                        active: !!list.person.bio
                        width: parent.width
                        sourceComponent: Text {
                            text: String(list.person.bio || "").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/https:\/\/[^\s"'<>]+/g, u => '<a href="' + u + '">' + u + '</a>').replace(/\n/g,"<br>")
                            textFormat: Text.StyledText
                            onLinkActivated: url => App.openUrl(url)
                            wrapMode: Text.Wrap
                            color: Theme.text
                            linkColor: Theme.accent
                            font.family: Theme.fontSans
                            font.pixelSize: Theme.textMd
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: 8
                        Repeater {
                            model: list.person.links || []
                            delegate: ScButton {
                                required property var modelData
                                text: modelData.label || String(modelData.url).split("/")[2]
                                width: Math.min(implicitWidth, list.width)
                                compact: true
                                iconName: "external-link"
                                onClicked: App.openUrl(modelData.url)
                            }
                        }
                    }
                    Loader {
                        active: !!list.person.stats
                        width: parent.width
                        sourceComponent: Text {
                            text: qsTr("%1 series · %2 chapters · %3 h this year").arg(list.person.stats.series).arg(list.person.stats.chapters).arg(list.person.stats.hours)
                            font.family: Theme.fontSans
                            wrapMode: Text.Wrap
                            color: Theme.textMuted
                        }
                    }
                    Text {
                        visible: list.person.followerCount !== undefined
                        text: qsTr("%1 followers · %2 following").arg(list.person.followerCount ?? 0).arg(list.person.followingCount ?? 0)
                        font.family: Theme.fontSans
                        color: Theme.textMuted
                    }
                    Loader {
                        visible: active
                        active: page.signedIn && list.person.relationship !== "self" && list.person.isFollowing !== undefined
                        sourceComponent: ScButton {
                            enabled: !page.busy
                            text: list.person.isFollowing ? qsTr("Unfollow") : qsTr("Follow")
                            onClicked: page.act(list.person.isFollowing ? "DELETE" : "POST", "/api/app/following/" + list.person.id)
                        }
                    }
                    Loader {
                        active: page.signedIn && list.person.relationship !== "self" && (list.person.relationship !== "none" || !!list.person.canRequest)
                        sourceComponent: Row {
                            spacing: 8
                            enabled: !page.busy
                            ScButton {
                                readonly property string stateKey: list.person.relationship || "none"
                                text: ({none:qsTr("Add friend"),requested:qsTr("Requested"),incoming:qsTr("Accept"),friends:qsTr("Friends") + " ✓"})[stateKey] || ""
                                variant: stateKey === "incoming" || stateKey === "none" ? "primary" : "secondary"
                                onClicked: stateKey === "friends" ? page.menu(this,false) : page.relationship(stateKey === "incoming" ? "accept" : stateKey)
                            }
                            Loader { active: list.person.relationship === "incoming"; sourceComponent: ScButton { text: qsTr("Decline"); onClicked: page.relationship("decline") } }
                        }
                    }
                }
                Loader {
                    visible: active
                    active: page.tabs.length < 3
                    width: parent.width
                    sourceComponent: Text { text: qsTr("Some sections are private."); color: Theme.textMuted; font.family: Theme.fontSans }
                }
                Segmented { width: parent.width; fill: true; options: page.tabs; value: page.selected; onPicked: v => page.tab = v }
                Loader {
                    visible: active
                    active: list.count === 0
                    sourceComponent: Text { text: qsTr("Nothing yet"); color: Theme.textMuted; font.family: Theme.fontSans }
                }
            }
            delegate: SettingRow {
                required property var modelData
                readonly property var entry: modelData.payload || modelData
                width: list.width
                title: entry.title || ""
                description: [modelData.eventType === "watched" ? qsTr("Watched") : modelData.eventType === "read" ? qsTr("Read") : "", entry.unit, modelData.createdAt ? App.relativeTime(modelData.createdAt) : ""].filter(Boolean).join(" · ")
                clickable: !!modelData.code || !!entry.sourceUrl
                onClicked: {
                    if (modelData.code) Router.push("pages/FriendsPage.qml", {listCodeToOpen:modelData.code})
                    else if (entry.sourceUrl) Router.openSeries(entry)
                }
                Loader { active: !!entry.cover; sourceComponent: Cover { width: 40; height: 54; source: entry.cover } }
            }
        }
    }
}
