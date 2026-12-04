package com.huefin.app.core

// Generated list of third-party parts in the Android app; keep in sync with android/THIRD-PARTY-NOTICES.md.

/** One third-party part: shown in Settings → Open-source licences. Licence texts are in assets/licences/. */
data class OpenSourceComponent(val group: String, val name: String, val version: String, val licence: String, val copyright: String,
                               val url: String, val licenceFiles: List<String>, val source: String? = null)

object OpenSource {
    const val COPYRIGHT = "Huefin © 2026 DaGoobter. All rights reserved."
    const val INTRO = "Huefin's own code is not open source. It is built with the open-source parts below, made by other people; each keeps its own licence, and nothing in Huefin's licence limits the rights those licences give you. For the parts under the GNU LGPL you may modify them, use your modified version with Huefin, and reverse-engineer Huefin as far as needed to debug such changes. Tap a part for its full licence."
    val groups: List<Pair<String, String?>> = listOf(
        "Huefin Engine (video player)" to "mpv and FFmpeg with the libraries they use, built without any GPL parts. They are separate libraries inside the app (libmpv.so, libav*.so, libsw*.so), so you may replace them with your own modified versions.",
        "Android player: FFmpeg audio decoder" to "Media3's FFmpeg extension, built from source against an FFmpeg with only audio decoders and no GPL parts (libffmpegJNI.so).",
        "Libraries" to null,
        "Font" to null,
    )
    val components: List<OpenSourceComponent> = listOf(
        OpenSourceComponent("Huefin Engine (video player)", "mpv (libmpv)", "0.41.0", "LGPL 2.1 or later", "Copyright the mpv developers, and MPlayer and mplayer2 contributors",
            "https://mpv.io", listOf("mpv-Copyright.txt", "LGPL-2.1.txt"), "Exact source: https://github.com/mpv-player/mpv/tree/v0.41.0, configured with -Dgpl=false. Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0)."),
        OpenSourceComponent("Huefin Engine (video player)", "FFmpeg (libavcodec, libavformat, libavutil, libavfilter, libavdevice, libswresample, libswscale)", "8.1", "LGPL 3 or later", "Copyright the FFmpeg developers",
            "https://ffmpeg.org", listOf("FFmpeg-LICENSE.md", "LGPL-3.0.txt", "GPL-3.0.txt"), "Exact source: https://github.com/FFmpeg/FFmpeg/tree/n8.1 (also https://ffmpeg.org/releases/ffmpeg-8.1.tar.xz), configured without --enable-gpl (with --enable-version3 for Mbed TLS). Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0)."),
        OpenSourceComponent("Huefin Engine (video player)", "libplacebo", "7.360.1", "LGPL 2.1 or later", "Copyright Niklas Haas and the libplacebo contributors",
            "https://code.videolan.org/videolan/libplacebo", listOf("LGPL-2.1.txt"), "Exact source: https://code.videolan.org/videolan/libplacebo/-/tree/v7.360.1 (statically linked into libmpv.so). Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0)."),
        OpenSourceComponent("Huefin Engine (video player)", "GNU FriBidi", "1.0.16", "LGPL 2.1 or later", "Copyright Behdad Esfahbod, Dov Grobgeld and the FriBidi contributors",
            "https://github.com/fribidi/fribidi", listOf("LGPL-2.1.txt"), "Exact source: https://github.com/fribidi/fribidi/tree/v1.0.16 (statically linked into libmpv.so). Built without GPL parts by https://github.com/DaGoobter/Lumim/blob/main/android/engine/build-libmpv-lgpl.sh from the libmpv-android v1.0.0 build scripts (https://github.com/jarnedemeulemeester/libmpv-android/tree/v1.0.0)."),
        OpenSourceComponent("Huefin Engine (video player)", "libmpv-android (JNI bridge, build scripts)", "1.0.0", "MIT", "Copyright (c) 2016 Ilya Zhuravlev, (c) 2016 sfan5, Jarne Demeulemeester",
            "https://github.com/jarnedemeulemeester/libmpv-android", listOf("libmpv-android-LICENSE.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "libass", "0.17.4", "ISC", "Copyright the libass contributors",
            "https://github.com/libass/libass", listOf("libass-COPYING.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "FreeType", "2.14.3", "FreeType License (FTL)", "Copyright The FreeType Project (www.freetype.org)",
            "https://freetype.org", listOf("FreeType-FTL.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "Fontconfig", "2.17.1", "MIT-style (Fontconfig licence)", "Copyright Keith Packard, Red Hat, Inc., Google LLC and the Fontconfig contributors",
            "https://www.freedesktop.org/wiki/Software/fontconfig/", listOf("fontconfig-COPYING.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "HarfBuzz", "14.1.0", "Old MIT", "Copyright Google, Inc., Red Hat, Inc. and the other HarfBuzz authors",
            "https://github.com/harfbuzz/harfbuzz", listOf("HarfBuzz-COPYING.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "libunibreak", "6.1", "zlib", "Copyright Wu Yongwei, Tom Hacohen, Petr Filipsky, Andreas Röver",
            "https://github.com/adah1972/libunibreak", listOf("libunibreak-LICENCE.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "Lua", "5.2.4", "MIT", "Copyright © 1994–2015 Lua.org, PUC-Rio",
            "https://www.lua.org", listOf("Lua-MIT.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "Mbed TLS", "3.6.6", "Apache 2.0 (offered as Apache 2.0 or GPL 2+; used under Apache 2.0)", "Copyright The Mbed TLS Contributors",
            "https://github.com/Mbed-TLS/mbedtls", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "dav1d", "1.5.3", "BSD 2-Clause", "Copyright © 2018-2025, VideoLAN and dav1d authors",
            "https://code.videolan.org/videolan/dav1d", listOf("dav1d-COPYING.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "libxml2", "2.15.2", "MIT", "Copyright © Daniel Veillard and the libxml2 contributors",
            "https://gitlab.gnome.org/GNOME/libxml2", listOf("libxml2-Copyright.txt")),
        OpenSourceComponent("Huefin Engine (video player)", "LLVM libc++ (from the Android NDK)", "NDK r29", "Apache 2.0 with LLVM exception", "Copyright the LLVM Project contributors",
            "https://libcxx.llvm.org", listOf("LLVM-Apache-2.0-exception.txt")),
        OpenSourceComponent("Android player: FFmpeg audio decoder", "Media3 FFmpeg decoder extension (decoder_ffmpeg)", "1.5.1", "Apache 2.0", "Copyright The Android Open Source Project",
            "https://github.com/androidx/media/tree/1.5.1/libraries/decoder_ffmpeg", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Android player: FFmpeg audio decoder", "FFmpeg (libavcodec, libavutil, libswresample; audio decoders only)", "6.0.1", "LGPL 2.1 or later", "Copyright the FFmpeg developers",
            "https://ffmpeg.org", listOf("FFmpeg-LICENSE.md", "LGPL-2.1.txt"), "Exact source: https://github.com/FFmpeg/FFmpeg/tree/n6.0.1 (also https://ffmpeg.org/releases/ffmpeg-6.0.1.tar.xz), configured without --enable-gpl by https://github.com/DaGoobter/Lumim/blob/main/android/ffmpeg-decoder/prepare.sh (statically linked into libffmpegJNI.so, whose own source is the Media3 extension above)."),
        OpenSourceComponent("Libraries", "Jetpack Compose (UI, Foundation, Material 3, Material icons, adaptive navigation suite, window size class)", "BOM 2024.12.01, Material 3 1.3.1", "Apache 2.0", "Copyright The Android Open Source Project",
            "https://developer.android.com/jetpack/androidx/releases/compose", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "AndroidX (Activity, AppCompat, Core, Lifecycle, Navigation, Window, Palette, WorkManager, MediaRouter, Room, Annotation and the other AndroidX libraries they use)", "see THIRD-PARTY-NOTICES.md", "Apache 2.0", "Copyright The Android Open Source Project",
            "https://developer.android.com/jetpack/androidx", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "AndroidX Media3 (ExoPlayer, HLS, UI, Session, OkHttp data source, Cast, Decoder)", "1.5.1", "Apache 2.0", "Copyright The Android Open Source Project",
            "https://github.com/androidx/media", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "Kotlin standard library", "2.1.0", "Apache 2.0", "Copyright JetBrains s.r.o. and Kotlin Programming Language contributors",
            "https://kotlinlang.org", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "kotlinx.coroutines", "1.9.0", "Apache 2.0", "Copyright JetBrains s.r.o. and Kotlin Programming Language contributors",
            "https://github.com/Kotlin/kotlinx.coroutines", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "kotlinx.serialization", "1.7.3", "Apache 2.0", "Copyright JetBrains s.r.o. and Kotlin Programming Language contributors",
            "https://github.com/Kotlin/kotlinx.serialization", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "OkHttp", "4.12.0", "Apache 2.0", "Copyright Square, Inc.",
            "https://square.github.io/okhttp/", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "Okio", "3.6.0", "Apache 2.0", "Copyright Square, Inc.",
            "https://square.github.io/okio/", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "Coil", "2.7.0", "Apache 2.0", "Copyright Coil Contributors",
            "https://coil-kt.github.io/coil/", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "Guava (with failureaccess and listenablefuture)", "33.3.1-android", "Apache 2.0", "Copyright The Guava Authors",
            "https://github.com/google/guava", listOf("Apache-2.0.txt")),
        OpenSourceComponent("Libraries", "Google Play services Cast framework (with the Play services libraries it uses)", "22.0.0", "Android Software Development Kit License (not open source)", "Copyright Google LLC",
            "https://developers.google.com/cast", listOf("Google-Play-services.txt")),
        OpenSourceComponent("Font", "Sora", "2.0", "SIL Open Font License 1.1", "Copyright 2019 The Sora Project Authors",
            "https://github.com/sora-xor/sora-font", listOf("OFL-Sora.txt")),
    )
}
