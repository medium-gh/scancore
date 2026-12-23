import QtQuick
import Scancore

// People in a sheet: the ones who asked, were asked, follow or are followed,
// the friends who read a title, and anyone looked for by username.
SheetDialog {
    id: sheet
    // "find", "received", "sent", "friends", "followers", "following",
    // "blocked" or "readers".
    property string kind: "find"
    property var readers: []
    panelWidth: 440
    gap: 4
    heading: ({ find: qsTr("Add a friend"), received: qsTr("Friend requests"), sent: qsTr("Requests you sent"), friends: qsTr("Friends"),
                followers: qsTr("Followers"), following: qsTr("Following"), blocked: qsTr("Blocked"), readers: qsTr("Friends") })[kind] || ""

    readonly property bool finds: kind === "find"
    property string query: ""
    property var found: []
    property bool looking: false
    property string problem: ""
    property int generation: 0
    readonly property var list: finds ? found : kind === "readers" ? readers.map(r => r.user) : Social.people[kind] || []
    function show(what, given) {
        kind = what
        readers = given || []
        query = ""
        found = []
        problem = ""
        open()
        if (finds && !Theme.touch) field.forceActiveFocus()
        if (what !== "readers" && what !== "find") Social.refresh()
    }
    function look() {
        const text = query.trim().replace(/^@/, ""), mine = ++generation
        problem = ""
        looking = text.length > 1
        if (!looking) { found = []; return }
        Social.ask("GET", "/api/app/friends/search?q=" + encodeURIComponent(text), null,
            r => { if (mine === sheet.generation) { sheet.found = r.people || []; sheet.looking = false } },
            e => { if (mine === sheet.generation) { sheet.problem = e; sheet.looking = false } })
    }
    onQueryChanged: { looking = query.trim().length > 1; later.restart() }
    Timer { id: later; interval: 350; onTriggered: if (sheet.finds) sheet.look() }

    SearchField {
        id: field
        visible: sheet.finds
        width: parent.width
        text: sheet.query
        placeholderText: qsTr("Username")
        onTextEdited: sheet.query = text
        onSubmitted: { later.stop(); sheet.look() }
    }
    Repeater {
        model: sheet.list
        PersonRow {
            id: row
            required property var modelData
            required property int index
            readonly property string rel: sheet.kind === "blocked" ? "blocked" : Social.relationOf(modelData)
            width: parent.width
            person: modelData
            detail: sheet.kind === "readers" ? [sheet.readers[index]?.unit, Social.ago(sheet.readers[index]?.at)].filter(Boolean).join(" · ") : "@" + modelData.username
            onClicked: sheet.close()
            ScButton {
                visible: sheet.kind !== "readers" && sheet.kind !== "following" && row.rel !== "friends" && row.rel !== "" && (row.rel !== "none" || row.modelData.canRequest !== false)
                compact: true
                anchors.verticalCenter: parent.verticalCenter
                variant: row.rel === "none" || row.rel === "incoming" ? "primary" : "secondary"
                text: ({ none: qsTr("Add"), incoming: qsTr("Accept"), requested: qsTr("Cancel"), blocked: qsTr("Unblock") })[row.rel] || ""
                onClicked: Social.change(row.modelData, row.rel === "incoming" ? "accept" : row.rel)
            }
            ScButton {
                visible: sheet.kind === "following"
                compact: true
                anchors.verticalCenter: parent.verticalCenter
                text: qsTr("Unfollow")
                onClicked: Social.follow(row.modelData, false)
            }
            IconButton {
                visible: row.rel === "incoming"
                iconName: "x"
                tip: qsTr("Decline")
                onClicked: Social.change(row.modelData, "decline")
            }
            Icon {
                visible: row.rel === "friends" && sheet.finds
                anchors.verticalCenter: parent.verticalCenter
                name: "user-check"
                size: 19
                color: Theme.textMuted
            }
        }
    }
    EmptyLine {
        visible: sheet.list.length === 0
        text: sheet.problem || (sheet.looking || (!sheet.finds && !Social.loaded) ? "…"
            : sheet.finds ? (sheet.query.trim().length > 1 ? qsTr("Nobody by that name") : "") : qsTr("Nobody"))
    }
}
