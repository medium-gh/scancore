pragma Singleton
import QtQuick
import Scancore

// Navigation entry points used by every page. Main.qml installs itself as
// the shell on startup.
QtObject {
    property var shell: null
    // The next video opens paused (an episode brought back, Main's shell).
    property bool holdPlayback: false
    // Carries a show's logo from one screen to the next (LogoLayer).
    property Item logos: null
    // Shared by grids and shelves. Coalesce progress notifications, and
    // keep the last snapshot while the next one loads.
    // How far along each row of covers was, for a tab let go and made again
    // (Shelf). Plain values: nothing follows them.
    property var rowPlaces: ({})
    property var animeStatus: ({})
    property var statusTask: null
    property Timer statusRefresh: Timer {
        interval: 350
        running: true
        onTriggered: {
            if (App.settings.animeCardStatus === false) {
                animeStatus = ({})
                return
            }
            if (statusTask?.loading) restart()
            else statusTask = Library.animeCardStatus()
        }
    }
    property Connections statusResult: Connections {
        target: statusTask
        function onFinished(result) { animeStatus = result }
    }
    property Connections statusChanges: Connections {
        target: Library
        function onChanged() { statusRefresh.restart() }
    }
    readonly property bool showAnimeStatus: App.settings.animeCardStatus !== false
    // A history entry's chapter or episode without the title it repeats (a
    // film's is its own title; "Iron Man (2026) Issue 3" is "Issue 3").
    function unitDetail(entry) {
        const unit = String(entry.unitTitle || "").trim()
        const title = String(entry.title || "").trim()
        if (!title || !unit.toLowerCase().startsWith(title.toLowerCase())) return unitText(unit)
        return unitText(unit.slice(title.length).replace(/^[\s:·\-–—|]+/, ""))
    }
    // A chapter's saved name in the app's words: "Chapter 4: The Lake" keeps
    // its number and its name.
    function unitText(text) {
        const name = String(text || "").trim(), m = /^(chapter|episode)\s+(\d+(?:\.\d+)?)(?=$|[\s:·\-–—|.,(])/i.exec(name)
        return m ? (/^e/i.test(m[1]) ? qsTr("Episode %1") : qsTr("Chapter %1")).arg(m[2]) + name.slice(m[0].length) : name
    }
    // The same in as few words as it can be: "Episode 8", "Chapter 57".
    function unitShort(entry) {
        if (!entry) return ""
        const detail = unitDetail(entry), number = Number(entry.unitNumber)
        if (entry.media === "anime")
            return VideoPrefs.isFilm(entry) ? "" : entry.unitNumber ? qsTr("Episode %1").arg(entry.unitNumber) : detail
        if (!entry.unitNumber || isNaN(number)) return detail
        return /^issue\b/i.test(detail) ? qsTr("Issue %1").arg(number) : qsTr("Chapter %1").arg(number)
    }
    // Watched to its end: the next episode is what goes on.
    function nextUp(entry) { return !!entry && entry.media === "anime" && entry.completed === true && Number(entry.unitNumber) > 0 && !VideoPrefs.isFilm(entry) }
    // The line of a title in hand ("Episode 9", a film's time left), and how
    // far along that is (0..1; below 0: not begun).
    function handLine(entry) {
        return nextUp(entry) ? qsTr("Episode %1").arg(Math.floor(Number(entry.unitNumber)) + 1) : unitShort(entry) || leftOf(entry) || (VideoPrefs.isFilm(entry) ? VideoPrefs.unitLine(entry) : "")
    }
    function handShare(entry) { return !entry || nextUp(entry) ? -1 : entry.completed ? 1 : Number(entry.percent) > 0 ? Math.min(1, Number(entry.percent)) : -1 }
    // The app's language for dates and numbers.
    readonly property var locale: { App.dependOn(Customize.language); return Qt.locale() }
    function dayText(day, shape) { App.dependOn(locale); return App.dayText(day, shape || "") }
    function weekday(day, brief) { return locale.standaloneDayName(day.getDay(), brief ? Locale.ShortFormat : Locale.LongFormat) }
    function ago(time) { App.dependOn(Customize.language); return App.relativeTime(time) }
    function clock(time) { return time.toLocaleTimeString(locale, Locale.ShortFormat) }
    // The words catalogues send in English: a status, a kind, a genre.
    readonly property var words: ({
        "finished": qsTr("Finished"), "airing": qsTr("Airing"), "upcoming": qsTr("Upcoming"), "cancelled": qsTr("Cancelled"), "hiatus": qsTr("On hiatus"), "on hiatus": qsTr("On hiatus"),
        "ongoing": qsTr("Ongoing"), "completed": qsTr("Completed"),
        "movie": qsTr("Movie"), "special": qsTr("Special"), "tv short": qsTr("TV Short"), "tv special": qsTr("TV special"), "music": qsTr("Music"), "novel": qsTr("Novel"), "comic": qsTr("Comic"),
        "one shot": qsTr("One shot"), "manga": qsTr("Manga"), "manhwa": qsTr("Manhwa"), "manhua": qsTr("Manhua"),
        "sequel": qsTr("Sequel"), "prequel": qsTr("Prequel"), "side story": qsTr("Side story"), "alternative": qsTr("Alternative version"), "spin off": qsTr("Spin-off"),
        "summary": qsTr("Summary"), "parent": qsTr("Main story"),
        "action": qsTr("Action"), "adventure": qsTr("Adventure"), "comedy": qsTr("Comedy"), "drama": qsTr("Drama"), "fantasy": qsTr("Fantasy"), "horror": qsTr("Horror"), "isekai": qsTr("Isekai"),
        "martial arts": qsTr("Martial arts"), "mystery": qsTr("Mystery"), "psychological": qsTr("Psychological"), "romance": qsTr("Romance"), "sci-fi": qsTr("Sci-Fi"), "slice of life": qsTr("Slice of life"),
        "sports": qsTr("Sports"), "supernatural": qsTr("Supernatural"), "thriller": qsTr("Thriller"), "school life": qsTr("School life"), "historical": qsTr("Historical"),
        "tragedy": qsTr("Tragedy"), "magic": qsTr("Magic"), "family": qsTr("Family"), "war": qsTr("War"), "crime": qsTr("Crime"), "documentary": qsTr("Documentary"), "animation": qsTr("Animation") })
    // A colour's name in the app's words ("retro-lime": "Lime").
    readonly property var shades: ({
        "mono": qsTr("Mono"), "violet": qsTr("Violet"), "indigo": qsTr("Indigo"), "sky": qsTr("Sky"), "emerald": qsTr("Emerald"), "amber": qsTr("Amber"), "ember": qsTr("Ember"), "rose": qsTr("Rose"),
        "lime": qsTr("Lime"), "green": qsTr("Green"), "teal": qsTr("Teal"), "cyan": qsTr("Cyan"), "cobalt": qsTr("Cobalt"), "pink": qsTr("Pink"), "magenta": qsTr("Magenta"), "crimson": qsTr("Crimson"),
        "red": qsTr("Red"), "orange": qsTr("Orange"), "yellow": qsTr("Yellow"), "brown": qsTr("Brown"), "olive": qsTr("Olive"), "steel": qsTr("Steel"), "mauve": qsTr("Mauve"), "taupe": qsTr("Taupe") })
    function shade(name) { return shades[String(name || "mono").replace(/^retro-/, "")] || qsTr("Custom") }
    function word(text) {
        const own = String(text || ""), key = own.toLowerCase(), said = words[key]
        return said && said.toLowerCase() !== key ? said : own
    }
    // What a catalogue says of a title, in one line: its kind, how far it
    // is, how it is rated.
    function factsLine(it) {
        const rate = Number(it.rating) || 0
        return [word(it.type || it.format), it.lastChapter ? qsTr("Ch. %1").arg(it.lastChapter) : "",
                rate > 0 ? "★ " + (rate > 10 ? Math.round(rate) + "%" : rate.toFixed(1)) : ""].filter(Boolean).join(" · ")
    }
    // A novel's: who wrote it first.
    function authorLine(it) {
        const rate = Number(it.rating) || 0
        return [it.author || word(it.type || it.format), rate > 0 ? "★ " + (rate > 10 ? Math.round(rate) + "%" : rate.toFixed(1)) : ""].filter(Boolean).join(" · ")
    }
    // One whose newest chapter just came out: "Ch. 432 · 2 h ago".
    function updatedLine(it) {
        return [it.lastChapter ? qsTr("Ch. %1").arg(it.lastChapter) : word(it.type), it.updatedAt > 0 ? ago(it.updatedAt) : ""].filter(Boolean).join(" · ")
    }
    // How a title begins, without its markup, cut near `most` letters.
    function plainWords(text, most) {
        const plain = App.plain(String(text || "").slice(0, most * 3)).replace(/\s+/g, " ").trim()
        return plain.length > most ? plain.slice(0, most) + "…" : plain
    }
    // What is left of it: in minutes where they can be told (a video, a
    // chapter by how fast it was being read), else in pages, else how far
    // along it is. "": not begun, or done.
    function leftOf(entry) {
        if (!entry || entry.completed) return ""
        const at = entry.position || {}, part = Math.max(0, Math.min(1, Number(entry.percent) || 0))
        const minutes = at.type === "video" ? (at.duration > 0 ? (at.duration - (at.seconds || 0)) / 60 : 0)
            : at.pace > 0 ? at.pace * (1 - part) / 60 : at.words > 0 ? at.words * (1 - part) / 230 : 0
        if (minutes > 0) {
            const whole = Math.max(1, Math.round(minutes)), hours = Math.floor(whole / 60)
            return hours > 0 ? qsTr("%1 h %2 min left").arg(hours).arg(whole % 60) : qsTr("%1 min left").arg(whole)
        }
        const pages = at.type !== "strip" && at.panels > 1 ? at.panels - Math.max(0, at.panel || 0) - 1 : 0
        if (pages > 0) return pages === 1 ? qsTr("1 page left") : qsTr("%1 pages left").arg(pages)
        return part > 0 && part < 1 ? Math.round(part * 100) + "%" : ""
    }
    // What came out of a title (Library.fresh), told by its numbers:
    // "Chapters 431 and 432", "Episodes 3 to 9", "Chapter 290".
    function freshLine(row) {
        const show = row.media === "anime", count = Number(row.count) || 1
        const numbers = Array.from(row.units || []).map(u => Number(u.number)).filter(n => !isNaN(n) && n > 0).sort((a, b) => a - b)
        const all = numbers.filter((n, i) => numbers.indexOf(n) === i)
        if (count === 1 || all.length === 1 && row.units.length === count)
            return all.length ? (show ? qsTr("Episode %1") : qsTr("Chapter %1")).arg(all[all.length - 1]) : row.latestTitle || (show ? qsTr("1 new episode") : qsTr("1 new chapter"))
        if (all.length === 2 && count === 2)
            return (show ? qsTr("Episodes %1 and %2") : qsTr("Chapters %1 and %2")).arg(all[0]).arg(all[1])
        if (all.length === count && all[all.length - 1] - all[0] <= count * 1.5)
            return (show ? qsTr("Episodes %1 to %2") : qsTr("Chapters %1 to %2")).arg(all[0]).arg(all[all.length - 1])
        return (show ? qsTr("%1 new episodes") : qsTr("%1 new chapters")).arg(count)
    }
    // When something comes out: "in 40 min", "in 3 h"; "now"; "2 h ago".
    function untilText(at, now) {
        const minutes = Math.round((at - now) / 60)
        if (minutes > 0) return minutes < 60 ? qsTr("in %1 min").arg(minutes) : qsTr("in %1 h").arg(Math.round(minutes / 60))
        return minutes > -5 ? qsTr("now") : ago(at)
    }
    // Where a cover may be asked for from: a library's or a history's entry
    // carries no referer, its source gives it (sites that refuse covers
    // without one, and extensions, which fetch covers themselves).
    function refererOf(item) {
        if (!item) return ""
        if (item.referer) return item.referer
        if (!item.sourceUrl) return ""
        return item.media === "comic" ? Comics.imageReferer(item.sourceUrl) : item.media === "novel" ? Novels.imageReferer(item.sourceUrl)
            : item.media === "anime" ? Anime.imageReferer(item.source || "") : ""
    }
    // The word chosen in a heading of several (PageArranger), by page.
    property var wordPlaces: ({})
    // A show seen to the end (its card's Watched): moved to Completed, the
    // last episode (or the film) watched, or every episode marked, in any order.
    function seenToEnd(item, watch) {
        if (!watch) return false
        const episodes = Number(item.episodes || (item.extra && item.extra.episodes) || watch.episodes || 0)
        return watch.category === "completed"
            || (!!watch.completed && episodes > 0 && Number(watch.episode) >= episodes)
            || (!!watch.completed && VideoPrefs.isFilm(item))
            || (episodes > 0 && Number(watch.known || 0) >= episodes && Number(watch.unwatched) === 0)
    }
    onShowAnimeStatusChanged: if (statusRefresh) statusRefresh.restart()

    property string section: "home"

    function go(name) { if (shell) shell.goSection(name) }
    // Comics, Novels and Anime show in the tabs and sidebar unless the
    // reader left them out (welcome, Settings → Interface); a link or key
    // still opens them.
    function sectionShown(section) {
        // Music is a preview, turned on in Settings → Interface.
        // (A TV has shown it from the start.)
        if (section === "music") return App.tv ? App.settings.musicSection !== false : App.settings.musicSection === true
        const media = { comics: "comic", novels: "novel", anime: "anime" }[section]
        if (!media) return true
        const shown = Array.from(App.settings.shownMedia || [])
        return shown.length === 0 || shown.indexOf(media) >= 0
    }
    // Shows only these media (["comic", "novel", "anime"], at least one):
    // the tabs and sidebar, Home's sections and Retro's hub follow.
    function setShownMedia(media) {
        const list = ["comic", "novel", "anime"].filter(m => media.indexOf(m) >= 0)
        if (list.length === 0) return
        App.setSetting("shownMedia", list)
        const sections = { comic: "comics", novel: "novels", anime: "anime" }
        for (const kind of ["comic", "novel", "anime"])
            PageLayout.setRemoved("home", sections[kind], list.indexOf(kind) < 0)
        const kinds = { comics: "comic", novels: "novel", anime: "anime" }
        const current = Retro.sections().map(s => s.key)
        const wanted = current.filter(k => !kinds[k] || list.indexOf(kinds[k]) >= 0)
        for (const k of ["comics", "novels", "anime"])
            if (list.indexOf(kinds[k]) >= 0 && wanted.indexOf(k) < 0) wanted.push(k)
        Retro.setSections(wanted)
    }
    // Music on or off (welcome, Settings → Interface); Retro's hub gets its
    // section too.
    function setMusicShown(on) {
        if (sectionShown("music") === on) return
        App.setSetting("musicSection", on)
        const hub = Retro.sections().map(s => s.key)
        if (on && hub.indexOf("music") < 0) Retro.setSections(hub.concat(["music"]))
    }
    // A page on top of the current section's stack.
    function push(path, props) { if (shell) shell.push(path, props || {}) }
    function back() { if (shell) shell.back() }
    // A page done: its own window closes (openWindow), else the shell
    // goes back.
    function leave(page) {
        const w = page && page.Window ? page.Window.window : null
        if (w && w.isPageWindow === true) w.close()
        else if (shell && page && page === shell.splitItem) shell.closeSplit()
        else back()
    }
    // The next reader opened goes beside the one that is open (a reader's
    // Side by side), not over it.
    property bool toSplit: false
    // Computers: `path` (a reader, the player, a page) in a window of its own.
    readonly property bool windows: !App.mobile
    function openWindow(path, props) {
        const component = Qt.createComponent(Qt.resolvedUrl("components/PageWindow.qml"))
        if (component.status !== Component.Ready) {
            console.warn("PageWindow:", component.errorString())
            return null
        }
        return component.createObject(null, { page: path, props: props || {} })
    }
    // A comic or book file: an archive, folder or PDF of pages, or a book
    // (EPUB, FB2, MOBI).
    property var documentTask: null
    property Connections documentResult: Connections {
        target: documentTask
        function onFinished(result) { openPreparedFile(result) }
        function onFailed(error) { toast(error, "error") }
    }
    function openFile(url) {
        if (String(url).startsWith("content://")) {
            documentTask = App.prepareDocument(url)
            return
        }
        openPreparedFile(url)
    }
    readonly property var videoFile: /\.(mkv|mp4|m4v|webm|avi|mov|ts|m2ts|mpg|mpeg|wmv|flv|ogv|3gp)$/i
    // A video file, as a film of its own: it plays at once.
    function playFile(path, name) {
        if (!shell) return
        shell.resume({ media: "anime", source: "aniyomi:local", sourceUrl: "aniyomi:local:film/" + encodeURIComponent(path),
                       title: name.replace(/\.[^.]+$/, "") })
    }
    function openPreparedFile(url) {
        // A plain path (C:\… or /…) as a file:// link.
        let address = String(url)
        if (/^(\/|[A-Za-z]:[\\/])/.test(address)) address = "file:///" + address.replace(/\\/g, "/").replace(/^\/+/, "")
        const name = App.fileName(address.replace(/\/$/, ""))
        if (videoFile.test(name)) { playFile(App.localPath(address), name); return }
        const media = /\.(epub|fb2|fb2\.zip|mobi|azw|azw3|prc)$/i.test(name) ? "novel" : "comic"
        openSeries({ media: media, sourceUrl: address, source: "local", title: name.replace(/(\.fb2)?\.[^.]+$/i, "").replace(/_/g, " ") }, null)
    }
    function openProfile(username) {
        if (username && username !== "[deleted]") push("pages/PublicProfile.qml", { username })
    }
    function takeProfileLink(text) {
        const raw = String(text).trim()
        if (!/^(?:https?:\/\/|scancore:\/\/|\/)/i.test(raw)) return false
        const path = raw.startsWith(Account.site + "/") ? raw.slice(Account.site.length)
            : raw.replace(/^scancore:\/\//i, "/").replace(/^https:\/\/scancore\.onl\//i, "/")
        const match = /^\/(u|lists)\/([a-z0-9_]+)\/?(?:[?#].*)?$/i.exec(path)
        if (!match) return false
        if (match[1] === "u") openProfile(match[2])
        else openSharedList(match[2])
        return true
    }
    // ------------------------------------------------ friends
    function openFriends() { push("pages/FriendsPage.qml", {}) }
    // The remote of a TV (one of Cast's `devices`; none: it asks which), and
    // a link of ours to open there.
    function openTvRemote(device, link) { if (shell) shell.openTvRemote(device || null, link || "") }
    // Series of the library shown as one (Seasons.gather).
    function openSet(tile) { push("pages/SetPage.qml", { setId: tile.setId, members: tile.members, title: tile.title }) }
    function openSharedList(code) { push("pages/SharedListPage.qml", { code: String(code) }) }
    // People in a sheet (PeopleSheet): "find", "sent", "readers"…
    function showPeople(kind, readers) { if (shell) shell.showPeople(kind, readers) }
    // A title sent to friends, with a word.
    readonly property bool recommends: Social.signedIn && Social.sends && !App.tv
    function recommend(item) { if (shell) shell.recommend(item) }
    function recommendEntry(item) { return { visible: recommends && !!item.title, icon: "send", text: qsTr("Recommend"), run: () => recommend(item) } }
    // The friends who read or watch a title, as a row about it.
    function friendsRow(media, titles) {
        if (Social.sends && Social.friends.length > 0 && titles[0]) Qt.callLater(Social.lookUp, media, titles)
        const list = Social.readersOf(media, titles[0])
        return { visible: list.length > 0, icon: "users", label: qsTr("Friends"), value: Social.readersText(list),
                 run: () => list.length === 1 ? openProfile(list[0].user.username) : showPeople("readers", list) }
    }
    // A character: more of them, and onto the reader's profile. `from`: the
    // title they are from, where they do not say it.
    function showCharacter(who, from) { if (shell && who) shell.showCharacter(who, from || "") }
    // Their birthday ("07-07") in words.
    function birthdayText(born) {
        const day = /^(\d\d)-(\d\d)$/.exec(born || "")
        // (Of this year, or its year would be said.)
        return day ? qsTranslate("CharacterCard", "Birthday: %1").arg(dayText(new Date(new Date().getFullYear(), Number(day[1]) - 1, Number(day[2]), 12))) : ""
    }
    // A title of another app or person, looked for on the sources here.
    function readFrom(item) { if (shell) shell.readFrom(item) }
    // A section's own search, for a title.
    function searchFor(section, title) {
        go(section)
        toSearch = { section: section, text: title, until: Date.now() + 15000 }
        Qt.callLater(searchThere)
    }
    // A section opened for the first time takes a moment to be there: the
    // search waits for its page, unless another one was opened meanwhile.
    property var toSearch: null
    readonly property Timer searchWait: Timer { interval: 50; repeat: true; running: !!toSearch; onTriggered: searchThere() }
    function searchThere() {
        const it = toSearch
        if (!it) return
        if (!shell || shell.section !== it.section || Date.now() > it.until) { toSearch = null; return }
        const stack = shell.stackFor(it.section), first = stack ? stack.get(0) : null
        if (!first) return
        toSearch = null
        if (stack.depth > 1) stack.pop(null)
        if (first.search) first.search(it.text)
    }
    // Settings, at one category.
    function openSettings(category) {
        App.setSetting("settingsCategory", String(category).split("/")[0])
        // Phones list the categories first; the page opens that one.
        settingsJump = category
        go("settings")
    }
    property string settingsJump: ""
    // Settings → Sources → Add-ons, with one to add (its address) or none.
    property string addonLink: ""
    function openAddons(link) {
        if (App.tv) { addonLink = link || ""; openSettings("sources/addons") }
        else push("pages/AddonsPage.qml", { link: link || "" })
    }
    // The link the TV's "Add a repository" reads.
    property string repositoryLink: ""
    // The "Add repository" sheet, for a link or (empty) to paste one.
    function addRepository(link) {
        if (!shell) return
        // An add-on's address, pasted where repositories are.
        if (/^stremio:\/\/|\/manifest\.json(\?|$)/i.test(String(link || "").trim())) return openAddons(String(link).trim())
        // A shared setup (several repositories and extensions) has its own sheet.
        const setup = link ? Extensions.readSetupLink(link) : null
        if (setup && (setup.repos || setup.packages)) shell.openExtensionSetup(setup, "link")
        else if (App.tv) { repositoryLink = link || ""; openSettings("sources/repository") }
        else shell.addRepository(link || "")
    }
    function openExtensionSetup(offer, from) { if (shell) shell.openExtensionSetup(offer, from) }
    // A repository link pasted into a search box opens the "Add repository"
    // sheet instead of searching for it. Returns whether it did.
    function takeRepositoryLink(text) {
        if (takeProfileLink(text)) return true
        const t = String(text).trim()
        if (!/^(scancore|tachiyomi|mihon|aniyomi|lnreader|cloudstreamrepo|mana):\/\//i.test(t) && !/^https?:\/\/\S+\/setup\/?#/i.test(t)
                && !/^https?:\/\/\S+\/(index\.min\.json|index\.pb|repo\.json|plugins\.min\.json|plugins\.json|sources\.json)$/i.test(t))
            return false
        addRepository(t)
        return true
    }
    // How a list of the library is sorted: its own way, else as All of its
    // medium, else as `key` says for everything. The own ones are kept in
    // `key`s: {media: sort, "media/list": sort}.
    function sortOf(key, media, list) {
        const own = App.settings[key + "s"] || {}
        return (list !== "all" && own[media + "/" + list]) || own[media] || App.settings[key]
    }
    // (Set to what it would follow anyway, it follows that again.)
    function setSortOf(key, media, list, value) {
        const next = Object.assign({}, App.settings[key + "s"] || {}), at = list === "all" ? media : media + "/" + list
        delete next[at]
        if (value !== (list !== "all" && next[media] || App.settings[key])) next[at] = value
        App.setSetting(key + "s", next)
    }

    // The library's categories, as anime or reading media call them.
    // The built-in lists, then the user's own (custom: true).
    // The library's lists in the user's order: [{value, label, custom,
    // hidden, renamed, media}]. Hidden ones only with includeHidden (Settings) or
    // when `keep` has them (the lists a series is on). With a media,
    // only the lists of that part of the library: a list made there, or one
    // of every part (older ones: where they hold something, else everywhere).
    // Without one (Settings), every list.
    function libraryCategories(media, includeHidden, keep) {
        App.dependOn(Library.listsRevision)
        const anime = media === "anime"
        const layout = Library.listLayout()
        const names = layout.names || {}
        const hidden = Array.from(layout.hidden || [])
        const builtin = { reading: anime ? qsTr("Watching") : qsTr("Reading"),
                          planned: anime ? qsTr("Plan to watch") : qsTr("Plan to read"),
                          paused: qsTr("On hold"), completed: qsTr("Completed"), dropped: qsTr("Dropped") }
        const own = {}
        const ownMedia = {}
        const customs = Array.from(Library.customCategories())
        const keeps = Array.from(keep || [])
        for (const c of customs) { own[c.id] = c.name; ownMedia[c.id] = c.media || "" }
        // What the older lists hold, only when there are some to place.
        let held = ({})
        if (media && customs.some(c => !c.media)) { App.dependOn(Library.revision); held = Library.listMedia() }
        const belongs = (id) => {
            if (!media || keeps.indexOf(id) >= 0) return true
            if (ownMedia[id]) return ownMedia[id] === media
            const holds = Array.from(held[id] || [])
            return holds.length === 0 || holds.indexOf(media) >= 0
        }
        const out = []
        for (const id of Array.from(layout.order || [])) {
            const isBuiltin = builtin[id] !== undefined
            if (!isBuiltin && (own[id] === undefined || !belongs(id))) continue
            const isHidden = hidden.indexOf(id) >= 0
            if (isHidden && !includeHidden && keeps.indexOf(id) < 0) continue
            out.push({ value: id, label: isBuiltin ? (names[id] || builtin[id]) : own[id], custom: !isBuiltin,
                       hidden: isHidden, renamed: isBuiltin && !!names[id], defaultLabel: isBuiltin ? builtin[id] : "",
                       media: isBuiltin ? "" : ownMedia[id] })
        }
        return out
    }
    // Whether a row of the library (Library.entries) is on a list, and on one
    // of several.
    function onList(e, id) { return (e.category || "reading") === id || (!!e.lists && e.lists.indexOf("," + id + ",") >= 0) }
    function onAny(e, lists) {
        for (const id of lists) if (onList(e, id)) return true
        return false
    }
    // The lists of these series, to tick (ListMenu).
    function listMenu(ids, media, anchor, x, y, more, done) { if (shell) shell.listMenu(ids, media, anchor, x, y, more, done) }
    // One source's own popular, latest and filtered lists.
    // With words, it opens on its search for them.
    function openSource(key, listing, query, mediaKind) {
        const props = { sourceKey: key }
        if (listing) props.listing = listing
        if (query) { props.query = query; props.listing = "search" }
        if (mediaKind) props.mediaKind = mediaKind
        push("pages/SourcePage.qml", props)
    }
    function openExtensions() { if (App.tv) openSettings("sources/extensions"); else push("pages/ExtensionsPage.qml", {}) }
    function openExtensionsDiagnostics() { if (App.tv) openSettings("sources/diagnostics"); else push("pages/ExtensionsDiagnostics.qml", {}) }
    // A step of a source's test (Extensions.testSource) in words, and how it went.
    function testStep(step) {
        return ({ popular: qsTranslate("ComicsPage", "Popular"), search: qsTranslate("MusicPage", "Search"), details: qsTranslate("SeriesMenu", "Details"),
                  chapters: qsTranslate("ComicReader", "Chapters"), episodes: qsTranslate("AnimeDetails", "Episodes"), pages: qsTranslate("ComicReader", "Pages"),
                  picture: qsTranslate("AnimeSettings", "Picture"), text: qsTranslate("ExtensionsDiagnostics", "Text"), videos: qsTranslate("WatchPage", "Video"), song: qsTranslate("NowPlayingPage", "Song"), subtitles: qsTranslate("WatchPage", "Subtitles") })[step] || step
    }
    // When a source last worked (Extensions.sourceHealth), and how often lately when that is not always.
    function workedText(health) {
        const when = health.okAt > 0 ? qsTr("Worked %1").arg(ago(health.okAt)) : qsTr("Has not worked yet")
        return [when, health.state === "unsteady" ? qsTranslate("HealthBars", "%1 of the last %2 worked").arg(health.worked).arg(health.recent.length) : "",
                // (The number stays beside its unit.)
                health.ms >= 50 ? qsTr("answers in %1 s").arg((health.ms / 1000).toFixed(1)).replace(/ (?=\S*$)/, "\u00a0") : ""].filter(Boolean).join(" · ")
    }
    function testOutcome(row) {
        if (row.state === "left" || row.state === "busy") return ""
        return [row.state === "none" ? qsTranslate("MusicSearch", "Nothing") : row.count > 1 ? String(row.count) : "",
                qsTranslate("InterfaceSettings", "%1 s").arg((row.ms / 1000).toFixed(1))].filter(Boolean).join(" · ")
    }
    // Changes several at once, with an Undo that puts back exactly what was.
    function undoable(ids, progress, message, change) {
        const kept = Library.keep(ids, progress)
        change()
        Library.settle(kept)
        toast(message, "info", { label: qsTr("Undo"), life: 7000, run: () => Library.putBack(kept) })
    }
    // No more of it to come, as its source or its catalogue says.
    function isOver(item) {
        return !!item && /^(finished|completed|ended|publishing finished|cancelled|canceled)$/i.test(String(item.rawStatus || item.status || ""))
    }
    // The reader's score for something done with; what is still among the
    // titles being read or watched may go to the finished ones.
    function scored(series, score) {
        Trackers.rate(series.id, score)
        const said = score + " / 10"
        // (No remote reaches a button in a message.)
        if (!score || App.tv || ["reading", "planned"].indexOf(Library.category(series.id)) < 0) return toast(said, "success")
        const list = (libraryCategories(series.media, true).find(l => l.value === "completed") || {}).label || word("completed")
        toast(said, "success", { label: qsTr("Move to %1").arg(list), life: 9000,
                                 run: () => undoable([series.id], false, qsTranslate("ListMenu", "Moved to %1").arg(list), () => Library.setOnList([series.id], "completed", true)) })
    }
    function markUnits(series, units, on) {
        const n = units.length, shows = series.media === "anime"
        undoable([series.id], true, (on ? (shows ? qsTr("%1 marked watched") : qsTr("%1 marked read"))
                                        : (shows ? qsTr("%1 marked unwatched") : qsTr("%1 marked unread"))).arg(n),
                 () => Library.markUnits(series, units, on))
    }
    function unsave(series) {
        undoable([series.id], false, qsTr("%1 left your library").arg(series.title || ""), () => Library.remove(series.id))
    }
    function forget(series) {
        undoable([series.id], true, qsTr("%1 left your history").arg(series.title || ""), () => Library.forget(series.id))
    }
    // An episode's own name, without the number many sources write before it
    // ("Episode 5 - The Slayer", "E05: The Slayer"); "" when a number is all
    // it has.
    // Its number, within its season where a source counts them by season.
    function episodeNumber(ep) { return ep.episode ?? ep.number ?? "" }
    function episodeName(ep) {
        const title = String(ep.title || "").trim()
        const rest = title.replace(/^(?:s(?:eason)?\s*\d+\s*[-–—:.,]?\s*)?(?:episode|epi|ep|e|#)\s*\.?\s*\d+(?:\.\d+)?\s*(?:[-–—:.|)]\s*|$)/i, "").trim()
        if (rest !== title) return rest
        // "5. The Slayer", when 5 is its number.
        const own = /^(\d+(?:\.\d+)?)\s*[-–—:.|)]\s+(.+)$/.exec(title)
        const its = (n) => Number(n) === Number(ep.number) || Number(n) === Number(ep.episode)
        if (own && its(own[1])) return own[2]
        return title && its(title) ? "" : title
    }

    // A chapter's number and name, told apart: "Vol. 3 Ch. 12: The Lake" is
    // { at: "12", number: "12", name: "The Lake", volume: "3" }, "Chapter 12"
    // { at: "12", number: "", name: "Chapter 12" }. What reads as neither
    // stays as it is, all of it the name. (title: the series', which some
    // repeat before it.)
    function chapterName(unit, title) {
        let text = String(unit.title || "").trim()
        const of = String(title || "").trim()
        if (of && text.toLowerCase().startsWith(of.toLowerCase()) && /^[\s:·\-–—|,([]/.test(text.slice(of.length)))
            text = text.slice(of.length).replace(/^[\s:·\-–—|,]+/, "").trim() || text
        const own = unit.number === undefined || unit.number === null ? "" : String(unit.number)
        if (!text) return { at: own, number: "", name: own ? qsTr("Chapter %1").arg(own) : "", volume: "" }
        const m = /^(?:(?:volume|vol|v)\.?\s*(\d+(?:\.\d+)?)\s*[,:;|\-–—]?\s*)?(?:(chapter|chap|ch|c|episode|ep|#)\.?\s*(\d+(?:\.\d+)?)(?![\d.]*\d)|(\d+(?:\.\d+)?)(?=\s*(?:[.:|\-–—]\s|$)))\s*(?:[:.|\-–—]+\s*)?(.*)$/i.exec(text)
        if (!m) return { at: "", number: "", name: text, volume: "" }
        const at = m[3] || m[4], rest = m[5].trim(), volume = m[1] || ""
        // Another number than its own, or a number after it: not one to trust.
        if ((own && Number(own) !== Number(at)) || /^\d[\d.\s]*$/.test(rest)) return { at: "", number: "", name: text, volume: "" }
        if (rest) return { at: at, number: at, name: rest.replace(/^[(\[]([^()\[\]]+)[)\]]$/, "$1"), volume: volume }
        return { at: at, number: "", name: /^e/i.test(m[2] || "") ? text : qsTr("Chapter %1").arg(at), volume: volume }
    }

    // The trackers a series is linked on, by name.
    function trackedOn(id) {
        App.dependOn(Trackers.services)
        App.dependOn(Library.revision)
        const links = id ? Trackers.links(id) : ({})
        return Trackers.services.filter(s => s.connected && links[s.key]).map(s => s.label).join(", ")
    }
    // A saved series' menu entry: whether its new chapters notify. They show
    // in Updates all the same.
    function muteEntry(id) {
        const muted = Library.seriesSettings(id).muted === true
        return { text: muted ? qsTr("Unmute notifications") : qsTr("Mute notifications"), icon: muted ? "bell" : "bell-off",
                 run: () => Library.setSeriesSetting(id, "muted", muted ? undefined : true) }
    }
    function toast(message, kind, action) { if (shell) shell.toast(message, kind || "info", action) }

    // An anime from an extension's source (Aniyomi, CloudStream, a
    // Jellyfin server) rather than AniList's.
    function extensionAnime(source) { return /^(aniyomi|cloudstream):/.test(String(source || "")) }

    // An AniList anime's id from any shape of it: a catalogue card, a saved
    // series (extra.anilistId), or a brief library row that has only its id
    // ("anime:anilist:<id>") and address. 0 when it has none.
    function anilistIdOf(item) {
        if (!item) return 0
        const direct = Number(item.anilistId || (item.extra && item.extra.anilistId) || 0)
        if (direct > 0) return direct
        const m = /^anime:anilist:(\d+)$/.exec(String(item.id || "")) || /anilist\.co\/anime\/(\d+)/.exec(String(item.sourceUrl || ""))
        return m ? Number(m[1]) : 0
    }

    // A show from the TV catalogue on the source picked for it, at the
    // episode asked for (0: its page).
    function openShowFrom(item, episode, season) {
        if (!shell) return
        if (!(episode > 0)) return openSeries(item)
        shell.push("pages/AnimeDetails.qml", { sourceUrl: item.sourceUrl, summary: item, wantedEpisode: episode, wantedSeason: season || 0 })
    }
    // item: a search/library map with id, media, sourceUrl, title, cover.
    function openSeries(item, fromCover) {
        if (!shell || !item) return
        if (item.media === "anime" && Router.extensionAnime(item.source))
            shell.push("pages/AnimeDetails.qml", { sourceUrl: item.sourceUrl || item.url || "", summary: item }, fromCover, item.cover)
        else if (item.media === "anime")
            shell.push("pages/AnimeDetails.qml", { anilistId: anilistIdOf(item), summary: item }, fromCover, item.cover)
        else if (item.media === "novel")
            shell.push("pages/NovelDetails.qml", { url: item.sourceUrl || item.url || "", summary: item }, fromCover, item.cover)
        else
            shell.push("pages/ComicDetails.qml", { url: item.sourceUrl || item.url || "", summary: item }, fromCover, item.cover)
    }

    // A catalogue's title that is on no source here: its page all the same,
    // with what is known of it. `note`: why there are no chapters.
    function openUnsourced(entry, note, fromCover) {
        if (shell) shell.push(entry.media === "novel" ? "pages/NovelDetails.qml" : "pages/ComicDetails.qml",
                              { url: "", summary: entry, note: note || "" }, fromCover || null, entry.cover)
    }

    // The chapters a reader goes through from `index`: the series' group
    // filters apply (one group picked, groups hidden), and of the copies of
    // a chapter number by different groups only one is read: that of the
    // group being read, else of the group with the most chapters (sites
    // such as Atsumaru list each chapter once per group, and reading went
    // 71 Alpha, 71 Delta, 72 Alpha). The chapter opened always stays.
    // `positions` holds where each one is in `chapters`.
    function readingOrder(seriesId, chapters, index) {
        const list = chapters || []
        if (!list[index]) return { chapters: list, index: index, positions: list.map((c, i) => i) }
        const settings = seriesId ? Library.seriesSettings(seriesId) : {}
        const picked = settings.scanlator || ""
        const hidden = {}
        for (const name of settings.hiddenScanlators || []) hidden[name] = true
        const group = i => list[i].scanlator || ""
        const kept = []
        for (let i = 0; i < list.length; ++i)
            if (i === index || ((!picked || group(i) === picked) && !hidden[group(i)])) kept.push(i)
        const counts = {}
        for (const i of kept) counts[group(i)] = (counts[group(i)] || 0) + 1
        const copies = {}
        for (const i of kept) {
            const number = ReadingTools.chapterIdentity(list[i])
            if (number) (copies[number] = copies[number] || []).push(i)
        }
        const reading = group(index)
        // The reader's own order of groups (the series' Preferred groups)
        // comes first; groups not in it after, as before.
        const order = settings.groupOrder || []
        const rank = name => { const at = order.indexOf(name); return at < 0 ? order.length : at }
        const skip = {}
        for (const number in copies) {
            const names = Array.from(new Set(copies[number].map(group)))
            if (names.length < 2) continue
            // The chapter opened is read in its own group's copy.
            const own = copies[number].indexOf(index) >= 0 ? reading
                : names.sort((a, b) => rank(a) - rank(b) || (b === reading) - (a === reading) || counts[b] - counts[a])[0]
            for (const i of copies[number]) if (group(i) !== own) skip[i] = true
        }
        const out = kept.filter(i => !skip[i])
        return { chapters: out.map(i => list[i]), index: out.indexOf(index), positions: out }
    }

    function openComicReader(series, chapters, index) { openReader("pages/ComicReader.qml", series, chapters, index) }
    function openWtr(address, series, chapters) {
        if (!/^https:\/\/(www\.)?wtr-lab\.com(\/|$)/i.test(address)) return
        if (App.embeddedBrowser || (App.mobile && App.webEngine))
            shell.openImmersive("pages/WebNovel.qml", {address: address, series: series || {}, chapters: chapters || []})
        else App.openUrl(address)
    }
    function openNovelReader(series, chapters, index) { openReader("pages/NovelReader.qml", series, chapters, index) }
    // A page bookmark: its chapter, at its page ({panel}) or place ({block}).
    function openReaderAt(media, series, chapters, index, startAt) {
        openReader(media === "novel" ? "pages/NovelReader.qml" : "pages/ComicReader.qml", series, chapters, index, startAt)
    }
    function openReader(path, series, chapters, index, startAt) {
        if (!shell) return
        if (series?.source === "wtr-lab" && chapters[index]) {
            toSplit = false
            openWtr(chapters[index].url, series, chapters)
            return
        }
        const order = readingOrder(series && series.id, chapters, index)
        const props = { series: series, chapters: order.chapters, index: order.index }
        if (startAt) props.startAt = startAt
        if (toSplit && shell.canSplit) {
            toSplit = false
            shell.openSplit(path, props)
        } else {
            toSplit = false
            shell.openImmersive(path, props)
        }
    }

    // SCANCORE Wrapped for a year, as a story over the whole window.
    function openWrapped(year) {
        if (!shell) return
        // Seen, from wherever it was opened (Glass's home has no banner, so
        // Activity's year card opened it there): Home's banner for that
        // year goes, in every look.
        if (year === wrappedYear()) App.setSetting("wrappedDismissed", year)
        shell.openImmersive("pages/Wrapped.qml", { year: year })
    }
    // The year Wrapped is in season for: December and the first week of
    // January show the year just ending; any other time -1.
    // Off for now: it is being remade as an event of its own, opened for
    // everyone signed in on one day, not a banner that turns up in December.
    readonly property bool wrappedOut: !!App.startAction.wrappedSeason
    function wrappedYear(now) {
        if (!wrappedOut) return -1
        // Development hook: SCANCORE_START {"wrappedSeason": year}.
        if (!now && App.startAction.wrappedSeason) return App.startAction.wrappedSeason
        const d = now || new Date()
        if (d.getMonth() === 11) return d.getFullYear()
        if (d.getMonth() === 0 && d.getDate() <= 7) return d.getFullYear() - 1
        return -1
    }

    // A watch party's anime (Party.state), for someone who joined from
    // elsewhere: its page, which starts the host's episode.
    function openPartyAnime(state) {
        if (!shell || !state || !state.anime) return
        shell.push("pages/AnimeDetails.qml", { anilistId: state.anime.anilistId,
                                               summary: { title: state.anime.title, cover: state.anime.cover || "" },
                                               partyEpisode: Number(state.episode) || 1 })
    }
    // The song playing, full screen; with a song, that song (and, with
    // `video`, its video).
    function openNowPlaying(song, video) {
        if (song && (!MusicQueue.current || MusicQueue.current.id !== song.id)) MusicQueue.playSong(song)
        if (App.tv) push("tv/TvNowPlaying.qml", { startWithVideo: !!video })
        else if (shell) shell.openImmersive("pages/NowPlayingPage.qml", { startWithVideo: !!video })
    }
    // A folder's name: "content://…/tree/primary%3AMusic%2FAlbum" (Android) is
    // "Album".
    function folderName(path) {
        const plain = /^content:/.test(path) ? decodeURIComponent(path) : String(path)
        return plain.replace(/[\/\\:]+$/, "").replace(/^.*[\/\\:]/, "") || plain
    }
    // The listener's own audiobooks, and the player: with an id, that book
    // goes on where it was left.
    function openAudiobooks() { push("pages/AudiobooksPage.qml") }
    function openAudiobook(id) {
        if (id) Audiobooks.open(id)
        if (!Audiobooks.active) return
        if (App.tv) push("tv/TvAudiobook.qml", {})
        else if (shell) shell.openImmersive("pages/AudiobookPlayer.qml", {})
    }
    // An album, artist, playlist, radio or mood of a music source (Music
    // app mode).
    function openMusicItem(item) {
        // A radio has no page: it plays.
        if (item.kind === "mix" && item.raw && item.raw.playlistId && !item.raw.browseId) MusicQueue.playRadio(item.raw)
        else push("pages/MusicCollection.qml", { item: item })
    }
    // The user's own playlists.
    function openPlaylist(p) {
        if (App.tv) openMusicItem({ kind: "playlist", source: ":own", id: p.id, title: p.title, cover: p.cover || "" })
        else push("pages/PlaylistPage.qml", { playlistId: p.id, title: p.title })
    }
    // Which one these songs go into; none: a new one.
    function addToPlaylist(songs) { if (shell) shell.playlists.get()?.show(songs) }
    // Speed, pitch and the equaliser for songs.
    function openSound() { if (shell && !App.tv) shell.soundSheet.open() }
    function renamePlaylist(p) { if (shell) shell.playlists.get()?.rename(p) }
    // opener: the page they are listed on, whose list the player follows.
    function openWatch(media, episodes, index, opener = null) {
        if (shell) shell.openImmersive("pages/WatchPage.qml", { media: media, episodes: episodes, index: index, opener: opener })
    }

    // AniList's sign-in inside SCANCORE (see AniListSignIn.qml).
    function openAniListSignIn() {
        if (shell) shell.openImmersive("pages/AniListSignIn.qml", {})
    }

    // Artists for Music's Home were picked (ArtistPicker).
    signal artistsPicked()

    // Google's sign-in for YouTube Music, inside SCANCORE.
    readonly property bool canSignInYtm: (App.embeddedBrowser || App.platform === "android") && !App.tv
    function openYtmSignIn() {
        if (shell) shell.openImmersive("pages/YtmSignInPage.qml", {})
    }

    // Lets the reader pass a site's browser check (see SiteCheck.qml).
    function openSiteCheck(url, browsing = false) {
        // Never SCANCORE's own site or the sync server (the account's session).
        if (App.protectedSite(url)) {
            toast(qsTr("SCANCORE does not open browser checks for its own site or your sync server."), "error")
            return
        }
        if (App.platform === "android") {
            // Android's own web view; its cookies come back to SCANCORE.
            const host = url.replace(/^https?:\/\//, "").replace(/\/.*$/, "")
            if (browsing) {
                if (!App.openSiteCheck(url, host, qsTr("Done"), true)) toast(qsTr("WebView unavailable."), "error")
                return
            }
            if (!App.openSiteCheck(url, qsTr("Browser check for %1. Complete any check the site shows, then press Done.").arg(host), qsTr("Done")))
                App.openUrl(url)
            return
        }
        if (shell && url) shell.openImmersive("pages/SiteCheck.qml", { url: url, browsing: browsing })
    }

    // A TV show or movie from the TV catalogue: kind "tv" or "movie".
    function openShow(kind, item, fromCover) {
        if (shell && item) shell.push("pages/ShowDetails.qml", { kind: kind, summary: item }, fromCover, item.cover)
    }

    // The same, going straight on to "Watch from".
    function watchShow(kind, item) {
        if (shell && item) shell.push("pages/ShowDetails.qml", { kind: kind, summary: item, autoWatch: true }, null, item.cover)
    }

    function openAnimeBrowse(filters) {
        if (shell) shell.push("pages/AnimeBrowse.qml", { initialFilters: filters || {} })
    }

    function openUpcoming() {
        if (shell) shell.push("pages/Upcoming.qml", {})
    }
    function openUpdates() {
        if (shell) shell.push("pages/UpdatesPage.qml", {})
    }
    function openVideoMatches() {
        if (shell) shell.push("pages/VideoMatches.qml", {})
    }
    function openLibraryCare() {
        if (shell) shell.push("pages/LibraryCare.qml", {})
    }
    // The Library at one of its media ("comic", "novel", "anime", "music"),
    // showing everything in it.
    function openLibrary(media) {
        App.setSetting("libraryMedia", media)
        App.setSetting("libraryCategory", "all")
        go("library")
    }
    function openAnimeSchedule() {
        if (shell) shell.push("pages/Upcoming.qml", { everything: true })
    }

    // For pages that refresh a list in the background: the old list when
    // the new one holds the same, so views keep their items (and scroll
    // position) instead of rebuilding them.
    // Each list remembers its own text, so a refresh writes only the new one
    // (a 2000-series library took a noticeable moment on phones). Long
    // lists come with their task's digest, made off the interface's thread,
    // which stands in for the text.
    // A task's rows, or `old` when its digest says nothing changed: then
    // the rows are never converted to JavaScript (2000+ library rows took
    // about 18 ms each load). Read in an onFinished without parameters.
    function keepTask(old, task) {
        if (old && typeof old === "object" && task.digest && old.__keepText === task.digest) return old
        return keep(old, task.result, task.digest)
    }
    function keep(old, fresh, digest) {
        if (!fresh || typeof fresh !== "object") return fresh
        const text = digest || JSON.stringify(fresh)
        if (old && typeof old === "object" && (old.__keepText || JSON.stringify(old)) === text) return old
        try { Object.defineProperty(fresh, "__keepText", { value: text, enumerable: false, writable: true }) } catch (e) {}
        return fresh
    }

    // A catalogue shelf's title by its key (Comics.catalogFeeds).
    function shelfTitle(key) {
        switch (key) {
        case "trending": return qsTr("Trending this week")
        case "ongoing": return qsTr("Popular ongoing")
        case "newfollow": return qsTr("Most followed new comics")
        case "popular": return qsTr("Most popular")
        case "top": return qsTr("Top rated")
        case "updated": return qsTr("Recently updated")
        case "newest": return qsTr("Recently added")
        case "manhwa": return qsTr("Top manhwa")
        case "manga": return qsTr("Top manga")
        case "manhua": return qsTr("Top manhua")
        case "season": return qsTr("Anime adaptations this season")
        case "finished": return qsTr("Completed series")
        case "completed": return qsTr("Recently completed")
        case "lightnovels": return qsTr("Top light novels")
        }
        return key
    }
    // Its word among others in a heading (PageArranger's groups).
    function shelfWord(key) {
        switch (key) {
        case "trending": return qsTr("Trending")
        case "popular": return qsTr("Popular")
        case "newfollow": return qsTr("New")
        case "manhwa": return qsTr("Manhwa")
        case "manga": return qsTr("Manga")
        case "manhua": return qsTr("Manhua")
        case "updated": return qsTr("Updated")
        case "newest": return qsTr("Added")
        case "ongoing": return qsTr("Ongoing")
        case "completed": return qsTr("Just finished")
        case "finished": return qsTr("Finished")
        case "season": return qsTr("On screen")
        case "lightnovels": return qsTr("Light novels")
        }
        return shelfTitle(key)
    }
    // The same list on its own page, where a list by period can be any of them.
    function listTitle(key) {
        switch (key) {
        case "trending": return qsTr("Trending")
        case "newfollow": return qsTr("Most followed new comics")
        }
        return shelfTitle(key)
    }
    // A catalogue shelf's whole list, a page at a time as it scrolls
    // (Comics.catalogList). `media`: "comic" or "novel".
    function openCatalogList(media, key, periods) {
        if (shell) shell.push("pages/CatalogueList.qml", { media: media || "comic", listKey: key, periods: !!periods })
    }

    // Incognito: nothing read or watched is recorded (Library, Activity,
    // Presence check the setting); what is showing on Discord goes now.
    function setIncognito(on) {
        App.setSetting("incognito", on)
        if (on) Presence.clear()
        toast(on ? qsTr("Incognito is on: nothing you read or watch is recorded") : qsTr("Incognito is off"), "info")
    }

    // Everything a theme file carries beyond its colours and background
    // (Customize.h): light or dark, accent, layout, arranged pages and the
    // readers' colours.
    readonly property var lookSettings: ["uiMode", "visualStyle", "materialYou", "glassBlur", "glassTint", "glassOpacity", "glassRim", "transitionStyle",
        "retroTitle", "retroTitleColor", "retroBackground", "retroCase",
        "retroLiveTiles", "retroSections", "navStyle", "navSide", "dockSide", "pageSpacing", "roundness", "barRoundness", "coverSize", "detailsLook",
        "motionSpeed", "motionIntensity", "textScale", "readerProgressWidth", "readerRailUnread", "readerRailRead", "readerRailCurrent",
        "readerProgressLook", "readerProgressEdge", "readerProgressOpacity",
        "novelTheme", "novelCustomBg", "novelCustomText"]
    readonly property var arrangedPages: ["home", "comics", "comics-top", "novels", "novels-top", "anime", "shows", "shows-tv", "shows-movie"]
    // What the ones with no stored value look like, so a file resets them too.
    readonly property var lookDefaults: ({ uiMode: "standard", visualStyle: "default", materialYou: false, glassBlur: 6.0, glassTint: 0.38,
        glassOpacity: 0.85, glassRim: 0.50, transitionStyle: "slide", navStyle: "sidebar", navSide: "left", dockSide: "bottom",
        pageSpacing: "default", roundness: "default", barRoundness: "auto", coverSize: "default", detailsLook: "corner", motionSpeed: "default", motionIntensity: "full", textScale: 1 })
    function currentLook() {
        const settings = {}
        for (const k of lookSettings) {
            const v = App.settings[k] !== undefined && App.settings[k] !== "" ? App.settings[k] : lookDefaults[k]
            if (v !== undefined) settings[k] = v
        }
        const pages = {}
        for (const p of arrangedPages) {
            const stored = PageLayout.stored(p)
            if (Object.keys(stored).length) pages[p] = stored
        }
        return { mode: App.settings.theme, accentName: App.settings.accent, settings: settings, pages: pages }
    }

    // Switches to a theme read from a .sct file (Customize.importTheme).
    function applyTheme(theme) {
        const t = Object.assign({}, theme)
        const accent = t.accent, preset = t.preset
        // Files from 2.12.0 call the Retro look "Metro".
        const look = t.look ? Object.assign({}, t.look) : t.look
        if (look) {
            if (String(look.accentName || "").startsWith("metro-")) look.accentName = "retro-" + look.accentName.slice(6)
            const settings = {}
            for (const k in (look.settings || {}))
                settings[k.startsWith("metro") ? "retro" + k.slice(5) : k] = k === "uiMode" && look.settings[k] === "metro" ? "retro" : look.settings[k]
            look.settings = settings
        }
        delete t.accent
        delete t.look
        delete t.preset
        if (!preset) {
            App.setSetting("customTheme", t)
            App.setSetting("theme", "custom")
        } else if (look && look.mode && look.mode !== "custom") {
            App.setSetting("theme", look.mode)
        }
        if (accent) {
            App.setSetting("customAccent", accent)
            App.setSetting("accent", "custom")
        } else if (look && look.accentName && (Theme.accents[look.accentName] || Theme.retroAccents[look.accentName])) {
            App.setSetting("accent", look.accentName)
        }
        // A version 2 file is the whole look: pages it does not arrange go
        // back to their defaults.
        if (look) {
            const settings = look.settings || {}
            for (const k of lookSettings) if (settings[k] !== undefined) App.setSetting(k, settings[k])
            const pages = look.pages || {}
            for (const p of arrangedPages) {
                if (pages[p]) PageLayout.save(p, pages[p])
                else PageLayout.reset(p)
            }
        }
        const name = t.name ? "“" + t.name + "”" : qsTr("The theme")
        if (!preset && t.windowOpacity < 1 && !Customize.translucentWindow && Customize.canRestart)
            toast(name + qsTr(" is on. Restart SCANCORE to make the window see-through."), "success")
        else
            toast(name + qsTr(" is on"), "success")
    }

    // A series' options at (x, y) of anchor: a long press or right click
    // on its cover.
    function seriesMenu(item, anchor, x, y) { if (shell) shell.seriesMenu(item, anchor, x, y) }

    // Resume an item from history or the library at its last unit.
    // Where the reader left off, or the chapter or episode with this key.
    function resume(entry, unit) {
        if (!shell || !entry) return
        shell.resume(entry, unit)
    }
    // A novel read aloud from where it was left, with no page of it open.
    // One whose chapters aren't known here is opened instead.
    function listen(entry) {
        const chapters = entry && entry.id ? Array.from(Library.storedUnits(entry.id)) : []
        let at = chapters.findIndex(c => c.key === entry.unitKey)
        if (at < 0) { resume(entry); return }
        if (entry.completed && at + 1 < chapters.length) at++
        const last = Library.lastProgress(entry.id)
        const block = last && last.unitKey === chapters[at].key && last.position ? (last.position.block || -1) : -1
        ReadAloud.start(Object.assign({}, entry, { media: "novel" }), chapters, at, [], block)
    }
}
