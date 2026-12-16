# Testing SCANCORE 3.4.7 beta 1

Use a spare device, Android emulator or separate OS user. This beta shares the stable app's identity. Installing over your everyday copy can change its data. Skip the test if that is your only copy.

## Start with a disposable 3.4.6 library

1. Install [3.4.6](https://github.com/medium-gh/scancore/releases/tag/v3.4.6) in that isolated environment. Stay signed out with sync and trackers disconnected. Use files you can replace.
2. Add two titles. Read one halfway, bookmark a page, add a note and download a chapter. Record the library count, position and queue. Check the chapter opens offline.
3. Go to **Settings → Storage → Back up everything → Export**. Keep the full export and media files separately outside the app folder. Treat the backup as private. Open Restore to preview the counts, then cancel.
4. Install the matching beta package over that test installation. Do not uninstall first. On Android the beta and 3.4.6 share a numeric version code. Check the version label in About. If the installer refuses the update, record the error and stop.

## First ten minutes

| Try | Expected |
| --- | --- |
| Restart twice in airplane mode | Same titles, position, note and bookmark. The downloaded chapter opens. |
| Open Library → Notes and search your note | The bookmark opens at the correct page or paragraph. |
| Link two saved editions, read one, then unlink | Each keeps its own position. Other translations stay unread by default. |
| Pause a queue, restart and resume | Paused jobs stay paused. Completed files remain. Retry a failure once and check for duplicates. |
| Turn on download ahead for one series | On eligible Wi-Fi, pass 70% of a chapter. At most the next two eligible chapters queue within the limit. Repeat with Incognito on and a fresh title. No new automatic jobs should appear. |
| Save a filtered search, change sources, then switch back | The saved search respects its scope and restores its filters. |
| On a native video with skip markers, skip and immediately tap Undo | Playback returns and the same marker does not skip again. Change episode and check that Undo clears. Try subtitle timing in both directions and reset. |

## Restore test on the disposable installation only

**Restore replaces the profile database at the next launch.** Daily copies omit settings, sign-ins, downloaded media and some temporary links. They are not a complete rollback.

1. In Storage, enable daily library copies. Use a private folder. Wait for the first successful save.
2. Change the note between saves until you have made four copies. Expect three recent copies.
3. Preview an older copy, verify the counts and cancel. The current note should remain.
4. Restore that older copy, restart and verify the earlier note, position and bookmark. Keep sync off. For rollback, use a clean isolated installation of 3.4.6 with the original 3.4.6 export and separate media files.

Stop if a title disappears, private activity syncs, progress jumps, or a restore count looks wrong. Keep the original backup untouched. Report the platform, version, exact steps, expected and actual result. Redact account details, titles, paths and URLs. Never attach a database, backup, token or unredacted log.
