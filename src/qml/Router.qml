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
        if (!title || !unit.toLowerCase().startsWith(title.toLowerCase())) return unit
        return unit.slice(title.length).replace(/^[\s:·\-–—|]+/, "").trim()
    }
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

    property int friendRequests: 0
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
        else push("pages/FriendsPage.qml", { listCodeToOpen: match[2] })
        return true
    }
    // Settings, at one category.
    function openSettings(category) {
        App.setSetting("settingsCategory", String(category).split("/")[0])
        // Phones list the categories first; the page opens that one.
        settingsJump = category
        go("settings")
    }
    property string settingsJump: ""
    // The link the TV's "Add a repository" reads.
    property string repositoryLink: ""
    // The "Add repository" sheet, for a link or (empty) to paste one.
    function addRepository(link) {
        if (!shell) return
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
        if (!/^(scancore|tachiyomi|mihon|aniyomi|lnreader|cloudstreamrepo):\/\//i.test(t) && !/^https?:\/\/\S+\/setup\/?#/i.test(t)
                && !/^https?:\/\/\S+\/(index\.min\.json|repo\.json|plugins\.min\.json|plugins\.json)$/i.test(t))
            return false
        addRepository(t)
        return true
    }
    // The library's categories, as anime or reading media call them.
    // The built-in lists, then the user's own (custom: true).
    // The library's lists in the user's order: [{value, label, custom,
    // hidden, renamed, media}]. Hidden ones only with includeHidden (Settings) or
    // when `keep` is one of them (the list a series is on). With a media,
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
        for (const c of customs) { own[c.id] = c.name; ownMedia[c.id] = c.media || "" }
        // What the older lists hold, only when there are some to place.
        let held = ({})
        if (media && customs.some(c => !c.media)) { App.dependOn(Library.revision); held = Library.listMedia() }
        const belongs = (id) => {
            if (!media || id === keep) return true
            if (ownMedia[id]) return ownMedia[id] === media
            const holds = Array.from(held[id] || [])
            return holds.length === 0 || holds.indexOf(media) >= 0
        }
        const out = []
        for (const id of Array.from(layout.order || [])) {
            const isBuiltin = builtin[id] !== undefined
            if (!isBuiltin && (own[id] === undefined || !belongs(id))) continue
            const isHidden = hidden.indexOf(id) >= 0
            if (isHidden && !includeHidden && id !== keep) continue
            out.push({ value: id, label: isBuiltin ? (names[id] || builtin[id]) : own[id], custom: !isBuiltin,
                       hidden: isHidden, renamed: isBuiltin && !!names[id], defaultLabel: isBuiltin ? builtin[id] : "",
                       media: isBuiltin ? "" : ownMedia[id] })
        }
        return out
    }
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
    // Changes several at once, with an Undo that puts back exactly what was.
    function undoable(ids, progress, message, change) {
        const kept = Library.keep(ids, progress)
        change()
        Library.settle(kept)
        toast(message, "info", { label: qsTr("Undo"), life: 7000, run: () => Library.putBack(kept) })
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

    // item: a search/library map with id, media, sourceUrl, title, cover.
    function openSeries(item, fromCover) {
        if (!shell || !item) return
        if (item.media === "anime" && Router.extensionAnime(item.source))
            shell.push("pages/AnimeDetails.qml", { sourceUrl: item.sourceUrl || item.url, summary: item }, fromCover, item.cover)
        else if (item.media === "anime")
            shell.push("pages/AnimeDetails.qml", { anilistId: anilistIdOf(item), summary: item }, fromCover, item.cover)
        else if (item.media === "novel")
            shell.push("pages/NovelDetails.qml", { url: item.sourceUrl || item.url, summary: item }, fromCover, item.cover)
        else
            shell.push("pages/ComicDetails.qml", { url: item.sourceUrl || item.url, summary: item }, fromCover, item.cover)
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
    // An album, artist, playlist, radio or mood of a music source (Music
    // app mode).
    function openMusicItem(item) { push("pages/MusicCollection.qml", { item: item }) }
    // The user's own playlists.
    function openPlaylist(p) {
        if (App.tv) openMusicItem({ kind: "playlist", source: ":own", id: p.id, title: p.title, cover: p.cover || "" })
        else push("pages/PlaylistPage.qml", { playlistId: p.id, title: p.title })
    }
    // Which one these songs go into; none: a new one.
    function addToPlaylist(songs) { if (shell) shell.playlists.get()?.show(songs) }
    function renamePlaylist(p) { if (shell) shell.playlists.get()?.rename(p) }
    function openWatch(media, episodes, index) {
        if (shell) shell.openImmersive("pages/WatchPage.qml", { media: media, episodes: episodes, index: index })
    }

    // AniList's sign-in inside SCANCORE (see AniListSignIn.qml).
    function openAniListSignIn() {
        if (shell) shell.openImmersive("pages/AniListSignIn.qml", {})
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
    function openLibraryCare() {
        if (shell) shell.push("pages/LibraryCare.qml", {})
    }
    function openAnimeSchedule() {
        if (shell) shell.push("pages/AnimeSchedule.qml", {})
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
    readonly property var lookSettings: ["uiMode", "retroTitle", "retroTitleColor", "retroBackground", "retroCase",
        "retroLiveTiles", "retroSections", "navStyle", "navSide", "dockSide", "pageSpacing", "roundness", "barRoundness", "coverSize",
        "motionSpeed", "textScale", "readerProgressWidth", "readerRailUnread", "readerRailRead", "readerRailCurrent",
        "readerProgressLook", "readerProgressEdge", "readerProgressOpacity",
        "novelTheme", "novelCustomBg", "novelCustomText"]
    readonly property var arrangedPages: ["home", "comics", "comics-top", "novels", "novels-top", "anime"]
    // What the ones with no stored value look like, so a file resets them too.
    readonly property var lookDefaults: ({ uiMode: "standard", navStyle: "sidebar", navSide: "left", dockSide: "bottom", pageSpacing: "default",
        roundness: "default", barRoundness: "auto", coverSize: "default", motionSpeed: "default", textScale: 1 })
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
}
