#!/usr/bin/env bash
# Builds the Huefin Engine for Windows: libmpv and FFmpeg as LGPL libraries (no GPL or non-free parts), so Huefin
# can stay closed source. Runs in MSYS2 (UCRT64) on the Windows build machine; see .github/workflows/windows.yml.
#
#   FFmpeg: configured WITHOUT --enable-gpl and --enable-nonfree (LGPL 2.1 or later), built as separate DLLs.
#   mpv:    configured with -Dgpl=false (LGPL 2.1 or later), as libmpv only (no mpv.exe).
#   Other libraries (libass, libplacebo, dav1d, ...) come from MSYS2's packages as DLLs; every DLL that ships is
#   listed with its MSYS2 package, version and licence in LIBMPV-BUILD-INFO.txt (checked by verify-libmpv.py).
#
# Usage: build-libmpv.sh <output folder>   (the DLLs, LIBMPV-BUILD-INFO.txt and dlls.tsv go there; the exact
#        FFmpeg and mpv source archives go to <output folder>/../libmpv-sources)
set -euo pipefail

FFMPEG_VERSION=8.0.1
MPV_VERSION=0.41.0

SCRIPT=$(realpath "$0")
OUT=$(realpath -m "${1:?output folder}")
SRC_OUT=$(dirname "$OUT")/libmpv-sources
WORK=$(realpath -m "${WORK:-libmpv-build}")
PREFIX=$WORK/prefix
mkdir -p "$OUT" "$SRC_OUT" "$WORK"
cd "$WORK"

fetch() {   # fetch <file> <url>...
    local f=$1; shift
    for u in "$@"; do curl -L --fail --retry 3 -o "$f" "$u" && return 0; done
    return 1
}
fetch "ffmpeg-$FFMPEG_VERSION.tar.xz" "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
fetch "mpv-$MPV_VERSION.tar.gz" "https://github.com/mpv-player/mpv/archive/refs/tags/v$MPV_VERSION.tar.gz"
cp "ffmpeg-$FFMPEG_VERSION.tar.xz" "mpv-$MPV_VERSION.tar.gz" "$SRC_OUT/"
cp "$SCRIPT" "$SRC_OUT/build-libmpv.sh"
tar xf "ffmpeg-$FFMPEG_VERSION.tar.xz"
tar xzf "mpv-$MPV_VERSION.tar.gz"

# --- FFmpeg (LGPL) ---
FFMPEG_FLAGS=(
    --prefix="$PREFIX" --enable-shared --disable-static
    --disable-programs --disable-doc --disable-debug
    # Huefin only plays: no encoders or muxers, except the one mpv uses to pass Dolby/DTS audio to an amplifier.
    --disable-encoders --disable-muxers --enable-muxer=spdif
    --disable-indevs --disable-outdevs --disable-sdl2
    # Windows' own TLS for https, Windows video decoding, dav1d for AV1.
    --enable-schannel --enable-d3d11va --enable-dxva2 --enable-libdav1d
    --disable-vulkan --disable-cuda --disable-cuvid --disable-nvdec --disable-nvenc --disable-ffnvcodec --disable-amf
)
cd "$WORK/ffmpeg-$FFMPEG_VERSION"
./configure "${FFMPEG_FLAGS[@]}"
if grep -q -- '--enable-gpl\|--enable-nonfree' ffbuild/config.mak; then echo "FFmpeg must not be GPL or non-free"; exit 1; fi
grep -E '^(CONFIG_GPL|CONFIG_NONFREE|CONFIG_VERSION3)=' ffbuild/config.mak || true
make -j"$(nproc)"
make install

# --- mpv (LGPL) ---
cd "$WORK/mpv-$MPV_VERSION"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
MPV_FLAGS=(
    --prefix="$PREFIX" --buildtype=release -Dstrip=true -Ddefault_library=shared
    -Dgpl=false -Dlibmpv=true -Dcplayer=false
    -Dd3d11=enabled -Dshaderc=enabled -Dspirv-cross=enabled -Dlcms2=enabled
    -Dlua=disabled -Djavascript=disabled -Dlibarchive=disabled -Dlibbluray=disabled -Ddvdnav=disabled -Dcdda=disabled
    -Ddvbin=disabled -Drubberband=disabled -Dvapoursynth=disabled -Dsdl2-audio=disabled -Dsdl2-video=disabled
    -Dsdl2-gamepad=disabled -Dopenal=disabled -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
)
meson setup build "${MPV_FLAGS[@]}"
meson compile -C build
meson install -C build

# --- Collect libmpv and every DLL it needs (except Windows' own) ---
cp "$PREFIX/bin/libmpv-2.dll" "$OUT/"
ldd "$PREFIX/bin/libmpv-2.dll" | awk '{print $3}' | grep -iE "^($PREFIX|/ucrt64)/" | sort -u | while read -r dll; do
    cp "$dll" "$OUT/"
done

# --- Record what's inside: versions, licences and where each part's source is ---
{
    echo "Huefin Engine for Windows (libmpv), LGPL build"
    echo "Built $(date -u +%Y-%m-%dT%H:%MZ) by apps/desktop/packaging/build-libmpv.sh in MSYS2 UCRT64."
    echo
    echo "mpv $MPV_VERSION   source: https://github.com/mpv-player/mpv/archive/refs/tags/v$MPV_VERSION.tar.gz"
    echo "  meson options: ${MPV_FLAGS[*]}"
    echo "FFmpeg $FFMPEG_VERSION   source: https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
    echo "  configure: ${FFMPEG_FLAGS[*]}"
    echo
    echo "Other DLLs (from MSYS2 packages; exact sources: https://repo.msys2.org/mingw/sources/<package>-<version>.src.tar.zst):"
} > "$OUT/LIBMPV-BUILD-INFO.txt"
: > "$OUT/dlls.tsv"
for f in "$OUT"/*.dll; do
    name=$(basename "$f")
    if [ -f "$PREFIX/bin/$name" ]; then
        case "$name" in
            libmpv*) printf '%s\tmpv\t%s\tLGPL-2.1-or-later\thttps://mpv.io\n' "$name" "$MPV_VERSION" ;;
            *) printf '%s\tffmpeg\t%s\tLGPL-2.1-or-later\thttps://ffmpeg.org\n' "$name" "$FFMPEG_VERSION" ;;
        esac >> "$OUT/dlls.tsv"
        continue
    fi
    pkg=$(pacman -Qqo "/ucrt64/bin/$name")
    ver=$(pacman -Q "$pkg" | awk '{print $2}')
    lic=$(LC_ALL=C pacman -Qi "$pkg" | sed -n 's/^Licenses *: *//p')
    url=$(LC_ALL=C pacman -Qi "$pkg" | sed -n 's/^URL *: *//p')
    case "$pkg" in   # MSYS2 source package (pkgbase) when it differs from the binary package's name
        *-gettext-runtime) base=mingw-w64-gettext ;;
        *-libgcc|*-libstdc++) base=mingw-w64-gcc ;;
        *-libwinpthread) base=mingw-w64-winpthreads ;;
        *) base=${pkg/-ucrt-x86_64-/-} ;;
    esac
    srcurl="https://repo.msys2.org/mingw/sources/$base-$ver.src.tar.zst"
    printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$pkg" "$ver" "$lic" "$url" >> "$OUT/dlls.tsv"
    echo "  $name  <- $pkg $ver  [$lic]  $url  (source: $srcurl)" >> "$OUT/LIBMPV-BUILD-INFO.txt"
    # The package's own licence files (MSYS2 installs them in share/licenses).
    if [ -d "/ucrt64/share/licenses/${pkg#mingw-w64-ucrt-x86_64-}" ] && [ ! -d "$OUT/licenses/${pkg#mingw-w64-ucrt-x86_64-}" ]; then
        mkdir -p "$OUT/licenses"
        cp -r "/ucrt64/share/licenses/${pkg#mingw-w64-ucrt-x86_64-}" "$OUT/licenses/"
    fi
    # Exact source of the (L)GPL/MPL libraries goes with the engine's source archive.
    # (Not GCC's runtime: its Runtime Library Exception asks for no source, and the GCC source is very large.)
    case "$pkg:$lic" in *-libgcc:*|*-libstdc++:*) ;; *GPL*|*MPL*)
        if [ ! -f "$SRC_OUT/$base-$ver.src.tar.zst" ]; then
            curl -L --fail --retry 3 -s -o "$SRC_OUT/$base-$ver.src.tar.zst" "$srcurl" || { rm -f "$SRC_OUT/$base-$ver.src.tar.zst"; echo "No source archive at $srcurl (needed: $name is $lic)"; exit 1; }
        fi ;;
    esac
done
echo >> "$OUT/LIBMPV-BUILD-INFO.txt"
echo "Licence texts of these libraries: the licenses folder next to this file." >> "$OUT/LIBMPV-BUILD-INFO.txt"
find "$OUT/licenses" -type f | sort | while read -r f; do echo "=== LICENCE FILE $f"; cat "$f"; echo; done
ls -la "$SRC_OUT"
cat "$OUT/LIBMPV-BUILD-INFO.txt"
ls -la "$OUT"
