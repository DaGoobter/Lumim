# Huefin DJ (Jellyfin plugin)

Gives the DJ in every Huefin app a natural voice, generated on your Jellyfin server with [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M). Free, private, nothing to set up in the apps.

## Install

1. In Jellyfin: **Dashboard → Plugins → Repositories → +**
2. Name: `Huefin`, URL: `https://github.com/DaGoobter/Lumim/releases/download/huefin-dj/manifest.json`
3. **Catalog → Huefin DJ → Install**, then restart Jellyfin.
4. The voice model (about 320 MB) downloads once in the background. Check progress on the plugin's settings page.

Needs Jellyfin 10.11 on Windows, Linux (x64/arm64, including Docker) or macOS.

## API

- `GET /HuefinDJ/Status` – is the voice ready, which voices exist.
- `POST /HuefinDJ/v1/audio/speech` – `{ "input": "...", "voice": "af_heart", "speed": 1.1, "response_format": "mp3" }`. Understands `[pause:0.5s]` and voice mixes like `af_heart(2)+af_bella`.

Both use the normal Jellyfin sign-in (any user).

Uses KokoroSharp (MIT), MisakiSharp, ONNX Runtime (MIT) and the Kokoro-82M model and voices (Apache 2.0).
