#!/bin/bash
# Fetches Media3's FFmpeg audio decoder extension (Apache-2.0) and builds the FFmpeg it needs under the LGPL.
#
# Media3's decoder_ffmpeg isn't published on Maven, so it is built here from source:
#   * Java + JNI code: https://github.com/androidx/media, tag $MEDIA3 (libraries/decoder_ffmpeg), Apache-2.0
#   * FFmpeg: https://github.com/FFmpeg/FFmpeg, tag $FFMPEG (6.0, the version Media3's README recommends), configured
#     like Media3's build_ffmpeg.sh: audio decoders only, and NO --enable-gpl / --enable-nonfree -> LGPL-2.1-or-later.
# Run it once before building the app (CI does). Needs git and the Android NDK (ANDROID_NDK_HOME).
set -euo pipefail
MEDIA3=1.5.1
FFMPEG=n6.0.1
DECODERS=(vorbis opus flac alac pcm_mulaw pcm_alaw mp3 amrnb amrwb aac ac3 eac3 dca mlp truehd)
ABIS=(arm64-v8a armeabi-v7a x86_64)
MIN_API=26
cd "$(dirname "$0")"
NDK=${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to the Android NDK}
TC="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"

if [ ! -f src/main/java/androidx/media3/decoder/ffmpeg/FfmpegLibrary.java ]; then
  rm -rf _media3
  git -c advice.detachedHead=false clone --depth 1 --branch "$MEDIA3" https://github.com/androidx/media _media3
  mkdir -p src/main
  cp -r _media3/libraries/decoder_ffmpeg/src/main/java _media3/libraries/decoder_ffmpeg/src/main/jni src/main/
  cp _media3/libraries/decoder_ffmpeg/proguard-rules.txt proguard-rules.txt
  rm -rf _media3
fi

FF=src/main/jni/ffmpeg
missing=0
for abi in "${ABIS[@]}"; do [ -f "$FF/android-libs/$abi/libavcodec.a" ] || missing=1; done
if [ "$missing" = 1 ]; then
  rm -rf "$FF"
  git -c advice.detachedHead=false clone --depth 1 --branch "$FFMPEG" https://github.com/FFmpeg/FFmpeg "$FF"
  rm -rf "$FF/.git"
  OPTS=(--target-os=android --enable-static --disable-shared --disable-doc --disable-programs --disable-everything
        --disable-avdevice --disable-avformat --disable-swscale --disable-postproc --disable-avfilter --disable-symver
        --enable-swresample --extra-ldexeflags=-pie --disable-v4l2-m2m --disable-vulkan
        --nm="$TC/llvm-nm" --ar="$TC/llvm-ar" --ranlib="$TC/llvm-ranlib" --strip="$TC/llvm-strip")
  for d in "${DECODERS[@]}"; do OPTS+=(--enable-decoder="$d"); done
  for abi in "${ABIS[@]}"; do
    case $abi in
      arm64-v8a) A=(--arch=aarch64 --cpu=armv8-a --cross-prefix="$TC/aarch64-linux-android$MIN_API-") ;;
      armeabi-v7a) A=(--arch=arm --cpu=armv7-a --cross-prefix="$TC/armv7a-linux-androideabi$MIN_API-"
                      --extra-cflags="-march=armv7-a -mfloat-abi=softfp" --extra-ldflags="-Wl,--fix-cortex-a8") ;;
      x86_64)    A=(--arch=x86_64 --cpu=x86-64 --cross-prefix="$TC/x86_64-linux-android$MIN_API-" --disable-asm) ;;
    esac
    (cd "$FF" && ./configure --libdir="android-libs/$abi" "${A[@]}" "${OPTS[@]}" && make -j"$(nproc)" && make install-libs && make clean)
  done
fi

# Prove it is the LGPL build (FFmpeg writes its licence into the library).
for abi in "${ABIS[@]}"; do
  lic=$(grep -a -o -E 'libavcodec license: [A-Za-z0-9 .]+' "$FF/android-libs/$abi/libavcodec.a" | head -1)
  echo "$abi: $lic"
  case "$lic" in *LGPL*) ;; *) echo "FFmpeg for the audio decoder is not LGPL" >&2; exit 1 ;; esac
done
