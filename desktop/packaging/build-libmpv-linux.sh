#!/usr/bin/env bash
# Builds the Huefin Engine for Linux: libmpv and FFmpeg as LGPL libraries (no GPL or non-free parts), so Huefin can
# stay closed source. Runs on Ubuntu 24.04 (the GitHub runner); see .github/workflows/linux.yml.
#
#   FFmpeg: configured WITHOUT --enable-gpl and --enable-nonfree (LGPL 2.1 or later), as shared libraries.
#   mpv:    configured with -Dgpl=false (LGPL 2.1 or later), as libmpv only. mpv's X11 code is GPL-only, so it's left
#           out; Huefin draws the picture itself through libmpv's render API (LinuxVideo.kt).
#   Other libraries (libass, libplacebo, dav1d, ...) come from Ubuntu's packages and ship next to libmpv; each is
#   listed with its package, version and licence in LIBMPV-BUILD-INFO.txt, and the exact source of every (L)GPL/MPL
#   one goes into the sources folder. The graphics driver, sound server and C libraries come from the computer itself.
#
# Usage: build-libmpv-linux.sh <output folder>   (the .so files, LIBMPV-BUILD-INFO.txt and libs.tsv go there; the
#        sources go to <output folder>/../libmpv-sources)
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
cp "$SCRIPT" "$SRC_OUT/build-libmpv-linux.sh"
tar xf "ffmpeg-$FFMPEG_VERSION.tar.xz"
tar xzf "mpv-$MPV_VERSION.tar.gz"

# --- FFmpeg (LGPL) ---
FFMPEG_FLAGS=(
    --prefix="$PREFIX" --enable-shared --disable-static
    --disable-programs --disable-doc --disable-debug
    # Huefin only plays: no encoders or muxers, except the one mpv uses to pass Dolby/DTS audio to an amplifier.
    --disable-encoders --disable-muxers --enable-muxer=spdif
    --disable-indevs --disable-outdevs --disable-sdl2 --disable-xlib --disable-libxcb
    # GnuTLS (LGPL) for https, VA-API for GPU decoding (Intel, AMD, Steam Deck), dav1d for AV1.
    --enable-gnutls --enable-vaapi --enable-libdrm --enable-libdav1d
    --disable-vulkan --disable-cuda --disable-cuvid --disable-nvdec --disable-nvenc --disable-ffnvcodec --disable-amf --disable-vdpau
)
cd "$WORK/ffmpeg-$FFMPEG_VERSION"
./configure "${FFMPEG_FLAGS[@]}"
if grep -q -- '--enable-gpl\|--enable-nonfree' ffbuild/config.mak; then echo "FFmpeg must not be GPL or non-free"; exit 1; fi
grep -E '^(CONFIG_GPL|CONFIG_NONFREE|CONFIG_VERSION3)=' ffbuild/config.mak || true
make -j"$(nproc)"
make install

# --- mpv (LGPL) ---
cd "$WORK/mpv-$MPV_VERSION"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig:$PREFIX/lib/x86_64-linux-gnu/pkgconfig"
MPV_FLAGS=(
    --prefix="$PREFIX" --libdir=lib --buildtype=release -Dstrip=true -Ddefault_library=shared
    -Dgpl=false -Dlibmpv=true -Dcplayer=false
    -Dgl=enabled -Degl=enabled -Ddrm=enabled -Dgbm=enabled -Degl-drm=enabled -Dvaapi=enabled -Dvaapi-drm=enabled
    -Dx11=disabled -Dwayland=disabled -Dvulkan=disabled -Dvdpau=disabled -Dcaca=disabled -Dsixel=disabled
    -Dpulse=enabled -Dalsa=enabled -Dpipewire=disabled -Djack=disabled -Doss-audio=disabled -Dlcms2=enabled
    -Dlua=disabled -Djavascript=disabled -Dlibarchive=disabled -Dlibbluray=disabled -Ddvdnav=disabled -Dcdda=disabled
    -Ddvbin=disabled -Drubberband=disabled -Dvapoursynth=disabled -Dsdl2-audio=disabled -Dsdl2-video=disabled
    -Dsdl2-gamepad=disabled -Dopenal=disabled -Dmanpage-build=disabled -Dhtml-build=disabled -Dpdf-build=disabled
)
meson setup build "${MPV_FLAGS[@]}"
meson compile -C build
meson install -C build

# --- Collect libmpv and every library it needs, except the ones that belong to the computer ---
# (C/C++ runtime, graphics driver, VA-API, display, sound server, systemd/dbus): those must match the computer.
SYSTEM='^(linux-vdso|ld-linux|libc\.|libm\.|libmvec|libpthread|libdl\.|librt\.|libresolv|libstdc\+\+|libgcc_s|libGL|libEGL|libOpenGL|libgbm|libdrm|libva|libX|libxcb|libwayland|libasound|libpulse|libpipewire|libdbus|libsystemd|libudev|libvulkan|libcap\.|libselinux|libz\.)'
LIBMPV=$(readlink -f "$PREFIX/lib/libmpv.so")
declare -A seen
queue=("$LIBMPV")
while [ ${#queue[@]} -gt 0 ]; do
    lib=${queue[0]}; queue=("${queue[@]:1}")
    name=$(basename "$lib")
    [ -n "${seen[$name]:-}" ] && continue
    seen[$name]=1
    cp -L "$lib" "$OUT/$name"
    # Its direct needs, resolved the way the loader would (ldd of the same file).
    while read -r need path; do
        [[ "$need" =~ $SYSTEM ]] && continue
        [ -z "$path" ] || [ ! -f "$path" ] && { echo "Can't find $need (needed by $name)"; exit 1; }
        queue+=("$path")
    done < <(for n in $(objdump -p "$lib" | awk '/NEEDED/{print $2}'); do
                 echo "$n $(LD_LIBRARY_PATH="$PREFIX/lib" ldd "$lib" | awk -v n="$n" '$1==n{print $3}')"
             done)
done
# The libraries find each other in their own folder. Huefin loads libmpv.so.2 by its full path.
[ "$(basename "$LIBMPV")" = libmpv.so.2 ] || mv "$OUT/$(basename "$LIBMPV")" "$OUT/libmpv.so.2"
for f in "$OUT"/*.so*; do patchelf --set-rpath '$ORIGIN' "$f"; done

# --- Record what's inside: versions, licences and where each part's source is ---
{
    echo "Huefin Engine for Linux (libmpv), LGPL build"
    echo "Built $(date -u +%Y-%m-%dT%H:%MZ) by desktop/packaging/build-libmpv-linux.sh on $(. /etc/os-release; echo "$PRETTY_NAME")."
    echo
    echo "mpv $MPV_VERSION   source: https://github.com/mpv-player/mpv/archive/refs/tags/v$MPV_VERSION.tar.gz"
    echo "  meson options: ${MPV_FLAGS[*]}"
    echo "FFmpeg $FFMPEG_VERSION   source: https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
    echo "  configure: ${FFMPEG_FLAGS[*]}"
    echo
    echo "Other libraries (from Ubuntu packages; source: the sources archive, or https://launchpad.net/ubuntu/+source/<package>/<version>):"
} > "$OUT/LIBMPV-BUILD-INFO.txt"
: > "$OUT/libs.tsv"
for f in "$OUT"/*.so*; do
    name=$(basename "$f")
    if [ -f "$PREFIX/lib/$name" ]; then
        case "$name" in
            libmpv*) printf '%s\tmpv\t%s\tLGPL-2.1-or-later\thttps://mpv.io\n' "$name" "$MPV_VERSION" ;;
            *) printf '%s\tffmpeg\t%s\tLGPL-2.1-or-later\thttps://ffmpeg.org\n' "$name" "$FFMPEG_VERSION" ;;
        esac >> "$OUT/libs.tsv"
        continue
    fi
    echo "== $name"
    sys=$(ldconfig -p | awk -v n="$name" '$1==n{print $NF; exit}')
    real=$(readlink -f "${sys:-/nonexistent}")
    pkg=
    for c in "$real" "$sys" "${real/#\/usr\/lib/\/lib}" "${sys/#\/lib/\/usr\/lib}" "*/$(basename "$real")" "*/$name"; do
        [ -n "$c" ] || continue
        pkg=$(dpkg -S "$c" 2>/dev/null | head -1 | cut -d: -f1) || true
        [ -n "$pkg" ] && break
    done
    [ -n "$pkg" ] || { echo "Which package has $name? ($sys -> $real)"; exit 1; }
    ver=$(dpkg-query -W -f='${Version}' "$pkg")
    src=$(dpkg-query -W -f='${source:Package}' "$pkg"); srcver=$(dpkg-query -W -f='${source:Version}' "$pkg")
    url=$(dpkg-query -W -f='${Homepage}' "$pkg")
    mkdir -p "$OUT/licenses/$pkg"
    cp -L "/usr/share/doc/$pkg/copyright" "$OUT/licenses/$pkg/copyright" || { echo "No copyright file for $pkg ($name)"; exit 1; }
    lic=$(grep -oE '^License: *[^ ]+' "$OUT/licenses/$pkg/copyright" | sed 's/^License: *//' | sort -u | paste -sd' ' -) || true
    if [ -z "$lic" ]; then   # not a machine-readable copyright file: name the licences it mentions
        lic=$(grep -oE 'Lesser General Public|Library General Public|GNU General Public|Mozilla Public|MIT|BSD|ISC|zlib|Apache' "/usr/share/doc/$pkg/copyright" \
              | sed 's/Lesser General Public\|Library General Public/LGPL/; s/GNU General Public/GPL/; s/Mozilla Public/MPL/' | sort -u | paste -sd' ' -) || true
    fi
    printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$pkg" "$ver" "$lic" "$url" >> "$OUT/libs.tsv"
    echo "  $name  <- $pkg $ver  [$lic]  $url  (source package: $src $srcver)" >> "$OUT/LIBMPV-BUILD-INFO.txt"
    # Exact source of the (L)GPL/MPL libraries goes with the engine's sources.
    if grep -qE 'GPL|MPL' <<<"$lic" && [ ! -d "$SRC_OUT/$src-$srcver" ]; then
        mkdir -p "$SRC_OUT/$src-$srcver"
        (cd "$SRC_OUT/$src-$srcver" && apt-get source --download-only "$src=$srcver") || { echo "No source for $src $srcver (needed: $name is $lic)"; exit 1; }
    fi
done
echo >> "$OUT/LIBMPV-BUILD-INFO.txt"
echo "Licence texts of these libraries: the licenses folder next to this file." >> "$OUT/LIBMPV-BUILD-INFO.txt"
ls -la "$SRC_OUT"
cat "$OUT/LIBMPV-BUILD-INFO.txt"
ls -la "$OUT"
