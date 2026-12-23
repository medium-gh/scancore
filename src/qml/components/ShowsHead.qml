import QtQuick
import Scancore

// The head of the Shows tab: what it is about (everything, series, films,
// anime), the search, the calendar, and the rest behind ⋯.
TabHead {
    id: head
    property string kind: "anime"
    property bool editing: false
    signal picked(string kind)
    signal edit()
    signal searched(string text)
    signal party()

    readonly property var names: ({ all: qsTr("Everything"), tv: qsTranslate("ShowsPage", "Series"), movie: qsTranslate("ShowsPage", "Movies"), anime: qsTranslate("ShowsPage", "Anime") })
    title: qsTranslate("ShowsPage", "Shows")
    place: names[kind] || ""
    placeDot: Extensions.updateCount > 0
    placesFor: () => {
        const rows = (Shows.available ? [["all", "layers"], ["tv", "tv"], ["movie", "play-filled"], ["anime", "sparkles"]]
            : kind === "all" ? [["all", "layers"], ["anime", "sparkles"]] : [["anime", "sparkles"]])
            .map(([key, icon]) => ({ text: names[key], icon: icon, checked: kind === key, run: () => head.picked(key) }))
        const updates = Extensions.updateCount
        rows.push(null, { text: qsTranslate("AnimePage", "Extensions"), icon: "puzzle",
                          detail: updates > 1 ? qsTranslate("ComicsPage", "%1 updates").arg(updates) : updates === 1 ? qsTranslate("ComicsPage", "1 update") : "",
                          run: () => Router.openExtensions() })
        if (Account.signedIn)
            rows.push({ text: Party.active ? qsTranslate("AnimePage", "Party %1").arg(Party.code) : qsTr("Watch together"), icon: "users", run: () => head.party() })
        return rows
    }
    moreFor: () => [
        { text: qsTranslate("AnimePage", "Browse"), icon: "compass", run: () => head.searched("") },
        { text: editing ? qsTranslate("AnimePage", "Done editing") : qsTranslate("AnimePage", "Edit page"), icon: "sliders-horizontal", run: () => head.edit() }
    ]
    searches: true
    hint: qsTranslate("AnimePage", "Search shows")
    fieldWidth: 300
    onSubmitted: (text) => { if (text.trim()) head.searched(text.trim()) }
    RoundButton {
        over: head.over
        iconName: "calendar"
        tip: qsTr("Calendar")
        Accessible.name: tip
        onClicked: Router.openAnimeSchedule()
    }
}
