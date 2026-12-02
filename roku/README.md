# Huefin for Roku (beta)

Sign in (a code you approve on your phone, or username and password), Home, Library, Search, playback, Live TV
(up / down change channel while watching) and Requests (Seerr, connected through your Jellyfin account like your
other Huefin devices).

## Getting it to a tester (Roku's "beta app")

1. Make a free account at developer.roku.com and enable developer features when asked.
2. Developer Dashboard → **Beta apps** → **Add app**. Name it Huefin.
3. Upload `Huefin-roku.zip` from the **roku-latest** release on GitHub.
4. Roku gives the beta app an **access code / link**. Send that link to your tester: they open it, sign in with their
   Roku account, and Huefin appears on their Roku.
5. New builds: upload the new zip to the same beta app; testers get it automatically.

Limits from Roku: up to 20 testers per beta app, and a beta app lasts 120 days (then make a new one and send a new
link).

## For people who just want to try it on their own Roku (developer mode)

Press Home 3×, Up 2×, Right, Left, Right, Left, Right on the Roku remote, turn on the developer installer, then open the
Roku's address in a browser and upload the zip.
