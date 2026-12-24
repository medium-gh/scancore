import QtQuick
import Scancore

// A list of titles someone shared, by its link: what is on it, whose it is,
// and all of it into the library at once.
Item {
    id: page
    objectName: "sharedListPage"
    required property string code
    property var list: null
    property var task: null
    readonly property bool mine: !!list && !!Social.who && list.owner.username === Social.who
    readonly property string link: String(Account.site).replace(/\/$/, "") + "/lists/" + code
    function load() {
        task = Account.request("GET", "/api/app/lists/" + code)
        task.finished.connect(r => page.list = r)
    }
    Component.onCompleted: load()
    // The library's own word for each: what has an address goes in, the
    // rest is said.
    function addAll() {
        let added = 0, skipped = 0
        for (const item of list.items) {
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
    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 40
        Column {
            id: column
            y: Theme.compact ? 0 : 20
            width: parent.width
            spacing: 10
            TabHead {
                title: page.list ? page.list.title : ""
                showBack: true
                note: page.list ? String(page.list.items.length) : ""
                RoundButton { visible: !!page.list; iconName: "plus"; tip: qsTr("Add all to my library"); onClicked: page.addAll() }
                RoundButton { visible: !!page.list; iconName: "link"; tip: qsTr("Copy link"); onClicked: { App.copy(page.link); Router.toast(qsTr("Link copied"), "success") } }
                RoundButton {
                    visible: page.mine
                    iconName: "trash"
                    tip: qsTr("Stop sharing")
                    onClicked: Social.ask("DELETE", "/api/app/lists?code=" + page.code, null, () => { Router.toast(qsTr("Not shared any more"), "info"); Router.back() })
                }
            }
            PersonRow {
                visible: !!page.list && !page.mine
                x: Theme.gutter
                width: Math.min(420, parent.width - 2 * x)
                face: 36
                implicitHeight: 52
                person: page.list ? page.list.owner : ({})
                detail: ""
            }
            CoverGrid {
                items: page.list ? page.list.items : []
                onOpened: (item, cover) => Social.open(item, cover)
            }
            StateView {
                width: parent.width
                within: flick
                end: 40
                task: page.list || page.task?.status === 404 ? null : page.task
                empty: !page.list && !!page.task && !page.task.loading && page.task.status === 404
                emptyTitle: qsTr("Not shared any more")
                onRetry: page.load()
            }
        }
    }
    BackToTop { flick: flick }
}
