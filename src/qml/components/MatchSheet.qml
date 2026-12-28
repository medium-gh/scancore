import QtQuick
import QtQuick.Controls.Basic
import Scancore

// Where a source's show gets its episodes' names and pictures: the title it
// was found to be, another one picked here, or the source itself.
SheetDialog {
    id: sheet
    property string seriesId
    property string show
    // A video of the reader's own: a show or a film, with nothing but its name.
    property bool file: false
    // One of several seasons of it (0: all there is).
    property int season: 0
    property var match: ({})
    property var titles: null
    property var others: null
    signal chosen()
    heading: file ? qsTr("Find details") : qsTr("Episode names from")

    readonly property bool looking: (!!titles && titles.loading) || (!!others && others.loading)
    readonly property var found: {
        const list = titles && titles.ok ? Array.from(titles.result.results || []).slice(0, 8).map(t => ({
            anilistId: t.anilistId, title: t.title, cover: t.cover || "",
            detail: [Router.word(t.format), t.year, t.episodes > 1 ? qsTr("%1 episodes").arg(t.episodes) : ""].filter(Boolean).join(" · ") })) : []
        // (What it may be, until the search is through.)
        if (file && !list.length && query.text === show) return Array.from(match.maybe || []).map(t => ({
            anilistId: t.anilistId, title: t.title, cover: t.cover || "",
            detail: [Router.word(t.format), t.year || "", t.episodes > 1 ? qsTr("%1 episodes").arg(t.episodes) : ""].filter(Boolean).join(" · ") }))
        return list.concat(others && others.ok ? Array.from(others.result.results || []).slice(0, 6).map(t => ({
            tmdbId: t.tmdbId, kind: t.kind, title: t.title, cover: t.cover || "",
            detail: [t.kind === "movie" ? qsTr("Movie") : qsTr("Series"), t.year].filter(Boolean).join(" · ") })) : [])
    }
    function look(text) {
        if (!text) return
        titles = Anime.search({ q: text })
        others = Shows.available ? Shows.search(file ? "all" : "tv", text) : null
    }
    function choose(what) {
        if (file) OwnVideos.choose(seriesId, season, what)
        else Anime.setMatch(seriesId, what)
        close()
        chosen()
    }
    onOpened: {
        const known = Anime.matchOf(seriesId)
        const one = season > 0 ? (known.seasons || {})[season] || (known.titles || {})[season] : null
        match = one ? Object.assign({ by: (known.seasons || {})[season] ? "you" : known.by }, one) : known
        query.text = match.title || show
        look(query.text)
    }

    SheetChips {
        options: sheet.file ? [{ text: qsTr("Automatic"), on: sheet.match.by !== "you", run: () => sheet.choose({}) },
                               { text: qsTr("None"), on: sheet.match.own === true, run: () => sheet.choose({ own: true }) }]
               : [{ text: qsTr("Automatic"), on: sheet.match.by !== "you", run: () => sheet.choose({}) },
                  { text: qsTr("The source"), on: sheet.match.own === true, run: () => sheet.choose({ own: true }) }]
    }
    SearchField {
        id: query
        width: parent.width
        placeholderText: qsTr("Title")
        onSubmitted: (text) => sheet.look(text)
    }
    // (As tall while it looks, so that the sheet stays as it is.)
    Item {
        width: parent.width
        height: Math.max(360, rows.height)
        Spinner { anchors.horizontalCenter: parent.horizontalCenter; y: 60; visible: sheet.looking && sheet.found.length === 0 }
        Text {
            y: 60
            width: parent.width
            visible: !sheet.looking && sheet.found.length === 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: sheet.titles && sheet.titles.error ? sheet.titles.error : qsTr("Nothing by that title")
            color: Theme.textMuted
            font.family: Theme.fontSans
            font.pixelSize: Theme.textMd
        }
        Column {
            id: rows
            width: parent.width
            Repeater {
                model: sheet.found
                AbstractButton {
                    id: row
                    required property var modelData
                    readonly property bool on: modelData.anilistId ? modelData.anilistId === sheet.match.anilistId : modelData.tmdbId === sheet.match.tmdbId
                    width: rows.width
                    height: 76
                    hoverEnabled: true
                    Accessible.name: modelData.title + ", " + modelData.detail
                    onClicked: sheet.choose(modelData.anilistId ? { anilistId: modelData.anilistId, title: modelData.title }
                                                                : { tmdbId: modelData.tmdbId, kind: modelData.kind, title: modelData.title })
                    background: Rectangle {
                        anchors.fill: parent
                        anchors.leftMargin: -10
                        anchors.rightMargin: -10
                        radius: Theme.radiusMd
                        color: Theme.alpha(Theme.text, row.pressed ? 0.08 : row.hovered || row.visualFocus ? 0.05 : 0)
                    }
                    contentItem: Item {
                        Cover {
                            id: art
                            anchors.verticalCenter: parent.verticalCenter
                            width: 42
                            height: 60
                            radius: 6
                            source: row.modelData.cover
                        }
                        Column {
                            anchors.left: art.right
                            anchors.leftMargin: 14
                            anchors.right: tick.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                width: parent.width
                                text: row.modelData.title
                                textFormat: Text.PlainText
                                color: Theme.text
                                font.family: Theme.fontSans
                                font.pixelSize: Math.round(15 * Theme.textScale)
                                font.weight: Font.Medium
                                elide: Text.ElideRight
                            }
                            Text {
                                width: parent.width
                                text: row.modelData.detail
                                color: Theme.textMuted
                                font.family: Theme.fontSans
                                font.pixelSize: Theme.textSm
                                elide: Text.ElideRight
                            }
                        }
                        Icon {
                            id: tick
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: row.on ? 20 : 0
                            visible: row.on
                            name: "check"
                            size: 20
                            color: Theme.accent
                        }
                    }
                }
            }
        }
    }
}
