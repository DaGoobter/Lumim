# Working on Huefin

## Change log: every change beta testers could notice

Beta testers read `CHANGELOG.md`, TestFlight's "What to Test" text and the Roku and Android download pages to see
what changed. All of them come from commit messages: the Changelog workflow rewrites `CHANGELOG.md` from each
commit's first line after every push to main (`scripts/changelog.py`). Don't edit `CHANGELOG.md` by hand; the next
push overwrites it.

So, for every change:

- **App changes:** start the commit's first line with the apps it affects, then say in plain words what testers will
  notice, e.g. `Roku: Options now has Quality, Stream info and Send a playback report`. Use the names people know
  (iPhone, iPad, Apple TV, Android, Android TV, Windows, Linux, LG, Roku) or `All apps`. Say what changed for the
  viewer, not how the code changed.
- **Server changes made outside this repo** (ErsatzTV Live TV channels, the Jellyfin library, the Huefin plugin's
  settings, server settings): add an entry to `docs/server-changes.md` and commit it with a first line starting
  `Server:`, e.g. `Server: Live TV channels play again instead of a black screen`. That puts it in the change log and
  on every app's notes.
- Build-machine, test and tidying changes nobody can notice still get commits, but start them with what they touch
  (`Build:`, `Tests:`) so they're easy to skip in the list.
