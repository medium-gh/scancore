pragma Singleton
import QtQuick
import Scancore

// The account's friends, kept once for the whole app: who they are, what
// they sent (titles with a note), and which of them read a title. Asked for
// a little after the start, and again as the app comes back after a while.
Item {
    id: social
    readonly property bool signedIn: Account.signedIn
    readonly property string who: signedIn ? String(Account.user.username || "") : ""
    readonly property var nobody: ({ friends: [], received: [], sent: [], followers: [], following: [], blocked: [] })
    property var people: nobody
    // [{id, from, item, note, at, seen}], the newest first.
    property var gifts: []
    property bool loaded: false
    property string problem: ""
    // The site knows titles between friends (one of the user's own may be
    // older).
    property bool sends: false
    property int pending: 0
    readonly property var friends: people.friends || []
    readonly property int unseen: gifts.filter(g => !g.seen).length
    readonly property int waiting: (people.received || []).length + unseen

    // Answers meant for another account are left out.
    property int turn: 0
    function ask(method, path, body, done, failed) {
        const mine = turn, task = Account.request(method, path, body || {})
        ++pending
        task.finished.connect(r => { --social.pending; if (mine === social.turn && done) done(r) })
        task.failed.connect(e => {
            --social.pending
            if (mine !== social.turn) return
            if (failed) failed(e, task.status)
            else Router.toast(e, "error")
        })
    }
    property real asked: 0
    function refresh() {
        if (!signedIn) return
        soon.stop()
        asked = Date.now()
        problem = ""
        ask("GET", "/api/app/friends", null, r => { social.people = Object.assign({}, social.nobody, r); social.loaded = true }, e => { social.problem = e })
        ask("GET", "/api/app/recommendations", null, r => { social.sends = true; social.gifts = r.recommendations || [] },
            (e, status) => { if (status === 404) social.sends = false })
    }
    onWhoChanged: {
        ++turn
        people = nobody
        gifts = []
        known = ({})
        loaded = false
        sends = false
        stars = null
        starsAsked = false
        problem = ""
        if (who) soon.restart()
    }
    Component.onCompleted: if (who) soon.restart()
    Timer { id: soon; interval: 5000; onTriggered: social.refresh() }
    Connections {
        target: Qt.application
        function onStateChanged() {
            if (Qt.application.state === Qt.ApplicationActive && social.loaded && Date.now() - social.asked > 10 * 60000) social.refresh()
        }
    }

    Connections {
        target: Account
        function onFriendsMoved() { social.refresh() }
    }

    // ------------------------------------------------ people
    function relationOf(person) {
        const has = (list) => (list || []).some(p => p.id === person.id)
        return !person ? "" : has(people.friends) ? "friends" : has(people.received) ? "incoming" : has(people.sent) ? "requested" : person.relationship === "friends" ? "" : person.relationship || "none"
    }
    // What the button beside someone does, by what they are.
    function change(person, action, done) {
        const base = "/api/app/friends/", then = () => { social.refresh(); if (done) done() }
        if (action === "none") ask("POST", base + "requests", { username: person.username }, then)
        else if (action === "friends") ask("DELETE", base + person.id, null, then)
        else if (action === "requested") ask("DELETE", base + "requests/" + person.id, null, then)
        else if (action === "blocked") ask("DELETE", base + "blocks/" + person.id, null, then)
        else ask("POST", base + "requests/" + person.id + "/" + action, {}, then)
    }
    function follow(person, on, done) {
        ask(on ? "POST" : "DELETE", "/api/app/following/" + person.id, {}, () => { social.refresh(); if (done) done() })
    }
    function nameOf(person) { return person ? person.displayName || person.username || "" : "" }

    // ------------------------------------------------ characters
    // The favourite ones on the reader's own profile ([{title, from, cover,
    // link, note, born}]); null until the site has told them (one of the
    // user's own may be older and not know them).
    property var stars: null
    property bool starsAsked: false
    readonly property int mostStars: 24
    function needStars() {
        if (!signedIn || starsAsked) return
        starsAsked = true
        ask("GET", "/api/app/characters", null, r => { social.stars = r.characters || [] }, (e, status) => { if (status !== 404) social.starsAsked = false })
    }
    function starKey(it) { return it ? it.link || String(it.title || "").toLowerCase() : "" }
    function starred(it) { return (stars || []).some(s => starKey(s) === starKey(it)) }
    function setStars(list, done, failed) {
        ask("PUT", "/api/app/characters", { items: list }, r => { social.stars = r.characters || []; if (done) done(social.stars) }, failed)
    }
    // On the profile, or off it again: the list there is asked for first, as
    // another device may have changed it since.
    function star(it, from) {
        const off = starred(it)
        ask("GET", "/api/app/characters", null, r => {
            const others = (r.characters || []).filter(s => starKey(s) !== starKey(it))
            if (off) setStars(others)
            else if (others.length >= mostStars) Router.toast(qsTr("%1 at most").arg(mostStars), "info")
            else setStars(others.concat([{ title: it.title, from: from, cover: it.cover, link: it.link, born: it.born }]))
        })
    }

    // ------------------------------------------------ titles
    // A title as it is sent and shared.
    function titleOf(series) {
        const link = /^https?:/.test(series.sourceUrl || "") ? series.sourceUrl : /^https?:/.test(series.url || "") ? series.url : ""
        const cover = /^https?:/.test(series.cover || "") ? series.cover : ""
        return { title: series.title || "", media: series.media || "comic", source: series.source || "", sourceUrl: link, cover: cover,
                 anilistId: series.media === "anime" ? Router.anilistIdOf(series) : Number(series.anilistId || 0) }
    }
    function send(ids, item, note, done, failed) {
        ask("POST", "/api/app/recommendations", { to: ids, item: titleOf(item), note: note }, done, failed)
    }
    function seeGifts() {
        if (!unseen) return
        gifts = gifts.map(g => Object.assign({}, g, { seen: true }))
        ask("PATCH", "/api/app/recommendations", {}, null, () => {})
    }
    function removeGift(id) {
        gifts = gifts.filter(g => g.id !== id)
        ask("DELETE", "/api/app/recommendations/" + id)
    }
    // One of a friend's titles: at its source where that is known here, by
    // its AniList or catalogue entry, or looked for by its name.
    function open(item, fromCover) {
        if (!item || !item.title) return
        const media = item.media || "comic", show = /themoviedb\.org\/(tv|movie)\/(\d+)/.exec(item.sourceUrl || "")
        if (media === "anime") {
            if (show) Router.openShow(show[1], { tmdbId: Number(show[2]), title: item.title, cover: item.cover || "" }, fromCover)
            else if (Router.anilistIdOf(item) > 0 || (item.sourceUrl && Router.extensionAnime(item.source))) Router.openSeries(item, fromCover)
            else Router.searchFor("anime", item.title)
            return
        }
        const id = String(item.sourceUrl ? (media === "novel" ? Novels.seriesId(item.sourceUrl) : Comics.seriesId(item.sourceUrl)) : "")
        if (id.split(":")[1]) Router.openSeries(item, fromCover)
        else Router.readFrom({ media: media, title: item.title, titles: [item.title], cover: item.cover || "" })
    }

    // ------------------------------------------------ who reads it
    // {media|title: {at, friends}}: asked once, then again after ten minutes.
    property var known: ({})
    function keyOf(media, title) { return media + "|" + String(title || "").toLowerCase() }
    function readersOf(media, title) { const k = known[keyOf(media, title)]; return k ? k.friends : [] }
    function lookUp(media, titles) {
        const names = titles.filter(Boolean)
        if (!sends || !friends.length || !names.length) return
        const key = keyOf(media, names[0]), had = known[key]
        if (had && Date.now() - had.at < 600000) return
        const keep = (friends) => { social.known = Object.assign({}, social.known, { [key]: { at: Date.now(), friends: friends } }) }
        keep(had ? had.friends : [])
        ask("GET", "/api/app/friends/on?media=" + media + names.slice(0, 5).map(n => "&title=" + encodeURIComponent(n)).join(""), null,
            r => keep(r.friends || []), () => {})
    }
    // "Kaito is at Chapter 1134", or their names.
    function readersText(list) {
        if (!list.length) return ""
        const names = list.map(f => social.nameOf(f.user))
        if (names.length === 1) return list[0].unit ? qsTr("%1 is at %2").arg(names[0]).arg(list[0].unit) : names[0]
        return names.length === 2 ? qsTr("%1 and %2").arg(names[0]).arg(names[1]) : qsTr("%1, %2 and %3 more").arg(names[0]).arg(names[1]).arg(names.length - 2)
    }

    // "3 h", "yesterday": how long ago, short.
    function ago(iso) {
        const minutes = Math.round((Date.now() - new Date(iso).getTime()) / 60000)
        if (minutes < 2) return qsTr("now")
        if (minutes < 60) return qsTr("%1 min").arg(minutes)
        if (minutes < 1440) return qsTr("%1 h").arg(Math.round(minutes / 60))
        const then = new Date(iso), days = Math.round((new Date(new Date().toDateString()) - new Date(then.toDateString())) / 86400000)
        return days <= 1 ? qsTr("yesterday") : days < 7 ? qsTr("%1 days").arg(days) : Router.dayText(then, "s")
    }
}
