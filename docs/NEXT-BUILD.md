# Next build — to do

Things the owner asked for that go into the next build. Remove an item once it ships.

## Still open

- **Ready for public betas:** TestFlight public link (Beta App Review, test info, privacy policy URL, export
  compliance), Google Play open testing (needs 12 testers for 14 days first), Microsoft Store flight, LG/Roku beta
  channels. Most of these are steps in each store's website that the owner does; list them and walk through them.
- **Quality pass:** go through each app for rough edges, now that the Dec 18 features are in.
- **Back button going to an earlier episode:** fixed the likely cause (after watching on into later episodes, the
  Apple TV episode page now comes back on the last one played). If it still happens, note which device and remote.
- **Mikey's resume point:** his app reports Huefin 0.4.28 (an LG/Roku-era build from about Dec 4). Pages now wait
  for the player's "stopped here" before refreshing, which fixes stale resume spots; he still needs to update.
- **Library filters on LG and Roku** (age rating, stars, decade), to match the other apps.
- **Build machines:** re-export the App Store signing certificate (.p12) so the newer macOS 26 GitHub Macs can read
  it (they fail with "MAC verification failed during PKCS12 import"). That gives a third machine type to race.
- **Get the engine tests running again:** they haven't run since Dec 6. Homebrew dropped Intel Macs, so "Install tools"
  builds about 30 tools from source and hits the 60-minute limit. Make the test clips on a Linux machine and pass them
  to the Mac, and download XcodeGen ready-made. Then check any failures against engine changes made since Dec 6.
- **Move the iPhone/Apple TV builds off Intel Macs:** same Homebrew problem (XcodeGen alone takes about 6 minutes), and
  GitHub retires Intel Macs in 2027. Use the ready-made XcodeGen there too.

## Shipped in the Dec 18 build

Apple TV ⏮/⏭ episode buttons; "Are you still watching?" only after 3 autoplayed episodes and 2 hours without
input (Windows/Linux, matching the other apps); added songs play before the rest of the album; music search;
age rating / stars / decade filters; shorter settings text; Huefin naming in the README; Dolby/DTS trademark notice.
