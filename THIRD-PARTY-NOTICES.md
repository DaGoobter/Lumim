# Third-party notices

Huefin © 2026 DaGoobter, licensed under PolyForm Noncommercial 1.0.0 (see [LICENSE](LICENSE)).

Huefin's own code is source-available for noncommercial use (not open source), and the apps are built with open-source parts made by other people. Each part
keeps its own licence, listed below. **Nothing in Huefin's licence limits the rights these licences give you.** In
particular, for the libraries under the GNU LGPL (mpv, FFmpeg and the others marked LGPL) you may modify the library,
use your modified version with Huefin, and reverse-engineer Huefin as far as needed to debug such changes.

Each app also lists these, with the full licence texts, in **Settings → Open-source licences**.

- [iPhone, iPad and Apple TV](#iphone-ipad-and-apple-tv)
- [Roku](#roku)
- [LG TVs (webOS)](#lg-tvs-webos)
- Android: [android/THIRD-PARTY-NOTICES.md](android/THIRD-PARTY-NOTICES.md)
- Windows and Linux: [apps/desktop/THIRD-PARTY-NOTICES.md](apps/desktop/THIRD-PARTY-NOTICES.md)

The full licence texts bundled in the iPhone, iPad and Apple TV apps are in [Lumen/Licenses](Lumen/Licenses).

## iPhone, iPad and Apple TV

The video engine (mpv and FFmpeg, with the libraries they use) comes from
[MPVKit 1.1.0-n9.0.2](https://github.com/mpvkit/MPVKit/releases/tag/1.1.0-n9.0.2), its standard **LGPL** edition
(the `MPVKit` product, not `MPVKit-GPL`). The compiled libraries confirm it: FFmpeg reports
`libavcodec license: LGPL version 3 or later` and was configured without `--enable-gpl`, and libmpv was configured with
`-Dgpl=false`. The Samba library (GPL), which only the GPL edition contains, is not included.

These libraries are linked into the app itself. Their exact source code is available from the addresses below; the
build scripts and the three small mpv patches MPVKit applies are in the
[MPVKit 1.1.0-n9.0.2 source](https://github.com/mpvkit/MPVKit/archive/refs/tags/1.1.0-n9.0.2.tar.gz).

| Part | Version | Licence | Copyright | Source |
|---|---|---|---|---|
| mpv (libmpv) | 0.41.0 | LGPL 2.1 or later | the mpv developers, and MPlayer and mplayer2 contributors | [v0.41.0](https://github.com/mpv-player/mpv/releases/tag/v0.41.0) |
| FFmpeg (libavcodec, libavformat, libavutil, libavfilter, libavdevice, libswresample, libswscale) | n9.0.2 | LGPL 3 or later | the FFmpeg developers | [n9.0.2](https://github.com/FFmpeg/FFmpeg/releases/tag/n9.0.2), [ffmpeg.org/releases](https://ffmpeg.org/releases/) |
| MPVKit | 1.1.0-n9.0.2 | LGPL 3 | the MPVKit contributors | [1.1.0-n9.0.2](https://github.com/mpvkit/MPVKit/releases/tag/1.1.0-n9.0.2) |
| libplacebo | 7.360.1 | LGPL 2.1 or later | Niklas Haas and contributors | [v7.360.1](https://github.com/haasn/libplacebo/releases/tag/v7.360.1) |
| FriBidi | 1.0.16 | LGPL 2.1 or later | Behdad Esfahbod, Dov Grobgeld and contributors | [v1.0.16](https://github.com/fribidi/fribidi/releases/tag/v1.0.16) |
| libbluray | 1.4.0 | LGPL 2.1 or later | the libbluray authors (VideoLAN) | [1.4.0](https://code.videolan.org/videolan/libbluray/-/tags/1.4.0) |
| GnuTLS | 3.8.11 | LGPL 2.1 or later | Free Software Foundation, Inc. and the GnuTLS authors | [gnupg.org](https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/) |
| Nettle (with hogweed) | 3.10 | LGPL 3 or later (offered as LGPL 3+ or GPL 2+; used under LGPL 3+) | Niels Möller and contributors | [ftp.gnu.org/gnu/nettle](https://ftp.gnu.org/gnu/nettle/) |
| GNU MP (GMP) | 6.2.1 | LGPL 3 or later (offered as LGPL 3+ or GPL 2+; used under LGPL 3+) | Free Software Foundation, Inc. | [gmplib.org](https://gmplib.org/download/gmp/) |
| uchardet | 0.0.8 | LGPL 2.1 or later (offered as MPL 1.1, GPL 2+ or LGPL 2.1+; used under LGPL 2.1+) | Netscape Communications Corporation and contributors | [v0.0.8](https://gitlab.freedesktop.org/uchardet/uchardet/-/tags/v0.0.8) |
| libass | 0.17.5 | ISC | libass contributors | [github.com/libass/libass](https://github.com/libass/libass) |
| FreeType | 2.14.3 | FreeType License (offered as FTL or GPL 2; used under FTL) | The FreeType Project | [freetype.org](https://freetype.org) |
| HarfBuzz | 14.2.0 | "Old MIT" | Google, Inc. and the other HarfBuzz authors | [github.com/harfbuzz/harfbuzz](https://github.com/harfbuzz/harfbuzz) |
| libunibreak | 6.1 | zlib | Wu Yongwei, Tom Hacohen, Petr Filipsky, Andreas Röver | [github.com/adah1972/libunibreak](https://github.com/adah1972/libunibreak) |
| dav1d | 1.5.3 | BSD 2-Clause | VideoLAN and dav1d authors | [code.videolan.org/videolan/dav1d](https://code.videolan.org/videolan/dav1d) |
| uavs3d | 1.0 | BSD 3-Clause | Peking University Shenzhen Graduate School, Peng Cheng Laboratory, Guangdong Bohua UHD Innovation Corporation | [github.com/uavs3/uavs3d](https://github.com/uavs3/uavs3d) |
| libdovi (includes Rust standard library and crates: MIT and/or Apache 2.0) | 3.3.2 | MIT | quietvoid | [github.com/quietvoid/dovi_tool](https://github.com/quietvoid/dovi_tool) |
| Little CMS (lcms2) | 2.17 | MIT | Marti Maria Saguer | [littlecms.com](https://www.littlecms.com) |
| MoltenVK (includes SPIRV-Cross and the Vulkan headers) | 1.4.2 | Apache 2.0 | The Brenwill Workshop Ltd., The Khronos Group Inc. | [github.com/KhronosGroup/MoltenVK](https://github.com/KhronosGroup/MoltenVK) |
| shaderc (includes glslang: BSD 3-Clause and others; SPIRV-Tools: Apache 2.0) | 2025.5 | Apache 2.0 | Google Inc., The Khronos Group Inc. and others | [github.com/google/shaderc](https://github.com/google/shaderc) |
| OpenSSL | 3.3.5 | Apache 2.0 | The OpenSSL Project Authors | [openssl.org](https://www.openssl.org) |

The MPVKit build scripts for each library are also published by the MPVKit project (for example
[libplacebo-build](https://github.com/mpvkit/libplacebo-build), [gnutls-build](https://github.com/mpvkit/gnutls-build),
[libass-build](https://github.com/mpvkit/libass-build)).

Other parts:

| Part | Version | Licence | Copyright | In | Source |
|---|---|---|---|---|---|
| ZIPFoundation | 0.9.x | MIT | Thomas Zoechling | iPhone, iPad | [github.com/weichsel/ZIPFoundation](https://github.com/weichsel/ZIPFoundation) |
| Google Cast SDK | 4.8.x | Google APIs Terms of Service (not open source) | Google LLC | iPhone, iPad | [developers.google.com/cast](https://developers.google.com/cast), packaged by [SRGSSR/google-cast-sdk](https://github.com/SRGSSR/google-cast-sdk) |
| Sora (typeface) | 2.0 | SIL Open Font License 1.1 | 2019 The Sora Project Authors | iPhone, iPad, Apple TV | [github.com/sora-xor/sora-font](https://github.com/sora-xor/sora-font) |
| Bricolage Grotesque (typeface) | Google Fonts | SIL Open Font License 1.1 | 2022 The Bricolage Grotesque Project Authors | Apple TV (added by the build) | [github.com/ateliertriay/bricolage](https://github.com/ateliertriay/bricolage) |

The Home Screen widgets, the Live Activity and the Apple TV Top Shelf use no third-party code.

## Roku

| Part | Version | Licence | Copyright | Source |
|---|---|---|---|---|
| Sora (typeface) | 2.0 | SIL Open Font License 1.1 | 2019 The Sora Project Authors | [github.com/sora-xor/sora-font](https://github.com/sora-xor/sora-font) |

Licence text: [roku/fonts/Sora-OFL.txt](roku/fonts/Sora-OFL.txt). Everything else the Roku app uses (video player,
screens, networking) is part of the Roku itself.

## LG TVs (webOS)

The webOS app has no npm packages: it is compiled from its own TypeScript, and its small service uses only Node.js's
built-in modules and webOS's own `webos-service`, which the TV provides.

| Part | Version | Licence | Copyright | Source |
|---|---|---|---|---|
| Sora (typeface) | 2.0 | SIL Open Font License 1.1 | 2019 The Sora Project Authors | [github.com/sora-xor/sora-font](https://github.com/sora-xor/sora-font) |
| TypeScript helper functions (`__extends`, `__read`, `__values`, written into `app.js` by the compiler) | TypeScript 6.0 | 0BSD (as published in tslib) | Microsoft Corporation | [github.com/microsoft/tslib](https://github.com/microsoft/tslib) |

Licence text: [webos/app/fonts/Sora-OFL.txt](webos/app/fonts/Sora-OFL.txt).

## Trademarks

Dolby, Dolby Vision, Dolby Atmos and the double-D symbol are trademarks of Dolby Laboratories Licensing Corporation; DTS is a trademark of DTS, Inc. Huefin is not made, endorsed or certified by Dolby or DTS. It names these formats only to tell you what a file contains and how your device will play it.
