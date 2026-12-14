> **Licence:** Huefin is © 2026 DaGoobter, all rights reserved: you may read the code here, but not copy, build, share or sell it without permission (see [LICENSE](LICENSE)). The open-source parts it uses keep their own licences (see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)).

# Huefin for Windows and Linux

The desktop builds of Huefin, a Jellyfin client. This fork keeps only the Windows/Linux app.
The original project, with the iPhone, Apple TV, Android, Roku and webOS apps, is
[DaGoobter/Lumim](https://github.com/DaGoobter/Lumim). This fork's `full-original` branch keeps
the full tree as it was before the trim.

## Layout

| Path | What it is |
|---|---|
| `apps/desktop/` | **Desktop app (Rust + Tauri v2 + React 19).** `src/` is the React UI and `src-tauri/` is the Tauri shell. |
| `crates/huefin-core/` | Shared Rust core: Jellyfin API, playback state, storage, sockets. |
| `Cargo.toml`, `Cargo.lock`, `deny.toml` | Rust workspace and licence audit config. |
| `desktop/` | Original desktop app (Kotlin + Compose, JVM 17). |
| `desktop/packaging/` | Builds and checks the LGPL libmpv ("Huefin Engine") for Windows. **Both** apps use it. |
| `.github/workflows/desktop-tauri.yml` | Checks the Tauri app, then builds it for Windows (NSIS + portable ZIP) and Linux (.deb + AppImage). |
| `.github/workflows/windows.yml`, `linux.yml` | Build the Kotlin app: `.exe`/`.msi`, and `.deb`/`.rpm`/`.tar.gz`. |
| `VERSION`, `scripts/version.sh` | Version number: the VERSION file plus one for each commit since it last changed. |

## Build locally (Tauri app)

You need Rust (stable), Node 22 and pnpm. On Linux you also need the Tauri/WebKitGTK system
packages (see `desktop-tauri.yml`).

```bash
cd apps/desktop
pnpm install
npx @tauri-apps/cli@^2 dev      # run the app
npx @tauri-apps/cli@^2 build    # make installers
```

## Build locally (Kotlin app)

```bash
cd desktop
gradle run
gradle packageDeb packageRpm createDistributable    # Linux
gradle packageMsi packageExe                        # Windows (run on Windows)
```

On Linux, video and music need libmpv: `sudo apt install libmpv2`
(Fedora: `sudo dnf install mpv-libs`, Arch: `sudo pacman -S mpv`).
