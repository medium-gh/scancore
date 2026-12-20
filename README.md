<div align="center">

<img src="resources/branding/scancore.svg" width="96" alt="SCANCORE">

# SCANCORE

### Open-source manga reader and anime player

Read manga, manhwa and light novels, watch anime and keep one library across devices.
No ads or account required. Read offline or sync your progress when you want.

[![Discord](https://img.shields.io/badge/discord-join-5865F2?logo=discord&logoColor=white&labelColor=27303D)](https://scancore.onl/discord)
[![Downloads](https://img.shields.io/github/downloads/medium-gh/scancore/total?label=downloads&labelColor=27303D&color=0D1117&logo=github&logoColor=white)](https://github.com/medium-gh/scancore/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/medium-gh/scancore/ci.yml?branch=main&label=build&labelColor=27303D)](https://github.com/medium-gh/scancore/actions/workflows/ci.yml)
[![License: GPL-3.0-or-later](https://img.shields.io/badge/license-GPL--3.0--or--later-0877d2?labelColor=27303D)](LICENSE)

## Download

[![Latest release](https://img.shields.io/github/v/release/medium-gh/scancore?label=latest&labelColor=06599d&color=043b69)](https://github.com/medium-gh/scancore/releases/latest)

**Android** 9+ · **Windows** 10/11 · **macOS** 13+ · **Linux** (AppImage, Flatpak)

[Choose your download](https://scancore.onl/desktop#download) · [Setup guide](https://scancore.onl/docs) · [Import a Mihon or Komikku backup](https://scancore.onl/docs#import)

**iOS** requires signing and sideloading the unsigned IPA from [GitHub Releases](https://github.com/medium-gh/scancore/releases/latest).

<br>

<img src="docs/screenshots/desktop.webp" alt="SCANCORE on a computer" width="820">

<br><br>

<img src="docs/screenshots/phone-setup.webp" alt="First-run setup" width="132">
<img src="docs/screenshots/phone-anime.webp" alt="Shows" width="132">
<img src="docs/screenshots/phone-anime-details.webp" alt="A show's page" width="132">
<img src="docs/screenshots/phone-comics.webp" alt="Comics" width="132">
<img src="docs/screenshots/phone-novels.webp" alt="Novels" width="132">
<img src="docs/screenshots/phone-music.webp" alt="YouTube Music" width="132">

## Features

<div align="left">

* Comics, novels and anime share one library, one history and one search.
* Runs the extensions you already use: Mihon and Tachiyomi for comics, Aniyomi for anime, LNReader plugins for novels.
* Coming from Mihon or Komikku? Import a backup with your categories and progress, and point SCANCORE at your downloads to read them where they are.
* A comic reader for strips and pages, and a novel reader with your choice of type, spacing and theme.
* Its own video player, with resume, intro skipping, quality and dub choices, and gestures on phones.
* Trackers: AniList, MyAnimeList, Kitsu, MangaUpdates, Shikimori, Bangumi and Comick.
* Downloads for reading and watching offline, and notifications for new chapters.
* Optional sync between your devices, through scancore.onl, WebDAV or a folder.
* Themes, layouts and shortcuts you can change, in 19 languages.

</div>

## Questions and help

[Discord](https://scancore.onl/discord) for questions and chat · [Issues](https://github.com/medium-gh/scancore/issues) for bugs and ideas · [Changelog](CHANGELOG.md)

<details>
<summary>Installing</summary>
<div align="left">

* **Android:** open the APK and allow installs from your browser when asked. Older 32-bit phones take the `armv7` APK. Updates are offered inside the app.
* **Android TV and Google TV.** Pick `android-armv7.apk` for most TVs or `android-arm64.apk` for newer 64-bit TVs. Get the APK from [Releases](https://github.com/medium-gh/scancore/releases/latest) with Downloader, or transfer it with Send Files to TV. Open it and allow that app to install from unknown sources when prompted.
* **Desktop anime downloads.** Install FFmpeg on your PATH or put it beside the SCANCORE executable, restart SCANCORE and choose a folder under *Settings → Storage → Anime downloads*. New episodes download and merge on that drive into one MKV each. Allow room for both the parts and the finished file during merging.
* **Windows:** if SmartScreen warns about an unknown app, choose *More info*, then *Run anyway*.
* **macOS:** the app is not notarised yet, so the first time, right-click it and choose *Open*.
* **Linux:** make the AppImage executable (it needs FUSE 2), or install the `.flatpak` with `flatpak install --user`. [AUR, Homebrew, Scoop and WinGet](docs/package-managers.md) packages are kept by the community.

</div>
</details>

## Contributing

Pull requests are welcome. For bigger changes, open an issue first so we can talk it through. Building, tests and where code goes are in [CONTRIBUTING.md](CONTRIBUTING.md).

<a href="https://github.com/medium-gh/scancore/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=medium-gh/scancore" alt="SCANCORE's contributors" />
</a>

### Disclaimer

SCANCORE hosts no content and is not affiliated with any site or extension. Extensions are other people's code, and you choose which to run. Rights holders, see [TAKEDOWN.md](TAKEDOWN.md). Please support the creators of the series you enjoy.

### License

[GPL-3.0-or-later](LICENSE) © Medium Dev; see [NOTICE.md](NOTICE.md). Fonts, icons and libraries keep their own licences: see Settings → About → Licences and [host/NOTICE.md](host/NOTICE.md).

</div>
