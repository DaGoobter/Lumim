#!/bin/bash
# Builds the Huefin Engine (libmpv for Android: mpv + FFmpeg + libplacebo) under the LGPL, with no GPL parts.
#
# Source: https://github.com/jarnedemeulemeester/libmpv-android at tag $TAG (MIT build scripts and JNI wrapper),
# which fetches the exact upstream versions listed in its buildscripts/include/depinfo.sh. The published
# dev.jdtech.mpv:libmpv AAR is built with FFmpeg --enable-gpl and mpv's GPL features, which makes it GPL-3.0;
# this script builds the same thing with two changes:
#   * FFmpeg without --enable-gpl  (keeps --enable-version3 because Mbed TLS is Apache-2.0) -> LGPL-3.0-or-later
#   * mpv with -Dgpl=false                                                                 -> LGPL-2.1-or-later
# and only for the ABIs Huefin ships (arm64-v8a, armeabi-v7a, x86_64). It then checks the result really is LGPL.
#
# Usage: build-libmpv-lgpl.sh <output.aar> [work dir]
# Needs: Linux, git, wget, JDK 17+, meson, ninja, nasm, autoconf, libtool, pkg-config, gperf.
set -euo pipefail
TAG=v1.0.0
OUT=$(realpath -m "$1")
WORK=$(realpath -m "${2:-$PWD/_libmpv-build}")
HERE=$(cd "$(dirname "$0")" && pwd)

rm -rf "$WORK"; mkdir -p "$WORK"
git clone --depth 1 --branch "$TAG" https://github.com/jarnedemeulemeester/libmpv-android "$WORK/src"
cd "$WORK/src/buildscripts"
echo "== depinfo.sh at $TAG"; cat include/depinfo.sh

# --- the LGPL switches -------------------------------------------------------------------------------------------
sed -i 's/--enable-{gpl,version3}/--enable-version3/' scripts/ffmpeg.sh
if grep -n -E 'enable-gpl|\{gpl' scripts/ffmpeg.sh; then echo "FFmpeg is still configured with GPL parts" >&2; exit 1; fi
grep -q -- '--enable-version3' scripts/ffmpeg.sh
sed -i 's/-Dlibmpv=true/-Dgpl=false -Dlibmpv=true/' scripts/mpv.sh
grep -q -- '-Dgpl=false' scripts/mpv.sh
# Night mode needs two of FFmpeg's audio filters (both LGPL); upstream turns every filter off. Keep that, but add
# back just these, plus the plumbing mpv's "lavfi=[...]" audio filter needs.
sed -i 's/--disable-{muxers,encoders,devices,filters} \\/--disable-{muxers,encoders,devices,filters} \\\n\t--enable-filter=acompressor,alimiter,abuffer,abuffersink,aformat,anull,aresample \\/' scripts/ffmpeg.sh
grep -q -- '--enable-filter=acompressor' scripts/ffmpeg.sh
# Only the ABIs the app ships.
sed -i 's/^archs=(.*)/archs=(arm64 armv7l x86_64)/' build.sh
sed -i 's/minSdk = \([0-9]*\)/minSdk = \1\n        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64") }/' ../libmpv/build.gradle.kts
grep -n 'abiFilters' ../libmpv/build.gradle.kts
echo "== ffmpeg.sh"; cat scripts/ffmpeg.sh; echo "== mpv.sh"; cat scripts/mpv.sh

# --- build ---------------------------------------------------------------------------------------------------------
export IN_CI=1   # tools come from the caller, not from the script's own apt/brew step
./download.sh
./patch.sh
./build.sh

AAR=$(realpath "$(ls ../libmpv/build/outputs/aar/*release*.aar | head -1)")

# --- prove it -----------------------------------------------------------------------------------------------------
CHECK="$WORK/check"; rm -rf "$CHECK"; mkdir -p "$CHECK"; (cd "$CHECK" && unzip -q "$AAR")
fail=0
for abi in arm64-v8a armeabi-v7a x86_64; do
  [ -f "$CHECK/jni/$abi/libmpv.so" ] || { echo "libmpv.so for $abi missing" >&2; fail=1; }
done
for so in "$CHECK"/jni/*/libav*.so "$CHECK"/jni/*/libsw*.so; do
  lic=$(strings "$so" | grep -E '^lib[a-z]+ license: ' | head -1)
  echo "$(basename "$(dirname "$so")")/$(basename "$so"): $lic"
  case "$lic" in *"LGPL"*) ;; *) fail=1 ;; esac
done
for so in "$CHECK"/jni/*/libmpv.so; do
  feats=$(strings "$so" | grep -E '^List of enabled features: ' | head -1)
  echo "$(basename "$(dirname "$so")")/libmpv.so: $feats"
  case " $feats " in *" gpl "*|"  ") fail=1 ;; esac
done
strings "$CHECK"/jni/arm64-v8a/libavcodec.so | grep -E -- '--target-os=android' | head -1
for f in acompressor alimiter; do
  strings "$CHECK"/jni/arm64-v8a/libavfilter.so | grep -qx "$f" || { echo "Night mode filter $f missing" >&2; fail=1; }
done
[ "$fail" = 0 ] || { echo "Not a complete LGPL build" >&2; exit 1; }

mkdir -p "$(dirname "$OUT")"; cp "$AAR" "$OUT"; ls -l "$OUT"

# Licence files of everything inside, for THIRD-PARTY-NOTICES / the app's licences screen.
cd deps
for d in *; do
  for f in $(ls "$d" | grep -i -E '^(copying|licen[cs]e|notice|copyright|ofl)' ); do
    [ -f "$d/$f" ] && { echo "######## $d/$f"; head -c 60000 "$d/$f"; echo; }
  done
done > "$WORK/licences.txt" || true
