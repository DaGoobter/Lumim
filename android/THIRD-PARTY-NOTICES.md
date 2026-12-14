# Third-party notices: Huefin for Android

Huefin © 2026 DaGoobter, licensed under PolyForm Noncommercial 1.0.0 (see [LICENSE](../LICENSE)).

Huefin's own code is source-available for noncommercial use (not open source). It is built with the open-source parts below, made by other people; each keeps its own licence, and nothing in Huefin's licence limits the rights those licences give you. For the parts under the GNU LGPL you may modify them, use your modified version with Huefin, and reverse-engineer Huefin as far as needed to debug such changes. The app shows the same list, with the full licence texts, in **Settings → About → Open-source licences**; the texts are also in [app/src/main/assets/licences](app/src/main/assets/licences).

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
| Jetpack Compose (UI, Foundation, Animation, Runtime, Material 3, Material icons, adaptive layouts) | BOM 2024.12.01 (Compose 1.7.6, Material 3 1.3.1) | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx/releases/compose |
| AndroidX Media3 (ExoPlayer, HLS, UI, Session, OkHttp data source, Cast, Decoder, Extractor) | 1.5.1 | Apache 2.0 | Copyright The Android Open Source Project | https://github.com/androidx/media |
| AndroidX Activity, AppCompat, Core, Fragment, Emoji2 | Activity 1.9.3, AppCompat 1.7.0, Core 1.15.0, Fragment 1.5.4, Emoji2 1.3.0 | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx |
| AndroidX Lifecycle and Navigation | Lifecycle 2.8.7, Navigation 2.8.5 | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx |
| AndroidX WorkManager, Room and SQLite | WorkManager 2.10.0, Room 2.6.1, SQLite 2.4.0 | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx |
| AndroidX Window, Palette, Media, MediaRouter | Window 1.3.0, Palette 1.0.0, Media 1.7.0, MediaRouter 1.7.0 | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx |
| Other AndroidX support libraries (Annotation, Collection, Arch Core, Concurrent, SavedState, Startup, Tracing, Profile Installer, RecyclerView, VectorDrawable, Graphics Path and others) | various (each listed in THIRD-PARTY-NOTICES.md) | Apache 2.0 | Copyright The Android Open Source Project | https://developer.android.com/jetpack/androidx |
| Kotlin standard library | 2.1.0 | Apache 2.0 | Copyright JetBrains s.r.o. and Kotlin Programming Language contributors | https://kotlinlang.org |
| kotlinx.coroutines | 1.9.0 | Apache 2.0 | Copyright JetBrains s.r.o. and Kotlin Programming Language contributors | https://github.com/Kotlin/kotlinx.coroutines |
| kotlinx.serialization | 1.7.3 | Apache 2.0 | Copyright JetBrains s.r.o. and Kotlin Programming Language contributors | https://github.com/Kotlin/kotlinx.serialization |
| JetBrains Java Annotations | 23.0.0 | Apache 2.0 | Copyright JetBrains s.r.o. | https://github.com/JetBrains/java-annotations |
| OkHttp | 4.12.0 | Apache 2.0 | Copyright Square, Inc. | https://square.github.io/okhttp/ |
| Okio | 3.9.0 | Apache 2.0 | Copyright Square, Inc. | https://square.github.io/okio/ |
| Coil | 2.7.0 | Apache 2.0 | Copyright Coil Contributors | https://coil-kt.github.io/coil/ |
| Accompanist Drawable Painter | 0.32.0 | Apache 2.0 | Copyright The Android Open Source Project | https://github.com/google/accompanist |
| Guava (with failureaccess and listenablefuture) | 33.3.1-android | Apache 2.0 | Copyright The Guava Authors | https://github.com/google/guava |
| Firebase encoders and Google Data Transport (used by Play services) | encoders 17.0.0, encoders-json 18.0.0, encoders-proto 16.0.0, transport 3.0.0 / 3.1.3 | Apache 2.0 | Copyright Google LLC | https://github.com/firebase/firebase-android-sdk |
| javax.inject | 1 | Apache 2.0 | Copyright The JSR-330 Expert Group | https://github.com/javax-inject/javax-inject |
| Google Play services Cast framework (with Play services Base, Basement, Cast, Flags, Tasks) | Cast 22.0.0, Base 18.5.0, Basement 18.4.0, Flags 18.1.0, Tasks 18.2.0 | Android Software Development Kit License (not open source) | Copyright Google LLC | https://developers.google.com/cast |

## Font

| Part | Version | Licence | Copyright | Project |
|---|---|---|---|---|
| Sora | 2.0 | SIL Open Font License 1.1 | Copyright 2019 The Sora Project Authors | https://github.com/sora-xor/sora-font |

## Every Java/Kotlin library in the APK

As resolved by Gradle (`releaseRuntimeClasspath`) for this build, with the licence each declares on Maven (printed by scripts/licence-check.sh on every build). javax.inject declares none in its POM; it is Apache 2.0.

| Library | Licence |
|---|---|
| androidx.activity:activity:1.9.3 | The Apache Software License, Version 2.0 |
| androidx.activity:activity-compose:1.9.3 | The Apache Software License, Version 2.0 |
| androidx.activity:activity-ktx:1.9.3 | The Apache Software License, Version 2.0 |
| androidx.annotation:annotation:1.9.1 | The Apache Software License, Version 2.0 |
| androidx.annotation:annotation-experimental:1.4.1 | The Apache Software License, Version 2.0 |
| androidx.annotation:annotation-jvm:1.9.1 | The Apache Software License, Version 2.0 |
| androidx.appcompat:appcompat:1.7.0 | The Apache Software License, Version 2.0 |
| androidx.appcompat:appcompat-resources:1.7.0 | The Apache Software License, Version 2.0 |
| androidx.arch.core:core-common:2.2.0 | The Apache Software License, Version 2.0 |
| androidx.arch.core:core-runtime:2.2.0 | The Apache Software License, Version 2.0 |
| androidx.autofill:autofill:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.collection:collection:1.4.4 | The Apache Software License, Version 2.0 |
| androidx.collection:collection-jvm:1.4.4 | The Apache Software License, Version 2.0 |
| androidx.collection:collection-ktx:1.4.4 | The Apache Software License, Version 2.0 |
| androidx.compose:compose-bom:2024.12.01 | The Apache Software License, Version 2.0 |
| androidx.compose.animation:animation:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.animation:animation-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.animation:animation-core:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.animation:animation-core-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.foundation:foundation:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.foundation:foundation-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.foundation:foundation-layout:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.foundation:foundation-layout-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material:material-icons-core:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material:material-icons-core-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material:material-icons-extended:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material:material-icons-extended-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material:material-ripple:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material:material-ripple-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.material3:material3:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.compose.material3:material3-adaptive-navigation-suite:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.compose.material3:material3-adaptive-navigation-suite-android:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.compose.material3:material3-android:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.compose.material3:material3-window-size-class:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.compose.material3:material3-window-size-class-android:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.compose.material3.adaptive:adaptive:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.compose.material3.adaptive:adaptive-android:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.compose.runtime:runtime:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.runtime:runtime-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.runtime:runtime-saveable:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.runtime:runtime-saveable-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-geometry:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-geometry-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-graphics:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-graphics-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-text:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-text-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-tooling-preview:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-tooling-preview-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-unit:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-unit-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-util:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.compose.ui:ui-util-android:1.7.6 | The Apache Software License, Version 2.0 |
| androidx.concurrent:concurrent-futures:1.1.0 | The Apache Software License, Version 2.0 |
| androidx.concurrent:concurrent-futures-ktx:1.1.0 | The Apache Software License, Version 2.0 |
| androidx.core:core:1.15.0 | The Apache Software License, Version 2.0 |
| androidx.core:core-ktx:1.15.0 | The Apache Software License, Version 2.0 |
| androidx.cursoradapter:cursoradapter:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.customview:customview:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.customview:customview-poolingcontainer:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.documentfile:documentfile:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.drawerlayout:drawerlayout:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.emoji2:emoji2:1.3.0 | The Apache Software License, Version 2.0 |
| androidx.emoji2:emoji2-views-helper:1.3.0 | The Apache Software License, Version 2.0 |
| androidx.exifinterface:exifinterface:1.3.7 | The Apache Software License, Version 2.0 |
| androidx.fragment:fragment:1.5.4 | The Apache Software License, Version 2.0 |
| androidx.graphics:graphics-path:1.0.1 | The Apache Software License, Version 2.0 |
| androidx.interpolator:interpolator:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.legacy:legacy-support-core-utils:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-common:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-common-java8:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-common-jvm:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-livedata:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-livedata-core:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-livedata-core-ktx:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-process:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-runtime:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-runtime-android:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-runtime-compose:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-runtime-compose-android:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-runtime-ktx:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-runtime-ktx-android:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-service:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-viewmodel:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-viewmodel-android:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-viewmodel-compose:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-viewmodel-compose-android:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-viewmodel-ktx:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.lifecycle:lifecycle-viewmodel-savedstate:2.8.7 | The Apache Software License, Version 2.0 |
| androidx.loader:loader:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.localbroadcastmanager:localbroadcastmanager:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.media:media:1.7.0 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-cast:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-common:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-container:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-database:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-datasource:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-datasource-okhttp:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-decoder:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-exoplayer:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-exoplayer-hls:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-extractor:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-session:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.media3:media3-ui:1.5.1 | The Apache Software License, Version 2.0 |
| androidx.mediarouter:mediarouter:1.7.0 | The Apache Software License, Version 2.0 |
| androidx.navigation:navigation-common:2.8.5 | The Apache Software License, Version 2.0 |
| androidx.navigation:navigation-common-ktx:2.8.5 | The Apache Software License, Version 2.0 |
| androidx.navigation:navigation-compose:2.8.5 | The Apache Software License, Version 2.0 |
| androidx.navigation:navigation-runtime:2.8.5 | The Apache Software License, Version 2.0 |
| androidx.navigation:navigation-runtime-ktx:2.8.5 | The Apache Software License, Version 2.0 |
| androidx.palette:palette:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.palette:palette-ktx:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.print:print:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.profileinstaller:profileinstaller:1.3.1 | The Apache Software License, Version 2.0 |
| androidx.recyclerview:recyclerview:1.3.0 | The Apache Software License, Version 2.0 |
| androidx.resourceinspection:resourceinspection-annotation:1.0.1 | The Apache Software License, Version 2.0 |
| androidx.room:room-common:2.6.1 | The Apache Software License, Version 2.0 |
| androidx.room:room-ktx:2.6.1 | The Apache Software License, Version 2.0 |
| androidx.room:room-runtime:2.6.1 | The Apache Software License, Version 2.0 |
| androidx.savedstate:savedstate:1.2.1 | The Apache Software License, Version 2.0 |
| androidx.savedstate:savedstate-ktx:1.2.1 | The Apache Software License, Version 2.0 |
| androidx.sqlite:sqlite:2.4.0 | The Apache Software License, Version 2.0 |
| androidx.sqlite:sqlite-framework:2.4.0 | The Apache Software License, Version 2.0 |
| androidx.startup:startup-runtime:1.1.1 | The Apache Software License, Version 2.0 |
| androidx.tracing:tracing:1.2.0 | The Apache Software License, Version 2.0 |
| androidx.tracing:tracing-ktx:1.2.0 | The Apache Software License, Version 2.0 |
| androidx.vectordrawable:vectordrawable:1.1.0 | The Apache Software License, Version 2.0 |
| androidx.vectordrawable:vectordrawable-animated:1.1.0 | The Apache Software License, Version 2.0 |
| androidx.versionedparcelable:versionedparcelable:1.1.1 | The Apache Software License, Version 2.0 |
| androidx.viewpager:viewpager:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.window:window:1.3.0 | The Apache Software License, Version 2.0 |
| androidx.window:window-core:1.3.0 | The Apache Software License, Version 2.0 |
| androidx.window:window-core-android:1.3.0 | The Apache Software License, Version 2.0 |
| androidx.window.extensions.core:core:1.0.0 | The Apache Software License, Version 2.0 |
| androidx.work:work-runtime:2.10.0 | The Apache Software License, Version 2.0 |
| androidx.work:work-runtime-ktx:2.10.0 | The Apache Software License, Version 2.0 |
| com.google.accompanist:accompanist-drawablepainter:0.32.0 | The Apache Software License, Version 2.0 |
| com.google.android.datatransport:transport-api:3.0.0 | The Apache Software License, Version 2.0 |
| com.google.android.datatransport:transport-backend-cct:3.1.3 | The Apache Software License, Version 2.0 |
| com.google.android.datatransport:transport-runtime:3.1.3 | The Apache Software License, Version 2.0 |
| com.google.android.gms:play-services-base:18.5.0 | Android Software Development Kit License |
| com.google.android.gms:play-services-basement:18.4.0 | Android Software Development Kit License |
| com.google.android.gms:play-services-cast:22.0.0 | Android Software Development Kit License |
| com.google.android.gms:play-services-cast-framework:22.0.0 | Android Software Development Kit License |
| com.google.android.gms:play-services-flags:18.1.0 | Android Software Development Kit License |
| com.google.android.gms:play-services-tasks:18.2.0 | Android Software Development Kit License |
| com.google.firebase:firebase-encoders:17.0.0 | The Apache Software License, Version 2.0 |
| com.google.firebase:firebase-encoders-json:18.0.0 | The Apache Software License, Version 2.0 |
| com.google.firebase:firebase-encoders-proto:16.0.0 | The Apache Software License, Version 2.0 |
| com.google.guava:failureaccess:1.0.2 | The Apache Software License, Version 2.0 |
| com.google.guava:guava:33.3.1-android | Apache License, Version 2.0 |
| com.google.guava:listenablefuture:9999.0-empty-to-avoid-conflict-with-guava | The Apache Software License, Version 2.0 |
| com.squareup.okhttp3:okhttp:4.12.0 | The Apache Software License, Version 2.0 |
| com.squareup.okio:okio:3.9.0 | The Apache Software License, Version 2.0 |
| com.squareup.okio:okio-jvm:3.9.0 | The Apache Software License, Version 2.0 |
| io.coil-kt:coil:2.7.0 | The Apache License, Version 2.0 |
| io.coil-kt:coil-base:2.7.0 | The Apache License, Version 2.0 |
| io.coil-kt:coil-compose:2.7.0 | The Apache License, Version 2.0 |
| io.coil-kt:coil-compose-base:2.7.0 | The Apache License, Version 2.0 |
| javax.inject:javax.inject:1 | Apache 2.0 (not declared in its POM) |
| org.jetbrains:annotations:23.0.0 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlin:kotlin-bom:1.8.0 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlin:kotlin-stdlib:2.1.0 | The Apache License, Version 2.0 |
| org.jetbrains.kotlin:kotlin-stdlib-common:2.1.0 | The Apache License, Version 2.0 |
| org.jetbrains.kotlin:kotlin-stdlib-jdk7:1.9.0 | The Apache License, Version 2.0 |
| org.jetbrains.kotlin:kotlin-stdlib-jdk8:1.9.0 | The Apache License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-android:1.9.0 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-bom:1.9.0 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-core:1.9.0 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm:1.9.0 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-serialization-bom:1.7.3 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-serialization-core:1.7.3 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-serialization-core-jvm:1.7.3 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-serialization-json:1.7.3 | The Apache Software License, Version 2.0 |
| org.jetbrains.kotlinx:kotlinx-serialization-json-jvm:1.7.3 | The Apache Software License, Version 2.0 |

## Not open source

Google Play services (Cast) is included under Google's [Android Software Development Kit License](https://developer.android.com/studio/terms); it is listed above for completeness.
