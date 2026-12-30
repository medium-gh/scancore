# Changelog

Downloads for the current version are listed on the [releases page](https://github.com/medium-gh/scancore/releases).

## 4.6.0 — Unreleased

Save different Home layouts, share reader and theme presets, and export the part of your library you’re looking at.

- **Home.** Rearrange sections, rename shelves, choose their size and style, and save the result under a name. Switch between layouts or share one as JSON.
- **Appearance and accessibility.** Try two new visual styles, adjust glass and page transitions, and preview text size and motion. The existing look stays the default.
- **Library.** Sort by source or progress, reverse the order, invert a selection, change favourites in bulk, or pick a random title. Export filtered titles as CSV. A copied library health summary leaves out reading titles.
- **Comic downloads.** Choose Re-index downloads on a series to link existing CBZ files and image folders. Review matches and pick a chapter for ambiguous files without downloading them again.
- **Library History.** Preview and download earlier sync versions on supported servers. When importing synced data, you can recover missing titles without changing current entries or progress.
- **Profiles.** Everyone can upload a still profile picture and banner. Plus supporters can animate both.
- **iPhone and iPad.** Text fields use the system editing menu. Select words in the novel reader on iOS 16 or later to copy, look up, highlight or share them from the native menu.
- **Add-ons.** Open magnet links in your torrent app or connect TorBox under Settings → Sources → Add-ons and choose a torrent to play. Pair with a QR code, browser or API key. Both playback and external downloads require a manual selection.
- **Reading and playback.** Duplicate and share reading presets, preview subtitles, and adjust player controls. Novels show estimated reading time.
- **Downloads and sources.** See low storage warnings, filter downloads and installed extensions, and review a shared extension setup before installing it.
- **Settings.** Search remembers recent queries. Home, Accessibility, Notifications and Advanced each have their own page.

Thanks to [shadowguarda](https://github.com/shadowguarda/scancore/tree/1c32746b3) for the original implementations and tests adapted for this update.

## 4.5.0 — 2026-12-29

Your own videos sort themselves, subtitles can be looked for and translated while you watch, one button downloads what you need for a trip, a damaged library repairs itself, and you choose how the page of a comic or a novel looks.

- **Find subtitles.** The subtitle menu has a search now. It asks your subtitle add-ons, your other sources and the other servers of the episode, and puts your languages first. Type another title or episode if it guessed wrong. The ones made for your video come first, and it says which are forced, for the hard of hearing or translated by a machine. With a free OpenSubtitles key of your own (Settings → Shows) it looks there too. On a TV it looks for what is playing.
- **Translated subtitles.** The subtitle menu can turn the lines into your language while you watch, a little ahead of the picture, with the translation you set up for pages and novels. Your size, colours and timing still apply.
- **Your own videos sort themselves.** Anime in your folders get their cover, title and episode names on their own. “What was found” in Settings → Sources lists each show with what it was taken for: put a whole season right there, or say that it is not anime.
- **Missing episodes.** The page of a show in your folders says which episodes are not there, gaps in the middle included.
- **For a trip.** One button in Downloads takes the next chapters and episodes of everything you are reading and watching. You choose how many of each.
- **Downloads your way.** One to five at once, as fast as you allow, only while charging if you like, and the last one, three or five finished can stay. Downloading ahead no longer stops at chapters you have read.
- **New episodes download themselves.** Choose the lists, the quality and the dub in Settings → Library. Saved episodes follow the quality you chose; they took the first one before.
- **How the page of a comic or a novel looks** is yours to choose, in Settings → Interface: the cover in the corner as before, a soft background, the whole cover in the middle, or a large cover on top.
- **The player** goes to a lower quality by itself when the connection cannot keep up, and can use another one on mobile data. Mark where an opening and an ending are, and it knows them in the next episodes. Playback details say what is playing and how.
- **Louder and clearer.** Volume boost up to 300% in the audio menu, held back where it would crackle, and a switch that brings voices forward.
- **Smoother dark scenes.** Takes the stripes out of dark and foggy pictures. Off at first, as it costs some battery.
- **Your own shaders** on computers, in the Sharpen menu.
- **When a source fails** SCANCORE says why in plain words and offers your other sources right there. “Repair and test” in Diagnostics starts a source afresh, and sources that fail go last until they work again.
- **An extension update broke something?** Go back to the version before it, and stay there.
- **Reading aloud** says names the way you write them down, and a book can have its own voice. Audiobooks can skip silence.
- **Pages at a glance.** Slide along the reader’s page bar, or point at it, and a small picture shows the page you would land on. Only pages that are already loaded are drawn, so it costs no data.
- **Your score,** 1 to 10, for shows, comics and novels. The player asks once when a show or a film is over, and a button is there after the last chapter of a finished story. AniList, MyAnimeList, Kitsu, MangaUpdates, Shikimori, Bangumi and Simkl are told, a list you import from AniList or MyAnimeList brings its scores along, and the library can be sorted by them.
- **How the picture fills the screen** is remembered for each show. The one in Settings counts for all others.
- **Contrast** for pale comic pages, in the reader’s settings. Your notes, bookmarks and highlights can be saved as a file.
- **Lighter for slow devices.** One switch in Settings → Interface.
- **A damaged library** no longer keeps SCANCORE from opening: it saves what can be read, takes the rest from your newest copy and says so. Before an update changes the library, a copy is kept, and backups from every older version can be added to the library you have. On Android the daily copies can go to a folder of yours too, where they stay after uninstalling.
- **Updates** are looked for in a second place when GitHub cannot be reached. Every file is checked the same way as before, wherever it comes from.
- **Volume and brightness at the side.** While the phone is upright they can show at the side across from your finger. Turn it on under Gestures; otherwise they stay at the top in the middle.
- **Menus no longer jump.** The menu of a chapter list has its full height from the start. Sheets, dialogs, settings and descriptions that grow do so softly.
- **Discord on Android** shows SCANCORE’s name, its logo and the cover instead of “a game” and question marks, and what you read or watch stays for five minutes after you switch to another app.
- **Subtitles and pages in old encodings** (Russian, Japanese, Chinese, Korean and others) are readable now.
- **Downloaded videos** no longer come out damaged when a server was too busy for a moment: what it said about that ended up in the video.
- **Fixed:** short messages (“1 filler skipped”, how far subtitles were moved, the sleep timer) were hidden behind the player and the readers.
- **Fixed on TV:** the remote goes to the next episode when it is offered, also while the controls are up.
- **Fixed:** the player held on to a little more of the system with every frame, which could slow a computer down after hours of watching.
- **Updates on Mac and iPhone** are only announced once the file for them is there.
- **No Location on Android.** SCANCORE had it on its list of permissions because of a building block, and never used it. It is gone, and so is Storage.

## 4.4.1 — 2026-12-28

Mana’s sources run on every device, iPhone included. Characters stay inside SCANCORE, downloads are faster, and you can say which dub you want.

- **Mana extensions.** Add a Mana repository under Extensions and its sources of comics and novels work like any other, on iPhones and iPads too. They run in SCANCORE itself, so there is nothing else to install.
- **Characters open in SCANCORE,** not on AniList. Press one in About to read about them and add them to your profile. A comic matched to Comick shows the characters Comick has for it.
- **Faster downloads.** Several parts of a chapter, a video or a song are fetched at once, as many as the site can take. A part that hangs is asked for again elsewhere, and a download that was cut off goes on where it was. While you watch something from the internet, downloads leave it room.
- **Downloads** show each episode with its picture. Press it to play.
- **Dubs in the language you want.** The audio menu has the other languages too. If the source you watch does not have one, SCANCORE looks for the episode in your other sources and goes on where you were.
- **The player names languages in your own:** “Japanese”, not “日本語”.
- **Volume and brightness** show at the top in the middle, where your finger does not cover them.
- **The page of a comic** no longer jumps or shows two tabs over each other when you go from one tab to another.
- **About texts** show bold, italics and links instead of the signs for them.
- **Search from another section** works the first time. Looking for a comic while in Shows only opened Comics before.
- **Comments on a comic** are in one place, whether it is matched to AniList or to Comick.
- **Favourites have a tab of their own** on a profile, next to Reading, Activity and Comments.
- **Extensions that run their site in a hidden page** work better on computers. If the site asks for a captcha there, SCANCORE shows it to you in a window, and text and pages come through as they do on Android.
- **Chapters stay read** when a site changes its links.
- **Pages put together from pieces** no longer go missing when a piece reaches past the picture.

## 4.4.0 — 2026-12-28

Extensions run on iPhones and iPads, Android TV has new pages and a new player, SCANCORE runs on Windows computers with an ARM processor, comics, novels and anime show who is in them, profiles have favourite characters, and speech bubbles are found in many more comics.

- **Extensions on iPhone and iPad (beta).** Mihon, Aniyomi, CloudStream and Echo extensions run on the device itself, without a computer or a server. There is still one file, `ios-unsigned.ipa`, installed with AltStore, SideStore or Sideloadly as before. It is about 100 MB now, as Java comes with it, and needs iOS 17 or later. So far it has only run in Apple’s simulator, so tell us how it does on yours.
- **Browser checks and sign-ins on iPhone and iPad** open inside SCANCORE: sites that ask for a check, YouTube Music, and trackers.
- **Windows on ARM.** An installer and a portable version of their own, for Windows 11. It is new and has only been started on GitHub’s test computers so far, so tell us how it runs on yours.
- **Characters.** About shows who is in a comic, a novel or an anime, the main ones first.
- **Favourite characters.** Up to 24 go on your profile, each with a line of your own if you like. Search for them there, or hold one in About.
- **Speech bubbles.** Bubbles without an outline and bubbles joined to each other can be lifted too. The page stays dark while you go from one to the next.
- **Videos** play on Windows computers without a graphics driver too, where the picture stayed black.
- **Leaving SCANCORE on Android TV** pauses what plays, songs and audiobooks too. The sound went on, and after a while the TV took the video for a broken one and stopped it. On a phone a video pauses as well, unless it goes on in the small window.
- **A black picture with sound** after coming back to a video, when the device was short of memory. Fixed.
- **Android TV looks new.** Films, series and anime open on their own picture, with episodes, watch order, characters and details one step below. Comics and novels show their cover beside the text. SCANCORE opens on a wall of covers from your own Home.
- **The player on a TV.** The next episode comes up as a card with its picture and a countdown. Audio and subtitles sit side by side while the video goes on. A paused video tells what the episode is about. Opening, ending and chapters are marked on the timeline. Server, quality, speed and the sleep timer are in one place.
- **Smoother video on TVs with a MediaTek chip,** Sony’s among them. Their video hardware was never used, so 4K stuttered. The first moment of sound is no longer lost either.
- **Sound straight to the receiver** on Android and Android TV no longer stops the video when the receiver or the TV refuses it: the sound is played the normal way then.
- **The player says what it waits for** when a video takes longer: which source it asks, whether the video’s server answers, how fast it loads. If a server hangs up or goes silent, it is asked again and the video goes on where it was. If none of the servers works, you see what each of them said, and whether it was the server or your device. After a lost connection the video goes on by itself.
- **Add-ons have a page of their own,** under Extensions and in Settings → Sources: what each one offers, its own set-up page, which of its catalogues you want to see, a test, and why one cannot be used.
- **Source health.** Extensions → Diagnostics shows which of your sources worked lately and which fail, at which step and why, and tests all of them at once. SCANCORE learns that on your device and keeps it there.
- **On a TV,** long titles are no longer cut off after the first line, and Comics and Novels say what a title is about.
- **Series from extensions.** Some extensions call every series a film. Those have their seasons, episodes and About page now, and are found when you look for a source.
- **Subtitles inside a video** show for Blu-ray, DVD, TV recordings and MP4 files too.
- **Subtitle add-ons** are asked for films and shows from extensions too.
- **Where part of GitHub cannot be reached,** extensions and their repositories load anyway: SCANCORE tries GitHub’s other addresses.
- **Home servers and sources without https** work on Android, for extensions too. Android refused their addresses before.
- **Keyboard on Android 12.** It was open but could not be seen (issue 74). Fixed.
- **Scrolling a comic.** A second finger that brushed the screen for a moment could still zoom (issue 73). Fixed.
- **Discord on Android.** Discord can show what you read, watch and play there too: turn it on under Settings → Connections. It needs the Discord app on the same phone. It is new and has not been tried with the real Discord app yet, so tell us how it does.
- **Closing SCANCORE** while covers were still loading could end in a crash. Fixed.
- **Sharing a look.** Rows set to “Its own row” stay that way when you share a look or bring one in.
- **Colours** can be typed in short, like #f60.

## 4.3.0 — 2026-12-27

Novels can be read page by page, audiobooks play from your own files, comics lift their speech bubbles, SCANCORE is a remote for Android TV, and a backup from another app is in your library at once.

- **Pages in novels.** Tap the sides to turn pages instead of scrolling, swipe, or use the volume keys. Each page begins with the line that did not fit on the last one.
- **Search in a book.** Find words in a novel and jump from one place to the next.
- **Speech bubbles.** Double-tap or hold a bubble in a comic to read it large, in pages and in strips.
- **Two pages.** The first page can stand by itself so that spreads line up, and a double tap goes to the panel you tapped.
- **Watch Order.** It is there even when AniList does not answer.
- **Reading Order.** The same for comics and novels: the parts of a series in the order to read them, with how far you are in each. On TV as well.
- **Audiobooks.** Books from your own files, under Novels: chapters, speed, a sleep timer, and each goes on where you stopped. A folder of files counts as one book.
- **Remote for Android TV.** Your phone, tablet or computer moves around on the TV, changes the volume, types there and opens the show you are looking at. You find it where you cast.
- **Sharing.** A watch order can be sent on as text, and a list of yours as a picture.
- **Moving here.** Everything in a backup from another app is in your library at once, with its chapters and what you read. Titles whose source you do not have wait there until you add one. If something was missing before, restore the same backup again.
- **Your own videos.** Find details gives them a cover, a description and episode names. Nothing is looked up before you ask.
- **Your own files.** A file you rename or move keeps its place, history and lists.
- **Your own servers.** Emby joins Jellyfin, so far tried with a simulated server only. Jellyfin shows pictures while you seek, and comics on a server open page by page instead of being fetched whole.
- **A usual source.** Choose which source opens first for comics, novels and shows.
- **Testing a source.** Diagnostics goes through a source step by step and says where it stops.
- **Music.** The queue is there again after a restart, the next song no longer starts paused, radio plays on, and suggestions follow what you listen to. New are a sleep timer, incognito and favourite artists. Song titles in old encodings are readable.
- **Song files.** WMA, APE and WavPack play too.
- **Novel Updates** is a tracker now, for novels: sign in on its own page, and it follows the chapter you read. On Windows, Mac and Android. It is new and has not been tried with a real account yet, so tell us if something goes wrong.
- **Trackers.** Episodes count for the right season, and a match you put right counts there too.
- **Videos** start again 5 seconds before the place you left.
- **Your place** in a novel or a strip stays when the screen turns.
- **Browser checks.** On Android, some novel sources asked for the same check again after it was passed. Fixed, and the check opens on the page that needs it.
- **Scrolling a comic** no longer zooms or opens the bars when a second finger brushes the screen (issue 73). A real pinch right after a scroll zooms again.
- **Turning the screen.** On Android 10 to 13, part of the app could stay cut off after turning. That should be gone; tell us if you still see it.
- **Damaged archives** no longer fill the memory.
- **On Linux,** a SCANCORE built for the system’s own mpv no longer closes when a song or a video starts.
- **Glass.** The small player no longer turns black after a reader or player was open.

## 4.2.0 — 2026-12-26

Shows get a watch order, titles and sources are easy to put right after a move to another device, the readers remember ways of reading, and the player shows the buttons you choose.

- **Watch Order.** A new tab on shows that belong to a series: its seasons, films, OVAs and specials in the order to watch them, with what you have seen, what comes next and what can be skipped. Where the story runs in another order than the releases, you can switch. It is there for combined seasons, shows from your sources and films too, on TV as well, and without a connection once it was opened.
- **Sources that are missing.** After restoring a backup, titles stay on their own source, and extensions you had trusted are installed again by themselves. Where one is still missing, the title’s page offers it, and so does Settings → Sources for comics and novels.
- **Moving many titles.** Those that were not found or did not move can be tried again together, and each can get another match.
- **Reading held sideways.** The comic and the novel reader can turn to landscape by themselves on phones, whatever the phone is set to.
- **Ways of reading.** Save how a comic or novel reads under a name, such as strip or pages, width, colours and text, and pick it for one title or for all manga, manhwa or webtoons.
- **Sorting.** Each list in Library keeps its own order, on phones, computers and TV. A list you never changed follows the general one.
- **Player buttons.** Choose which buttons the player shows and in which order, under Settings → Shows, with a way back to the usual ones.
- **Subtitles from add-ons.** Streams show at once instead of waiting for subtitles. All add-ons are asked together, about the very file you picked.
- **Comic strip.** Its scroll bar can be turned off, next to the page bar’s switch.
- **Pages that went empty.** After loading a page again, or trying again after an error, its content could disappear some seconds later, or never arrive. Fixed everywhere.
- **Long lists.** A library of 5,000 titles and a playlist of 5,000 songs answer much faster, and downloading a long playlist or adding it to the queue no longer stops the app.
- **Episodes marked together.** Library shows the last of them, not the first.
- **Hard swipes.** On Android they now carry as far as in the phone’s other apps.
- **Dark pages in the novel reader.** The phone’s clock and icons stay readable on black and dark pages, and the sentence being read aloud has its right colour there.

## 4.1.1 — 2026-12-25

Scrolling is redone on phones and tablets, videos with sharpening no longer stop the app while they open, and the player can change speed in steps of 0.05.

- **Scrolling.** Every list on phones and tablets now glides the way the phone’s other apps do: it follows the finger from the start, moves on without a pause when you let go, and slows down softly instead of stopping short. On screens faster than 60 Hz it runs at the screen’s own pace. A swipe up or down that starts on a row of covers scrolls the page, not the row.
- **Comic pages.** Wide pages, as on a phone held sideways, are made ready before they come into view, so the strip no longer catches on them.
- **Bars in the comic reader.** The scroll bar and the page bar no longer jump when you brush them while scrolling. Rest a finger on them for a moment, then drag. A list’s own bar only shows where you are on phones and tablets.
- **Speed.** Turn on Steps of 0.05 under Speed in the player, and it goes up and down by 0.05, with the keyboard too.
- **Sharpening.** With Anime4K on, opening a video or going full screen could stop SCANCORE for several seconds, up to 18 on a computer with Best. It now comes on in small steps while the video plays, and computers keep what they prepared for the next video.
- **Comic strip.** When a page above the one you read loads during a swipe, what you read stays where it is.
- **Covers.** A cover of your own is only replaced once the new one is saved, so a full disk no longer loses it.
- **Reports.** On Android 12 and later, a report about SCANCORE closing by itself also has what Android recorded about it, and which part of the app was at work. A report about a video that froze says how the video was decoded.

## 4.1.0 — 2026-12-25

The music update: sign in to YouTube Music, keep songs for offline, watch their videos and follow the lyrics word by word. And the seasons of a show can be combined into one.

- **YouTube Music account.** Sign in from Music on phones, tablets and computers. Home, liked songs, playlists, albums and artists are then your own, and what you like or save here shows up there. The songs you play count for your recommendations, unless you turn that off. The session stays on your device.
- **Without an account.** Home is built from what you play here instead of general mood playlists.
- **Seasons in one.** Select several titles in Library and pick Combine: one tile, with its seasons inside. Each keeps its own progress, tracker and source, and Separate takes them apart again. For shows, comics and novels.
- **Offline songs.** Keep a song, an album or a playlist on your device, with its cover. They are listed under Downloads.
- **Videos.** One tap in the player shows a song’s video from the same moment, and another goes back. The song keeps playing until the video is ready.
- **Lyrics.** Word by word where someone has timed them, with Japanese, Korean and other scripts spelled in Latin letters, and a translation where there is one.
- **Sound.** Speed, pitch, a ten-band equaliser, less voice, and skipping silence.
- **Charts.** The top songs, videos and artists of 69 places.
- **Playlists by link.** Paste a link from YouTube, Spotify, Apple Music or Deezer when you make a playlist. Spotify gives the first 100 songs.
- **Songs you play.** They can be sent to ListenBrainz, under Settings → Connections.
- **Trackers.** Progress can come back from them too: what you read or watched elsewhere is marked here. Turn it on under Settings → Connections.
- **Comic files.** CBR, RAR and 7z files open on phones and tablets, and on computers without 7-Zip.
- **Songs that would not play.** Some YouTube Music songs stopped after about a minute, or never started. They now start in about a second, and a connection that gets stuck is swapped for another.
- **Home.** Your profile picture is in the corner, at the size it should be, and no longer twice.
- **When something is wrong.** A page that cannot load says so with a picture of its own, and says when the site itself is down.
- **Logos.** Trackers, Discord and GitHub show their own logos in Settings.
- **Reports.** A report about SCANCORE closing by itself now says where in the app it happened.

## 4.0.1 — 2026-12-24

Titles open even when none of your sources has them, covers in searches load faster, and you can pick the app’s icon.

- **Titles without a source.** A comic or novel that none of your sources has now opens anyway: what it is about, who wrote it, its genres, the discussion and titles like it. Find a source looks again from there.
- **Title pages.** Comics and novels no longer jump for a moment when more about them arrives.
- **Moving to another source.** Look on the same source again when a title’s address there changed or stopped working. It is found by its name, and your progress is kept.
- **Covers.** In a search over many sources, a slow one no longer holds up the covers of the others, and covers already on your device show at once.
- **App icon.** Pick one of eight under Settings → Theme. On Android the icon now takes the shape of your other icons and can follow the system’s colours.
- **Home.** A title new in Continue shows its picture straight away instead of only a blur. Your profile picture is back at the top on phones.
- **First start.** The opening shows the whole SC mark. Three of its four pieces were missing in 4.0.0.
- **Floating bar.** No more pale patch in the wrong place while it folds and opens.
- **Music.** Tapping the song in the floating bar opens the player and nothing else. The tap also reached the page behind it and could start another song. Swiping SCANCORE away while music plays or a book is read aloud no longer keeps it from opening again on Android.
- **Discord.** Show what you read, watch and listen to on your Discord profile, with the cover, chapter or episode and the time. On computers, under Settings → Connections. Titles can stay private.
- **Trackers.** Finishing a chapter from Home and then opening a title no longer closes SCANCORE for people with a tracker connected.
- **Reports.** When SCANCORE stops answering on Android, its report now says what it was waiting for ([#69](https://github.com/medium-gh/scancore/issues/69)).

## 4.0.0 — 2026-12-24

The biggest update yet: every page is redrawn, everything opens faster, and there is a new video player, a new page-by-page comic reader, friends, casting to speakers and TVs, and two-step sign-in.

- **New look.** Home, Comics, Novels, Shows, Library, Music, Activity, History, Updates, Downloads, Friends, profiles and settings are redesigned for phones, tablets and computers. Titles have new pages: a picture first for shows, the book itself for comics and novels. Pages with nothing on them yet are centred and quiet.
- **First start.** The welcome shows the real app while you choose how it looks, and lets you pick a few titles to start with. Comics and novels you picked are looked for by themselves once you add a source. A new opening on phones, computers and TV.
- **Glass.** Glass is now a switch for the default look, with the same pages in either.
- **Settings.** On phones a button at the top of Home opens them. Pages are shorter and easier to scan.
- **Speed.** Tabs open in a fraction of the time and keep their place. A show, comic or novel you opened before is there at once and refreshes behind you, and a new show lists its episodes without waiting for their names. Requests share their connections, and a cover, logo or page picture stuck on a bad one is fetched again over another. Rows on Comics and Novels that do not load keep their last titles and are asked for again. Phones let go of what is off screen to use less memory. Changing a setting no longer redraws the whole app.
- **Pull to refresh.** Pull Home, Comics, Novels, Shows, Library or Updates down to load it again. A line along the top fills as you pull and runs while it loads.
- **Video player.** Redesigned on phones, computers and in landscape: one set of controls, one panel for quality, sound, subtitles, speed and servers, and a clear way on when a video fails. Double-tap to skip, hold for 2×, drag to seek, pinch to fill, swipe for brightness and volume, lock the screen, turn the picture, save a frame, set a sleep timer. Tall videos fill the screen upright. Swipe up or down to open and close it.
- **Episodes.** Shows from your sources get their names, pictures and dates from AniList, with fillers marked, as pictures or as a grid of numbers. Settings → Shows can skip the fillers for you.
- **Subtitles.** Open a subtitle file of your own, show two languages at once and move the lines up.
- **Picture in picture.** On Android a show carries on in a small window when you leave the app.
- **Your own videos.** Add folders under Settings → Sources and play what is in them, with progress, next episode and subtitles beside the file.
- **Comic reader.** Page by page, the page follows your finger. Pages loading above no longer move the one you are reading, and a page that fails can be tried again. Two pages side by side now work on tablets and unfolded phones too. Hold a page to copy, look up or translate its text, or to hide a picture. A chapter opens where you left it, phones get the buttons along the bottom, and strip or pages is chosen for each comic. This addresses [#68](https://github.com/medium-gh/scancore/issues/68).
- **Novels.** Books you open yourself (EPUB, FB2 and MOBI) show their pictures, and a tap on any picture opens it over the whole screen. Taps and quick swipes on the words work again on phones, and the status bar stays hidden when you come back to a book. Hold a word to select it and look it up in your dictionary or translator. Your place is kept even when the system closes SCANCORE. Extensions can read larger illustrated chapters, and more sites offer a way through their browser check.
- **Music.** Play on a speaker or TV and set its volume from the app. Songs fade into each other at an even volume, pause for calls, other apps and unplugged headphones, and are tried again when they fail. Make your own playlists, arrange them, and bring them in or take them out as files. They sync with your library.
- **Casting.** Goes on with the phone’s screen off and shows on the lock screen. Devices can be added by their address.
- **Library.** A series can be on several lists. Filter by status, genre, source and more, and save a set of filters as a view. Surprise me in the ⋯ menu opens something you have not finished.
- **Coming up.** Your next episodes and chapters by day, or everything that airs. Titles on hold or dropped stay out of it.
- **Friends.** Send a title with a note, leave a heart on what friends read and watched, and see who among them is on the same title. Profiles show favourites, what you have in common and shared lists. Comments can be replied to.
- **Activity.** Your week, month and year by time or by chapters, with music.
- **Account.** Two-step sign-in with an authenticator app or a code by email. See what your synced library takes up, download it, and bring it back in.
- **TV.** Home, Shows, Comics, Novels, Music, Library, details, search and settings are redesigned for the remote. What you are watching shows in the TV’s own “continue watching” row. Under Settings → Shows, match the TV’s refresh rate to the video or send the sound straight to a receiver.
- **Undo.** Marking, clearing, moving and removing can be taken back for a few seconds.
- **Gestures.** The back swipe follows your finger, on iPhone too. Swipe a chapter or episode to mark it or download it.
- **Extensions.** One page to browse, install and update them. Filter by kind and language, see what is installed first, open an extension to read what it does or to turn its sources on and off, and add or remove repositories in one place. A repository that moved or changed its format is followed instead of failing.
- **Languages.** Every text, date and message is translated, in all 18 languages.
- **Downloads.** They finish with the app closed on Android. See what each series takes up. A show can keep its next few episodes downloaded and drop the ones you have watched.
- **Notifications.** With the cover, and Mark as read or Download from the notification, on Windows and Linux too. Mute a series, or hear about friend requests.
- **Trackers.** Choose what they hear about under Settings → Connections: everything, only what you link, or nothing. A series you unlink stays unlinked. MangaBaka, NovelList and Comick keep a series that is still coming out as reading when you catch up with it.
- **Sync.** Interrupted transfers retry while healthy copies still update your library. When two devices save progress in the same second, a finished chapter or the farther position wins.
- **Your year.** A card of your year to save or share. SCANCORE keeps reading sittings, list changes and songs played on your devices for it. Clearing your history clears them.

## 3.6.4 — 2026-12-21

Fill gaps in comic chapters from other sources, cast episodes to Roku and confirm before removing downloads.

- **Downloads.** Tap or hold a downloaded chapter’s green checkmark to review the removal and choose Remove download or Cancel. Episodes and bulk removals also ask for confirmation. This addresses [#67](https://github.com/medium-gh/scancore/issues/67).
- **Comics.** Turn on Unified chapters in a series’ chapter filters to check up to six other sources in the same language, starting with pinned sources. Matching copies can fill gaps and serve as backups if a chapter fails to open. Ambiguous matches are skipped.
- **Sources.** Pin or hide individual sources and filter discovery to English. Hiding a source keeps your library entries and downloads available.
- **Phone player.** Playback controls are centered. Enable Hold before seeking to avoid jumping ahead when you swipe.
- **Casting.** Find a Roku on your network or enter its IP address. SCANCORE converts supported subtitles for Roku. If Play on Roku is unavailable, try Media Assistant.
- **Android.** Choose Web Video Caster as an external player. SCANCORE now passes the video type and request headers to compatible players.

## 3.6.3 — 2026-12-21

Lock the player on your phone, browse updates from your sources and find translated novels with Novel Updates.

- **Phone player.** Tap the open padlock to prevent accidental pauses, seeks and swipes. Tap the video to show the padlock in the top left, then tap it to unlock.
- **Comics and novels.** Global shows popular and recently updated titles from enabled sources. Selected uses the sources you pick. A slow source no longer holds up the others.
- **Latest chapters.** Comics now uses the same latest lists as each extension's own page. Sources without a listing show an explanation instead of a blank row.
- **Continue Reading.** Finish the latest chapter and the comic leaves Continue Reading. When a refresh finds another chapter, the comic returns at the next unread one. Your library and history stay intact.
- **Comic library.** See downloaded and available chapter counts on the library screen. Chapter lists and grids point out gaps in the source's numbering.
- **Novel highlights.** Select a passage to copy it or highlight it. Select a highlighted passage again to remove the mark.
- **Novel catalogues.** AniList stays the default. Choose Novel Updates in Settings → Connections → Novels catalogue for trending, popular and recently updated novels. If a catalogue is unavailable, you can switch directly from the Novels page.

## 3.6.2 — 2026-12-20

Preview a page before jumping, keep your place when a video fails and merge reading data from another device.

- **Reading.** Drag to preview the page number or chapter percentage. Release to jump. Turn on chapter thumbnails in Reading settings for sources that provide them.
- **Playback.** Automatic quality selection tries other available streams when one fails. With autoplay on, the player can prepare the next episode’s sources on unmetered Wi-Fi or Ethernet. TV controls show the time and when playback will finish.
- **TV.** Review extensions from your other devices in one dialog with the remote. If audio starts without a picture, the player retries with software decoding. You can also turn it on in playback settings.
- **Sources.** Updated comic extension support. Anime sources can show related titles on the details page.
- **Downloads.** See estimated episode sizes during downloads. SCANCORE checks free space on the target drive, including room to merge files. New novel downloads keep illustrations for EPUB export.
- **Backups.** Merge library entries, progress, bookmarks and notes under Settings → Storage. Newer changes take priority. Full restore is still available.
- **NovelList.** Sign-in can follow redirects to the login provider.
- **Android.** The installer checks the app signature and install permission, and explains what to do if the active profile still blocks the update.

## 3.6.1 — 2026-12-20

SCANCORE filters adult results on Comick, scrolls both ways between novel chapters and saves desktop anime downloads as single MKV files.

- **Comick.** Turning off adult sources now hides explicit and unrated titles in search, lists and home shelves.
- **Sources.** Open a site inside SCANCORE with the globe button or use your browser as before.
- **Novels.** Scroll back into the previous chapter. Check the percentage or drag the progress bar to move through the chapter.
- **Sign-in.** Google sign-in shows when it’s connecting and lets you reopen or copy the link. MyAnimeList waits for you to return on phones and retries a failed address lookup.
- **Anime downloads.** On desktop, install FFmpeg and choose a folder in Settings → Storage. Episodes download and merge on that drive into one MKV each, including downloaded subtitles. ([#65](https://github.com/medium-gh/scancore/issues/65))

## 3.6.0 — 2026-12-20

SCANCORE comes to Android TV, and you can now download comics to a folder you choose.

- **TV.** A new opening, Home and player controls built for the remote. Give each profile a PIN and choose All titles, No 18+ or Kids. Scan a QR code to sign in with Google on your phone. Add repositories with the remote and keep browsing while extensions install.
- **TV installation.** Most TVs use the armv7 APK. Use Downloader or Send Files to TV to install it.
- **Library.** Anime and manga can have separate categories. Watched marks now appear on covers.
- **Phones.** Settings opens from the tile you tap. The player uses the full width of the screen.
- **Episodes.** Subbed and dubbed versions share one entry, using your preferred audio when available.
- **Comic downloads.** Choose a folder in Settings → Storage. Save one CBZ per chapter or keep the individual images ([#64](https://github.com/medium-gh/scancore/issues/64))
- **Performance.** Lower memory use on phones and faster first opens.

## 3.5.2 — 2026-12-19

A new Shows page, and lists you can keep out of All.

- **Shows.** One page for films, series and anime: a spotlight to start, Continue watching, then trending, popular, in cinemas, top rated and genre rows, anime and your video sources, each loading as you reach it. All, Movies, Series and Anime narrow the page, and search covers films and series together. Watch on the spotlight goes straight to where to watch it.
- **Library.** Hold or right-click a list and choose Keep out of All: its series stay under their own chip but leave All ([#63](https://github.com/medium-gh/scancore/issues/63)).

## 3.5.1 — 2026-12-19

YouTube Music built in, a new first-run setup, and a new licence.

- **YouTube Music.** Settings → Interface → Music from switches the Music tab between your sources and YouTube Music, no account needed. Home has moods, Speed dial, Quick picks and Forgotten favourites from what you play, then YouTube Music’s own shelves. Explore has new releases, charts, and moods and genres. Search suggests as you type and narrows to songs, videos, albums, artists or playlists. Artist pages have a banner, top songs, albums and an about section. Albums and playlists open in full, long playlists load as you scroll, and every song starts a radio. Now Playing adds a Related tab and synced lyrics. Library keeps your saved songs, albums, followed artists, playlists and history on this device.
- **Setup.** Five steps instead of seven: what you’re into, the look, bringing your library over, an optional account, and a last screen with alerts, trackers and where music comes from. Sign in with Google or email, or tap Not now.
- **Licence.** SCANCORE is now licensed under the GNU GPL, version 3 or later. Releases up to 3.5.0 stay under the MIT licence (see NOTICE.md).

## 3.5.0 — 2026-12-19

Shows and films alongside anime, new Settings and Music, and MangaBaka tracking.

- **Shows and films.** Browse TV shows and movies by genre and trending lists, with cast, episodes, the franchise and similar titles on each page. Track them on Simkl, which also scrobbles what you watch and brings back what you watched there. Pin catalogues and trending lists to Home.
- **Watching.** Skip intros, recaps and credits where the data exists. Each title remembers its speed and subtitle timing, and subtitles can be matched to the speech on your device. After three episodes in a row SCANCORE asks before playing a fourth. The next episode stays on the same release, and films show as films in Continue.
- **Schedule.** Saved shows' air dates appear in the Schedule.
- **MangaBaka.** Track comics and novels on MangaBaka and import your MangaBaka library from Settings → Connections.
- **Library filters.** Downloaded and Unread each cycle through on, reversed and off, and work together.
- **Settings.** A new layout: quick tiles, settings you can change in place, a search that finds single settings, section chips, and Undo for recent changes.
- **Music.** Every source gets its own pill: your files, saved songs and each music extension. Search all of them at once, reorder or switch sources off, and play the current song from another source. Extensions that offer a home show moods, albums, artists, playlists and a radio that keeps playing.
- **Fixed.** Large video extensions no longer run out of memory while loading on computers. The keyboard no longer pushes the page out of view.

## 3.4.8 — 2026-12-18

The phone tab bar, closer to its design.

- **Search from the bar.** The round button stretches into a search field, with recent searches and shortcuts to every page without a tab.
- **Music player.** Tap the player to open it in place, with larger controls and seeking. While docked in the folded bar it shows a small equaliser.
- **Keyboard.** The bar moves out of the way while you type in any other field.
- **Tab bar corners.** Settings → Interface → Tab bar corners sets the bar's corners on their own. By default they follow Corners.
- **Small phones.** The current tab keeps its name on screens narrower than 360 px.
- **Fixed.** Titles on hold, planned, dropped or completed no longer appear in Continue Reading.

## 3.4.7 — 2026-12-18

A new floating tab bar on phones, plus better downloads and reading tools.

- **Floating tab bar.** On phones the Classic bottom bar becomes a floating bar. Swipe across it to change tabs. It folds while you scroll, and the music player docks inside it. Search opens from the round button. The bar follows your Corners setting.
- **Download queue.** Pause and resume the whole queue, or download only on Wi-Fi or Ethernet. Interrupted comic chapters continue from the last saved page.
- **Download ahead.** Turn it on for a series to queue the next two unread chapters while you read, on Wi-Fi only. It never runs in Incognito.
- **Notes and bookmarks.** Search every note and bookmark from the Library. EPUB and FB2 footnotes now open in place.
- **Editions.** Link two saved editions of a title to move between them. Each keeps its own progress.
- **Saved searches.** Save a filtered search and run it again later.
- **Video.** Undo a skip within a few seconds. Change subtitle timing on SCANCORE's own player. Auto-skip for endings is now a separate setting.
- **Daily library copies.** Settings → Storage can keep three daily copies of your titles, progress and notes in a folder you choose, and restore one.
- **Sync.** When a synced position moves you back a long way in a chapter, you can keep it or restore your own.
- **Removed.** Online anime songs and online lyrics. Music plays your own files and music extensions; lyrics come from your files or the extension.

## 3.4.6 — 2026-12-16

- **Privacy choices.** Sign in with a local-only library to keep SCANCORE sync off on this device. Choose Anonymous for individual comments, replies and reviews or set it as your default in Settings → Privacy. The server retains the link to your account for moderation.
- **Larger library covers.** Choose a cover size separately for Comics, Novels and Shows. On phones, open the Library's View menu and choose Extra large covers for two covers per row. Choose Use interface size to follow the app-wide setting again.
- **Android playback.** Rotating into fullscreen now skips layout work on hidden tabs. New timing diagnostics help distinguish rotation delays from video startup.

## 3.4.5 — 2026-12-14

Large libraries sync in smaller batches. Reading and viewing progress goes first.

- **Resumable uploads.** SCANCORE saves its place after each library request and backs off when a server is busy. Signing out cancels the active sync.
- **Video diagnostics.** Hang reports now include the last known decoder and ask what happened before playback froze. We are still investigating [#58](https://github.com/medium-gh/scancore/issues/58).

## 3.4.4 — 2026-12-13

Choose a folder on Android to browse multiple EPUBs at once.

- **EPUB folder scanning.** Add a folder in Settings → Sources. Novels → On this device refreshes automatically and shows books from that folder and its immediate subfolders, including titles and covers when available. [#57](https://github.com/medium-gh/scancore/issues/57)

## 3.4.3 — 2026-12-13

Open EPUBs directly from Android’s system file picker.

- **Android EPUB imports.** Choose a book from Novels or Settings → Sources, even when the storage provider hides the filename in the document link. SCANCORE keeps a private copy so you can reopen it after the picker’s permission expires. No manual extraction or moving files is needed. [#56](https://github.com/medium-gh/scancore/issues/56)

## 3.4.2 — 2026-12-12

Turn back into the previous chapter at its last page, zoom out in the vertical strip, and smoother zooming and reader menus.

- **Previous chapter.** In page mode, swiping back from a chapter's first page opens the previous chapter at its last page. The chapter buttons still open a chapter at its start.
- **Zoom.** Pinch below the screen's width in the vertical strip to see more of it at once; Settings → Reading → Zoom out in the vertical strip turns this off. Pinching past the fit no longer stops dead, a release near the fit settles onto it, and double tap zooms to 2x with a smoother animation.
- **Taps.** Where double tap zooms, a single tap waits a moment, so a double tap no longer shows or hides the controls or scrolls the strip first. Taps between the header buttons no longer hide the controls, and tooltips on phones appear only on a long press.
- **Reader menus.** Tapping the settings, chapters or More button again closes its menu instead of reopening it. On phones, Reader settings moved into the More menu, and its sheet slides up and down smoothly.

## 3.4.1 — 2026-12-12

Compare comic sources in tabs, auto-scroll from the reader header, and more LNReader plugins load again.

- **Search tabs.** Middle-click a comic result, or use its menu, to open that source in its own tab and compare sources. The tab bar stays hidden until you open one.
- **Reader.** A small play/pause button in the header starts and stops auto-scroll. Zooming in and out is animated, unless reduced motion is on.
- **Pickers.** Tapping outside an option sheet closes it.
- **LNReader plugins.** Plugins that use LNReader's newer error and web-page helpers load again; many recently updated sites had stopped opening. Filters that take several words show as one field: separate the words with commas.

## 3.4.0 — 2026-12-12

Customize Home across comics, novels and shows, browse WTR-LAB, and set comic strips to the width you prefer.

- **Startup and search.** Installed sources load before the full repository catalogue. Automatic library checks respect the last check time and use at most three workers. The “Watch from” screen lists matching sources as they answer and cancels unfinished searches when you leave.
- **Touch controls.** Search requests the keyboard on press. Cover cards skip entrance animations on touch screens, ignore long presses during a scroll or after reuse, and close their menu on Back and navigation. [#48](https://github.com/medium-gh/scancore/issues/48)
- **Comic links.** Ordinary site links can open through a matching Mihon extension. If a saved title belongs to a retired source, choose Move to another source to transfer progress. [#55](https://github.com/medium-gh/scancore/issues/55)
- **Reader.** Set a vertical strip to 67% of the window, choose another percentage, or keep a fixed pixel width. The controls work with per-series settings, the keyboard and Ctrl+wheel.
- **Home.** Comics, Novels and Shows have discovery shelves. Choose a catalogue feed or My library, reorder or hide sections, and add a WTR-LAB shelf. The main navigation now uses Shows and Music.
- **Show covers.** Watch status and episode progress appear on cards. Switch them off in Settings → Shows.
- **Novels.** Browse WTR-LAB in Novels or paste a book link. Save books to your library and resume chapters in the site's online reader. WebToEpub runs in your browser. Open the exported EPUB from Novels or drop it onto the desktop window.
- **CloudStream.** Plugin lists now accept internal names with spaces and plus signs, including CNC Verse. [#54](https://github.com/medium-gh/scancore/issues/54)

## 3.3.2 — 2026-12-10

Full-screen fixes, an Android crash fix, and safer downloads and network requests.

- **Full screen.** On phones with a camera cutout, full-screen video, the readers and Now Playing now fill the strip beside the cutout with their own colour. Previously that strip showed the theme's background.
- **Android stability.** The Android app now uses Qt 6.12.1. Earlier versions could close when the phone woke or when you returned to SCANCORE while an accessibility service was active. [#50](https://github.com/medium-gh/scancore/issues/50), [#53](https://github.com/medium-gh/scancore/issues/53)
- **Downloads.** A comic page is saved only if it is a picture. A site's error page or empty reply now fails the download, which can be retried.
- **Network.** When a site asks to wait a few seconds (Retry-After), SCANCORE retries once after that delay. Sign-in headers, cookies and keys are no longer sent to a different site after a redirect.
- **Diagnostics.** Shared reports also hide access tokens, API keys and IP addresses.
- **Library.** A library left partly upgraded by an earlier build now opens instead of stopping at start-up.

## 3.3.1 — 2026-12-08

Watch native video in a floating Windows player, choose an external player, and adjust the spacing on Home.

- **Windows playback.** Open Picture in picture from the player toolbar or menu. Resize the floating window, pause or skip five seconds, then return to the main player. Under Settings → Anime, choose the Windows video association or a player executable with optional launch arguments.
- **Home and Browse.** Choose greeting spacing and refresh shelves individually. Source pages retain saved titles when a list refresh times out and can open another enabled anime source with the same search.
- **Library and backups.** Preview entry and progress counts before restoring a SCANCORE backup. Restore checks database integrity and preserves a copy of the previous library.
- **Downloads and reading.** Move a queued item to the front. Choose a comic page-preloading profile in Reading settings.
- **Diagnostics.** Preview a redacted extension report with database and cache checks. Incognito searches stay out of Recent searches.

## 3.2.2 — 2026-12-07

- **Profile comments and social links.** Leave a comment on a visible profile. Profile owners can remove any comment on their profile. Paste a social profile address to display its platform icon.
- **Home on phones.** The default greeting and Edit page button now share a row.
- **Followers and following.** Follow a profile, see its counts, and find your followers and the accounts you follow under Friends. Following someone keeps friends-only activity private.
- **Anime playback.** External HLS audio tracks use the same stream handling as the video. Tested with Solo Leveling episode 1 on AnimeKai and AniWave.
- **Extension feeds.** Sources without a Latest listing can show Popular titles, including J-Novel. The default Feed omits AnimePahe, Royal Road, XOXO Comics, and ShowBox. Installed sources remain accessible from their source pages.
- **CloudStream and comics.** The extension runtime includes Gson for plugins that need it. When a comic source sends a web page in place of a page image, the reader explains what happened.

## 3.2.1 — 2026-12-06

Fixes for video playback, comic extensions, and profile pictures, plus an optional Shows catalogue.

- **Video playback.** Updated the Windows extension runtime for compiled video extensions. Playback now selects available external audio when no track is active, while respecting audio-off and language preferences.
- **Extension discovery.** Repositories can supply multiple lists. A failed refresh keeps saved results where available, and a failed update keeps the installed extension. Search also finds packages by their identifiers.
- **Comic extensions.** The reader passes chapter names to extensions such as XOXO Comics, and MangaDex covers load through the source's image client.
- **Novel extensions.** Royal Road's shelf offers a browser check and retries once it finishes.
- **Profile pictures.** Account settings and profile pages reuse cached images and retry failed downloads.
- **Shows.** Choose Shows under Settings → Anime to browse films and series from enabled sources. Films have one playback action, and series can show a season selector. Choose Anime to switch back.
- **On phones.** Catalogue covers load as they approach the screen.

## 3.2.0 — 2026-12-06

Profiles, friends and account settings are available across the app and website.

- **Profile cards.** Choose a gradient, add a bio and links, and share your profile. Plus members can use an image or animated banner.
- **Friends and privacy.** Find readers by username, manage requests and blocks, and choose who can see your profile, reading activity and library.
- **Account settings.** Edit your profile, crop images, review signed-in devices and manage sign-in methods from one place.
- **Android extensions.** Opening an installed anime source now downloads missing support files and uses the installed version.
- **Phone navigation.** Tapping a search field opens the Android keyboard. Comics and Novels keep their page actions beside the title.

Android TV support is planned for 3.3.

## 3.1.1 — 2026-12-05

Panel by panel reading, profiles for everyone on one device, editable series details, chapters that stay when a source removes them, preferred scan groups, comments shared by every source of a comic, extensions that set themselves up from your other devices or a shared link, much smaller downloads and smooth scrolling on phones.

- **Panel by panel**: in pages, turn it on in the reader's settings (or press G). Each page's panels are found along their gutters and shown one at a time, zoomed to fit with the rest of the page darkened, in the reading direction. Turning goes to the next panel, then the next page; a pinch or double tap frees the zoom until the next turn. A page without clear panels shows whole.
- **Profiles** (Settings → Profiles): several people on one device, each with their own library, progress, history, settings, sync account and sign-ins.
- **Edit details**: a series' title, cover, author, status, genres and description can be changed from its page, and Use as cover is on a page's menu.
- **Removed chapters stay**: a chapter a source takes down stays in the list while it is downloaded or bookmarked here, marked Removed from source.
- **Preferred groups**: in a series' chapter filters, pick whose copy the reader goes on with when a chapter is out from more than one group.
- **Shared comments**: a comic from any source finds its entry in the public catalogue by title, so comments, reviews and page reactions are the same whichever source you read it from.
- **Easier extensions**: your repositories and extensions go with your sync, and your other devices offer what they lack (a card on Extensions, and a note when they arrive). Series in your library offer the extensions they come from. Install all sets everything up at once, and Share this setup gives a link that opens the same sheet on any device. An extension that isn't signed asks to be trusted as it installs.
- **Smaller downloads**: the Android download is about half the size. Windows and macOS pass site checks and sign-ins in the system's own browser engine, as the anime player already did, so they no longer carry a browser of their own; the extensions runtime now comes with the desktop packages instead of downloading with the first extension.
- **Smooth on phones**: lists no longer stutter as they scroll, in every look. The Glass look's pieces behind each button, card and panel were built and moved on every frame even when the look was off; now they exist only in the Glass look. Covers build less as they scroll in, and the app opens a little sooner on computers.
- **Plus**: Settings → Account has Upgrade, which opens Plus on scancore.onl.
- **Wrapped**: opening this year's Wrapped from anywhere counts as seen, so its banner on Home goes away.


Hide or erase ads and banners in pages, animated GIF and WebP pages, avatar frames and titles, time spent in each series, suggestions of what to read next, and sheets on phones that open again.

- **Hide or erase ads and banners**: a page's menu (long press or right click) has Hide this picture everywhere, for a group's ad or banner that comes back every chapter, and Erase part of it…, where boxes dragged over the page are painted over with the colours round them. Either one follows the picture to every chapter it shows up in; in the long strip a hidden picture folds to a thin line you can tap to show it there. Settings → Reading → Hidden and erased pictures lists them all, to show one whole again.
- **Animated pages**: GIF and animated WebP pages play in the comic reader, in pages and in the long strip, and only while they are on screen.
- **Frames and titles**: the owner can give an account an animated frame round its picture and a title, shown beside your name in comments and on the website alike. Your picture now shows on the home page in the Glass look too, not just an icon.
- **Time in each series**: a series' page says how long you have spent in it (on every synced device), about how long a chapter or episode takes you, and how long it would take to catch up.
- **What to read next**: comic and novel pages suggest what other readers went on to, and Comics and Novels have a For you shelf from what you read lately, without what you have read or saved. Not interested on a cover's menu (long press or right click) leaves one out.
- **Sheets on phones**: the language list, menus and Read from no longer dim the screen and stay hidden after they were closed once.
- **Novels**: the shelves of sources that were taken out no longer show on the Novels page.
- **Profile pictures**: animated (GIF) pictures can't be uploaded for now.

## 3.0.1 — 2026-12-04

Reading and watching come from extensions only, downloading many chapters or episodes at once, switching search modes without a stall, the search bar above the keyboard on phones, your own font for the whole app, a clean start, and installs that repair themselves. 3.0.0 was withdrawn; everything in it ships here.

- **Extensions only**: SCANCORE no longer has sources of its own. Comics, novels and anime come from the extension repositories you add, your own servers and your files; Comick, AniList and MyAnimeList stay for finding series and their details. Series saved from the old built-in sources keep their progress and are listed under Settings → Sources → No longer available, with Move them. The downloadable pack of extra novel sites is gone too: its series are listed there the same way, and its download (about 400 MB) is removed.
- **Download many at once**: the download button on a series offers the next 5 or 10 unread chapters (unwatched episodes), all of them, or everything not downloaded yet, and Choose… lets you pick: tap to pick one, hold for everything between it and the last one picked, or pick all, unread or not downloaded with one tap, then download, mark or remove the downloads of the ones picked. "Pick from here" on a chapter's or episode's menu starts with it.
- **Novels run on**: keep scrolling at the end of a chapter and the next one follows, its title and text right below, with no button to press (as comics in long-strip mode do). On by default; the reader's text options and Settings → Reading turn it off.
- **Translate into any language**: the reader's language list and Settings → Reading → Translate into offer about 90 languages, not only the 19 the app itself is in, each under its own name with the English one beside it, and a search over both. The list fits the Glass look, and on phones opens as a sheet above the keyboard.
- **No stall switching search modes**: Catalogue, Global and Selected switch without the shelves being rebuilt (a quarter of a second on a computer, longer on phones).
- **Search on phones**: the field stays above the keyboard instead of being pushed off the top, and long titles no longer run into the chapter beside them.
- **Coming back to the app**: SCANCORE redraws when you return to it, so the Glass look no longer comes back blank, and stops drawing as soon as it is left, which fixes a crash on Android when the keyboard was open as you switched away.
- **Welcome**: covers come in sooner, and the wall stays dark until they do instead of showing coloured tiles.
- **Your font**: Settings → Interface → Font sets one font for the whole app, the app’s own or any installed on your device, each shown in its own face. The novel reader’s font list shows its fonts the same way.
- **A clean start**: the window no longer flashes white before it is drawn on Windows, and on Android the app opens dark, status bar included.
- **Broken installs repaired**: installing over a copy clears the files an older version left behind (an old plugin or library could keep SCANCORE from starting), a folder deleted by hand is installed again, and records of copies that are no longer there are removed.
- **Updates go to the copy you run**: with SCANCORE installed both for you and for everyone, an update now goes to the copy that is running, not the one the installer guesses.

## 3.0.0 — 2026-12-04

Withdrawn; everything here ships in 3.0.1.

Search where you choose (the catalogue, every source, or the sources you pick), translated pages that look drawn on and work into every language, updates on Windows that stick, magnifying where you hold, and dialogs that fit on phones.

- **Search where you choose**: Comics, Novels and Anime each search their catalogue (Comick or AniList), every source you have at once (Global), or the ones you pick (Selected), chosen under the search field or in Settings → Sources. Results from several sources come in as each one answers, a row per source or one grid; sites that failed or need a browser check fold into chips you can open. A site you had picked before carries over as Selected. Read from also asks your pinned, recent and own-language extensions.
- **Translation into every language**: translating pages failed for most targets other than English (Traditional Chinese and both Portuguese were refused, pages came back untranslated or English into English) and could not download its offline parts on Windows and Linux. Each service is now sent the language codes it accepts, the source language is read from the text when it is not known, and offline translation covers every language: a model of its own where there is one, a many-language model for the rest.
- **Translated pages look drawn on**: each bubble takes the page's own colours and its room, text starts at the original's size and never breaks a word over two lines, and text over the art is a light label the drawing shows through. Page numbers, dots, watermarks and other marks are no longer "translated", side-by-side captions are kept apart, and vertical Japanese and Chinese are read better.
- **Updates on Windows that stick**: with SCANCORE installed twice (for you and for everyone), an update went to one copy while your shortcut opened the other, so every start offered the same update. The installer now removes the older copy; your library and settings stay.
- **Hold to magnify**: holding on a page magnifies the spot under your finger or pointer.
- **Dialogs on phones**: buttons in dialogs share the width or stack instead of running off the edge, and dialogs stay above the keyboard and below the status bar.
- **Translating on Android**: waits while Play services fetches its text reader instead of failing, and no longer crashes under ARM translation.
- **Extensions**: filter what is installed by kind, updates, trust and errors; long names use the room there is. Adding a repository asks only for its link.
- **Welcome**: the covers always load (and ask again if they fail), and the optional scancore.onl account has a step of its own.

## 2.20.0 — 2026-12-03

A Feed of what your extensions just released, Comix and Weeb Central work again, your theme follows you to every device, tidier filters, zoom in the long strip, and subtitles that keep your language.

- **Feed**: a new page in the sidebar (and under More on phones) with the newest releases from every extension you have, one row for each source, loaded as you scroll. Filter it to comics, anime or novels; See all opens that source's full latest list.
- **Comix, Weeb Central and other extensions work again**: extensions that run the site's own scripts showed Error on Windows, macOS and Linux, as the stand-in for Android's script engine could not run modern scripts. The Extensions runtime now carries QuickJS, the same engine as on Android. It updates by itself to version 13.
- **Your look on every device**: syncing (with an account, your own server, WebDAV or a folder) now carries your theme, Glass or Retro, accent, roundness, cover size, motion and Home greeting. The latest change wins; text size, e-ink and where the sidebar or dock sits stay per device.
- **Filters as dropdowns**: long lists of genres and tags (Comick, AniList, extensions' own filters) are now a searchable dropdown instead of a wall of chips. Click a genre once to include it and again to leave it out; what you picked shows as chips below. Several extension filters that did nothing (sort, content rating, group options such as Formats and Demographic) now work.
- **Zoom in the strip**: pinch (on a touchpad too), double-tap, or Ctrl + mouse wheel past the window's width zooms the long-strip reader; scrolling and the next chapter work as before.
- **Subtitles keep your language**: the subtitle language you pick in the player is kept for the next episodes, even when a source lists its tracks in another order, instead of switching between languages.
- **The update banner after updating**: the "is ready, Restart" banner could stay after updating, when the installer had failed or a second copy of SCANCORE was installed elsewhere. It now says when another copy is newer and offers to open it, and runs the installer again when the last one did not finish.
- **Hints where they help**: installing an extension says where its titles are, with a Browse button; adding a series to your library says it will be checked for new chapters. On phones, pressing and holding an icon button shows what it does.
- **No false hang reports on Android**: turning the screen off with SCANCORE open could leave a report saying the app had stopped answering, though nothing went wrong: Android pauses the app before telling it so, and that pause was counted. It no longer is.
- **Glass**: the Continue button on Home has a hover and press of its own.

## 2.19.0 — 2026-11-29

Library checks are faster and gentler on sites, searching while one runs no longer stalls, your library's covers stay put, no more freezes coming back to SCANCORE on Android, and NovelList for web novels.

- **Searching during a library check**: a check of a large library used the same workers as search, so a search started meanwhile could wait behind hundreds of series and report sources as too slow. Library checks now run on their own.
- **Each site at its own pace**: a library check asked a site about many series at once, which sites answered with "too many requests" and browser checks. Each site is now asked about one series at a time, more (up to three) while it answers quickly, and paused, then asked again, when it pushes back. A site showing a browser check SCANCORE cannot pass is not asked about the rest of its series in that check, so it no longer waits on the same check for each one.
- **Only series that are due**: checks by themselves skip series not due a chapter yet, going by how often each one releases, and keep looking every check while a chapter is late. Series on a break are looked at less often, and every series at least every four weeks. Checking by hand looks at them all. Turn it off in Settings → Library ("Skip series not due a chapter yet").
- **Checks cut short keep what they found**: each series is saved as soon as it is checked, longest unchecked first, so a check Android stops after its ten minutes keeps its new chapters, and the next one picks up where it ended. The one-notification-for-all summary carries over too.
- **Library covers stay**: covers of your saved series and of the 200 you read last are kept apart from the image cache, so filling it with chapter pages or pressing Clear no longer removes them, and they show without asking the site again.
- **No freeze coming back on Android**: after SCANCORE sat in the background a while, coming back to it could leave it stuck, and Android reported that it had stopped answering (issue #46). Its window is now put away while SCANCORE is in the background and brought back when you return, so nothing tries to draw while Android has taken the screen away. Hang reports on Android and Linux now show every thread, to find any freeze that is left.
- **NovelList**: NovelList (novellist.co) joins Settings → Connections, for web novels. Press Connect, sign in on the page that opens and press Done, and your reading progress goes to your NovelList reading list (issue #42).
- **No freeze starting the installer on Windows**: starting the update's installer, an outside video player or a restart waited in the window while Windows (often an antivirus) looked at the program, and SCANCORE stopped answering for seconds (issue #41). They start in the background now.
- **Linux AppImage with your own Qt settings**: Qt settings meant for the system's Qt (QML import paths, the qt6ct theme, the kvantum style) made the AppImage load plugins built for another Qt and crash before its window appeared (issue #44). It now leaves out paths outside itself and themes or styles it does not carry.
- **Database warnings**: threads could meet the database connection of a thread that had ended ("requested database does not belong to the calling thread"), and ended threads kept theirs open. Each thread now has its own, closed when it ends.

## 2.18.1 — 2026-11-19

Downloading novel chapters no longer trips the sites' limits.

- **Novel downloads, spaced out**: downloading many chapters of a novel at once went so fast that sites answered some of them with errors. Chapters now download one at a time with a short random pause between them, and a chapter the site turns away (too many requests, or a server error) is tried again after a longer wait instead of being marked failed. Chapters you have already read save without waiting. Comics and anime download as before.

## 2.18.0 — 2026-11-19

The Comics page browses like Comick, every list goes on as far as you scroll, iPhone and iPad builds, and no more freezes on the Downloads page.

- **Comics, as Comick lays it out**: with Comick as the catalogue, the Comics page now has the lists readers look for, in this order: Trending this week, Popular ongoing, Most followed new comics, Most popular, Top rated, Recently added, Top manhwa, Top manga, Top manhua, Anime adaptations this season, Completed series and Recently completed. Edit page (the layout button) still moves or hides any of them.
- **See all**: every list ends in a **See all** card (and a See all button by its title) that opens the whole list, loading more as you scroll, much like Comick's own "See more". Lists ordered by rank show each title's place. Trending and Most followed new comics can be switched between this week, this month and the last 3 months. AniList's and MyAnimeList's shelves have See all too, on Comics and on Novels.
- **Sites and extensions**: with one site picked from the Sources menu, its list loads more as you scroll instead of stopping at a button, and sites with latest updates have **Popular** and **Latest** to switch between, as on the site's own page. Latest chapters goes up to 360.
- **Downloads no longer freezes SCANCORE**: opening Downloads, or Settings → Storage, added up the size of every downloaded file while the window waited, which took seconds with a big library. It is measured in the background now (issue #39, #38).
- **Better hang reports**: on Android, hang reports now show where SCANCORE was stuck (they had a single line, issue #40), and reports sent to GitHub fit more of the stack and leave out repeated log lines.
- **iPhone and iPad**: each release has an unsigned IPA to sign and install with AltStore, SideStore or Sideloadly. Extensions, the novel pack and the libmpv player are not there; anime plays in the system's web view.
- **Comments and reviews in Latest** can be closed from their heading, and brought back from the top of the page.

2.17.1 was tagged but never published (its Linux, Android and Flatpak builds failed when a package mirror went away), so its changes come with 2.18.0:

- **One copy of each chapter**: where a site lists a chapter once per group (Atsumaru's Alpha, Delta and so on), the reader goes from chapter 71 to 72 in the group you are reading, instead of reading 71 again in the next group. The group picked or hidden in a series' chapter filters now counts in the reader, for Continue and for new chapters that download by themselves.
- **Extensions on computers**: extensions installed several at once could fail with errors such as "'void eu.kanade.tachiyomi.a.a.a…'" (MangaFire every time, others after a while), because their converted copies mixed up each other's code. Each extension is now prepared on its own, and every one is prepared again once (Extensions runtime 12).
- **Comics filters with any catalogue**: with AniList, MyAnimeList or no catalogue chosen in Settings → Connections, All sources had no filter button. It is always there now, and filtered searches go through Comick's catalogue.
- **Add new series to** (Settings → Library → Lists): pick the list that comics, novels and anime go on when you add them to your library, like Mihon's default category. Adding a series that is already there keeps its list.
- **TV remote**: on Android TV (checked on a Sony Bravia) and in TV mode on computers, the remote reaches every control: menus, sheets and dialogs, the readers' controls (Select shows them), the anime player (Select plays or pauses, Left and Right jump 10 seconds), Glass's home hero, and Back steps out to the sidebar before leaving SCANCORE. A TV lays SCANCORE out at about 1280 wide instead of twice a computer's size.
- **Repository links on Android**: one-tap aniyomi://, mihon:// and scancore:// links open in SCANCORE again (they were all dropped). The Add a repository dialog's buttons wrap on narrow phones.
- **Story elsewhere** finds the main series instead of its one-shot of the same name, and Glass's search bar flows into the search palette. Bold and italics in descriptions show.

## 2.17.0 — 2026-11-07

A third look: Glass, liquid glass over your art.

- **Glass** (Settings → Interface → Look, or the welcome screens, beside Classic and Retro tiles): the controls are liquid glass. You see what is behind them, lightly blurred, with a soft lens at the edges and text and icons that turn dark or light to stay readable. They move like liquid: a selection flows from one item to the next as a droplet, presses squash and menus pour out from where you opened them.
- **Your art behind everything**: each section shows what you last opened of its kind (Comics your last comic, Novels your last novel, Anime your last anime, Home whatever was last), blurred, and it fades over as you move between them. Home opens with it as a hero, with a glass card to continue where you left off.
- **On phones** the tab bar floats as a glass capsule with a search orb beside it, and what is playing sits just above it. Scrolling down draws the bar in to the current tab; scrolling up brings it back.
- **On computers** the sidebar floats as a pane of glass.
- **Readers and Now Playing**: in the comic and novel readers the controls float over the page as glass, and the comic reader's main buttons sit on a card at the bottom with its page bar (as set in Settings → Reading, or off). Now Playing has your cover blurred behind it and its controls on glass.
- **Tray**: with "Keep running in the tray when the window closes" off, closing the window now quits SCANCORE. It kept running in the tray before.
- **See-through windows**: over a background picture, the Anime page's banner and a series' header now fade out as they should.

## 2.16.24 — 2026-11-07

Music in the Retro look is a hub of its own.

- **Retro music hub**: in the Retro look, Music opens a panorama like Windows Phone's music hub. **collection** lists your artists, albums and songs, the anime openings and endings, the songs you saved and your music extensions (radio). **new** shows this season's anime songs as tiles, and **now playing** shows what is playing (or shuffles your music). The full music page is still one tap away (all music).
- **Glass menus removed**: the "Glass menus and sheets" option (Settings → Theme) blurred little and is gone; menus and sheets are solid again. A complete Glass look is planned.

## 2.16.23 — 2026-11-06

New chapters can be cleared without reading them, and sites' own search filters are on the Comics page.

- **Clear updates**: opening a series or show now clears its new chapters or episodes from the Library badge. **Clear updates** on the Library page (and **Clear** on Home's "New in your library") clears them all at once. Nothing is marked read or watched.
- **A site's own filters**: with a site picked from the Sources menu, the filter button beside the search box opens that site's own search filters, as Mihon does (extension sites; SCANCORE's built-in sites have none). With Comick as the catalogue and All sources, it opens Comick's filters as before.
- **Quitting** can no longer leave SCANCORE running with no window. If closing takes more than 15 seconds, it ends by itself and leaves a hang report (on Linux with every thread's stack). By then everything is saved.

## 2.16.22 — 2026-11-06

The Comics page keeps its sites in one menu.

- **Sources menu**: with Comick as the catalogue, "All sources" already finds every site's titles, so the sites no longer take a chip each under the search box. They are in one **Sources** menu (the site you pick keeps its chip while you browse it). With another catalogue the chips stay as they were.

## 2.16.21 — 2026-11-06

Updating from inside the app works on Windows again, and SCANCORE no longer freezes there for minutes at a time.

- **Updating on Windows**: after "Restart to update", the installer waited for SCANCORE to close, which could take minutes; Windows marked it "Not Responding" and the update failed. SCANCORE now closes within a second or two, and the installer closes it by force if an older copy does not (updating from 2.16.20 or earlier can take about half a minute).
- **"Not Responding" on Windows**: for a minute or two after loading pages and covers, opening the video player (or anything else that waited for background work to end) could freeze the whole app. Background work that finishes no longer holds everything else up.
- **Hang reports** on Windows now show where the app was stuck (Settings → About), and quitting that takes too long leaves one too.

## 2.16.20 — 2026-11-06

Covers no longer stay stuck loading.

- **Covers stuck loading**: a cover whose site never answered kept loading until you left the page and came back. It now asks again by itself after 20 seconds (then 40 and 60), which matters most for sources that limit how fast they can be read.

## 2.16.19 — 2026-11-06

Covers that went missing come back by themselves, and AVIF covers show on older Android phones.

- **Covers stuck missing on one device**: when a site answered a cover with a page (a browser check, "image not available") instead of the picture, SCANCORE kept that page as the cover and showed the title from then on. Such answers are no longer kept, and a cover that cannot be read is downloaded again the next time it is shown.
- **AVIF covers on Android 9 to 11**: Android reads AVIF only from Android 12; SCANCORE now carries its own decoder there too, as on Windows and macOS.

## 2.16.18 — 2026-11-06

Covers in AVIF show on Windows and macOS.

- **Missing covers on Windows and macOS**: some sources (atsu.moe among them) give their covers as AVIF pictures, which only the Linux and Android apps could read; the rest showed the title instead. Both now carry an AVIF decoder, for covers and chapter pages alike.

## 2.16.17 — 2026-11-06

New chapters and episodes are found on Android while SCANCORE is closed, single episodes can be marked watched, and downloads are grouped by series.

- **Notifications on Android** no longer need SCANCORE open. Android ends apps soon after they leave the screen, and the library checks stopped with it; the system now runs the check every few hours (Settings → Library), also after a restart, and notifies new chapters and episodes. Chapters picked up for automatic downloads download the next time SCANCORE opens.
- **Mark an episode watched** with the circle beside it, without playing it. A long press or right click on an episode marks it, or all those before it, watched or not, and downloads it.
- **Downloads** list each series once: tap it to see its chapters or episodes, retry the failed ones or delete them all.
- **Lists** no longer re-check their scroll direction over and over (#35).

## 2.16.16 — 2026-11-05

Taps open a series again, and the security fixes of 2.16.15, which was never published.

- **Series options** open only on a long press or right click. On touch screens a plain tap on a comic, novel or anime opened them too.
- **Includes everything in 2.16.15** below: its release stopped before publishing, because the signing step could not read the key.

## 2.16.15 — 2026-11-04

Security fixes from a review of the app and scancore.onl.

- **Plugins** (LNReader and music) could reach SCANCORE's own site with your session, and this device or your network, by being redirected there. Every redirect is now checked, and so is where a site's name actually leads.
- **Casting**: the small server your TV fetches from relayed any address to anyone on the network who saw a cast's link, with the video site's cookies. It now relays only the video it shared, and a shared file no longer exposes the rest of its folder.
- **Other people's text** (comments and replies in notifications, the Latest feed, party chat, friends, shared lists, story suggestions) is always shown as plain text. Before, a comment could make the app load an image from someone's server, showing them your address.
- **Updates** install only when their signature matches SCANCORE's release key; an altered or unsigned download is deleted, never run.
- **Extensions** update only from the repository they were installed from, so another repository listing the same extension cannot replace it.
- **App lock**: the wait after wrong PINs no longer resets when the app restarts.
- **Delete account** in Settings → Account removes your scancore.onl account (or your own server's) with its library, history and synced devices.
- Android backups leave out sign-in cookies, extensions and downloads; the cookie and library files are readable only by you on computers.



History that stays cleared, and options on every cover.

- **Clearing history** (all of it, one kind, or one series) now sticks. Before, the next sync brought it back: comic history from the website, anime progress from the website, and everything from your other devices. The clearing now syncs too, so your other devices drop the same history; anything you read or watch afterwards shows up as usual.
- **Long press or right-click** a comic, novel or anime (Home, Library, History, browsing) for its options: Details, Continue, Add to or Remove from library, and **Remove from history**.

## 2.16.13 — 2026-11-03

Faster Aniyomi imports that keep anime on their own extension.

- **Aniyomi imports** no longer take minutes: an anime whose extension is installed comes back from the episode list in the backup, the way Aniyomi restores it, instead of asking the site for each one (200 anime now take a fraction of a second). A site that failed used to send its anime off to be looked for on other sources and AniList, though often only that extension has them; now they stay on it, switched off or not. Anime from an extension one of your repositories offers but that is not installed stay on it too, and their page has an **Install** button that brings their episodes back. Only anime from extensions no repository here has are still looked up on AniList.

## 2.16.12 — 2026-11-03

Keiyoushi's extensions on computers, new-episode notifications, a music library and a Retro music player. Desktop copies download Extensions runtime 11 with it.

- **Keiyoushi extensions on Windows, macOS and Linux** failed after Keiyoushi's big update with "Bad type on operand stack": their new builds are minified, and converting them from Android code broke them. Computers now install the Java version Keiyoushi publishes beside each extension (checked against the repository's key, as Suwayomi does); ones already installed are offered as an update.
- **Notifications for new episodes**: saved anime are now checked with comics and novels (AniList ones by the episodes aired so far, extension ones by their episode list). On Android, Settings → Library says when Android is not showing SCANCORE's notifications, and **Allow** asks again or opens Android's settings for them.
- **Freezes after a big import** (#33): the "Waiting to be found" list in Settings → Connections built every title at once and took seconds to close on phones; it now shows them 50 at a time.
- **Aniyomi imports** look for an anime on the extension it came from (and same-named ones) by its title when its address no longer opens, before AniList; on AniList, when several anime share the title, the one with that main title and at least the episodes you watched is taken.
- **Continue** puts anime with an episode to watch first (one half watched or several already out), then a new episode of a show you had caught up on, then the shows waiting for their next one; before, following an airing show sent it to the back. An anime's page no longer offers episode 2 when its episodes were marked watched together (an import or a tracker): it goes on from the furthest.
- **Studios**: tap the studio on an anime's page to see everything it made; its genres open a browse by genre.
- **Music library**: save songs (openings, endings, your files, extensions' songs) from a song's menu or Now Playing; they are under Library → Music.
- **Retro Now Playing** in the manner of Windows Phone's music app: pivots for now playing, lyrics and queue (swipe or tap), a square cover tile, a flat progress line and ring buttons; the mini player and song lists follow the Retro look too.
- **Your own greeting** on Home, and your name after it (Settings → Interface → Pages).

## 2.16.11 — 2026-10-30

The changes listed under 2.16.10, which was not published (its build stopped because the desktop Extensions runtime had to be updated first). Desktop copies download Extensions runtime 10 with it.

## 2.16.10 — 2026-10-30 (not published)

- **Extensions that read the site in a web view** (The Blank and others built the same way): when the site wants its "Verify you are human" check, the series or chapter now offers **Open browser check** for that page. Pass it once and its chapters and pages load; before, it only said "Open in WebView", with nothing to press.
- Friends see the anime you watch in SCANCORE in their activity (only comics showed before).

## 2.16.9 — 2026-10-30

- **Comments**: edit or delete your own (⋯ beside a comment), and report someone else's as spam, abuse, unmarked spoilers or piracy links. Deleting a comment and unfollowing a friend failed before ("could not read" or nothing happened); both work now.
- A comic the catalogue has dropped (or a catalogue that is down) keeps its comments on scancore.onl instead of showing an error.
- Chapters are numbered the same way on every source for discussions, page reactions and moving a series to another source: "Vol. 3 Ch. 12" is chapter 12 (it was taken as 3), a chapter whose source gives no number is read from its title ("Chapter 45", "第45話", "제45화"), and a prologue is chapter 0.

## 2.16.8 — 2026-10-30

- **Moving a series to another source** sticks: Continue reading showed it on the old source again after a sync, because the old source's reading history came back from your other devices or from scancore.onl. A move is now remembered and travels with sync, so the old source's history stays gone on every device (anything read there after the move still counts).

## 2.16.7 — 2026-10-30

Signing out, picking up where you left off, cleaner browser checks, and replies to your comments.

- **Signing out** takes your library, reading progress and lists off the device after a last sync, so a new account no longer starts with the old one's library (they stay in your account and come back when you sign in again). "Keep them on this device" leaves them, and signing in to a different account then asks whether to replace them or add them to that account; nothing syncs until you choose.
- **Continue reading** opens the chapter you were in, where you stopped. A chapter of a few tall images used to count as read as soon as its last image appeared, so Continue jumped to the next chapter; now a chapter is read only once you reach its end, and the place inside a long image is kept.
- **Browser checks** stay on the site being checked: ads that send the page elsewhere on a tap, pop-ups and pop-unders are blocked, and so are the common ad networks while the check is open (phones and computers).
- **MangaDex** finds titles it rates adult when adult sources are turned on (Settings → Sources), and their chapters load. "Read from" found them on Comick but never on MangaDex.
- **Replies, mentions and votes** on your comments arrive in the notification area (replies and mentions as system notifications too), and reading them here marks them read on scancore.onl.
- Signing in to another account reads all of that account's devices again; an account switch could skip the older ones.

## 2.16.6 — 2026-10-30

What people are reading and watching, and what they are saying about it.

- **Latest**, a new page in the sidebar (on phones under More): this week's trending comics, anime and novels on scancore.onl, ranked by how many people there read or watched them, and the newest comments and reviews as they are posted. The feed updates by itself while the page is open, and sits beside the trending titles on wide windows. A trending anime opens on its AniList page, a comic asks which source to read it from, and a novel opens where it is published. On your own sync server the page says it is only on scancore.onl.

## 2.16.5 — 2026-10-29

Scrolling on phones, a crash when downloading, anime downloads from the info page, and Aniyomi backups.

- **Scrolling on Android** works as the system's own lists do. A short swipe used to count as a tap: it pressed the setting, switch, menu or row under the finger and the page did not move, and pulling down at the top of a page tapped whatever was there. Now a finger that moves more than Android's own touch distance is scrolling, and only a touch that stays put is a tap.
- Downloading an episode could close the app (issue #32). It no longer can, and a download that cannot be queued says so in the log instead.
- **Download from the anime's page**: the download buttons on an AniList anime's page no longer wait until it has played from an extension. Without a source picked yet, downloading asks where to download from (the player's "Watch from"), then starts.
- **Aniyomi backups**: anime still waiting to be found are listed as anime, with the episodes watched, not as comics. They keep the extension and address they came from, so once that extension is installed, "Find them" brings each one in where it was, with the episodes watched. Another version or language of the same extension is tried too. Anime with no tracker link are looked up on AniList ten at a time and spaced out for AniList's limits, so a library of hundreds of anime is matched in a few minutes, where only the first 30 were looked up before. The backup's anime and comic extension repositories are offered when it is brought in.
- **Reviews**: the stars fill as you pick them (hovering previews), and your own review is edited instead of added a second time.
- Signing out no longer removes the next sign-in, and a session ended on another device (or on the website) signs the app out instead of leaving it half signed in.

## 2.16.4 — 2026-10-27

Forgot your password? Reset it without leaving the app.

- **Forgot password?** sits beside the password when you sign in (the welcome screen and Settings → Sync). Enter your email and scancore.onl sends a 6-digit code: type it into the app and choose a new password right there. The same email has a link that works on any device. The code and the link work once and expire in 30 minutes, and five wrong codes use the reset up. On your own sync server, the app tells you to ask whoever runs it.
- **Safer passwords**: new passwords that appeared in known data breaches are refused, and so are passwords built from your username or email. The check is private: only five characters of a hash leave the server, never the password. The strength meter shows what is still missing.
- The sign-in form eases between signing in, creating an account and each recovery step instead of jumping, and a focused field or button brightens its own edge instead of drawing a ring over what is next to it.

## 2.16.3 — 2026-10-27

Copy a page, and pin your sources.

- **This page**: copy a comic page as a picture, save it, or share it on Android. Right-click the page on a computer; on a phone, use More → This page…, or hold the page when Settings → Reading → Long press to zoom is off. A saved page keeps its own file (a JPEG stays a JPEG), named after the series, chapter and page.
- **Pinned sources**: pin an extension on the Extensions page, one of its sources, or a built-in source in Settings → Sources. Pinned ones come first in the source chips on Comics and Novels, in Anime's sources and in Settings, and pinned extensions come first on the Extensions page.
- Long menus (an episode's servers, for one) scroll inside the window instead of running off it.

## 2.16.2 — 2026-10-27

Anime fixes.

- **Continue watching**: Home's Continue row lists every show you're still watching again. After importing a list from MyAnimeList or AniList it could stop at a handful, and shows came and went as you synced.
- **Library**: an anime opened from the Library loads its page (episodes, details, In library) instead of saying AniList has no entry for it. Resuming from the search palette and sharing a list with friends had the same problem.
- **Covers**: when AniList replaces an anime's cover, the old picture stops loading. Covers in the Library and Continue are now fetched again, and anime saved without a cover get one.
- **Player servers**: on desktop, when an episode has more servers than fit beside the title (extensions such as Anikoto list many), they fold into one button with the server in use that opens the whole list. Long menus scroll instead of running off the window.

## 2.16.1 — 2026-10-27

Echo music extensions, and fixes.

- **Echo extensions**: add an Echo extension list (its link or code) in Extensions, and its music extensions' songs show under Music → Extensions: search, their home feed, playback and lyrics. Each extension is signed by its author, and an update must keep that key. On Android the Echo part (under 1 MB) downloads with your first Echo extension. Echo's library is under its own GPL-3.0-based licence and ships only in that download and in the desktop Extensions runtime; SCANCORE itself stays MIT.
- **Series and anime pages**: switching between Chapters (or Episodes), Reviews and Discussion no longer throws you back to the top on phones: the tabs stay where they were.
- **Android**: no more crash report when SCANCORE closes itself (after an update or a restore, for one).
- **Strip reader**: the scroll bar follows the page you are on instead of jumping as pages load, and dragging it goes to a page.
- Home, Library and History skip their refresh work when nothing changed, which helps big libraries on phones.
- "1 chapter" and "1 episode" instead of "1 chapters"; a series page opened from a plain file path (C:\… or /…) works.
- The release no longer fails to publish over the smoke tests' leftover files.

## 2.16.0 — 2026-10-27

CloudStream extensions, your own OPDS and Jellyfin servers, a home-screen widget, FB2 and MOBI books, a new Wrapped, and a steadier strip reader. The last 2.x feature release: fixes come as 2.16.x until 3.0.

- **CloudStream extensions**: add a CloudStream repository (its link, a `cloudstreamrepo://` link or a repository code) in Extensions, and its plugins' sites show under Anime like any other source: browse their sections, search, open a title with its seasons and dub or sub, and play from every server they find, with subtitles. On Android the CloudStream part (about 4 MB) downloads with your first CloudStream extension. CloudStream's library is GPL-3.0 and ships only in that download and in the desktop Extensions runtime; SCANCORE itself stays MIT.
- **Your servers**: OPDS catalogues (Calibre-web, Kavita, Komga, Ubooquity, Codex) in Settings → Sources → Your servers: their comics and EPUB books are sources like the others. A Jellyfin server's shows and films play under Anime, with resume points kept in step both ways.
- **FB2 and MOBI books** (also AZW3, AZW and PRC) open in the novel reader, from a file or a folder you added.
- **Home-screen widget** (Android): continue reading and watching, and how many new chapters wait, in your wallpaper's colours.
- **Music in the system's now playing**: cover, time and a seek bar on Android's lock screen and media controls, MPRIS on Linux, and Windows' and macOS' media controls.
- **On-device translation and sharper scans on Android**: Settings → Reading downloads ONNX Runtime the first time, for translation without Google services and Enlarge downloaded pages.
- **Wrapped, redone**: four styles, slides you can hide, titles and covers you can keep private, a music slide, and a card to save as a story, square or wide picture, with up to six stats you pick.
- **Strip reader**: no more jump or black flash when a page above the screen finishes loading, and the next chapter is fetched again when the first try fails.
- Faster: the Extensions page with hundreds installed and Settings → Sources open at once, Library refreshes skip what did not change, and read aloud starts only when used.
- Long translations fit on phones: Wrapped's card, the tab bar (Portuguese, Turkish, Vietnamese) and the reader layout cards. On phones, "Settings → Sources" links open Sources itself.
- Fixed: Wrapped's Customise changed nothing; Wrapped's month letters in Japanese, Korean, Chinese and Vietnamese.

## 2.15.0 — 2026-10-26

Music: anime songs, your own files and music extensions, with lyrics that follow along.

- **Music** is a new section (a preview: turn it on in the welcome's first step or Settings → Interface). It plays on while you read or watch, from a mini player above the tabs, and in the system's media controls.
- **Anime songs**: openings, endings and inserts from AnimeThemes. Search by song, singer or anime, play this season's by anime, or open the **Songs** tab on an anime's page.
- **Your files**: pick folders of MP3, FLAC, Ogg, Opus or M4A files. They're listed album by album with their covers; nothing is copied. Android reads folders chosen in the system picker.
- **Music extensions**: add a repository of music extensions in Extensions and their songs show under Music → Extensions. SCANCORE doesn't come with any; how to write one is in docs/music-plugins.md.
- **Now Playing**: the cover over a backdrop in its colours, a scrubber, shuffle and repeat, and the queue. Synced lyrics light up line by line and a tap jumps there. They come from a .lrc file next to your file, lyrics kept in the file, the extension, or LRCLIB.
- **Watch the video**: an anime song's creditless video plays beside its lyrics, from where the song was.
- Retro's hub gets a Music section, and the welcome asks what you read, watch and listen to.
- Fixed: in the comic reader on phones, the previous-chapter button ran into the close button. When the top bar is too narrow, reactions, comments, another device and full screen move into a More menu.

## 2.14.1 — 2026-10-26

- **Android player**: the picture no longer freezes, with the app, when the next episode starts on some phones (#30). Video is decoded by the phone's hardware with its frames copied back; Settings → Anime → Picture → Video decoding keeps the faster direct way to choose.
- **macOS**: the release can now be signed and notarized by Apple (#31), so the app opens without a trip to Privacy & Security. This starts once the project has an Apple developer account.

## 2.14.0 — 2026-10-26

A new welcome: real covers, what you read and watch, your Mihon library in one step, and a look you can see before you pick it.

- **Opening**: the mark draws in over drifting covers of the most followed comics and trending anime, then settles into the first question.
- **What do you read and watch?** Comics, novels and anime as three big toggles. The tabs, the sidebar, Home and Retro's hub follow, and Settings → Interface → Sections brings any back.
- **Coming from another app?** Pick Mihon, Tachiyomi, Komikku, Aniyomi or LNReader: the backup, Mihon's downloads folder and the extensions your series came from, in one card that counts what is coming over.
- **Pick a look** beside a live preview of Home or Retro's hub that changes with the layout, theme, accent and glass.
- **Try the reader** on a short sample chapter of our own: scroll it or turn its pages, and see the progress bar you pick on it.
- **Extras** as three short cards: trackers, the scancore.onl account and notifications. The last step sums up your answers, each a tap away from changing it.
- Swipe between steps on phones, tap the dots, use the arrow keys or Back; on a TV the remote's D-pad moves between controls. Standard and Retro each have their own layout, on phones, tablets and computers.
- Fixed: in most languages the light theme was called "thin" (the font weight) in Settings.

## 2.13.2 — 2026-10-26

Search Comick your way, and Anime4K's Best looks right on Linux.

- **Search filters**: the funnel beside the Comics search box opens Comick's own filters: sort, status, type, demographic, content rating, genres and tags to include or leave out (every one of Comick's tags can be searched), years, chapter counts, rating, how recently a series was added, and fully translated. Filters stay until you clear them, and with some set an empty search browses by them.
- **Sharpen (Anime4K)** is also in the player's settings while watching, to compare. On Linux, Best no longer turns the picture teal and checkered: SCANCORE now draws with desktop OpenGL where the computer has it. Phones offer Off and Fast.

## 2.13.1 — 2026-10-25

Back does what you expect in the anime player's own menus and on the welcome screens.

- **Anime player (built-in servers, Android)**: Back closes the player's own menu (quality, subtitles, speed) first, also in full screen, instead of closing the whole player.
- **Welcome screens**: Back goes to the previous step. On the first step it leaves SCANCORE in the background, as on any first screen, or closes the welcome when Settings opened it again.
- **Sources** show their catalogue right below the source chips when you pick one. Thanks to Fpsroxas (#27).

## 2.13.0 — 2026-10-25

Friends, reactions and shared lists; two readers side by side; voices, translation and sharper scans that work on the computer with nothing sent anywhere; and glass.

- **Friends**: Activity → Friends. Follow each other by username on scancore.onl (or your own SCANCORE server) to be friends; once they choose to share it, you see what they read and watch. Sharing is off until you turn it on. Share a library list by link, and add a list someone shared with you to your library in one go.
- **Reactions**: the comic reader's heart reacts to the page you are on, and pages other readers reacted to show as dots beside the page bar.
- **Side by side**: in a wide window, a reader's Read beside opens another comic or novel you are reading on the right half, at the chapter you are on. Keys go to the reader you clicked last.
- **Key profiles**: Settings → Keyboard can keep other reader keys for the series you choose, one-handed keys for webtoons, say. Pick a series' profile in the reader's settings, under Keys.
- **Neural voices on computers**: Settings → Reading → Neural voices downloads natural voices (Piper) that read aloud with no internet. On Android, read aloud uses the best offline voice for the language by itself.
- **Translate on this computer**: download a language once in Settings → Reading, and comic pages and novel chapters are translated on the computer, with nothing sent anywhere (ONNX Runtime, PaddleOCR and Opus-MT).
- **Novels in your language**: chapters from a source in another language, such as WTR-LAB's English novels, can open translated by themselves, and the reader remembers Translate for each series.
- **Sharper downloads on computers**: Enlarge downloaded pages, in the reader's settings, enlarges small scans as they download (waifu2x), on the computer.
- **Komga and Kavita as trackers**: a series you read from another source moves forward on your server too.
- **Mihon import** also offers the extensions you had set up there, even ones with no series in your library (#25).
- **Glass**: menus, sheets and dialogs can show what is behind them, blurred (Settings → Theme) (#25).
- **Retro** page turns now move smoothly instead of jumping to their last frame.
- **Player**: in Stretch and Crop to fill, the picture reaches under a phone's camera cutout. The player no longer waits on mpv to draw, and when the app stops answering it offers a report like a crash report.
- The name is spelt SCANCORE everywhere, including the app's folders. Folders made under the old spelling move over the first time you start this version.
- Fixed, thanks to Fpsroxas: sites' browser checks keep the extension's own User-Agent (#28).
- Not yet checked on real devices: neural voices and on-device translation on Windows and macOS (tested on Linux).

## 2.12.3 — 2026-10-25

Retro's pages show again: Settings and other pages could stay empty in the Retro look.

- **Retro page turns** are back to the way 2.12.0 drew them. The page drawn as one turning picture (2.12.1) could leave the page itself hidden, so a section such as Settings stayed empty under the app bar.

## 2.12.2 — 2026-10-25

Fixes the empty pages of 2.12.1, which was withdrawn, and makes SCANCORE easier to use with a TV's remote. Everything 2.12.1 brought is in this release too (below).

- **Pages show again**: after updating to 2.12.1, Home and every other section could stay empty under the tabs, and the first reader or player opened blank. Page slides and the reader's fade are drawn as in 2.12.0 again; Retro's page turns stay on the drawing thread.
- **Android TV**:
  - Back leaves the player. Before, it only tried to turn the screen to portrait, so the player could not be closed.
  - Drop-downs in Settings no longer take the remote's up and down: the D-pad moves on to the next setting, Select opens the list, and in it the D-pad picks and Select chooses.
  - Settings' list of categories scrolls, so Storage and About can be reached with the D-pad or a pointer remote.
  - A setting whose choices do not fit beside its text puts them under it, instead of squeezing the text into a column a few letters wide (Settings → Connections).
  - Signing in to AniList no longer presents the TV's web view as desktop Chrome, which Cloudflare's check refused.
- Not yet checked on a real TV: the Android TV fixes were tested with the interface on a computer, as a TV with its remote.

## 2.12.1 — 2026-10-24

Withdrawn: its pages could stay empty. Its changes are in 2.12.2.

- **Retro**: the Windows Phone look is now called Retro (it was Metro). Your choice, title, sections, pinned tiles and accent carry over, and so do theme files saved in 2.12.0.
- **Smooth Retro animations**: page turns, the pivot, opening a reader and the standard page slides now run on the drawing thread, so they stay smooth while the page they open is still loading (on phones they could drop to a few frames). The hub switches sections once a swipe settles, and remembering the last section no longer stalls the next swipe.
- **Translation as one story**: with a language model, each page is translated with the pages before it (and what they said), the page after it, the series' title and chapter, and a running summary and glossary of names kept for the series, so a sentence that runs over several bubbles or onto the next page reads as one. It can also show the model the page itself (Settings → Reading → Translate). Novels keep the story between parts of a chapter too.
- **Pick the language in the reader**: while translating, the reader's bar has the language to translate into (on phones, tap the Translate button), and the bar stays up while you pick.
- **Player freeze fixed**: after moving to the next episode the picture could freeze while the sound went on and the app stopped answering (Android). The player no longer waits on the video engine from the interface's thread.

## 2.12.0 — 2026-10-24

A Windows Phone look, comic pages translated where they are, your own comic servers, watching together, and scrolling that keeps up with your finger.

- **Metro**: a new look (Settings → Interface → Look) in the manner of Windows Phone, on phones, tablets and computers. A panorama hub with a big title over a picture from what you read, sections you swipe through (Explore, Recent, Library, Comics, Novels, Anime and more, in the order you pick), tiles in three sizes that flip to show new chapters, pivots, turnstile page turns, an app bar with a button you can hold for more, Selawik type, uppercase or lowercase headers, and Windows Phone's twenty accent colours or any colour from the wheel. Series pages can pin themselves to the hub.
- **Scrolling that keeps up**: on phones a quick swipe now glides the way Android's own lists do, as far as Mihon's; before, a list often stopped the moment the finger lifted (#22, #25). Swipes in a row add up, so long libraries go fast. On computers, two-finger touchpad scrolling moves 2.5 times further (as in GTK apps and browsers) and glides on when the fingers lift. On Linux with NVIDIA graphics, the interface now draws on its own thread, so animations no longer stutter while pages load.
- **Translate comic pages**: the reader's Translate button finds the speech bubbles, translates them and draws the translation over the page, in strip and page mode. On Android it works on the phone with Google's ML Kit (Japanese, Korean, Chinese and Latin-script languages); everywhere it can use DeepL, Google Cloud or any OpenAI-compatible model (a local Ollama works) with your own key, set in Settings → Reading → Translate. Novels can translate a chapter too.
- **Watch together**: start a watch party from the player, share its six-letter code, and everyone watches the same episode from their own source while the host's play, pause and seek steer the others. Chat beside it. Needs a scancore.onl account.
- **Your own comic servers**: add Komga, Kavita or Suwayomi in Settings → Sources → Your servers. Their comics are searched with your other sources, saved to your library, and chapters you finish are marked read on the server too.
- **Webtoons run on into the next chapter**: the next chapter joins the strip as you near the end, with a line naming it, so reading never stops for a button (#9). **Auto-scroll** in the reader's settings (or S), with its speed by your thumb; in page mode the pages turn by themselves. A quick flick now turns a manga page however short it is.
- **Read aloud, rebuilt**: sentence by sentence with the spoken one highlighted, pauses you choose, a voice per language, a sleep timer, and it goes on with the screen off and into the next chapter, with controls in the notification and on headphones.
- **Novels as EPUB**: Save as EPUB on a novel's page makes a book for any e-reader, from the downloaded chapters or after downloading the rest.
- **Spanish**: MangaSin is built in.
- **Phones**: the screen's full refresh rate on ColorOS and realme phones too; readers fill the screen beside a punch hole, with the status and navigation bars hidden while you read (Settings → Reading). The reader's settings are a sheet from the bottom that scrolls (#25).
- **Library**: tapping a list no longer opens its menu on phones; hold it for that (#9, #25). Swipe sideways to move between lists. A Most unread sort. The card about things that need a look can be hidden until there is something new (#25).
- **Computers**: readers and the player open in windows of their own; a magnifying lens under the mouse in the comic reader (L); Android TV runs SCANCORE in the TV's launcher, driven by the remote.
- **Extensions**: Aniyomi extensions that run their own video server play; videos from other players, VLC and casts go through SCANCORE's relay; Extensions → Diagnostics tests a source and lists the sites each extension contacts; the Extensions list keeps its place when one installs (#25). Computers get Extensions runtime 6 by themselves.
- A series' own reader settings now follow you to your other devices; small scans can be sharpened as they are enlarged; the player shows its sources as chips.
- Fixed, thanks to Fpsroxas: a source without settings showed an error instead of "no settings", and opening some sources' settings on computers failed.
- Contributors now appear with their pictures in the README and CONTRIBUTING.
- Not yet checked on real devices: page translation with ML Kit on a phone and with real cloud keys (tested with test engines and on the emulator), the 120 Hz request on a realme GT 6T, Android TV on a real TV, and a live Suwayomi server.

## 2.11.0 — 2026-10-24

Switch from Mihon without losing your downloads, a progress bar you can make your own, and web views for extensions on computers.

- **Mihon and Komikku downloads, read where they are**: choose Mihon's storage folder (or its `downloads` folder) in Settings → Connections → Chapters Mihon downloaded, or right in the backup import. Each downloaded series is matched to the same series from your Mihon backup (by source and title, and by Mihon's own chapter fingerprints when a title was renamed), and each chapter to its chapter. They then count as downloads: they open offline, your progress is kept, and nothing is copied, so 50 GB of chapters do not take another 50 GB. Series not in your library show up under On this device. Works with Android's folder picker too (one quick look per folder: 9,000 chapters are linked in about 6 seconds on a slow test phone), and SCANCORE looks again at each start for chapters Mihon added. The Downloads page shows them as one row per series, and removing one there only stops using the files; Mihon's files are never deleted.
- **The built-in anime player no longer turns into an ad site**: on Android, tapping the player could open an advertiser's page inside it instead of the episode. Pop-ups are refused, the player page cannot be sent elsewhere, and taps on web players now go to SCANCORE's controls (double tap the sides to skip 10 seconds, the middle to pause; hold to reach the site's own menus for a few seconds).
- **A progress bar your way**: three looks for the comic reader's progress bar (a piece per page, one line, or a floating bar with the page number), on the left, right or bottom edge, three thicknesses, your own colours for pages read, unread and current (or one of five sets), and how see-through it is. Settings → Reading shows each one as you change it.
- **Welcome screens**: pick your progress bar (or none) by looking at them, then choose which notifications you want and allow them.
- **Extensions that open a web view now work on computers** (Comix and other newer Keiyoushi sources): SCANCORE downloads the browser they need (about 250 MB, once, the first time such a source is used) and runs it out of sight, as Suwayomi does. Comix's search and chapter lists work on Windows, macOS and Linux. Its chapter pages fail everywhere right now (Android too) after a change on the site; that needs a new version of the extension. Computers get the new Extensions runtime 5 by themselves.
- **Extension updates are easy to find**: Extensions → Installed starts with what is ready to update and an Update all button, or says everything is up to date with when it last checked and a Check for updates button. You get a notification when trusted extensions update by themselves.
- **Browse extensions your way**: under Available, filter by comics, novels or anime, by repository and 18+, beside the language. A repository opens its own list.
- **All sources finds titles in your extensions too**: a search through the catalogue (Comick, AniList or MyAnimeList) now also searches your installed extensions and shows what they have below, as it comes in. Searching many sources at once no longer opens browser checks over the app; a source that needs one gets a button instead.
- **Anime from AniList and MyAnimeList play from the built-in servers** by default, without first searching every installed extension. Settings → Anime → Play from switches to your extensions or to asking, and which extensions to look in. Watch from lets you tick the extensions it searches.
- **Anime pages on wide screens** show the details in a column beside the episodes, each scrolling by itself.
- **Extension log** (computers): Settings → Sources → Extension log opens what extensions reported, errors included, for bug reports.
- Fixed: a second grid of covers lower on a page (such as extension results) stayed empty while scrolling.
- Not yet checked on real devices: Mihon downloads in a real Mihon folder on a phone (tested with Mihon's layout on the Android emulator and on Linux), the extension web view on Windows and macOS (tested on Linux), the ad fix on a phone where an ad appears (the emulator showed none), and Watch from's extension choices with real anime extensions.

## 2.10.0 — 2026-10-23

Lists your way, Komikku backups, a player that stays open, and smoother on slow phones.

- **Built-in lists can be renamed, reordered and hidden** ([#9](https://github.com/medium-gh/scancore/issues/9)): Reading, Plan to read, On hold, Completed and Dropped can't be deleted, because trackers, sync and backups rely on them. You can now give them your own name, move them among your own lists and hide them from the library (long-press or right-click a list chip, or Settings → Library → Your lists). A hidden list's series stay on it and under All. The layout syncs between your devices, and Mihon backups keep the names you chose.
- **Komikku and TachiyomiSY backups** ([#9](https://github.com/medium-gh/scancore/issues/9)): merged entries come in as their main source, series written twice in the backup come in once with everything both copies knew, hidden categories become hidden lists, and edited titles still find their series. Saved searches and edited covers and descriptions stay in the other app, and the import summary says how many. The import dialog and file picker name Komikku and TachiyomiSY.
- **Smoother on slow phones** ([#9](https://github.com/medium-gh/scancore/issues/9)): saving your place while reading made every page behind the reader reload its list. Pages now catch up once when you return. Long chapter lists reuse their rows (about 70% less work per scroll step in our measurements), and a crash when scrolling covers fast is fixed.
- **The anime player no longer closes when you press it**: the hidden back button took clicks at the top-left of the video, and the back arrow on the landscape rail sat where double taps seek. Hidden controls now ignore presses, and the first tap only shows them. The side rail is gone: close is at the top-left, and previous and next episode sit with the other controls. Android's Back leaves full screen before it closes the player.
- **One player settings panel**: Quality, Audio, Subtitles, Speed, the server, episodes and the page's actions (download, cast, other app…) are in one dark panel. It opens as a bottom sheet on phones and scrolls instead of running off a short screen.
- **Fit the picture** (asked on Discord): Fit, Crop to fill (no black bars), Stretch or Original size, from the player's settings or Settings → Anime.
- **Player gestures on phones**: swipe up or down on the left for brightness and on the right for volume, swipe sideways to seek (with a time preview), double tap the sides to skip 10 seconds or the middle to pause, and hold for 2× speed. Each one can be turned off in Settings → Anime → Gestures.
- **Series listed once per uploader** (Kagane): search, "Read from" and moving a series now pick the fullest edition, not the first one found, and results show how many chapters each has.
- **Keiyoushi extensions show their chapters**: Comix and other newer Keiyoushi sources failed with "getMangaUpdate must not be called concurrently for same manga". Details and chapters for a series are now one request. Sources that page through a site slowly get five minutes instead of two. Computers get the new Extensions runtime 4 by themselves.
- **Sources that need Android's web view** (such as Comix) now say on computers that they work on Android, instead of failing with a vague error.
- Not yet checked on real devices: the player gestures (tested on the Android emulator), keeping the screen on with Android, Windows and macOS, the 32-bit ARM (armv7) Android package, and the Quality menu with a real extension's stream.

## 2.9.0 — 2026-10-23

Mihon backups that bring back everything, Kagane, and chapters your way.

- **Extensions on Windows, macOS and Linux** ([#20](https://github.com/medium-gh/scancore/issues/20)): "Browse this source" no longer fails with "Cannot read field mQueue because looper is null". Extensions such as Komga, Comix and others that hand work to Android's main thread now run, and Komga's settings open. Computers get the new Extensions runtime 3 by themselves.
- **Multiple-choice extension settings save** ([#21](https://github.com/medium-gh/scancore/issues/21)): ticking a genre under Blocked genres (or any setting with several choices) failed with "JsonNull is not a JsonArray"; it never saved on any platform. It does now.
- **Settings no longer reset on restart**: settings made of lists (custom keyboard shortcuts, custom theme colours, recent searches, a series' own reader settings and others) were kept only until SCANCORE closed. They now stay.
- **Mihon backups bring back everything**: every Mihon category becomes one of your lists in Mihon's order (empty ones too), with each series' date added, history (so Continue lands on the chapter you read last), every chapter you left part-way on its page, bookmarks, the chapter list's sort and filters, the reading mode you chose for it, Kitsu, MangaUpdates, Shikimori and Bangumi links, and the groups you hid (a new **Hide groups** filter on the series page). Before importing, SCANCORE offers to add the backup's extension repositories and install the extensions its series came from, so they come back on their own sources. A series in several Mihon categories goes to the first, and the import says how many.
- **And back to Mihon**: Back up for Mihon now keeps bookmarks, the page you are on, chapter groups and dates, chapter and reader settings, hidden groups, tracker links and your repositories, and Reading is Mihon's Default. Checked with Mihon 0.21: a library sent there and back comes back the same.
- **Kagane** as a built-in source, read with SCANCORE's own engine, in English and 14 more languages (adult titles left out).
- **Chapters as a grid**: short chapter titles (volumes such as 第01卷191p) can show two to a line on phones and more on wide screens, per series from the grid button above the chapters, or for all in Settings → Reading → Chapter layout. Chapter titles now take two lines instead of being cut off.
- **Volumes, Chapters and Extras**: when a series has more than one kind (卷/巻/Vol. volumes, 话/話/Ch. chapters, 番外/特别篇/Extra/Special/Omake extras), tabs above its chapters show one kind at a time.
- **Hold to zoom**: in the comic reader, hold a finger or the mouse on the page to see it twice as big until you let go, under your finger or at the centre (Settings → Reading). Double tap to zoom can be switched off there.

## 2.8.0 — 2026-10-23

Your own library lists, a quality and dub choice for anime, and the screen stays on.

- **Extensions work on Windows, macOS and Linux again** ([#14](https://github.com/medium-gh/scancore/issues/14)): every extension from Keiyoushi's repository said "This extension uses lib {4:1070386381}, which this SCANCORE does not run" (in Source settings and when loading). The fix was in the app since 2.1.1, but the Extensions runtime that computers download separately was older than it, so it never arrived; that older runtime could not run anime extensions either. SCANCORE now asks for a new runtime and replaces an older one by itself in the background, and a release can no longer go out with a runtime older than its extension host.
- **The screen stays on while you watch or read**: phones no longer dim and lock in the middle of an episode, and computers do not start the screensaver while a video plays (Android, Windows, macOS, and Linux desktops that offer the screensaver or portal inhibit). Readers keep the screen on too; Settings → Reading → Keep the screen on while reading turns that off.
- **Choose the quality** (asked on Discord): Settings → Anime → Preferred quality (best, 1080p, 720p, 480p or 360p) picks which of a source's videos plays first and which resolution a stream with several starts on. A new Quality button on SCANCORE's player lists the stream's resolutions and the server's other videos while you watch.
- **Dubs** ([#15](https://github.com/medium-gh/scancore/issues/15)): Settings → Anime → Preferred audio picks a dub (English, Spanish, Portuguese, French, German, Italian or Hindi) or the original Japanese. Videos and servers are chosen by their names (Dub, Sub, English…), and streams with several audio tracks start on that language.
- **Your own library lists** ([#9](https://github.com/medium-gh/scancore/issues/9)): add lists beside Reading, Plan to read, On hold, Completed and Dropped with New list in the library or Settings → Library → Your lists; rename, reorder or remove them by long-pressing or right-clicking their chip. They sync between your devices, new ones are checked for new chapters, and Mihon and LNReader backups bring their own categories along (and SCANCORE's Mihon export takes yours).
- **Compact grid with titles on the covers** ([#9](https://github.com/medium-gh/scancore/issues/9)): the library's compact grid now shows each title over the foot of its cover, more covers to a row.
- **One chapter list** ([#17](https://github.com/medium-gh/scancore/issues/17)): a comic's or novel's chapters are one list that loads as you scroll, as anime episodes are, instead of ten to a page. Settings → Reading → Show chapters brings the pages of ten back.
- **Reversing the chapter order keeps your place** ([#18](https://github.com/medium-gh/scancore/issues/18)): it no longer jumps to the top of the page, and the page stays at its top while its details load.
- **32-bit Android phones** ([#19](https://github.com/medium-gh/scancore/issues/19)): a separate `android-armv7.apk` for older phones that cannot install the arm64 one, which then updates itself like the other.
- **Open a book file from the Novels page** ([#16](https://github.com/medium-gh/scancore/issues/16)): the folder button opens an EPUB in the novel reader (or a PDF as pages), beside the folders in Settings → Sources → On this device.
- The Flatpak is published again (2.7.1's build pointed at a lexbor tag that does not exist).

## 2.7.1 — 2026-10-21

- **Status bar icons match SCANCORE's theme on Android**: with the phone in light mode, the clock, battery and signal icons were dark on SCANCORE's dark screens and hard to see. They now follow the app's theme (light icons on dark, dark icons on light), including the navigation bar, and the readers and player choose by their own background (the novel reader by its reading theme).

## 2.7.0 — 2026-10-21

- **Anime works while AniList is down**: AniList switched off its service on 21 October, leaving the Anime page saying "Anime details are unavailable right now". SCANCORE now fills the page, anime details, search, episode lists and the schedule from Kitsu and ani.zip whenever AniList does not answer, with the same anime, so your library, progress and sync carry on. Recommendations come back when AniList does. When nothing can be reached, the page shows what it loaded last time, or says why.
- **The MyAnimeList catalogue keeps working too**: its lists and its spotlight fall back the same way when MyAnimeList or AniList is down.
- **A full screen button in the player**: SCANCORE's own video player has one at the end of its controls; on phones it turns the video to landscape.
- **The spotlight's shade covers the whole picture while swiping**: on phones, a bright strip of the banner showed at the edge as you swiped.
- **Sharper comic pages**: pages are decoded at exactly the size they appear on screen and drawn pixel for pixel, instead of being shrunk or stretched by the graphics card. Paged reading is noticeably crisper, and pages no longer go slightly soft between screen pixels while a strip scrolls.
- **Crisper webtoons on large screens**: art narrower than the strip (most webtoons on a computer or a phone) is enlarged with a sharper filter, with cleaner lines and text.
- **Pages sharpen after a resize or zoom**: widening the strip, resizing the window or zooming in decodes the page again at the new size, keeping the old picture until it is ready. Before, a widened strip stayed blurry.
- **Lighter on memory**: paged reading no longer decodes the pages it reads ahead only to learn their shape, and pages use far less video memory.
- **The image cache keeps what you are reading**: when it trims itself it now drops the images you looked at least recently, not the oldest downloads (pages you were still reading could go), and it writes to disk far less while you scroll.

## 2.3.5 — 2026-10-21

- **Extension anime plays again** ([#13](https://github.com/medium-gh/scancore/issues/13)): since 2.2.0 SCANCORE's player turned down most extension videos with "unrecognized file format". It now plays them.
- **Servers that disguise their videos play**: some servers (such as HD-1 on AnimeKai, Anikoto, AniWave and Anichi) send each part of a video dressed up as a picture. SCANCORE now unwraps them on the way to the player, on every platform, and downloads of them play offline.
- **AniZone loads** on desktop instead of failing with an error, and extensions that stream from a server of their own no longer stop about ten minutes into an episode.

## 2.3.4 — 2026-10-21

- **Swipe the anime spotlight**: swipe or drag sideways for the next or previous title, as in most apps. The slide follows your finger, a quick flick is enough, and a swipe that drifts a little no longer scrolls the page instead. (Swiping was meant to work before, but never changed the slide.)

## 2.3.3 — 2026-10-21

- **Reader controls stay out of the status bar**: on phones, the novel reader's top bar no longer slides up over the clock and icons when it hides as you scroll. Both readers now draw under the status bar and keep their controls below it.
- **The novel's title is readable on phones**: it gets its own row under the reader's buttons instead of shrinking to "…".

## 2.3.2 — 2026-10-21

- **Settings → Sources is fast again**: it lists SCANCORE's built-in sources (extensions have their own page), those you have series on first, a dozen at a time with Show all and a search. With many extensions installed it used to build a row for each of their sources.
- **Long lists elsewhere stay light**: the source chips on Comics and Novels, Anime's sources, Add a section, moving several series, Library health, chapter comments and reviews only build what is on screen or show the first ones with Show more.

## 2.3.1 — 2026-10-21

- **Read from opens faster**: a catalogue title is looked up on SCANCORE's built-in sources only, not on every installed extension, and each match shows as soon as its source answers. **My extensions** lists your extensions (recently used first, with a search) and looks on the one you pick; moving a series still asks everything, showing built-in matches first.
- **The Read from list scrolls** when it is long, and opens as a sheet from the bottom on phones.
- **Nothing spills out of its card on phones**: settings buttons beside long descriptions drop below them, wide choices stay inside, and the About, Activity and Sync buttons and tabs fit at 360 px.
- **No more crashes at startup** on systems whose Qt hashes through OpenSSL 3 (such as Arch Linux).
- **Your scancore.onl session stays yours**: the cookies of scancore.onl and your sync server are never shared with extensions, plugins or browser checks.
- The welcome tour says adding a repository is optional: the built-in sources work without one.

## 2.3.0 — 2026-10-21

SCANCORE 2.3 "One story": comic, novel and anime as one story, and a library that looks after itself.

- **The story elsewhere**: a series page shows its other forms side by side (the manhwa an anime adapts, the web novel behind it, every season) with how far you are in each, and opens them in one tap.
- **Where the anime leaves off**: anime pages say where the comic or novel goes on after that season ("Manhwa continues from chapter 46"), and comic and novel pages say where each season ends, with a button to go there. Readers suggest and vote on these on scancore.onl; SCANCORE's own list starts it off.
- **Continue the story** on Home: after you finish a season, or catch up on a comic whose novel is further ahead, a card shows where to go on.
- **Upcoming**: one calendar for what comes out next in your library, anime episodes from their schedule and comic and novel chapters guessed from each series' rhythm (Library → Upcoming).
- **Library health**: sources that stopped answering or updating are listed with a move to another source, and series saved twice on different sources can be merged, keeping everything you read in either. Library shows when something needs a look.
- **Five more trackers**: Kitsu, MangaUpdates and Bangumi (and Shikimori and Simkl in builds with their ids) in Settings → Connections.
- **Read a title from your extensions**: a search result or a series on a built-in source can be looked up on your installed extensions alone.
- **Home is yours to shape**: remove sections you do not want (they no longer load) and add shelves of an extension's latest or popular titles.
- Update checks can send one notification for everything they found (Settings → Library).
- The Flatpak builds again with SCANCORE's own player.
- Android: opening Sources no longer closes SCANCORE on phones without a working text-to-speech engine.

## 2.2.1 — 2026-10-21

- **Adding a second repository no longer closes SCANCORE.**
- **Repository links work however you paste them**: a GitHub repository's page or just owner/name, a raw folder, jsDelivr, Codeberg or GitLab pages, or the link to an index.min.json, repo.json or LNReader plugin list (such as raw.githubusercontent.com/LNReader/lnreader-plugins/…/plugins.min.json). Paste several at once and they are added one after another.
- **AniList connects inside SCANCORE**: sign in and allow it, and the account is connected; nothing to copy. When AniList, MyAnimeList or Comick signs SCANCORE out, you are told and can connect again in one tap.
- **Watching updates your trackers reliably**: an episode counts as watched from 85%, in its last two minutes, once the ending starts, or when you go on to the next one.
- **Continue watching and reading** show the episode or chapter you are really on, say which episode is next, and leave out series you only plan to watch, dropped or finished. Starting a planned series moves it to Watching or Reading.
- **Crash reports**: if SCANCORE closes unexpectedly, the next start offers a report to copy, share or post on GitHub. Settings → About → Crash reports and diagnostics has past reports and a log to send for other problems.

## 2.2.0 — 2026-10-21

SCANCORE 2.2 "Together": your devices and your TV, in step.

- **SCANCORE Wrapped**: your year in comics, novels and anime as a story across the whole window (time spent, chapters and episodes, the series you came back to most and your number one of each, the genres and author you read most, your busiest month and weekday, your longest streak, where your year started) and a card to save as a picture. Home shows it from 1 December to 7 January, and the year review opens it any time.
- **Live progress between your devices**: signed in to scancore.onl (or a SCANCORE sync server 1.1), where you are in a chapter or episode reaches your other open devices within seconds, not at the next sync. **Continue on another device** in the readers and the player sends your exact page or second to one of them, which offers to continue there. Settings → Sync shows which devices are open now.
- **Anime downloads**: download one episode, the next five or every unwatched one from an anime source (or the one playing) and watch without a connection, with its subtitles. Streams are kept as they are, up to 1080p, and a download that stopped goes on where it was.
- **Cast to a TV**: Chromecasts and smart TVs (DLNA) on your Wi-Fi. SCANCORE passes the TV what the video needs, so episodes from extensions and your downloads play there too; the player follows the TV with play, pause, seek and next and keeps your progress.
- **Open in another player**: mpv, VLC or IINA on computers, or MX Player, mpv, VLC and others on Android, with the video's headers, start position and subtitles.
- **Subtitle style** (size, colour, outline, a dark box behind the lines) and **Anime4K sharpening** for lower-resolution episodes, in Settings → Anime.
- **E-ink mode** for Boox, Kobo and other e-paper devices: black on white, no animation, comics in pages with a flash on page turns to clear ghosting, and novels turned page by page with a tap on the sides (Settings → Interface).
- **The Flatpak plays anime from extensions** with SCANCORE's own player, like the other packages, instead of only web players.
- **Four more interface languages**: Polski, ไทย, Filipino and हिन्दी (eighteen besides English).
- Bookmarks and each series' chapter-list settings (sort, filters) now sync between devices too.
- On phones, the player's bar has a menu for the new actions, and the readers' top bars fit on 360 px screens.

## 2.1.1 — 2026-10-21

- **Keiyoushi extensions work again.** Their current builds refused to start in SCANCORE ("CloudflareInterceptor must be present in default client") because SCANCORE's network setup was not exactly Mihon's; on desktop they also failed to load at all. Every one of them runs now, on Android and desktop.
- **Cloudflare checks pass by themselves**, as in Mihon: when a site shows a check, SCANCORE passes it in a browser you do not see and loads the page, usually in a few seconds. SCANCORE now introduces itself as the browser it really is, which is what lets most checks through without a click.
- When a site still wants you to tick the box, the check opens by itself while the page loads: one tap and it closes and the page carries on, nothing to try again. "Open browser check" appears on phones too, and every extension source has "Open the site" in Extensions (to pass a check or sign in), like Mihon's WebView.
- Extensions that open the site in a web view of their own (Comix) no longer wait minutes for a check they cannot see: the first visit to a site in a session passes it first.
- **Adding a repository** no longer has to install anything: "Add only" or "Add and install" the extensions in your language, which then install in the background while you use the app, with progress and a Stop button in Extensions.
- **Search your installed extensions** by name, source or site. Typing in a search box on phones (Extensions, History, a series' chapters) no longer closes the keyboard after every letter.
- On some Linux computers (Intel graphics with an NVIDIA laptop GPU) opening a Cloudflare check, or any page with 3D graphics, closed SCANCORE. It no longer does.

## 2.1.0 — 2026-10-20

SCANCORE 2.1 "Parity": what people coming from Mihon, Aniyomi and Kotatsu reach for first.

- **Move a series to another source**: "Move to another source" on a comic's or novel's page finds it on your other sources (under every name its catalogue knows), shows the match first (chapters, newest, how many will count as read) and moves it with its library list, favourite, tracker links, bookmarks and progress, carried by chapter number. Select series in the library to move them together, and Settings → Sources moves every series of a source at once, including sources that are gone. "Keep the old one too" copies instead.
- **Update rules**: choose which library lists are checked for new chapters, skip finished series, series with chapters left to read or series not started, and check by itself only on Wi-Fi and (Android) only while charging. New chapters of the lists you pick download by themselves, and "Delete chapters once read" clears a download when you finish the next chapter.
- **Chapter tools**: bookmarks, a filter for one translation group, unread, downloaded and bookmarked filters and a sort order remembered per series, "mark previous as read", and Select to download, mark, bookmark or remove many chapters at once.
- **Incognito mode and app lock** (Settings → Privacy): incognito keeps nothing of what you read or watch (no history, place, reading time, tracker updates or Discord status) and shows a badge while it is on. The app lock asks for a PIN when SCANCORE starts and after it has been away (right away, 1, 5 or 15 minutes); on Android fingerprint or face unlocks it too.
- **Comic reader**: a colour filter (brightness, warmth, greyscale, invert), wide spreads split into their two halves in the Pages layout, tap zones (left and right, L shape, Kindle, edges or off, flippable) shown on screen when you change them, volume keys that turn pages on Android, and page bar colours you choose (unread pages very light, read pages grey and the page you are on black to start). On phones the series and chapter title have their own row under the buttons, and the page count in the Pages layout no longer lags a page behind.
- **Backups**: Aniyomi backups restore onto the same anime extension exactly (episodes watched, the one part-way, bookmarks, list), or through AniList when the extension is not installed; LNReader backups restore novels onto the same plugin. Mihon backups now bring categories and bookmarks too.
- **Themes carry your whole look**: a theme file holds light or dark, accent, navigation, spacing, corners, text and cover sizes, motion, the pages you arranged and the readers' colours, and any theme can be exported, not only a custom one. Older theme files still open.
- **Phones**: dropdowns open as a sheet from the bottom, the first-run screen has a cleaner language picker and buttons, the library header takes four rows instead of seven, and Settings shows your scancore.onl profile photo.
- **Long novel chapters** open and scroll quickly: only the paragraphs near the screen exist (a 6000-paragraph chapter opens three times faster).
- **AVIF covers and pages** on Linux, in the Flatpak and on Android 12 and later.
- A repository's GitHub page (for example github.com/keiyoushi/extensions) can be added as an extension repository; SCANCORE reads the repository's own files from it.
- Taps no longer reach the tabs behind the first-run screen.

Still to come: the interface in Polish, Thai, Filipino and Hindi, SCANCORE's video player in the Flatpak, AVIF on Windows and macOS, and bookmarks and per-series settings in sync.

## 2.0.1 — 2026-10-20

- **"Read from" on Windows** found a series only under the names the catalogue gives it, never under the other names a source lists it by, so a series a source lists under its Russian, Spanish or Korean name was missed. It is found again, as on the other systems.
- **Kakao Page** for Korean comics: webtoons and manga with every episode it shows without an account (wait-for-free and paid episodes, and adult titles, need one and are left out). "Read from" opens a series there directly when AniList links to it.

## 2.0.0 — 2026-10-20

SCANCORE 2.0: comics, novels and anime from the extensions you already use, SCANCORE's own video player, pages you arrange yourself, the interface in fourteen languages, and sources in your language. Everything in 2.0.0-beta.1 below is in it, and since the beta:

- **Korean webtoons**: Naver Webtoon, with every episode it shows without an account (paid previews and adult titles, which need one, are left out).
- **Official WEBTOON in six more languages**: Spanish, French, German, Indonesian, Thai and Traditional Chinese, and Dongman Manhua in Simplified Chinese. They come with your content language like the other built-in sources.
- **Much more Spanish**: ZonaTMO, Olympus Scanlation and LectorManga, and ten scanlation groups' own sites (House Of Otakus, InfraFandub, Inventario Oculto, MHScans, Monopoly Scan, Ragnarok Scanlation, RichtoScan, Uchuujin Projects, UnderTranslations, Yuri-Online), each checked from search to the last page image.
- **"Read from" finds series under their translated names**: a source that lists a series as "Lector omnisciente" or "Torre de Dios" is now found from its English name, using the names the source and MangaDex know in your language. When AniList links a title to an official edition (WEBTOON in your language, Naver Webtoon), "Read from" opens that one directly. A spin-off that shares its series' name no longer stands in for the series.
- **MangaDex in other languages was always English** in "Read from": its series show under their name in that language, which never matched the catalogue's. They match now, and a title with no name in your language shows its English name instead of a romanised one.
- Chapter names SCANCORE makes up are in the source's language (Chapitre, Capítulo, Kapitel, Глава, 화, 話 and more).
- **Back up for Mihon** (Settings → Connections): saves the comics you read from extensions, with their categories and the chapters you read, as a .tachibk file Mihon or Tachiyomi restore. Restoring a Mihon backup puts each series on the same extension source when it is installed, as Mihon does.
- **Licences** (Settings → About): the open-source software inside SCANCORE and the full text of each licence.
- Built-in sources can be switched off and back on for everyone without an update, and are a separate part of SCANCORE's code; extensions and your files keep working either way.

Still to come: the interface in Polish, Thai, Filipino and Hindi, exact restores of Aniyomi and LNReader backups, and SCANCORE's video player in the Flatpak (the Flatpak plays anime in its web player). Kakao Webtoon and most Japanese publishers' sites protect their page images, so SCANCORE does not read them.

## 2.0.0-beta.1 — 2026-10-20

A test version of 2.0: comics, novels and anime from the extensions you already use, SCANCORE's own video player, pages you arrange yourself, ten more languages with sources in them, a library per media with categories, notifications, and a faster app everywhere. Export a backup before you install it (Settings → Storage → Back up everything).

- **Arrange every page**: Home, Comics, Novels and Anime have an Edit page button. Drag sections (or move them with arrows on phones), hide the ones you do not use, and give each shelf its own look: a row or a grid, small to large cards, how many items, and whether details and progress bars show. The search bar, source chips, greeting and anime spotlight move and hide too. Settings → Interface → Pages sets the spacing between sections and how round corners are, and resets everything.
- **SCANCORE in ten more languages**: Korean, Japanese, Chinese (simplified and traditional), Portuguese (Portugal), German, Italian, Russian, Turkish and Vietnamese, beside Spanish, French, Indonesian and Brazilian Portuguese.
- **Sources in your language**: built-in comic sources for Brazilian Portuguese, Indonesian, French, Turkish, Thai and Vietnamese, and MangaDex in Portuguese, Indonesian, French, Russian, Turkish, Vietnamese, Arabic, Thai, Korean, Chinese, German, Italian and Polish. SCANCORE shows the sources in your language (Settings → Sources → Source languages adds others), and when none of them has a series, "Read from" offers to look for it in another language.
- **Extensions for all three media**: add a comic, novel or anime extension repository from Settings or the first-run screen, or with one tap on a repository link (scancore://, tachiyomi://, mihon://, aniyomi:// and lnreader:// links open in SCANCORE). The new Extensions page installs, updates and removes extensions, asks before trusting a new signing key, and has each source's own settings. Comic and anime extensions run inside the app on Android; on desktop, SCANCORE downloads a small Java runtime for them the first time. Novel plugins run in SCANCORE itself on every system.
- **Browse any source**: its popular and latest lists and its own search filters, with covers and downloads through the extension. Search shows each source's results as soon as they arrive instead of waiting for the slowest, and "Read from" finds a series on your extension sources too, without being held up by a stuck one. Sites that ask for a browser check open in a browser window (on Android, the system's web view) and continue afterwards.
- **SCANCORE's own video player** for anime from extensions: hardware decoding, HLS streams, subtitles, switching servers without losing your place, the next episode starting by itself, resuming where you stopped, skipping openings and endings that the video marks, and Space, arrow and M keys. **Watch from** plays an anime from the AniList catalogue on one of your anime sources: SCANCORE picks the source when only one in your language has it, and asks otherwise.
- **Catalogues and trackers**: Comics, Novels and Anime each browse the catalogue you choose (AniList, MyAnimeList or Comick for comics; AniList or MyAnimeList for anime), chosen on first run or in Settings → Connections, where AniList, MyAnimeList and Comick connect too. A series page says when a tracker could not find the series and links it in one tap. "Read from" lists sources in your content language first.
- **Library per media**, each with Reading, Planned, Paused, Completed and Dropped, favourites, and a grid, compact or list view.
- **Notifications**: new chapters, extension and app updates and announcements from scancore.onl are kept in a notification area with an unread count, and reach the system's notifications when SCANCORE is not on screen.
- **Full-screen reading** that is remembered, without the status bar or the page bar.
- **The comic reader's page bar your way**: always shown, only with the reader's controls (tap the page), or off, in thin, medium or thick (the reader's settings menu). Drag along it to move through the pages.
- **Anime on Android start with sound and go full screen**: episodes from the built-in servers used to start muted, and the player's full screen button said full screen was not supported. It now turns the phone to landscape without the system bars, and Back leaves it. The full screen button above the player turns the phone too, even with auto-rotate off.
- "Add to library" on an anime saves it and changes to "In library" at once; it said "Removed from your library" and stayed as it was. The library button, favourites and progress on comic and novel pages, and lists of sources and extensions, also update as soon as they change instead of when the page is opened again.
- **Novels**: read aloud with your system's voices, and much more control over the page: fonts, weight, line and paragraph spacing, margins, indent, your own colours, dimming and auto-scroll. A built-in source for a machine-translated novel site (English).
- **Faster**: SCANCORE starts about twice as fast, covers are drawn by one shader and grids create only what is on screen, sections no longer freeze the window the first time they open, and fitted comic pages shrink cleanly. Mouse wheels and touchpads scroll the same way everywhere, with a speed setting in Settings → Interface.
- Covers and pages from servers that sent AVIF images show again: SCANCORE now asks only for formats it can show.
- MangaDex says when every chapter of a series was taken down instead of showing an empty list.
- Continue reading shows a series once, from the source you read it on last, and a saved cover that a site moved is fetched again. Episodes of one anime airing at the same time are one entry in the schedule (Ep 1–10).
- Android: SCANCORE keeps running in the background for downloads, update checks and notifications, and offers to turn off battery restrictions for it.

Not in this beta yet: Flatpak and package-manager builds (use the AppImage on Linux), restoring Mihon, Aniyomi and LNReader backups exactly, the licences screen, and the interface in Polish, Thai, Filipino and Hindi. The video player has been tested on Linux and in the Android emulator so far; on Windows, macOS and phones it is new in this beta.

## 1.5.0 — 2026-10-19

Spanish comic sources, source languages, accent-proof title matching, episodes that open again from an anime's page, and search from the Android keyboard.

- **Comics in Spanish**: five new sources. MangaDex (Español) lists Spanish and Latin American Spanish translations, with Spanish titles and descriptions where MangaDex has them; ManhwaWeb, InManga, LeerCapitulo and MangaOni are Spanish sites. A series read in Spanish is its own library entry, separate from the same series in English. InManga has lost the pages of many older chapters, and SCANCORE says so when you open one.
- **Source languages**: Settings → Sources shows each source's language, and comic source chips show it when it is not English. A new setting keeps "All sources" (and "Read from" for Comick's catalogue) to one language; it searches every language unless you change it.
- **Language on the first screen**: the welcome screen starts with the interface language, so the rest of the intro is in it, and its look step can pick the comic source language. Its Theme, Accent, Comics open as and Reduce motion labels are translated now.
- **Titles match with or without accents**: "Pequeña" and "pequena" are the same title in search, "Read from" and AniList, MyAnimeList and Comick matching. Japanese, Korean and Chinese titles take part in comic search ranking too; they were ignored before.
- **Tracking by MangaDex's links**: comics from MangaDex (either language) are matched on AniList and MyAnimeList by the ids MangaDex gives, not only by title.
- **Spanish chapter numbers**: "Capítulo 12", "Cap. 12" and "Episodio 12" are read as chapter 12, and "Temporada 2 Capítulo 12" no longer counts as chapter 2. Chapter names SCANCORE makes up are in the source's language.
- Tapping or clicking an episode on an anime's page plays it again; it did nothing since 1.4.0. The play button on episode thumbnails is white again instead of a black disc.
- Sites behind Cloudflare that work normally are no longer reported as asking for a browser check.
- Android: pressing Enter on the keyboard in a search field searches, instead of moving to the clear button.
- Android: the comic reader's top bar sits right under the status bar instead of a gap below it.

## 1.4.0 — 2026-10-19

Comments and reviews from scancore.onl in the app, comics from Comick's catalogue, chapter lists ten at a time, the page bar back at the reader's edge, and access codes for new scancore.onl accounts.

- **Comments and reviews in the app**: comics, novels and anime have Reviews and Discussion tabs beside their chapters or episodes, and the readers and the player have a comments button for the chapter or episode you are on. They are the same threads as on scancore.onl, so a comment posted on the website shows in the app and the other way round. Anyone can read them; sign in to your scancore.onl account in Settings → Sync to post, reply, vote and rate.
- **Comics keyed on Comick's catalogue**: the Comics page shows Comick's trending, most popular, new and recently completed comics, and a comic opened from the catalogue keeps its catalogue entry. That ties it to the same comments and reviews whichever source you read it on, and Comick tracking uses it instead of guessing by title. "Read from" also looks for a comic under every name the catalogue knows, so entries from the shelves are found on more sources.
- **Chapter lists ten at a time**: a series page shows ten chapters per page with page numbers and a chapter search (on phones too, where the list used to be one long column), and opens on the page of the chapter you are on.
- **The comic reader's page bar is back at the left edge**: one thin segment per page (read pages dark, unread grey, the page you are on white) that you can tap to jump to a page. The bottom bar with the page slider is gone; the page number is under the chapter title and the previous and next chapter buttons are at the top.
- **Creating a scancore.onl account needs an access code**: the sign-up form shows six boxes for it when the site asks for one ("Contact logesh@mediumdev.com for access"). Existing accounts, signing in, your own SCANCORE sync server, WebDAV and folder sync are unchanged.

## 1.3.0 — 2026-10-18

Activity stats, self-hosted/WebDAV/folder sync, local comics and EPUBs, Comick-powered search, AniList/MAL/Comick tracking, library imports, two-page and zoom in the comic reader, theme gallery, four new languages, and many fixes.

- **Activity**: a new page (Ctrl+8) with the time you spent reading and watching, chapters and episodes finished, your streak, a calendar of active days coloured by what you did, and charts for the last 30 days, 12 weeks or 12 months, on every device you sync. **Your year** sums it up on one card you can save as a picture.
- **Sync without scancore.onl**: Settings → Sync can use a SCANCORE sync server on your own computer, NAS or server ([scancore-web](https://github.com/medium-gh/scancore-web), one Docker command), any WebDAV folder (Nextcloud, ownCloud, a NAS) or a folder that Syncthing, Dropbox, OneDrive or iCloud Drive keeps in step. Each device keeps its own small file and reads the others', so the library, removals, progress and activity follow you without an account, and Settings lists the devices that sync together.
- **Comics and books on your device**: choose folders in Settings → Sources and Comics and Novels list them under On this device: folders of images, CBZ, CBR and 7z archives and PDF files as comics, and EPUB books as novels. They open from your file manager too.
- **Search almost every series**: the comic search asks Comick's catalogue, which knows nearly every manga, manhwa and manhua under all its names, and opens your pick from whichever of your sources has it (it asks which one when several do). Settings → Sources turns this off to search each source directly, as before.
- **AniList, MyAnimeList and Comick** (Settings → Connections): finishing a chapter or episode moves the series forward on your lists there. Anime are matched by their AniList entry and comics and novels by title, and any series can be linked by hand from the new tracking button on its page.
- **Bring your library**: import a Mihon or Tachiyomi backup, a public AniList list, a MyAnimeList export or your Comick library. Anime come in with the episodes you watched, comics with the chapters you read when one of your sources has them, and the rest wait in a list that SCANCORE can search every source for.
- Comic reader, in page mode: **two pages side by side** in wide windows (covers and double-page spreads stay alone), **trimming of white or black page borders**, and **zoom** by pinching, double-clicking the middle of the page or Ctrl + scroll; drag to look around a zoomed page. **Each series can keep its own reader settings** (layout, direction, width, spreads, trimming) from the reader's settings.
- **Theme gallery** in Settings → Theme: eight themes to start from, and anyone can share theme files through the scancore repository. Opening a .sct file from your file manager now opens it in SCANCORE, and SCANCORE appears among the apps that open CBZ, CBR and EPUB files.
- **SCANCORE speaks Spanish, French, Brazilian Portuguese and Indonesian**, following your system or chosen in Settings → Interface → Language, which switches without a restart.
- Account sync no longer starts a second sync a minute after every sync.
- **Fixed parts of SCANCORE working on separate copies of the library, account, downloads and updater**, a mix-up present since 1.0. Automatic update checks now show the update banner (only a check from Settings → About did before), saving or removing a series starts a sync and removals reach scancore.onl, signed-in users no longer sync twice at startup, and changes in Settings, such as how often to check for new chapters or app updates, apply without a restart.
- Opening SCANCORE while it is already running, for example in the tray, brings its window back instead of starting a second copy on the same library.
- Reading keys are yours to change as well: scrolling by a line or a screen (↓ ↑, J K, Space, Page Up/Down) is in Settings → Keyboard, and the novel reader now follows all your reader shortcuts; it ignored changed keys before.
- The novel reader goes back to where you stopped in a chapter that was loaded ahead (it started at the top), counts a chapter that fits on one screen as read, and its menus and messages fit narrow phones.
- The Ctrl+K palette groups its results under Search, Recent, Pages and Commands, and pointing at or clicking a result works again.
- The anime player remembers the server you picked and starts the next episode on it.
- Release pages list what changed and which file to download for each system.

## 1.2.0 — 2026-10-18

- **Your own theme.** Pick the window colour on a colour wheel, with a brightness slider that decides how dark it is, and the whole app follows it. Add a picture or animated GIF behind everything, fitted, dimmed and blurred to taste. Panels can be see-through, and so can the whole window, showing your desktop through it. Accents can be any colour too, and indigo, emerald and amber join the presets.
- **Share themes** as .sct files: one file with the colours, transparency and background picture inside it, which works on every system. Import from Settings → Theme, or drop the file on the window.
- **Settings shows one category at a time** on desktop, with a search box over the list of categories, instead of one long page to scroll through.
- **Navigation your way**: a full sidebar, a floating one, an icon rail or a dock, on the left or right (the dock on the top or bottom).
- **Change any shortcut** in Settings → Keyboard: click it and press the new keys. A key taken from another action moves over, and each one can go back to its default. The shortcuts sheet (**?**) shows yours.
- Settings → Interface adds text size, cover size (fit more covers on screen, or fewer and larger), animation speed (relaxed, default or snappy) and the page SCANCORE opens on.
- **Pick up where you left off.** Home leads with the last thing you read or watched, with its progress and a Continue button.
- **Library sorting**: new chapters first, recently read, recently added, or by title. History has a search box.
- **Recent searches** on the Comics and Novels pages, one click to search again.
- **Quick commands** in the Ctrl+K palette: switch theme, reduce motion, check for new chapters, sync, and a sheet of every keyboard shortcut (also on **?**).
- Comic reader: in page mode, swipe or drag sideways to turn the page.
- Anime: endings can be skipped automatically too, and the next-episode countdown can be 3, 8 or 15 seconds. With intros skipped automatically, the Skip button now still appears for endings, which were otherwise impossible to skip.
- Livelier details: notifications show an icon and the time left, pause while you point at them and can be swiped away; the anime spotlight shows when the next title comes, pauses on hover and can be swiped; shelves fade at the edge that scrolls; long pages have a back-to-top button; dialogs spring in.
- Lists no longer blink or replay their entrance when the library changes in the background, for example after a sync or while chapters download, and the Downloads list keeps its place during downloads.
- Signing out asks first.
- The sidebar scrolls instead of overlapping its Settings button in short windows.
- The logo on Settings → About is no longer stretched.
- **Anime plays on Windows, macOS and Linux again.** Episodes are H.264 video, which the browser built into the desktop downloads could not decode, so the player only ever showed a spinner (Android was unaffected). Windows now plays through Microsoft Edge WebView2 and macOS through the system's WebKit. The Flatpak gains the player, using Flathub's Qt WebEngine, which has the codec, and the AppImage is built with a Qt WebEngine that has it too. Where a build still cannot play a video, the player says so and offers to open the episode in your browser.
- The player has a button to open the episode in your browser. On Windows and macOS the episode list sits beside the video, and in full screen the controls come back when the pointer reaches the top edge.
- **Sync is lighter.** While you watch or read, changes are sent to scancore.onl at most once a minute instead of every few seconds, and saves the website does not recognise are no longer offered again at every sync.
- Series you remove from your library are removed on scancore.onl too, instead of coming back at the next sync.
- A sync started from Settings can no longer stop halfway and leave "Syncing…" showing until a restart.
- Settings → Account no longer lists what syncs.
- Phones: page titles keep their full width (their buttons move below them), download progress shows its text again, and the anime schedule's day picker, search field and long titles fit the screen. Dialogs and reader messages fit narrow screens.
- Anime Browse shows a Load more button when the first results do not fill the page.
- The mouse wheel scrolls the page again with the pointer over a row of covers (Home, Anime, Novels and more); the row kept the wheel for itself, most noticeably on Windows. Shift with the wheel, or a sideways wheel, still scrolls the row.
- Comic pages from sites that protect their images (Webtoon among them) could stay black when a chapter opened, the first page in page mode most of all: the page was requested before the reader knew which site it came from. They load now, and a page that fails in page mode says so and offers Retry, as the vertical strip does.
- The Downloads page no longer measures the whole downloads folder on every page that downloads, which made it stutter during large downloads.

## 1.1.0 — 2026-10-17

- **Back works again.** Esc, the close arrow and Android Back now leave the comic reader, novel reader, anime player and browser checks; they did nothing before. Esc also goes back from details pages, and the back button on mice works.
- **Comic reader controls stay out of the way.** They no longer reappear on their own while you read or scroll; move the mouse (desktop) or tap (phone) to bring them back. On phones the readers now fill the screen behind the status bar, and the comic reader's top bar sits at the very top.
- **Anime progress syncs.** With a scancore.onl account, episodes you watch and where you stopped now sync between your devices and the website.
- **New Settings.** Settings is organised into categories with picture choices for the theme and reader layout, a live preview for novel text, and its own phone layout. Panel gap, progress rail, line spacing, column width and justified text are now adjustable there.
- **Faster to pick up where you left off.** Comics and novels you have opened before show their chapters immediately, and Continue starts reading without waiting for the site. A request that fails because the connection blinked is retried once automatically.
- Android: Back on Home now leaves the app (it stays running in the background), and a tap shows or hides the reader controls.
- Buttons and chips on the accent colour have readable text in the light theme and with coloured accents.
- Phones: source pickers scroll sideways instead of wrapping, the library filter no longer runs off screen, and reader titles show.
- Leaving the phone player in landscape no longer leaves the app in full screen (thanks to @Doomguy-BFG9000).
- Building from source now requires Qt 6.9.

## 1.0.0 — 2026-10-16

- First release in the reset v1 series. This release retains the current SCANCORE code, including the desktop and phone interface improvements.
- Read comics and novels, browse and watch anime, keep a local library and reading history, and download chapters for offline use.
- Linux packaging supports Flatpak-managed updates and can build without the optional downloadable Python novel-source pack.
- Android's numeric build code remains above previously shipped builds so existing Android installations can upgrade despite the public version reset.
