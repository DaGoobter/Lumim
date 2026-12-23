#!/usr/bin/env bash
# Builds the Huefin DJ plugin zip and the Jellyfin repository manifest.
# Usage: package.sh <version e.g. 1.0.12.0> <download-base-url>
set -euo pipefail
VERSION="$1"; BASE="$2"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/out"; PKG="$HERE/pkg"; rm -rf "$OUT" "$PKG"; mkdir -p "$PKG"
dotnet build "$HERE/Jellyfin.Plugin.HuefinDJ/Jellyfin.Plugin.HuefinDJ.csproj" -c Release -o "$OUT" \
  -p:Version="$VERSION" -p:AssemblyVersion="$VERSION" -p:FileVersion="$VERSION"
for f in Jellyfin.Plugin.HuefinDJ.dll KokoroSharp.dll MisakiSharp.dll Microsoft.ML.OnnxRuntime.dll NAudio.Core.dll NAudio.WinMM.dll NumSharp.dll System.Numerics.Tensors.dll; do
  [ -f "$OUT/$f" ] && cp "$OUT/$f" "$PKG/" || echo "note: $f not in build output"
done
for rid in linux-x64 linux-arm64 win-x64 win-arm64 osx-arm64 osx-x64; do
  src="$OUT/runtimes/$rid/native"; [ -d "$src" ] || continue
  mkdir -p "$PKG/runtimes/$rid/native"
  # Only the main ONNX Runtime library (the CPU voice doesn't need the GPU provider bridge).
  find "$src" -maxdepth 1 -type f \( -name 'onnxruntime.dll' -o -name 'libonnxruntime.so' -o -name 'libonnxruntime.dylib' \) -exec cp {} "$PKG/runtimes/$rid/native/" \;
  # Jellyfin loads every .dll in a plugin folder as .NET code, so native Windows libraries get another name.
  for f in "$PKG/runtimes/$rid/native/"*.dll; do [ -e "$f" ] && mv "$f" "$f.native"; done
done
mkdir -p "$PKG/voices"
VOICES="$OUT/voices"
[ -d "$VOICES" ] || VOICES=$(find "$HOME/.nuget/packages/kokorosharp" -type d -path '*content/voices' | sort | tail -1)
find "$VOICES" -maxdepth 1 -name '*.npy' -exec cp {} "$PKG/voices/" \;
cp "$VOICES/LICENSE" "$PKG/voices/LICENSE" 2>/dev/null || true
ls "$PKG/voices" | grep -c npy
if find "$PKG" -name '*.dll' | xargs -r file | grep -v 'Mono/.Net assembly' | grep -q .; then echo "Native .dll left in the package:"; find "$PKG" -name '*.dll' | xargs file | grep -v 'Mono/.Net'; exit 1; fi
ZIP="huefin-dj_${VERSION}.zip"
(cd "$PKG" && rm -f "$HERE/$ZIP" && zip -qr -9 "$HERE/$ZIP" .)
MD5=$(md5sum "$HERE/$ZIP" | cut -d' ' -f1)
NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
cat > "$HERE/manifest.json" <<JSON
[
  {
    "guid": "31488551-796e-4d67-b595-7aa340e112a7",
    "name": "Huefin DJ",
    "description": "A natural-sounding DJ voice for Huefin's music stations, generated on your server.",
    "overview": "Gives the DJ in every Huefin app on this server a natural voice (Kokoro), free and private. Huefin apps find it automatically.",
    "owner": "DaGoobter",
    "category": "General",
    "versions": [
      {
        "version": "$VERSION",
        "changelog": "Keeps HDR when a movie is sent as a lighter stream (Nvidia cards). Apps signed in at home learn the outside address.",
        "targetAbi": "10.11.0.0",
        "sourceUrl": "$BASE/$ZIP",
        "checksum": "$MD5",
        "timestamp": "$NOW"
      }
    ]
  }
]
JSON
du -sh "$PKG" "$HERE/$ZIP"
echo "ZIP=$ZIP" >> "${GITHUB_OUTPUT:-/dev/null}"
