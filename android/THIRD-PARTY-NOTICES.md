# Third-party notices: Huefin for Android

Huefin © 2026 DaGoobter. All rights reserved (see [LICENSE](../LICENSE)).

Huefin's own code is not open source. It is built with the open-source parts below, made by other people; each keeps its own licence, and nothing in Huefin's licence limits the rights those licences give you. For the parts under the GNU LGPL you may modify them, use your modified version with Huefin, and reverse-engineer Huefin as far as needed to debug such changes. The app shows the same list, with the full licence texts, in **Settings → About → Open-source licences**; the texts are also in [app/src/main/assets/licences](app/src/main/assets/licences).

No part of the Android app is under the GPL. The two libraries that came with GPL builds are now built from source without their GPL parts:

- **Huefin Engine** (mpv + FFmpeg): the published `dev.jdtech.mpv:libmpv:1.0.0` was built with FFmpeg `--enable-gpl` and mpv's GPL features (GPL 3). [engine/build-libmpv-lgpl.sh](engine/build-libmpv-lgpl.sh) builds the same versions with FFmpeg without `--enable-gpl` and mpv with `-Dgpl=false`, and checks the result (`libavcodec license: LGPL version 3 or later`, no `gpl` in mpv's features).
- **FFmpeg audio decoder for Android's player**: Jellyfin's `org.jellyfin.media3:media3-ffmpeg-decoder` (GPL 3) is replaced by Media3's own `decoder_ffmpeg` extension, built by [ffmpeg-decoder/prepare.sh](ffmpeg-decoder/prepare.sh) against an FFmpeg without `--enable-gpl` (`libavcodec license: LGPL version 2.1 or later`).

Every build runs [scripts/licence-check.sh](scripts/licence-check.sh), which fails if any library in the APK reports a GPL licence.

## Huefin Engine (video player)

mpv and FFmpeg with the libraries they use, built without any GPL parts. They are separate libraries inside the app (libmpv.so, libav*.so, libsw*.so), so you may replace them with your own modified versions.

| Part | Version | Licence | Copyright | Project |
|---|---|---|---|---|
| mpv (libmpv) | 0.41.0 | LGPL 2.1 or later | Copyright the mpv developers, and MPlayer and mplayer2 contributors | https://mpv.io |
| FFmpeg (libavcodec, libavformat, libavutil, libavfilter, libavdevice, libswresample, libswscale) | 8.1 | LGPL 3 or later | Copyright the FFmpeg developers | https://ffmpeg.org |
| libplacebo | 7.360.1 | LGPL 2.1 or later | Copyright Niklas Haas and the libplacebo contributors | https://code.videolan.org/videolan/libplacebo |
| GNU FriBidi | 1.0.16 | LGPL 2.1 or later | Copyright Behdad Esfahbod, Dov Grobgeld and the FriBidi contributors | https://github.com/fribidi/fribidi |
| libmpv-android (JNI bridge, build scripts) | 1.0.0 | MIT | Copyright (c) 2016 Ilya Zhuravlev, (c) 2016 sfan5, Jarne Demeulemeester | https://github.com/jarnedemeulemeester/libmpv-android |
| libass | 0.17.4 | ISC | Copyright the libass contributors | https://github.com/libass/libass |
| FreeType | 2.14.3 | FreeType License (FTL) | Copyright The FreeType Project (www.freetype.org) | https://freetype.org |
| Fontconfig | 2.17.1 | MIT-style (Fontconfig licence) | Copyright Keith Packard, Red Hat, Inc., Google LLC and the Fontconfig contributors | https://www.freedesktop.org/wiki/Software/fontconfig/ |
| HarfBuzz | 14.1.0 | Old MIT | Copyright Google, Inc., Red Hat, Inc. and the other HarfBuzz authors | https://github.com/harfbuzz/harfbuzz |
| libunibreak | 6.1 | zlib | Copyright Wu Yongwei, Tom Hacohen, Petr Filipsky, Andreas Röver | https://github.com/adah1972/libunibreak |
| Lua | 5.2.4 | MIT | Copyright © 1994–2015 Lua.org, PUC-Rio | https://www.lua.org |
| Mbed TLS | 3.6.6 | Apache 2.0 (offered as Apache 2.0 or GPL 2+; used under Apache 2.0) | Copyright The Mbed TLS Contributors | https://github.com/Mbed-TLS/mbedtls |
| dav1d | 1.5.3 | BSD 2-Clause | Copyright © 2018-2025, VideoLAN and dav1d authors | https://code.videolan.org/videolan/dav1d |
| libxml2 | 2.15.2 | MIT | Copyright © Daniel Veillard and the libxml2 contributors | https://gitlab.gnome.org/GNOME/libxml2 |
| LLVM libc++ (from the Android NDK) | NDK r29 | Apache 2.0 with LLVM exception | Copyright the LLVM Project contributors | https://libcxx.llvm.org |

Where to get the exact source code of the LGPL parts:

- **mpv (libmpv)**: Exact source: https://github.com/mpv-player/mpv/tree/v0.41.0, configured with -Dgpl=false. Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0).
- **FFmpeg (libavcodec, libavformat, libavutil, libavfilter, libavdevice, libswresample, libswscale)**: Exact source: https://github.com/FFmpeg/FFmpeg/tree/n8.1 (also https://ffmpeg.org/releases/ffmpeg-8.1.tar.xz), configured without --enable-gpl (with --enable-version3 for Mbed TLS). Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0).
- **libplacebo**: Exact source: https://code.videolan.org/videolan/libplacebo/-/tree/v7.360.1 (statically linked into libmpv.so). Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0).
- **GNU FriBidi**: Exact source: https://github.com/fribidi/fribidi/tree/v1.0.16 (statically linked into libmpv.so). Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0).

## Android player: FFmpeg audio decoder

Media3's FFmpeg extension, built from source against an FFmpeg with only audio decoders and no GPL parts (libffmpegJNI.so).

| Part | Version | Licence | Copyright | Project |
|---|---|---|---|---|
| Media3 FFmpeg decoder extension (decoder_ffmpeg) | 1.5.1 | Apache 2.0 | Copyright The Android Open Source Project | https://github.com/androidx/media/tree/1.5.1/libraries/decoder_ffmpeg |
| FFmpeg (libavcodec, libavutil, libswresample; audio decoders only) | 6.0.1 | LGPL 2.1 or later | Copyright the FFmpeg developers | https://ffmpeg.org |

Where to get the exact source code of the LGPL parts:

- **FFmpeg (libavcodec, libavutil, libswresample; audio decoders only)**: Exact source: https://github.com/FFmpeg/FFmpeg/tree/n6.0.1 (also https://ffmpeg.org/releases/ffmpeg-6.0.1.tar.xz), configured without --enable-gpl by https://github.com/DaGoobter/Lumim/blob/main/android/ffmpeg-decoder/prepare.sh (statically linked into libffmpegJNI.so, whose own source is the Media3 extension above).

## Libraries

| Part | Version | Licence | Copyright | Project |
|---|---|---|---|---|
| Jetpack Compose (UI, Foundation, Material 3, Material icons, adaptive navigation suite, window size class) | BOM 2024.12.01, Material 3 1.3.1 | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx/releases/compose |
| AndroidX (Activity, AppCompat, Core, Lifecycle, Navigation, Window, Palette, WorkManager, MediaRouter, Room, Annotation and the other AndroidX libraries they use) | see THIRD-PARTY-NOTICES.md | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx |
| AndroidX Media3 (ExoPlayer, HLS, UI, Session, OkHttp data source, Cast, Decoder) | 1.5.1 | Apache 2.0 | Copyright The Android Open Source Project | https://github.com/androidx/media |
| Kotlin standard library | 2.1.0 | Apache 2.0 | Copyright JetBrains s.r.o. and Kotlin Programming Language contributors | https://kotlinlang.org |
| kotlinx.coroutines | 1.9.0 | Apache 2.0 | Copyright JetBrains s.r.o. and Kotlin Programming Language contributors | https://github.com/Kotlin/kotlinx.coroutines |
| kotlinx.serialization | 1.7.3 | Apache 2.0 | Copyright JetBrains s.r.o. and Kotlin Programming Language contributors | https://github.com/Kotlin/kotlinx.serialization |
| OkHttp | 4.12.0 | Apache 2.0 | Copyright Square, Inc. | https://square.github.io/okhttp/ |
| Okio | 3.6.0 | Apache 2.0 | Copyright Square, Inc. | https://square.github.io/okio/ |
| Coil | 2.7.0 | Apache 2.0 | Copyright Coil Contributors | https://coil-kt.github.io/coil/ |
| Guava (with failureaccess and listenablefuture) | 33.3.1-android | Apache 2.0 | Copyright The Guava Authors | https://github.com/google/guava |
| Google Play services Cast framework (with the Play services libraries it uses) | 22.0.0 | Android Software Development Kit License (not open source) | Copyright Google LLC | https://developers.google.com/cast |

## Font

| Part | Version | Licence | Copyright | Project |
|---|---|---|---|---|
| Sora | 2.0 | SIL Open Font License 1.1 | Copyright 2019 The Sora Project Authors | https://github.com/sora-xor/sora-font |

## Not open source

Google Play services (Cast) is included under Google's [Android Software Development Kit License](https://developer.android.com/studio/terms); it is listed above for completeness.
