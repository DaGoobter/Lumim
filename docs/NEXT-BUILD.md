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
