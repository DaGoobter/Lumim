# Huefin changelog

Every change to Huefin, newest first. The number in front of each change is the version that
the apps built from it show (Settings → About). An app on that version or newer has the change.

This file updates itself after every change is pushed to main (see scripts/changelog.py).

## January 1, 2027

- **0.4.274** All apps: leaving a Live TV channel lets the server stop tuning it, instead of keeping it open for hours

## December 30, 2026

- **0.4.273** iPhone, iPad, Apple TV: a song that drops out picks up again instead of skipping to the next
- **0.4.272** iPhone, iPad, Apple TV: Next and the end of a song move on straight away
- **0.4.271** iPhone, iPad: a downloaded album opens and plays with no connection
- **0.4.270** iPhone, iPad: choose the quality music downloads at (Settings → Music → Download music as)
- **0.4.269** iPhone, iPad, Apple TV: songs flow into the next one without a pause
- **0.4.268** iPhone/iPad: music away from home stops buffering mid-song
- **0.4.267** iPhone/iPad/Apple TV: the next song plays right away from the songs saved ahead
- **0.4.266** iPhone/iPad/Apple TV: music starts faster away from home
- **0.4.265** Server: Live TV channels skip a missing movie instead of going black, and are cleaned up nightly after the movie tidy-up
- **0.4.264** Server: Live TV channels 24/7 Movies, Movierama, Back-to-Back, Throwback Theater and Late Night Laughs play again instead of a black screen
- **0.4.263** TestFlight: What to Test lists the newest changes; download pages include server changes
- **0.4.262** All apps: a changelog on GitHub that keeps itself up to date
- **0.4.261** iPhone/iPad: play files whose subtitles share a name when sending to AirPlay

## December 28, 2026

- **0.4.260** iPhone/iPad: a season opens its show's page, and Play on a season starts an episode

## December 27, 2026

- **0.4.259** All apps: start in English unless another audio language is chosen
- **0.4.258** Linux: use lighter video scaling while a laptop runs on battery
- **0.4.257** Linux: stop the rainbow highlight redrawing forever, drop glass blur

## December 26, 2026

- **0.4.256** Linux: stop the window flickering see-through after a video
- **0.4.255** Linux: keep the desktop from showing through while the player opens and closes
- **0.4.254** Linux: fix a randomly black picture
- **0.4.253** Linux: video engine starts in every language, and controls show over the video
- **0.4.252** Android TV: Down goes into the page's list, only Left opens the side menu
- **0.4.251** Android TV: Down goes into the page's list, only Left opens the side menu
- **0.4.250** Android TV: opening a page moves the remote onto it
- **0.4.249** TV look: a real 1080p TV screen
- **0.4.248** Android: resume from the right spot after watching, clearer remote highlight on TVs
- **0.4.247** TV look: keep the pictures on a branch
- **0.4.246** TV layout: fixes from the look test
- **0.4.245** Android TV: keep clear of the screen's edges, fit more on screen, and text boxes no longer trap the remote
- **0.4.244** Android: support 32-bit TVs (armeabi-v7a), so Huefin installs on Hisense and other 32-bit Android TVs
- **0.4.243** iPhone, iPad, Apple TV: Quality choice inside the player
- **0.4.242** Windows/Linux: Quality menu in the player and "Send a playback report"
- **0.4.241** LG: Quality, Speed and "Send a playback report" in the player menu
- **0.4.240** Android: Quality choice and "Send a playback report" in the player menu
- **0.4.239** Roku: Options now has Quality, Stream info and Send a playback report
- **0.4.238** Android: plays your language when a file's first sound track is a dub and the server converts

## December 25, 2026

- **0.4.237** Roku: plays the right language when a file's first sound track is a dub, and Sound lists every track when the server converts

## December 23, 2026

- **0.4.236** iPhone, iPad: subtitles in Picture in Picture after swiping home, with the Huefin Engine
- **0.4.235** iPhone, iPad: subtitle and chapter menus keep their place while you scroll; PiP finds the right subtitle more often
- **0.4.234** iPhone, iPad: subtitles stay on in Picture in Picture with the Huefin Engine too
- **0.4.233** Apple TV: season chips in the player's Episodes list build on tvOS (no system background colour there)
- **0.4.232** Roku: player Episodes list covers the whole show (season switcher, left / right) and chapters (timeline marks + Options → Chapters)
- **0.4.231** LG: player shows the whole show (season switcher in Episodes) and chapters (time bar ticks, names, Chapters menu)
- **0.4.230** Windows/Linux: whole-show season switcher and chapters list in the player
- **0.4.229** Android: the player's Episodes list shows the whole show (season tabs, opens on the playing episode) and a Chapters list jumps to any chapter (phone and TV remote)
- **0.4.228** iPhone, iPad, Apple TV: the player shows the whole show (every season's episodes) and chapter markers in both players
- **0.4.227** iPhone, iPad: subtitles stay on in Picture in Picture (Apple's player)

## December 22, 2026

- **0.4.226** Apps learn the outside address; posters retry; low quality when the speed test fails; HDR test on a real Jellyfin
- **0.4.225** Keep HDR10/HLG when the server lightens a movie (Huefin plugin + iPhone, iPad, Apple TV)

## December 20, 2026

- **0.4.224** iPhone, iPad, Apple TV: closing a live channel while it's still opening no longer leaves it running on the server (the close request was being cancelled along with the player)

## December 19, 2026

- **0.4.223** Roku: the remote can't get stuck after going back — the page underneath takes over before the old one closes, buttons keep the highlight when they change, and a safety net gives the remote back (and reports it)

## December 18, 2026

- **0.4.222** docs: next-build list — engine tests and Intel build Macs [skip ci]
- **0.4.221** iPhone, iPad, Apple TV: Automatic quality goes as low as 0.7 Mbps (was 1.5), so video can start on very slow connections
- **0.4.220** Apple TV licences: trademark notice as the section footer
- **0.4.219** cargo fmt; next-build list updated
- **0.4.218** Trademark notice for Dolby and DTS on every app's licences page (no Dolby logos are used; formats are named only to describe files)
- **0.4.217** Resume points: LG, Roku and Apple TV pages wait for the player's stop report before refreshing, so Resume never starts from an older spot
- **0.4.216** Shorter, plainer settings text on Android, Apple TV, Windows/Linux and LG; README says Huefin
- **0.4.215** Library filters: age rating, stars and decade on iPhone/iPad, Apple TV (plus Unwatched/Favorites/In progress), Android and Windows/Linux
- **0.4.214** Music search on every app: artists, albums and songs inside Music, as you type (iPhone, Apple TV, Android, Windows/Linux)
- **0.4.213** Music: songs you add (Add to Queue / Play Next) play before the rest of the album or playlist, and stay first when shuffling — iPhone, Apple TV, Android, Windows/Linux
- **0.4.212** Apple TV: after watching on into later episodes, the episode page comes back on the last one played (Back no longer lands on an earlier episode); ⏮/⏭ never get the first highlight
- **0.4.211** Apple TV: own Previous/Next episode buttons in the Huefin Engine control row; Apple's player shows them on screen while paused and keeps them first in the bar (extras in More). Windows/Linux: 'Are you still watching?' only after 3 autoplayed episodes and 2 hours without input

## December 17, 2026

- **0.4.210** Next-build list: re-export signing .p12 for macOS 26 runners [skip ci]
- **0.4.209** Windows/Linux music anywhere: quality (Automatic = original at home, 256 kbps away), load-ahead + smart cache, mpv buffers/reconnects, rescues failed or stalled songs; Settings card + Now Playing note. Next-build list: owner's new items
- **0.4.208** Android music anywhere: Wi‑Fi/mobile data quality, load-ahead + smart music cache swapped in as songs save, rides out signal drops
- **0.4.207** iPhone music anywhere: Wi‑Fi/cellular quality (Lossless/256/128/64/Automatic), load-ahead + smart music cache, rides out signal drops (saved copy, lighter stream, other address, next saved song, resume same spot)
- **0.4.206** Huefin DJ plugin: list users in a way that works on every Jellyfin 10.11 release
- **0.4.205** Huefin DJ plugin: nobody signs in to Seerr — use Jellyfin Enhanced's Seerr address/key when ours is empty, add every Jellyfin user to Seerr at start-up, every 6 h and whenever someone signs in; publish only from main

## December 16, 2026

- **0.4.204** docs: next-build list — Windows 'still watching' should only follow idle autoplay [skip ci]

## December 15, 2026

- **0.4.203** Windows/Linux: autoplay the next episode again — mpv's keep-open never sends END_FILE at the end, so also act on eof-reached (once per file)
- **0.4.202** docs: next-build list — Apple TV previous/next episode buttons [skip ci]
- **0.4.201** TestFlight signing: don't fail when Apple refuses to delete last build's profile; use a fresh profile name instead [skip ci]
- **0.4.200** iPhone: bring back the paused info (simpler upright layout, no GeometryReader); dock glow steps aside on Search, where iOS reshapes the dock
- **0.4.199** iPhone: dock stays visible while scrolling and its glow now traces the real dock (tabs pill + Search circle); player controls and paused info lay out properly upright; shade behind the clock on Home; shorter settings descriptions
- **0.4.198** TestFlight: choose which kind of GitHub Mac to run on (intel, macos-15, macos-26) so we can try whichever is free
- **0.4.197** TestFlight via Codemagic: codemagic.yaml + scripts/testflight.sh (same steps as the GitHub workflow), for when GitHub has no Macs
- **0.4.196** Windows/Linux Admin: full rebuild in the current look — live refresh, storage, sessions with transcode reasons, libraries (scan/replace/fix a title), user editor (permissions, parental limits, libraries, password, add/remove), grouped tasks, activity, log viewer, app feedback, Quick Connect, plugins, devices, Jellyfin dashboard link
- **0.4.195** Admin core (Windows/Linux): Quick Connect, add/remove users, passwords, parental ratings, plugin on/off, app feedback, paged activity, server settings
- **0.4.194** iPhone: fix the download button's caption type (DownloadState) so the new look builds
- **0.4.193** chore(ios): default Solar Eclipse placement to Bottom Tab Bar
- **0.4.192** feat(ios): refine Library tabs (Movies/Shows/Books), brand sort & tab bar Solar Eclipse halo
- **0.4.191** feat(ios): adopt native SwiftUI Cinema dark & Liquid Glass UI
- **0.4.190** Lyrics: leave out lines that are only a web address (an uploader's ad stored in the music file), in every app
- **0.4.189** iPhone/iPad live TV: reopen the channel when the server has closed it (it stayed frozen after locking the phone or losing the connection)

## December 14, 2026

- **0.4.188** Windows/Linux music: Now Playing screen with full screen, a manageable queue, Music Home, and Play next / Add to queue everywhere
- **0.4.187** Music engine (Windows/Linux): queue management (jump, remove, reorder, play next, add to queue, clear) and the DJ speaks with the server's Huefin DJ voice
- **0.4.186** Builds started on a branch only check that the app builds; only main publishes downloads
- **0.4.185** iPhone, iPad, Apple TV: previous/next episode, the season's episodes and paused info in every player
- **0.4.184** Android: previous/next episode buttons, the season's episodes and paused info in the player
- **0.4.183** Player: previous/next episode, the season's episodes and paused info on Windows/Linux, LG and Roku
- **0.4.182** Apple TV album and playlist pages: pressing left from any song reaches Play, Shuffle and Radio
- **0.4.181** Apple builds: also try GitHub's macOS 26 Macs (macOS 15 machines have had no capacity all day)
- **0.4.94** Faster posters on iPhone/iPad/Apple TV, HDR video on Linux Wayland, remove the old Kotlin desktop app
- **0.4.93** Windows app: a seek bar on Music's Now Playing (and tap a lyric to jump to it), dragging the sidebar edge no longer selects page text, Ctrl+K / Ctrl+F open search
- **0.4.82** ci(desktop): use recursive glob for Windows mpv license resources
- **0.4.81** fix(desktop): prevent window-state plugin from restoring native Windows title bar
- **0.4.80** feat(desktop): v0.4.63 frameless chrome, HDR/libplacebo renderer, glass dropdowns, live TV auto-scaling, and player upgrades
- **0.4.79** fix(windows): resolve custom protocol image URLs and DirectComposition video presentation

## December 13, 2026

- **0.4.92** MSIX: the icon path parameter no longer clashes with the icon image (PowerShell names ignore case)
- **0.4.91** New Windows app: Microsoft Store package (Huefin.msix, same Store identity) published with each build; Windows/Linux versions count from 0.5 so they're newer than the old app in the Store
- **0.4.90** Make the new app the main Windows build: main publishes it to windows-latest; the old Kotlin app builds only by hand; iOS builds skip desktop-only changes
- **0.4.89** New Windows app: Edit Metadata opens a real editor on the title's page — Details, Identify, and Images with posters, backdrops and logos to pick from the online databases; drag the window by hand while a video plays
- **0.4.88** New Windows app: drag the picture to move the window while playing, Original quality has no bitrate cap (remuxes play as-is), Server Dashboard analytics read the Playback Reporting results correctly
- **0.4.87** New Windows app: Music gets Albums and Artists (open one to see and play its songs), Songs comes from your music library
- **0.4.86** New Windows app: Up Next card only in the last 20 seconds, and only a real end of an episode (or song) moves on — loading the next file no longer skipped straight through a show
- **0.4.85** New Windows app: Movies and TV Shows open your real libraries (they used the preview's stand-in ids), Music loads each part on its own
- **0.4.84** Format
- **0.4.83** New Windows app: aspect-ratio lock on by default and remembered, previous/next episode buttons, request approvals in the Server Dashboard with new-request notifications
- **0.4.78** fix(desktop): defer HuefinCore background listener spawn until Tokio runtime is active
- **0.4.77** fix(windows): resolve x86_64-pc-windows-msvc build & clippy issues
- **0.4.76** feat(desktop): rebuild Huefin Desktop in Rust + Tauri v2 + React 19

## December 11, 2026

- **0.4.75** Android: stop Dolby Vision Profile 5 showing purple and green

## December 10, 2026

- **0.4.74** Add the Linux build workflow [skip ci]

## December 9, 2026

- **0.4.73** Apple TV (Apple's player): a live channel left while it is still tuning is now let go on the server instead of staying tuned for hours [skip ci]

## December 8, 2026

- **0.4.72** Windows: Watch Together says "Paused by Watch Together — press Play to start everyone" while the group holds the video, closing the player leaves the group, and a group-held pause is no longer sent as a problem report

## December 6, 2026

- **0.4.71** iPhone, iPad, Apple TV: Live TV keeps to the quality limit (a slower connection gets a lighter channel instead of one that never starts), and a channel left mid-tune is closed on the server
- **0.4.70** Privacy policy (for the Microsoft Store and app stores)

## December 4, 2026

- **0.4.69** LG TVs: the player's controls hide on their own after 5 seconds without pressing a button or moving the pointer, even when paused
- **0.4.68** Roku: the player's controls hide on their own after 5 seconds without pressing a button, even when paused
- **0.4.67** iPhone, iPad, Apple TV: the player's controls hide on their own after 5 seconds without touching the screen or remote, even when paused
- **0.4.66** Android, Windows: the player's controls hide on their own after 5 seconds without input, even when paused (Windows hides the mouse pointer too)
- **0.4.65** Apple TV: stop bundling an unused font (Bricolage Grotesque)
- **0.4.64** Android: night mode works in the Huefin Engine (the two audio filters it needs are now built in; still LGPL)
- **0.4.63** Windows: the Open-source licences list is complete (every part of the app and of the Huefin Engine, with its licence text), and the engine's source download now also has the text-translation library's source
- **0.4.62** Windows: the Open-source licences screen lists every part of the app with its licence, and Play after the last song starts it again
- **0.4.61** Android: the open-source licences list now names every library in the app with its exact version
- **0.4.60** Android: trim the FFmpeg audio decoder's build-time extras
- **0.4.59** Android: Settings → About → Open-source licences lists every open-source part with its licence and where to get its source
- **0.4.58** Windows: Settings → About → Open-source licences (list still being filled in), the engine's libraries ship with their licence texts and source code, and music finds the engine's files reliably
- **0.4.57** Android: fix a path in the engine build so it can check its own result
- **0.4.56** Windows: the Huefin Engine (video and music player) is now built from source by the Windows build itself, without any GPL parts, and its exact source code is attached next to each download
- **0.4.55** Windows: music and the DJ voice now play through the Huefin Engine instead of VLC (songs follow each other without a gap), and the engine comes from a licence-friendly (LGPL) build so the app can stay closed source
- **0.4.54** Android: rebuild the Huefin Engine and the FFmpeg audio decoder without GPL parts, so the app can be sold as closed software
- **0.4.53** LG TVs: Settings → Open-source licences shows Huefin's copyright and the licences of the open-source parts it uses
- **0.4.52** Roku: Settings → Open-source licences shows Huefin's copyright and the licence of its font
- **0.4.51** iPhone, iPad, Apple TV: Settings → Open-source licences lists the open-source parts Huefin uses, with their licences and where to get their source
- **0.4.50** All apps: Huefin's code is now marked "All rights reserved" (LICENSE), with a list of the open-source parts each app uses and their licences (THIRD-PARTY-NOTICES.md)
- **0.4.49** Android: temporary check of which licences the app's playback libraries use (second look)
- **0.4.48** Android: temporary check of which licences the app's playback libraries use
- **0.4.47** Android, Windows: admins can edit a title's details and IDs, fix a wrong match (Identify) and pick new posters and backdrops
- **0.4.46** iPhone, iPad: admins can edit a title's details and IDs, fix a wrong match (Identify) and pick new posters and backdrops
- **0.4.45** Roku: Live TV asks the server for at most 10 Mbps (was up to 20 Mbps or more), easier on the Roku and on the home upload for viewers away from home
- **0.4.44** Apple TV: leaving the player lets go of the stream before telling the server to stop, so a live channel's conversion isn't started again and the channel is released straight away

## December 3, 2026

- **0.4.43** Windows: rows that scroll sideways (Home shelves, studios, seasons, music, Rewind) show ‹ › buttons when the mouse is over them, and Shift + mouse wheel scrolls them too
- **0.4.42** Android, Windows: music plays lossless: FLAC and WAV untouched (Windows also ALAC, AIFF, APE, WavPack and DSD), anything else converted to FLAC instead of compressed AAC; the 320 kbps cap that forced every lossless track to be converted is gone
- **0.4.41** All apps: every studio and network tile has a picture (the studio's own card or logo from the server, else a backdrop from its best-rated title), and libraries without their own picture, like Music and Books, show covers from inside them
- **0.4.40** Roku: fixes the three errors from Roku's package check: voice and search can open a title while Huefin is running, the manifest declares rsg_version 1.3, and Huefin sends Roku's launch and sign-in timing signals; drops deprecated calls
- **0.4.39** Apple TV: Settings' Audio language, Subtitles and Subtitle language are now drop-down menus instead of a squished row of choices
- **0.4.38** iPhone, iPad: turning the screen while the backup player (mpv) plays restarts it at the new size from the same moment, so the picture no longer stays portrait-sized in a corner
- **0.4.37** Apple TV: changing channel stops the old channel first (its playlist stopped being fetched and its server stream is closed before the new one tunes)
- **0.4.36** CI: Roku build file readable again (a step name needed quotes)
- **0.4.35** iPhone, Apple TV: playback reports from Apple's player say why it failed or never started (the item's error and the error underneath, the last error-log entries with HTTP status, domain and comment, and the access log); tokens and keys are removed
- **0.4.34** iPhone, Apple TV: song lyrics on Now Playing (synced lines light up and follow the song, plain text otherwise, hidden when there are none); Apple TV Now Playing shows album, progress with times, and play/pause from the remote
- **0.4.33** LG TVs: README covers the new player options, playlists, music, Watch Together and recordings
- **0.4.32** LG TVs: changing channel stops the old channel completely first (video unloaded, server conversion stopped, live stream closed) before tuning the next; a channel skipped past mid-tune is closed too
- **0.4.31** LG TVs: music now-playing screen (artwork, song, artist, album, progress, ⏮ ▶ ⏭) with lyrics (timed lines follow the song, plain ones scroll with ▲ ▼); a song in an album plays the album on from there
- **0.4.30** LG TVs: Live TV recordings (Recordings and Scheduled on the Live TV tab; record or cancel from the guide: OK on a later programme, the red button on any; record every episode)
- **0.4.29** iPhone, Apple TV: sleep timer in the player menu for Apple TV (Apple's player and the Huefin Engine) and the Huefin Engine on iPhone/iPad (15–90 minutes or end of this episode, like Android)
- **0.4.28** Android: fix the build (player start runs in a coroutine)
- **0.4.27** LG TVs: Watch Together (Jellyfin SyncPlay): start a group from the player, join one from the player or Settings; play, pause and seeking are shared
- **0.4.26** Android, Windows: changing Live TV channel fully stops the old one (player let go before telling the server, old conversion and live stream closed on reconnect, a channel picked while one plays in picture in picture now replaces it)
- **0.4.25** LG TVs: Playlists (row on the Library tab; Play, Shuffle or start from any item; ⏮ ⏭ and CH+/CH− move along it and the next item plays by itself)
- **0.4.24** LG TVs: pictures while scrubbing with ◀ ▶ (the server's trickplay thumbnails), and the timeline follows where you'll land
- **0.4.23** LG TVs: Skip Credits (and Skip Preview / Skip Ad) from the server's media segments; at an episode's credits Up Next shows as before, Skip Credits for films and the last episode
- **0.4.22** Android, Windows: lyrics on Now Playing (synced lines light up and follow the song, tap a line to jump; plain lyrics scroll; hidden when a song has none), blurred album art backdrop and what's next
- **0.4.21** LG TVs: sleep timer in the player options (15, 30, 45, 60, 90 minutes or the end of this episode; carries on to the next episode)
- **0.4.20** Roku: Live TV channel change replaces the player and closes the old channel's stream, so the old channel is no longer requested
- **0.4.19** Roku: music: albums and songs play on a now-playing screen (artwork, song, artist, album, progress, previous / play-pause / next) with lyrics, timed lines following the song
- **0.4.18** Windows: sleep timer in the player (15-90 minutes or end of this episode); Android and Windows: sleep timer on a live channel closes it instead of pausing
- **0.4.17** Roku: playlists (in Library): play in order or shuffled, start from any entry, next and previous in the player's options
- **0.4.16** Roku: trickplay pictures above the timeline while skipping back and ahead
- **0.4.15** Roku: skip intro, recap and credits buttons from the server's media segments, and Up Next when the credits start
- **0.4.14** Roku: sleep timer in the player options (15 to 90 minutes or the end of this episode)
- **0.4.13** Roku: "Are you still watching?" after 3 episodes in a row or 3 hours of Live TV without a key press (Huefin's own player controls, next episode starts by itself)
- **0.4.12** iPhone, Apple TV: "Are you still watching?" after 3 episodes in a row or 3 hours of live TV with no input; stops properly after 60 s without an answer
- **0.4.11** LG TVs: "Are you still watching?" after 3 episodes in a row or 3 hours of Live TV with no remote input (stops after 60 s; the server stops converting and the tuner is released when the player closes)
- **0.4.10** Android, Windows: "Are you still watching?" after 3 episodes in a row or 3 hours of live TV with no input; stops playback if nobody answers in a minute
- **0.4.9** Versions: one number for every app (0.4.9, then +1 per change; 0.5.0 at release)
- `92548d1` Admin: show how much home upload remote viewers are using right now (meter with your upload speed on iPhone/iPad)

## December 2, 2026

- `6649e11` Roku: decode pictures at their on-screen size and load sharper backdrops
- `8b688a0` Roku: ask the server for video and sound this Roku can actually play (1080p and AAC on non-4K models)
- `413a9f1` Roku: send playback errors to the server log; keep the menu and rows inside the TV's safe area
- `d85c79c` Roku: playback over https (trust certificates on the video and send the sign-in, like the official Jellyfin app)
- `e891f96` Roku: Huefin's Sora font, smaller text and cards inside the TV-safe area, styled buttons, channel names no longer show behind logos
- `5c8ea5d` Roku: web addresses use https (an http->https redirect dropped the sign-in details: error 400)
- `625380e` Roku: send the Jellyfin sign-in identity reliably (it wasn't reaching the server, so sign-in failed with 400)

## December 1, 2026

- `e21c778` Privacy policy (for the Roku beta app listing and other stores)
- `a3ed5fb` Roku: avoid reserved names
- `8b7c57c` Roku beta: sign-in (Quick Connect or password), Home, Library, Search, details, playback, Live TV with up/down channels, Requests with the shared sign-in, Settings; CI checks and packages it
- `1921f32` Live TV: up/down change channel while watching (LG: arrows and CH+/CH−; Apple TV: clicks and swipes), with a channel banner
- `d9d7565` Remote control: tell the server only valid command names (it refused the whole list, so no Huefin device showed as controllable); one connection at a time
- `4512256` Audio & subtitle languages: saved on the Jellyfin account so every device follows them; Huefin Engine now applies them; Apple TV and LG settings for them
- `8615e7e` Engine: start and resume without the 5 s wait when Huefin decodes the pictures (4K Dolby Vision on Apple TV)
- `92916e6` LG TVs: Studios & Networks on Home and Library, Live TV guide tab, Requests tab (Seerr, shared sign-in via a bundled webOS service); arrows stay within a row
- `a65c6a0` Home: Studios and Networks rows at the bottom on iPhone/iPad, Apple TV, Android and Windows
- `d09d97a` LG TVs: Up Next waits for the real end without a credits marker (same as the Apple apps); the app shows its build version
- `7a6571f` LG TVs: Huefin for webOS (first build)
- `14559e8` Up Next: without a server credits marker, wait for the real end (stop cutting off the last 20s); label the iPhone engine player
- `38c2758` CI: launch check on the Intel Macs (arm64 queue was full)
- `c9c6346` CI: launch check (opens the iPhone app on a simulator and fails if it closes within 25 s)

## November 30, 2026

- `edea2ac` Android: remove black-bar trimming; every film plays exactly as stored
- `967c7f7` Android: black bars found faster, and remembered per file so the picture fills the screen straight away next time
- `03e146e` Android: black-bar detection keeps looking until it's sure, in both players
- `86d84c1` Apple TV: on Automatic, MKV (including Dolby Vision) plays in the Huefin Engine instead of being repackaged by the server
- `aafca10` Android: Android's own player also cuts black bars that are part of the picture
- `cc60242` Apple TV / iPhone: keep the screen saver and auto-lock away while the Huefin Engine plays
- `a991f4c` Android: Huefin Engine cuts black bars that are part of the picture, so wide films fill the screen
- `ef5009e` Android: Stream info shows how the picture is drawn (build, window, view and video sizes, decoder, dropped frames)
- `c822b78` Android: Huefin Engine sends dual-layer Dolby Vision (UHD Blu-ray) to the phone's HDR decoder
- `ecc79b6` Android: Huefin Engine fills the screen properly and plays smoother
- `f337c68` Android: subtitles inside the video are fetched when turned on, not before starting (the server reads the whole file to pull one out; with many tracks on a 4K remux the player buffered forever)
- `d39961f` Fonts actually in the apps: the Sora files were being skipped by an old ignore rule (Android crashed drawing its first text; iPhone and Apple TV fell back to the system font). Android loads Sora as font resources; Android also built for x86_64 (emulators and VMs on a PC)
- `2e7392a` Requests: connect/share as soon as you're signed in (not only in Search); show how sharing with other devices went
- `75479d3` Requests (Seerr): sign in once on any device; the address and sign-in are kept with your Jellyfin account so every other device (Apple TV with Quick Connect too) connects without asking; also finds Seerr on the Jellyfin machine's port 5055
- `f701cee` Windows, Android: new logo (white h, spectrum glow), glowing huefin wordmark, accent colour (default sky) for progress bars, switches and sliders, section colours switch in Settings
- `fe2a42f` iPhone, iPad, Apple TV: new logo (white h, full-spectrum glow) for icons, Top Shelf and sign-in; huefin wordmark glows instead of the stripe; accent colour (default sky) for progress bars, the playhead, sliders and switches, with section colours on tabs as a switch
- `64fd835` iPhone: Send a playback report in Apple's player too; video keeps playing when the little window goes back into the app (both players)
- `fc00800` Version 0.4 on every app; the engine's problem reports say why it couldn't open a file
- `a78a79a` Away from home: when the original is too big for the connection (or the server's limit for remote users), play the server's lighter stream instead of the engine; backup player follows rotation
- `98959fa` iPhone, iPad, Apple TV: Sora for every piece of text (following text-size settings), glowing pill buttons; Apple TV buttons light up in their hue when focused
- `3457ce1` Android: Huefin, glowing (true black, Sora everywhere, glowing pill buttons, Live TV sun and Search amber), h icon; look picker removed
- `0d74128` Appearance: always the glowing dark look
- `c659e20` iPhone/Apple TV: server never copies MP3 sound into Apple's stream ("Cannot Open"); no automatic PiP/background reports (notes kept for reports people send)
- `b00d4d9` iPhone engine PiP: one controller per video (a second one on the same picture floated black and closed the real one when leaving the app)
- `1562c01` iPhone engine: picture pinned to the screen with constraints so it follows rotation (also after Picture in Picture)
- `2f6eda9` iPhone engine PiP: back-to-full-screen handler, PiP buttons kept in step, every PiP event noted for reports
- `c0cad95` iPhone engine: Send a playback report in the player menu; automatic report 10 s after going to the background (doesn't rely on PiP's own callbacks)
- `57428a6` iPhone, iPad, Apple TV: Huefin, glowing (true black, Sora type, Cloud play buttons, Live TV sun and Search amber), h app icon and Top Shelf; look picker removed
- `8fa1258` Windows: Huefin, glowing (true black, Sora, glowing pill buttons, section hues as light), Apple TV layout (floating section tabs on top, full-height edge-to-edge hero, TV margins and row spacing), new h icon
- `af327bd` Windows player: the see-through controls window had a solid background that hid the video

## November 29, 2026

- `5218826` iPhone PiP: record the picture side's state while floating and send a report automatically after 10 s
- `d1e51c7` iPhone PiP: restart the picture when it's interrupted while floating instead of waiting (or falling back to mpv); keep a PiP controller's core alive; PiP notes in reports
- `c904e1f` iPhone engine PiP: hand the picture to Apple's decoder while floating (Huefin Sharp's GPU work stops in the background, which left the window black)
- `fb7c3c2` iPhone engine: picture follows the screen when turning sideways
- `88c9537` Engine: don't start or keep the clock running until the decoded pictures are ready (fixes fast-forward burst after starting/seeking)
- `14019c3` Apple TV engine: compact Apple-style play bar, preview pictures and smooth speed-based scrubbing
- `7a2a646` Dolby Vision decode-ahead (mode C) on by default for testing
- `b959240` Engine: hand frames to Apple's decoder without estimated decode timestamps (MKV has none; off estimates can show neighbouring frames out of order); report says whether the Dolby Vision decode-ahead experiment ran
- `0f21dca` Apple player report: describe the requested display mode
- `a807a71` Apple TV Apple player: 'Send a playback report' with the TV refresh rate actually in use, the frame rate asked of the TV, dropped frames
- `971ea8b` Dolby Vision experiment: accept Dolby Vision video ('dvh1'/'dvhe') for decode-ahead
- `9609d36` Dolby Vision experiment: decode ahead (mode C) for Dolby Vision too, with per-frame HDR/Dolby Vision display data kept attached to decoded pictures; report lists what the first decoded frame carried
- `408b268` Apple TV engine: picture timing C (decoded ahead by Huefin) is now the standard for non-Dolby Vision video; shorter run of decoded 4K frames for memory
- `5009feb` Remote: hide leftover duplicate sessions (same device already controllable, or inactive 10+ min) and show which app each entry is
- `2e5ef16` Engine: start the clock once Apple's sound renderer is ready (no quarter-second still picture right after starting)
- `19f1974` Engine: use displayedPixelBuffer()
- `2f28096` Engine diagnostics: count held frames actually on screen (display layer's displayed picture per refresh), and a test switch for picture timing (A follows the sound's clock, B own centred clock, C decoded ahead by Huefin)
- `98c5b76` Apple TV engine: hide the overlay layer completely when there's nothing to show, so the video is alone on screen and can go straight to the TV (no per-frame compositing of the 4K picture), like Apple's player
- `abbd4ed` Apple TV engine: undo per-refresh pacing (it made things worse); instead the picture runs on its own clock slaved to the sound's, with a picture-only offset re-centred (at most half a frame, only when needed) to keep frames half-way between refreshes
- `7d4dc71` Apple TV engine: pace frames on every screen refresh (FramePacer). The display layer runs on its own clock, set once per refresh on a dedicated thread to the middle of the frame that belongs there; steps a whole number of frames per refresh, follows the sound's clock, re-syncs only past half a frame. Fixes the hitch every few seconds seen with on-time frames and a perfect clock.
- `af7525b` Engine: log each clock hold-back with the sound side's state, and the synchronizer's own rate changes
- `3d3bc98` Apple TV Settings: Player choice (Automatic / Huefin Engine always / Apple's player only)
- `965235c` Engine measurements: clock hiccups (clock moving slower than real time = picture holds with every frame on time), clock jumps, sound/video feeders running dry, screen refresh period and missed refreshes; logged every 30 s in playback reports
- `e6836b5` Apple TV smoothness: on Automatic, play MKV and other files in Apple's player via a server repackage whenever the picture can pass through untouched (Apple's player is smooth on this TV; the engine's frames, though on time, were shown unevenly); the Huefin Engine only when the picture itself would be re-encoded. Title page says what will happen.
- `9717441` Engine: line frames up with the screen by nudging the start position (at most half a frame) instead of scheduling a future start instant
- `ae5ffb7` Engine: give the synchronizer its start instant via the host clock (now + wait); soak test reports late frames instead of failing on the software-decoding CI simulator
- `87d5240` Engine: report where refreshes fall between frames (refresh phase) every 30 s and in playback reports
- `d5f5d38` Engine smoothness: start/resume the clock lined up with the screen's refreshes so each frame lands half-way between two refreshes (frames were all on time but some missed their refresh by a hair: a held frame every few seconds)
- `19896a8` PiP crash: don't free the controller inside iOS's 'Picture in Picture stopped' callback (closing the little window) or when a new video replaces it; hand it to PiPGraveyard
- `192812c` Smoothness: frame statistics in the engine (frames late = dropped, stalls), checked every 30 s and sent with problem reports; 'Send a playback report' in the Apple TV player (Speed & report); TV refresh/Match Content in reports; soak test fails if frames arrive late
- `e38a7ec` Huefin Sharp: never above 720p (1080p enlarging removed)
- `0570c55` Huefin Sharp: 1080p-on-4K back to an opt-in beta (it made 1080p HEVC stutter on Apple TV); keep a real cushion of finished pictures (measured from what's been handed to the screen, not the compressed queue)
- `7e90a4d` Smooth motion: ProMotion iPhones/iPads refresh at a whole multiple of the video's frame rate (120 Hz for 24 fps) instead of 60 Hz; Apple TV shows a one-time tip when Match Frame Rate is off for 24/25 fps video; problem reports note the display setup
- `5b53911` Huefin Sharp: compile the GPU programs once at launch instead of for every video (shorter wait for the first picture)
- `0861f2f` Huefin Sharp for 1080p on 4K screens (12,766 of the library's items), with 10-bit frames kept 10-bit for HEVC so gradients don't band; shorter queue for 4K frames; Apple TV switch; tests for 1080p->4K and 10-bit
- `b010cd0` Engine: rebuild the sound only when the speakers really change (switching to a Dolby track sent the same notice and restarted playback)
- `3401474` Remote: Apple TV connects its live link first, reconnects on wake and every 30 s; remote commands reach the Huefin Engine too; Remote screen lists all your devices and says why one can't be controlled
- `ce8cbd1` Apple TV: show Apple's player over the screen (not replacing it) and don't treat being covered as leaving; fixes live channels opening and closing at once
- `a3a3dcf` Huefin Sharp: sharpen detail at the video's own size before enlarging (stronger for big enlargements like 416x320 on 4K), lighter after; Apple TV engine now shows picture details (incl. Huefin Sharp) with the controls
- `1526a98` Apple TV Live TV: stop polling the live playlist (each request started and killed a server transcode), and only put Apple's player on screen once the video is ready, so a channel can't end up playing sound with no picture and nothing on screen; problem report notes sound-without-picture
- `6af0cb3` Engine tests: real start time judged by the soak test (under 6 s); the decoder check only catches hangs
- `c260aa3` Engine: count a reconnect as recovered only when new data arrives (fixes cut-short files never ending and a dead server retrying forever)
- `52443ae` Engine: correct name for the audio output-change notice
- `e963ddf` Engine dependability: restart Apple's decoder at the current moment when it chokes or loses its place mid-play (hand over to mpv after three in a minute) instead of freezing the picture
- `6d1add2` Engine dependability: rebuild the sound when the system flushes it or the output changes (AirPods, receivers switching modes, HDMI), pause for calls/Siri and resume after, recover from media-services resets
- `e98401c` Engine: damaged data at a file's cut, or a local file, also counts as the real end
- `5203ddf` Engine dependability: a dropped connection mid-movie no longer ends it early (or marks it watched / jumps to the next episode); Huefin reconnects for up to 45 s and carries on from the exact frame, notes it in the problem report, and files that really end early still end; soak test for a cut-short file
- `018eb67` Dependability: keep retired Picture in Picture controllers alive until iOS is done with them (the AVKit/Pegasus crash in builds 73, 107, 118), engine PiP included; new engine soak test plays clips like a person (start, pause, seek, audio switch, finish)
- `836bfe8` Engine tests: time to first picture no longer counts the test's own audio check
- `ed4e8f3` Engine: pass the file's pixel shape (anamorphic DVDs) to Apple's decoder; Huefin Sharp now sizes 720x480 16:9 correctly
- `19b2685` Huefin Sharp test: check at 1080p with the busy-device switch off (CI's GPU is emulated)
- `1d4e75a` Huefin Sharp: read the screen size on the main thread
- `9d94bc2` CI: package fetch retries for the engine tests too
- `3e72c82` Huefin Sharp: GPU upscaling for SD and 720p in the Huefin Engine (Lanczos with anti-ringing + contrast-adaptive sharpening on brightness, smooth colour, anamorphic DVDs reshaped), sharper mpv scaler, Settings switch, engine test
- `962cd94` Huefin Rewind on Apple TV (Settings → Huefin Rewind)
- `eda9d8d` Engine tests: allow 8 s to first picture on the Intel CI Mac (software 4K HEVC decode)
- `b4932a7` CI: name the scheme when fetching packages
- `2206aee` Huefin Rewind on Windows
- `ed4f2dd` CI: fetch Swift packages with retries and a clean cache (fixes the 'already exists in file system' failures)
- `a095c5f` Watch Together reactions (iPhone, iPad, Apple TV) floated over the video; messages now show during playback too
- `b8b4592` Welcome tour after the first sign-in on iPhone and iPad
- `57e384f` iPhone as Apple TV remote: Play on… hands a title to your Apple TV, a Remote screen with play/pause/skip/stop, and a keyboard that types into the TV's search
- `4fecb05` Huefin Rewind on Android
- `fd4171b` Apple TV Live TV: wait for the channel's stream to be ready, reconnect cleanly, and don't quit when tvOS closes its player after a stream error
- `a0cf678` Huefin Rewind on iPhone and iPad: a recap of your year — titles, hours, top shows, movies, genres, month by month
- `cc521cd` Downloads: choose a size (Original, High 1080p, Medium 720p, Small); the server makes a smaller copy for the phone when the file is bigger
- `c519fc9` Engine tests: fetch dovi_tool through the GitHub CLI so the Dolby Vision clips get made; fix the open-GOP clip
- `29de969` Problem reports on Android and Windows too, with a Settings toggle
- `3898fc5` Problem reports (iPhone, iPad, Apple TV): when playback errors, never starts or keeps stalling, a short diary of what happened goes to your own Jellyfin server's logs (keys stripped); Settings toggle
- `6f6f1a2` Engine tests: torture pack — Dolby Vision 8.1 and 5, 11 audio + 39 subtitle MP4, fragmented / moov-at-end / edit-list MP4s, 1080p60 and 4K60, open-GOP B8 HEVC, 7.1 TrueHD and PCM, ASS with attached fonts
- `f2a4e3e` Apple TV: Instant Play — opening a movie or episode page pre-opens the file when the Huefin Engine will play it, so Play starts right away
- `4f0e451` Huefin Engine: steady frame timing for MKV/WebM (millisecond-rounded frame times put back on the film's exact frame grid, so 24 fps films don't stutter on a 23.976 Hz TV); frame-rate fallback so the TV always switches to the film's rate; ask for every output channel so 5.1/7.1 reaches the receiver as surround
- `d2d5bd3` Apple TV trace: also send it when playback never got going, however long it took
- `c16c314` Apple TV: when playback closes within 20 seconds, send a short trace to the server's client logs (to find why live channels back out)

## November 28, 2026

- `bc3b2d2` Settings: show what the install was given (bundle ID, default keychain group, profile groups) to sort out the widget
- `30fa0c0` Apple TV Top Shelf: refresh it whenever Continue Watching changes, share the list through the keychain when there's no shared folder, and show the Top Shelf status in Settings
- `8ff8d0e` Apple TV: home and detail artwork runs to the top of the screen, behind the tabs
- `2516e42` Apple TV engine: swipe on the remote to drag the playhead along the progress bar; click to jump, Back to cancel
- `218f880` iPhone: ask for a shared keychain item in the app's entitlements so Sideloadly grants it under your team code (lets the widget work without an app group)
- `c81e91d` iPhone widget: when the install gives no shared folder, share Continue Watching through the keychain instead and let the widget load the pictures from the server; Settings says which route works
- `bab4b07` Android: restore the heading font setup dropped in the last change
- `8e46822` Huefin look, refined: fine ink lines and soft shadows on cards, posters and tiles; only a small crisp offset left on buttons (all four apps)
- `e0f9730` Android and Windows: the Huefin look (paper, ink outlines, sticker cards and buttons; Bricolage headings on Android) by default, Night in Settings → Appearance; the video player stays dark
- `9820d7e` Apple TV: the Huefin look (paper, ink outlines, sticker buttons, Bricolage headings) by default, Night in Settings → Appearance; players and Now Playing stay dark
- `4bc4316` iPhone/iPad: bring back the Huefin look (paper, ink outlines, sticker buttons and cards, Bricolage Grotesque headings) as the default, with Night (the dark look) in Settings → Appearance; video always plays on black
- `4f417c2` iPhone widget: new app group name (Apple can refuse the old one; Sideloadly then drops it silently) and a clearer Settings status
- `4a93279` Huefin Engine: gather decoded sound into ~20 ms blocks before handing it to the speakers (Dolby TrueHD comes in 1,200 tiny pieces a second, some without a time, and played silent)

## November 27, 2026

- `21a216b` Apple TV Huefin Engine: catch Menu/Back with a gesture so open Subtitles/Audio panels close first instead of leaving playback
- `fa9787b` Apple TV: show Apple's player the standard way so Menu/Back closes Subtitles, Audio and other open panels first instead of leaving the movie
- `362cc1b` Huefin Engine: seamless sound for MKV files (AAC, Opus, DTS, FLAC…): place each decoded audio frame right after the previous one instead of on the container's millisecond-rounded time, which left tiny gaps and overlaps heard as crackling
- `1c9a529` Settings shows whether the Home Screen widget can see the app's Continue Watching list
- `5e8b10a` Apple TV sideloading: new app group name (Apple refused the old one), find the group the sideloading tool actually grants, and publish HuefinTV-Basic.ipa (no app group, no Top Shelf) as a always-installs backup
- `dd6c323` Profiles with PINs and kids' limits: optional 4-digit PIN per profile (asked when switching to it, removing it, and at launch if the last profile was locked); lock and 'Kids · up to PG' badges from each user's Jellyfin parental limit; set/remove in Settings (iPhone, Apple TV, Android, Windows)
- `392e579` Remember audio and subtitle choices per show: pick them once and every other episode of that show starts the same way (iPhone and Apple TV, both players; Android; Windows)
- `fb2ca3c` Up Next in the Huefin Engine (iPhone and Apple TV): when the credits start, a card shows the next episode with a 10-second countdown; Play Now / Watch Credits (Apple TV: click / Menu); honours auto-skip credits
- `92c54e7` Smart downloads also refresh after watching an episode in the Huefin Engine
- `83a2e56` iPhone Continue Watching widget (small/medium/large) and Apple TV Top Shelf (Continue Watching, click to play); app shares the list through an app group; huefin://play/<id> links; ad-hoc signature declares the group for sideloading tools
- `f6eddb8` Easy sign-in: find Jellyfin servers on the home network (iPhone/Apple TV: quick address scan; Android/Windows: Jellyfin's UDP discovery) and tap to pick; one server is filled in automatically
- `ba99134` AirPlay from the Huefin Engine: AirPlay button in the engine player; picking a TV hands the video to Apple's player at the same moment
- `0d63c1c` Subtitle appearance: size, color, background (outline / dark box / none) and position for Huefin-drawn subtitles (iOS with live preview, Apple TV) and mpv text subtitles (Android, Windows)
- `a4b972e` Engine tests: night mode + audio sync must produce stereo sound shifted by the delay on every clip's audio
- `af8cb49` Android & Windows: audio sync (per title) and night mode in the Huefin Engine (mpv)
- `b37daa0` Huefin Engine: audio sync (per title) and night mode (stereo mix with full-level dialogue + smooth compressor and ceiling) in the native core and mpv; iPhone/iPad audio menu and Apple TV audio pop-up
- `0343d4b` Drawn subtitles: allow the slow first extraction from big files (240 s) and show the file's own subtitle in the same language until Huefin's copy arrives
- `e811180` Movies with several versions start with the best one the connection can carry (highest resolution, HDR, directly playable) instead of the server's first
- `85e1428` Apple TV (Apple's player): Huefin draws text subtitles in sync over the picture, Subtitles and Subtitle timing menus in the top bar, original file keeps playing
- `e3c1ce7` Apple's player: Huefin draws text subtitles itself, timed to the picture (fixes drift from the server's HLS subtitle stream, keeps the original file playing instead of forcing a server stream, instant subtitle switching, styled ASS via libass), plus subtitle timing controls
- `27f76cc` Instant Play on Android and Windows: Play reuses the item page's playback answer (no extra round trip before the player starts)
- `6ef8762` Windows: subtitle timing controls in the subtitles menu plus G/H keys (mpv sub-delay, remembered per title)
- `d79c045` Android: subtitle timing controls (Huefin Engine/mpv sub-delay, remembered per title; hint on the Android player)
- `2936b12` Apple TV engine: Subtitle timing button (−0.5/−0.1/reset/+0.1/+0.5 s, stays open while you nudge)
- `c76579d` Huefin Engine: styled ASS/SSA subtitles drawn by libass (embedded fonts, colours, positions, signs, karaoke); subtitle timing controls (remembered per title); subtitles line up with non-16:9 video
- `7668ac3` Apple TV build: include the shared trickplay file
- `2d8ee5c` Windows: scrubbing preview pictures from the server's trickplay images
- `a8d4981` Android & Windows: shorter header probe and 1 s resume-after-stall cushion in mpv for faster starts
- `4d26ff4` Windows: automatic quality from a speed test to the server; mpv reads up to 60 s / 500 MiB ahead
- `df2e1d2` Android: automatic quality from a speed test to the server (app open, network changes, every 10 min); mpv reads up to 60 s ahead with a memory-scaled cache
- `2aa2c2e` Huefin Engine: read up to 60 s ahead (memory-scaled 150-500 MB cap instead of 15 s / 200 MB); quicker recovery after a stall on a fast link
- `93530da` Huefin Engine player: scrubbing preview pictures from the server's trickplay images (shared TrickplayThumbs/TrickplayBubble)
- `6db3f64` Play reuses the item page's playback answer for 2 minutes instead of asking the server again
- `bb505e0` Instant Play: the Huefin Engine opens a movie or episode in the background on its page and the next episode during the last 90 s; Play picks up from there (skipped on cellular)
- `9ed0e9b` Automatic quality: speed test to the server at app open, on network changes and every 10 min; playback picks untouched vs a lighter server stream from it (iPhone, iPad, Apple TV)
- `a6dfc93` Engine self test: create the core on the main thread (making its view on a test thread stalled 20-30 s at random)
- `bb4ad83` Huefin Engine: interlaced video goes to mpv (deinterlaced properly instead of comb lines; Apple's decoder is slow with it)
- `f26c2bc` Engine tests: 10 s first-picture limit for optional clips (simulator software decode of interlaced H.264 varies 0.3-6 s)
- `ef878f4` Huefin Engine: free Apple's decoder immediately after a successful first-frame test (only a stuck one is closed in the background)
- `cb87761` Huefin Engine: 10-bit and 4:2:2/4:4:4 H.264 go straight to mpv (Apple has no decoder for them and can jam instead of refusing)
- `4cd17e5` Huefin Engine: the first-frame test's time limit now really can't hang (decoder shut down in the background)
- `e0b979c` Huefin Engine: big 4K files start and seek much faster

## November 26, 2026

- `53fb407` Huefin Engine: 3-second limit on the first-frame decoder test, so a stalled Apple decoder hands the file to mpv instead of freezing the player
- `1ddde68` Fix iPhone crash in Picture in Picture (controller freed while iOS was mid-update); Huefin Engine native core plays AV1 with Apple's hardware decoder on A17 Pro/M3 and newer
- `520c694` Volume host: blank knob/track images so iOS 26 draws no glass pill at all
- `ac84af7` Hide the invisible volume slider's iOS 26 glass knob (faint pill in the middle of the player)
- `6c46818` Hide empty seasons (leftover extras/sample folders)
- `3581870` Shows with odd folder layouts: list all episodes instead of a blank page; Play never sends a season
- `080af1b` Huefin Engine tests: synthetic clip pack (one per kind of file in the library) played through the native engine's self test on an iPhone simulator in CI
- `ab88fc8` iPhone/iPad/Apple TV: check MP4s for hidden video setup (hev1/avc3) before playing and remember the answer, so those files start straight on the server's stream instead of after a 4-second wait
- `c8e9717` Apple TV: same sound-but-no-picture check for directly played files
- `c38f493` iPhone/iPad: if a directly played video gives sound but no picture for 4 seconds, switch to the server's repackaged stream automatically (fixes hev1 files the server doesn't flag)
- `1bbcbb5` Huefin Engine (native): repair files that keep their setup data inside the video (hev1/avc3 MP4s, some web and TV files) and test-decode the first frame before playing, handing anything Apple can't show to mpv instead of a black screen
- `92c70fa` iPhone/iPad/Apple TV: HEVC files tagged hev1 no longer play as sound over a black screen (the server repackages them with the hvc1 tag Apple needs)
- `564b9c6` Windows: Studios & Networks in the Library tab
- `530c3b6` Android: Studios & Networks in the Library tab
- `c3f9a2a` Apple TV: Studios & Networks in the Library tab
- `4639e05` iPhone/iPad: Studios & Networks — Library switches between Libraries, Studios and Networks; brands group studio names (Disney, Pixar, Marvel, Star Wars…) with a page per brand
- `41961a2` All apps: authenticate with ApiKey instead of the legacy api_key parameter (Jellyfin 10.11 with legacy auth off was rejecting the live-updates socket and downloads)

## November 25, 2026

- `4e70901` iPhone/iPad: engine safety switch (a crash while the Huefin Engine starts sends later videos to Apple's player until the next build) and crash reports uploaded to the server log
- `8ff8ddf` Android: crash reports now include the last steps the app took, the exit history, and frozen-app thread dumps
- `c007009` Android: bring back FFmpeg audio (TrueHD/DTS) for Android's player, loaded safely so a problem can never crash playback
- `6ccc602` Native engine: close a race that could stall the picture or sound
- `073b4a8` Android: fix crash when a video starts (negative padding under the loading spinner)
- `f907606` Level 4 (Apple): native Huefin Engine core — FFmpeg reads the file, Apple's decoder and display show it: true Dolby Vision (P5/P8), HDR10/HLG, Atmos via untouched E-AC3, lossless TrueHD/DTS to multichannel PCM, native Picture in Picture, Apple TV Dolby Vision display mode, app-drawn subtitles; mpv takes over for anything else
- `d57150d` Android: fix video crash — drop the Media3 FFmpeg add-on (clashed with the engine's native libraries), add crash reports and an automatic engine safety switch
- `9764886` Windows: wait for the engine to shut down before the player window closes
- `3e12d74` CI: fail the Apple builds if the Huefin Engine isn't inside the app
- `5324126` Fix tvOS audio session and Windows overlay keys; iPhone uses the Huefin Engine when the server would otherwise re-encode the picture (keeps HDR/Dolby Vision)
- `93bea26` Windows: Huefin Engine moves to mpv drawing with Direct3D 11 into a native window (real HDR with Windows HDR on, proper tone mapping off, Dolby Vision reshaping), controls in a see-through window on top; receiver passthrough setting
- `3044cab` Huefin Engine on iPhone, iPad and Apple TV moves to mpv (MPVKit): real HDR on HDR screens, Dolby Vision reshaping, tone mapping, multichannel audio, Apple TV Match Content; Android uses libmpv 1.0.0
- `bf8a0b0` Android: Huefin Engine moves to mpv (HDR passthrough, Dolby Vision P5 reshaping, tone mapping, receiver passthrough); FFmpeg audio for Android's player
- `67afcb8` Fix build: PiP handle runs on the main thread
- `6f0e162` iPhone/iPad: swipe home always floats the video — Apple's player for everything, player stays put underneath, snaps back on return
- `b670314` iPhone/iPad: seamless Picture in Picture from the Huefin Engine — Apple's player warms up silently behind it, then takes over
- `0a0095c` iPhone/iPad: rename the app icon set so iPadOS drops its cached old icon
- `e677019` iPhone/iPad: real Picture in Picture — the video floats while you browse; Engine videos hand off to Apple's player to pop out
- `d9c90ee` Build iPhone and Apple TV on the Intel Macs only (the Apple Silicon Macs keep getting stuck in the queue)
- `8270e39` iPhone/iPad: round-button player controls with a progress pill; tall edge-to-edge Home hero; title artwork on Continue Watching
- `c4a76c0` iPhone/iPad: VLC no longer steals taps from the player controls; spinner clears as soon as video plays

## November 23, 2026

- `ac0f05c` Apple TV engine: Subtitles/Audio/Speed buttons beside the progress bar, real track names
- `002ce02` Apple TV: Huefin Engine is now a UIKit screen so the Siri Remote controls work
- `a01e576` Apple TV engine: fix selector name
- `5b2499f` Apple TV engine: Siri Remote swipes and clicks handled directly (no focus bubble)
- `177144c` Apple TV: Huefin Engine (VLC) plays MKV and other files directly, so sound stays in sync
- `00d1be1` Apple TV: pictures stay inside their space, nothing pushed off the edge
- `c188384` iPhone/iPad and Android: no endless spinner while a video is actually playing
- `386a2fe` iOS: taps on the video always bring back the player controls
- `fccd291` iPhone/iPad: publish each build to a direct-download release
- `338d139` Apple TV: tighter, Apple-TV-sized layout (smaller posters and text, more per row)
- `167d249` Apple TV: readable buttons everywhere (Now Playing, details, albums, requests, player)
- `7d857dd` Apple TV: names under posters; going back keeps your place
- `7078cf2` Apple TV: fix button style
- `fca9a37` Apple TV: readable sign-in buttons (dark text on colour, bright when selected)
- `01eb7e5` Apple TV: keep sound in sync on repackaged (MKV) videos by re-encoding the audio track
- `2e038b1` Apple TV: Requests tab (Seerr): discover, request, track and approve
- `47bfeb3` Apple TV: full-screen, larger sign-in screen
- `f8291ca` Apple TV build: show app contents in the log
- `e236b8b` Apple TV: use SyncPlayManager
- `8899c9d` Apple TV: fix build
- `68652f6` Apple TV: Huefin for tvOS (first version)
- `c95b9cb` Windows: fetch every image at its exact on-screen size; no grey box behind logos
- `89d61e1` Windows: crisp thumbnails (server-sized images, smooth mipmapped scaling)
- `05b317d` Windows: opt in to system font API
- `e53d193` Windows: sharper thumbnails (2x resolution, smooth scaling) and Segoe UI text
- `49489e6` Smooth round glows on the sign-in screen (Windows and Android)
- `ef1c696` Windows: fix build
- `8feb406` Windows: music + Huefin DJ, books, downloads, Watch Together, requests, Family, admin dashboard
- `d709032` Windows: fix volume setter clash
- `3a36ec2` Windows: fix track event type
- `7629b55` Windows: Huefin desktop app (first version)
- `ab791c5` iOS: Live TV no longer shows 'cancelled' while it reconnects
- `3b4658f` iOS: Live TV tile in Library opens the channel list
- `fcee9ea` Android: plain-English error when the server address is mistyped
- `cb81540` Android: ignore stray spaces keyboards add after the username
- `77a7c0c` Android: publish each build to a direct-download release
- `1a46f88` Android: fix speed setter name clash
- `77a3444` Android: Huefin for phones, tablets and foldables
- `da8f9fd` Rebrand to Huefin: new icon, section hues, rounded type, hue-shadow buttons
- `52dae94` Requests: find Seerr automatically, sign in with the Prism login, per-profile sessions, inline connect in Search
- `ebeaf62` Server-pushed Prism defaults, Seerr requests, Chromecast, download Live Activity
- `0758958` Family remote for admins/parents, auto-skip, versions/extras/parts, Who's watching, Will it play, Prism Engine (VLC)
- `1cfa1ee` CI: also try Intel Mac pools (macos-14 retired)
- `19f9387` CI: build on three Mac runner pools in parallel
- `a21ef4a` Prism 0.2: accounts + Quick Connect, search, filters, My List, smart downloads, speed/sleep, guide grid, Siri, Watch Together
- `5d671b5` Player: scrubbing thumbnails (Jellyfin trickplay), chapter marks, chapter menu
- `51d7273` Fix numericText label
- `3c50583` Player: Skip Intro/Recap, Up Next countdown, auto-play next episode

## November 22, 2026

- `d955265` Dashboard: per-user away-from-home quality limit
- `a806ca0` Fix async seek call
- `f3b0fb7` Live TV: keyframe-aligned 2s segments with a startup cushion, play behind the live edge, auto-reconnect on stalls

## November 20, 2026

- `bfde421` Rebrand to Prism: new icon, spectrum palette, name throughout
- `5aa8626` Server Dashboard: live sessions, stats, watch time, storage, libraries, users, tasks, activity, logs, devices, plugins, Quick Connect, web dashboard
- `a206797` CI: move to Apple silicon runners (Intel runners not being assigned)

## November 18, 2026

- `fa56b47` AirPlay video: switch to a 1080p H.264 stream receivers like car screens can decode
- `774c3b2` DJ: away-from-home Kokoro address with automatic fallback

## November 17, 2026

- `f6611a6` DJ: more natural delivery — on-air pacing, pauses before reveals, talking pace, radio voice blends
- `e345862` DJ: human-sounding neural voices and radio-style talk-over
- `1e5f94b` Music: queue building, Lumen DJ and stations; fix rows hidden by mini player
- `3ff512d` Apple Music–style mini player and Now Playing
- `dfe7270` Downloads for music, audiobooks and books; fix artwork overflow
- `629e788` Books: EPUB/PDF/CBZ readers and audiobooks
- `64078d3` Music: albums/artists/songs/playlists, queue player, mini player, Now Playing
- `301138b` Live TV: request channels as HLS (master.m3u8) instead of raw MPEG-TS
- `ff8b871` Live TV: channel list with now/next guide, live playback
- `ae9fb3d` Fix home-network switching; brightness & volume sliders in player
- `d3c6be8` Custom player: zoom (pinch, double-tap, menu), new controls, AirPlay, PiP
- `988c675` Edge-to-edge art under the Dynamic Island; phone landscape layouts; build number
- `6ca7f85` Apple TV–style redesign, iPad sidebar, app icon
- `88c869a` Downloads: offline progress sync, season downloads, queue, pause/resume, storage
- `aa13727` Audio & subtitle preferences and OpenSubtitles search
- `2e33816` Library: default sort is alphabetical
- `a20635d` Auto local/remote switching, audio & subtitle picker, full-art Home banner
- `2cdf048` Player: X and info buttons fade out with the playback controls
- `9d0b229` Playback: stop subtitle burn-in forcing re-encodes; show server-side copy/re-encode status
- `06bfa06` Details: show full uncropped artwork that scales to screen
- `cb921f9` CI: add iOS Simulator build for browser testing (Appetize)
- `2b51ca6` CI: try Intel macOS runner (arm64 runners at capacity)
- `e2e6c3d` CI: build on macos-26 runner (macos-15 queue timed out)
- `2e1e4e8` Lumen v0.1: native iOS Jellyfin client
