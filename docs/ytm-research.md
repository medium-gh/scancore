# YouTube Music: what Prism and BitChord do, and what SCANCORE takes

Research note, 2026-12-19, from the source of [Prism](https://github.com/Yigder/Prism) (1.8.x, GPL-3.0-or-later) and [BitChord](https://github.com/kushagrasinghx/BitChord) (GPL-3.0). Metrolist's InnerTubeX was read for the client catalogue. Everything below was checked against the live API from this machine on the same day. Internal only: UI text never names another app.

## How they talk to YouTube Music

**Browsing** is the web app's API (`music.youtube.com/youtubei/v1/{browse,search,next,music/get_search_suggestions}`).
- They call it as `WEB_REMIX` 1.2026xxxx, with Origin and Referer set to music.youtube.com.
- Requests carry a **visitor id** (`X-Goog-Visitor-Id` and `context.client.visitorData`). Without it, Home's continuations come back empty. We confirmed this live.

**Playback.** Prism's "quick way" is one `player` request as YouTube's **visionOS app**, version 1.02. It asks for the visitor id from `visitor_id` once and reuses it.
- **Bot check:** a "confirm you're not a bot" answer gets one fresh visitor id and one more try.
- **Fields:** `clientName VISIONOS`, `clientVersion 1.02`, `clientScreen WATCH`, `platform MOBILE`, Apple `RealityDevice14,1`, `osName visionOS` `25.6.0.23O471`.
- **Headers:** UA `com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; {gl})`, `X-YouTube-Client-Name 101`, sent to www.youtube.com.
- **Links:** they need no signature or `n` solving. googlevideo serves the whole file to ranged reads. Live test: `Range: bytes=0-` downloads at about 10 MB/s, while a plain GET is throttled to about 30 KB/s. mpv sends ranges.
- **Fallbacks:** NewPipeExtractor (also visionOS underneath), then the account's clients when signed in, then an old TV client for made-for-kids content.
- **What breaks:** Metrolist's notes from November 2026 say ANDROID_VR gets cut off after the first megabyte, and IOS needs PO tokens.
- **BitChord** uses the same InnerTubeX catalogue, plus optional "module sources" for lossless audio.

**Lyrics** are asked of many sources, best first.
- **Prism:** YouTube Music's own timed lyrics (asked as the `ANDROID_MUSIC` client, `timedLyricsData`), Better Lyrics (Apple TTML), LRCLIB, NetEase, KuGou, LyricsPlus, Genius and others.
- **Matching:** every answer is checked against the song's title, artist and length before use. A wrong song's lyrics are worse than none.
- **Titles:** they are cleaned first, dropping "(Official Video)", "[Lyrics]" and the like.

## What they do well

**Prism.**
- **Home.**
  - YTM's own shelves with mood chips.
  - On-device sections: Quick picks, On repeat, Forgotten favourites, Daily Mixes and a time-of-day mix.
  - Release Radar: new releases from your artists, from comparing artist pages over time.
  - Discover: New to you and Deep cuts.
  - Your history never leaves the phone.
- **No account needed:** like songs, save albums and make playlists locally. Sign-in is optional and syncs.
- **Lyrics:** word by word, with six styles, translation and romanisation, sync-it-yourself and share as a card.
- **Canvas:** animated covers (Apple Music, Tidal, community index) and loops cut from the music video.
- **Player:** colours taken from the cover, an immersive mode, a queue with Smart Shuffle and DJ mode (key-matched order), crossfade, speed and pitch, and Sing (vocals removed on device).
- **Replay and Rewind:** stats for any period and a yearly story.
- **Elsewhere:** song recognition, podcasts, downloads with lyrics, cast, listen together and history import.
- **Robustness:** a failed stream retries from the same place, and a song turned away tries another way.

**BitChord.**
- **Apple-Music-like UI.**
  - A mesh backdrop from the cover's own colours, which settles rather than drifting forever.
  - Frosted panels.
  - Release pages with a full-bleed sleeve that dissolves into the page, and Shuffle and Save either side of a Play pill.
  - Artist pages with a tall photo.
  - Explore's moods as one grid of tinted duotone tiles with a solid stripe.
- **Home.**
  - "Top Picks" lead row of tall 3:4 cards.
  - **Speed dial:** YTM's replacement for Listen again, a grid of tiles, three columns and a sliver.
  - Mixes laid out as stations.
- **Lyrics:** word-synced from ten providers. Bit-perfect USB output, per-network quality, sleep timer, stats for nerds.

## What SCANCORE takes

The **Music from** switch in Settings picks music extensions or YouTube Music. The YouTube Music mode has the following.

- **Built now (3.5.1):**
  - **Playback:** Prism's way, visionOS with a visitor id and one fresh try after a bot check.
  - **Home:** YTM's shelves with mood chips, paged as you scroll.
  - **Home, on device:** Quick picks (a radio of what you played last), Speed dial (what you play most, as tiles) and Forgotten favourites.
  - **Explore:** new releases, charts, trending, moods and genres as tinted tiles, new videos.
  - **Search:** suggestions as you type with quick results, filter chips (songs, videos, albums, artists, playlists), a top result card and paged results.
  - **Album and playlist pages:** a cover backdrop, Play with Shuffle and Save either side, numbered tracks, paged playlists, more by the artist.
  - **Artist pages:** a wide photo, Play, Shuffle and Radio, Follow, top songs, albums, singles, videos, fans also like, About.
  - **Library, no account needed:** liked songs, saved albums, playlists and artists, history.
  - **Radio and autoplay:** YTM's radio continues the queue when it ends.
  - **Lyrics:** YTM timed, then LRCLIB (checked against title, artist and length), then YTM plain. Titles are cleaned first.
- **Later, in order:**
  1. Optional sign-in (cookies from the in-app browser), syncing likes, library and history.
  2. Daily Mixes and Release Radar on the device.
  3. Animated covers.
  4. Word-by-word lyrics and more lyric sources.
  5. Replay stats for music.
  6. Smart Shuffle, crossfade and DJ mode.
  7. Song recognition.
- **Skipped:** Sing, bit-perfect USB, listen-together servers, Android Auto and TV specifics.

## Licence

Both apps are GPL-3.0. SCANCORE moves to GPL-3.0-or-later in this release so their code can be reused where it helps. Earlier MIT contributions keep their notice (see NOTICE).
