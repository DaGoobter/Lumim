# Next build — to do

Things the owner asked for that go into the next build. Remove an item once it ships.

## Apple TV

- **Previous / Next episode buttons are not visible.** Owner reports (2026-12-15) they still don't show while
  watching an episode. Cause: on both Apple TV players they only exist *inside* a menu, not as buttons of their own:
  - Huefin Engine player (`HuefinTV/TVEngine.swift`): Previous/Next are the first rows of the "Episodes" pop-up
    (`EngineMenus.episodeRows`), reached through the last button in the row (`visibleButtons`).
  - Apple's player (`HuefinTV/TVPlayer.swift`, `episodeMenus()`): added to `transportBarCustomMenuItems`, where tvOS
    tucks them among the other menus.
  - Fix: give episodes their own ⏮ Previous episode and ⏭ Next episode buttons in the control row of both players
    (keep the Episodes list for the season), shown only when there is a previous / next episode.

## Windows / Linux

- **"Are you still watching?" appears even when you're clearly there.** Owner reports (2026-12-16) it pops up after
  pressing *Play next episode* yourself. It should only appear when nobody has touched the player (no key, click,
  mouse or remote input) for that whole stretch of episodes / time.
  - Cause: `crates/huefin-core/src/player/video_controller.rs` counts every episode that starts while the player is
    open (`episodes_since_confirm`, +1 in the start path) and prompts after `STILL_WATCHING_EPISODES` (3), whether the
    episode started on its own or because you picked it. Live TV uses a 3-hour timer the same way.
  - Fix: only count episodes that start automatically (autoplay at the end); reset the count and the live timer on
    any user action in the player (manual next/previous/episode pick, seek, pause/play, track changes, key or mouse
    input from the UI). Check the same rule on the other apps.

## From the owner's list (2026-12-17)

- **Shorter settings descriptions everywhere.** iPhone done; still to do on Android, Apple TV, Windows/Linux, LG and Roku.
- **Dolby (Vision / Atmos): make it as good as possible without breaking any rules** (licensing and trademark
  wording, no unlicensed decoding or logos), on every app.
- **Say "Huefin" everywhere.** Old names (Lumen, Lumim, Prism, CoreTube…) still show in places: app names, bundle
  display names, settings, notices, folders users can see, logs.
- **Quality pass** (owner's note: "Quality items"): go through each app for rough edges.
- **Back button while watching a show sometimes goes to the previous episode** instead of backing out of the menus.
  Check which app/remote (Apple TV Menu/Back, Android TV, Roku, LG). The previous-episode action must never sit on
  the Back button.
- **Ready for public betas:** TestFlight public link (Beta App Review, test info, privacy policy URL, export
  compliance), Google Play open testing, Microsoft Store flight, LG/Roku beta channels; anything each store needs.
- **Resume position wrong for Mikey** (going back to "As Told by Ginger" starts at the wrong spot). Mikey's app
  reports as Huefin 0.4.28 in the server log, an old build; check progress reporting and resume on that app and
  make sure he updates.
- **More filters in libraries:** rating (age rating and stars), and more.
- **Music queue order:** songs you add play right after the current song, before the rest of the album (your
  added songs, then the album continues), instead of only after the whole album.
- **Music search** in the Music section (search your library's songs, albums, artists). Requests (Seerr) can't
  request music; consider Lidarr later.

- **Build machines:** re-export the App Store signing certificate (.p12) so the newer macOS 26 GitHub Macs can read it (they fail with "MAC verification failed during PKCS12 import"). That gives us a third machine type to race for faster TestFlight uploads.
