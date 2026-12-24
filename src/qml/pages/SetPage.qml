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
            CoverGrid {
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
    ConfirmDialog {
        id: naming
        asksText: true
        heading: qsTr("Rename")
        confirmText: qsTr("Rename")
        onConfirmed: Library.nameSet(page.setId, value)
    }
    BackToTop { flick: flick }
}
