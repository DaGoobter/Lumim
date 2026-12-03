# Huefin for LG TVs (webOS)

Huefin for LG OLEDs and other LG smart TVs from 2016 on (webOS 3 and later). It plays your files through the TV's
own video player, so Dolby Vision, HDR10, HLG and Atmos come through untouched, and the TV switches into Dolby Vision
or HDR mode by itself.

Every push to `main` that touches `webos/` builds a new `Huefin.ipk` and publishes it to the
[**webos-latest**](https://github.com/DaGoobter/Lumim/releases/tag/webos-latest) release.

## Installing on a TV

LG only lets apps outside its store onto a TV in two ways. Pick whichever fits the TV.

### A. Rooted TVs (Homebrew Channel): one-time setup, then updates come by themselves

If the TV has the [Homebrew Channel](https://www.webosbrew.org/) (installed by rooting it with
[RootMyTV](https://rootmy.tv/) or a newer method for its firmware):

1. Open **Homebrew Channel → Settings** (the gear).
2. Under **Additional repositories**, add:
   `https://github.com/DaGoobter/Lumim/releases/download/webos-latest/apps.json`
3. Go back. **Huefin** is now in the list: open it and choose **Install**.
4. New builds show up in the Homebrew Channel as an **Update**.

Apps installed this way stay installed for good.

### B. Any LG TV (Developer Mode): no rooting

1. On the TV, install **Developer Mode** from the LG Content Store and sign in with a free
   [LG developer account](https://webostv.developer.lge.com/).
2. Turn **Dev Mode Status** on and let the TV restart.
3. On a PC, install [**webOS Dev Manager**](https://github.com/webosbrew/dev-manager-desktop/releases) (Windows, Mac or
   Linux). Add the TV with the passphrase shown in the Developer Mode app.
4. In Dev Manager: **Apps → Install** and choose `Huefin.ipk` from the
   [webos-latest release](https://github.com/DaGoobter/Lumim/releases/tag/webos-latest).

Developer Mode switches itself off after about 50 hours unless it's renewed. webOS Dev Manager renews it for you
whenever it can reach the TV, and the Developer Mode app has an **Extend** button. Apps installed this way disappear
if Developer Mode runs out. Installing the Homebrew Channel from Dev Manager (it offers to) makes that permanent.

## Using it

- **Sign in:** type the server address once (`192.168.1.20:8096` or `jellyfin.example.com`), then your username and
  password, or choose **Quick Connect** and approve the code from Huefin on your phone.
- **Remote:** arrows move, OK selects, Back goes back. The Magic Remote's pointer and scroll wheel work too.
- **Player:** OK pauses and plays; ◀ ▶ skip 10 seconds (hold to skip further, with pictures of where you'll land when
  the server has made them); ▼ opens Audio, Subtitles, Next Episode, Watch Together, Sleep timer and Info. The red
  button switches audio and the green button switches subtitles. Skip Intro / Skip Credits appear when the server
  knows where they are. After 3 episodes in a row, or 3 hours of Live TV, with no button pressed, Huefin asks
  "Are you still watching?" and stops if nobody answers within a minute.
- **Playlists** are on the Library tab; ⏮ ⏭ (or CH+/CH−) move along a playlist or album. Songs get a now-playing
  screen with lyrics when the server has them.
- **Watch Together** (Jellyfin SyncPlay): start a group from the player, or join one there or from Settings.
- **Settings → This TV** shows the model, its webOS version, and what it plays untouched.
- **Home** ends with **Studios** and **Networks** rows (the Library tab has the full list); a tile opens everything
  from that studio or network.
- **Live TV:** the guide for the next three hours. OK on a channel or on what's on now plays it; OK on a later
  programme, or the red button on any, records it. **Recordings** and **Scheduled** are at the top of the tab.
- **Requests:** ask for movies and shows that aren't on the server (Seerr or Jellyseerr). If you've connected on your
  phone or another Huefin device, the TV is already connected. Otherwise connect once on the TV with your Jellyfin
  username and password, and your other devices pick it up.

## How it's built

- Plain TypeScript with no framework or libraries, compiled to ES5 so it runs on the oldest supported TVs (Chrome 38
  on webOS 3). The sources are in `src/`, and the app as installed is in `app/`.
- `src/device.ts` works out what the TV plays untouched (codecs, Dolby Vision, DTS and TrueHD by model year), which is
  what tells the server to send the original file.
- `services/com.huefin.app.service` is a tiny webOS service bundled in the same `.ipk`. Seerr keeps your sign-in in a
  cookie, which a web page isn't allowed to send, so Requests calls Seerr through it.
- Text subtitles are drawn by the app. Picture-based ones (PGS) are drawn into the video by the server, but only when
  you turn them on, because that means converting the picture.

To build and test on a PC:

```sh
cd webos
tsc -p tsconfig.json                  # → app/app.js
node tools/mock-server.js test.webm   # a stand-in Jellyfin on :8096, the app on :8000
node tools/ui-test.js shots/          # drives it with remote keys in Chromium, screenshots each screen
```
