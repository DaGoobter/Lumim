> **Licence:** Huefin is © 2026 DaGoobter under the PolyForm Noncommercial 1.0.0 licence: anyone may read, build and use it for noncommercial purposes, nobody may sell it, and the Huefin name and logo are reserved (see [LICENSE](LICENSE)). The open-source parts it uses keep their own licences (see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)).

# Huefin

Huefin is a Jellyfin client built around playing everything at its best quality: Direct Play, Dolby Vision, HDR10
and lossless audio, with as little converting on the server as possible.

What changed, and in which version: see [CHANGELOG.md](CHANGELOG.md). It updates itself after every push to main.

## Apps

| App | Folder | How it's built |
|---|---|---|
| iPhone and iPad | `Lumen/` | SwiftUI; TestFlight |
| Apple TV | `HuefinTV/` | SwiftUI + UIKit; TestFlight |
| Android, Android TV and Google TV | `android/` | Jetpack Compose, Media3 ExoPlayer and the Huefin Engine (mpv) |
| Windows and Linux | `apps/desktop/` | Tauri 2 (Rust + React), with the shared Rust core in `crates/huefin-core` |
| LG TVs (webOS) | `webos/` | TypeScript |
| Roku | `roku/` | BrightScript / SceneGraph |
| Huefin DJ server plugin | `server-plugin/` | C# plugin for Jellyfin 10.11 |

The folder names `Lumen` and the repository name `Lumim` are older working names; everything people see says Huefin.

## Huefin DJ plugin

Add this repository on your Jellyfin server (Dashboard → Plugins → Repositories), then install **Huefin DJ**:

`https://github.com/DaGoobter/Lumim/releases/download/huefin-dj/manifest.json`

It gives the DJ a natural voice, lets the apps collect feedback for the server owner, and signs everyone in to
Seerr (requests) automatically.

## Building

Each app builds on GitHub Actions (`.github/workflows`). Pushes to `main` publish the Android, Windows and Linux
builds; the TestFlight workflow uploads the iPhone, iPad and Apple TV builds.
