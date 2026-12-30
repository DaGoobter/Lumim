# Server changes

Changes made on the Huefin server rather than in the apps: ErsatzTV Live TV channels, the Jellyfin library, the
Huefin plugin and server settings. They reach everyone at once, with no app update. Each one is committed here with a
commit message starting "Server:", so it also shows up in CHANGELOG.md.

## December 30, 2026

- Live TV: ErsatzTV now skips any movie or episode it can't find instead of showing a black screen with no sound
  (ErsatzTV setting "Skip Missing Items"). A nightly cleanup also runs at 3:47 AM, after the 2:13 AM movie-folder
  tidy-up, so renamed movies stay on their channels.
- Live TV: 24/7 Movies, Movierama, Back-to-Back, Throwback Theater and Late Night Laughs showed a black screen with no
  sound. After the nightly movie-folder tidy-up renamed 515 movies, ErsatzTV still scheduled the old copies, which no
  longer existed. Fix: added the renamed copies to the 24/7 Movies and Movierama lists, removed the 526 missing
  entries from ErsatzTV (no files deleted), and rebuilt every channel's schedule.
