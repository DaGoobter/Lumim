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
