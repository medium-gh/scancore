import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Several series of the library shown as one (Library.combine): the seasons
// of a show, each opened on its own.
Item {
    id: page
    objectName: "setPage"
    required property string setId
    // As the library had them, until they are read again.
    property var members: []
    property string title: ""
    property var task: Library.entries("", true)
    readonly property var goesOn: members.length ? Seasons.current(members) : null
    Connections {
        target: page.task
        function onFinished(result) {
            const now = Array.from(result).filter(e => e.setId === page.setId)
            // Taken apart, here or on another device.
            if (now.length < 2) { if (page.StackView.status === StackView.Active) Router.back(); return }
            const as = Seasons.tile(page.setId, now)
            page.members = Router.keep(page.members, as.members)
            page.title = as.title
        }
    }
    property bool stale: false
    Connections {
        target: Library
        function onChanged() { if (page.visible) refresh.restart(); else page.stale = true }
    }
    onVisibleChanged: if (visible && stale) { stale = false; refresh.restart() }
    Timer { id: refresh; interval: 300; onTriggered: page.task = Library.entries("", true) }

    // A show's: the order of its whole family, in and out of the library.
    readonly property int knownId: {
        for (const m of members) {
            if (m.media !== "anime") return 0
            const id = /^anime:anilist:(\d+)$/.exec(m.id)
            const known = id ? Number(id[1]) : Anime.matchOf(m.id).anilistId || 0
            if (known) return known
        }
        return 0
    }
    property string tab: "set"
    property bool orderSeen: false
    onTabChanged: if (tab === "order") orderSeen = true
    WatchOrder {
        id: family
        anilistId: page.knownId
        openId: 0
        likely: true
        wanted: page.orderSeen
        revision: page.members.length ? Library.revision : 0
        onThereChanged: if (!there) page.tab = "set"
    }

    function goOn() {
        const it = goesOn
        if (it.unitKey) Router.resume(Object.assign({}, it, Library.seriesRow(it.id)))
        else Router.openSeries(it, null)
    }

    SmoothFlickable {
        id: flick
        anchors.fill: parent
        contentHeight: column.height + 60
        Column {
            id: column
            y: Theme.compact ? 0 : 20
            width: parent.width
            spacing: 10
            TabHead {
                title: page.title
                showBack: true
                note: String(page.members.length)
                moreFor: () => [{ text: qsTr("Rename"), icon: "pencil", run: () => { naming.value = page.title; naming.open() } },
                                { text: qsTr("Separate"), icon: "layers", run: () => Library.separate(page.members.map(m => m.id)) }]
                RoundButton {
                    visible: !!page.goesOn && !Seasons.done(page.goesOn)
                    iconName: "play"
                    tip: page.goesOn && page.goesOn.media === "anime" ? qsTr("Continue watching") : qsTr("Continue reading")
                    onClicked: page.goOn()
                }
            }
            DetailsTabs {
                visible: family.there
                model: [{ key: "set", label: qsTranslate("AnimeDetails", "Seasons"), count: page.members.length }, { key: "order", label: family.name }]
                current: page.tab
                onPicked: (key) => page.tab = key
                IconButton {
                    visible: page.tab === "order" && family.rows.length > 1
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 44
                    iconSize: 20
                    iconName: "share-2"
                    tip: qsTranslate("PartyPanel", "Share")
                    onClicked: family.share(page.title)
                }
                IconButton {
                    id: wayButton
                    visible: page.tab === "order" && family.choice
                    anchors.verticalCenter: parent.verticalCenter
                    diameter: 44
                    iconSize: 20
                    iconName: "arrow-up-down"
                    tip: family.ways[family.told ? 1 : 0].label
                    onClicked: ways.openAt(wayButton, 0, height, family.ways.map(w => ({
                        text: w.label, checked: (w.value === "story") === family.told, run: () => family.choose(w.value) })))
                }
            }
            Loader {
                width: parent.width
                active: page.orderSeen
                visible: page.tab === "order"
                sourceComponent: Item {
                    implicitHeight: rows.height
                    WatchOrderList { id: rows; width: Math.min(parent.width, 820 + 2 * sides); topPadding: 0; order: family }
                }
            }
            CoverGrid {
                visible: page.tab === "set"
                items: page.members
                showStatus: false
                rowGap: 18
                badgeFor: (it) => it.newUnits > 0 ? "+" + it.newUnits : ""
                progressFor: (it) => Seasons.share(it)
                subtitleFor: (it) => Seasons.subtitle(it)
                onOpened: (it, cover) => Router.openSeries(it, cover)
            }
        }
    }
    ActionMenu { id: ways; implicitWidth: 190 }
    ConfirmDialog {
        id: naming
        asksText: true
        heading: qsTr("Rename")
        confirmText: qsTr("Rename")
        onConfirmed: Library.nameSet(page.setId, value)
    }
    BackToTop { flick: flick }
}
