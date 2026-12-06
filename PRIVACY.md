# Huefin privacy policy

_Last updated: 6 December 2026_

Huefin is an app for watching and listening to the media on **your own Jellyfin server**. It is made by Dagubter and is free. This policy covers every Huefin app: iPhone and iPad, Apple TV, Android, Windows, Linux, LG webOS and Roku.

## The short version

- Huefin talks to **your Jellyfin server**, and only to the other services you choose to connect.
- Huefin has **no accounts of its own, no ads, no analytics and no tracking**. We (the makers of Huefin) don't receive any information about you or what you watch.
- What Huefin keeps on your device stays on your device.

## What Huefin sends to your Jellyfin server

Your Jellyfin server is run by you or by whoever invited you. Huefin sends it what any Jellyfin app sends:

- your sign-in (user name and password, or a Quick Connect code), to get an access token;
- the name and type of your device, so the server can list it under Devices;
- what you play, how far you got and what you pause, skip or finish, so the server can keep your progress, Continue Watching and watched status;
- your choices such as audio and subtitle languages, which the server saves so they follow you to your other devices;
- a short connection speed test to the server, used to pick a playback quality your connection can carry;
- **playback problem reports**, only when playback fails or when you choose "Send a playback report". A report says what went wrong (for example the error and the steps the player went through) and is saved in your server's logs, where the server's administrator can read it. You can turn automatic reports off in Settings.

How your server stores and uses this is up to its administrator, under Jellyfin's own software.

## Other services, only if you use them

- **Seerr / Jellyseerr requests:** if your server's owner has set this up, Huefin sends your requests to that Seerr server, and loads posters from The Movie Database (image.tmdb.org).
- **DJ voice (music):** if you choose OpenAI or ElevenLabs voices and enter your own key, the short lines the DJ speaks (for example the name of the next song) are sent to that company to be turned into speech, under its privacy policy. The built-in voices on your device send nothing anywhere.
- **Watch Together:** uses your Jellyfin server's SyncPlay. Only people on the same server can join.
- **Casting and AirPlay:** handled by Google Cast or Apple AirPlay on your local network.

## What Huefin keeps on your device

Your server addresses, access tokens, settings, downloaded videos and music, and cached pictures stay on your device. An optional profile PIN is kept on the device too. Removing Huefin removes them. Huefin doesn't sell, share or upload any of it.

## Children

Huefin isn't directed at children and collects nothing for its makers. Parental limits (ratings, profile PINs) are set on your Jellyfin server and in Huefin's settings.

## Changes and contact

If this policy changes, the new version will be posted here with a new date. Questions: open an issue at <https://github.com/DaGoobter/Lumim/issues>.
