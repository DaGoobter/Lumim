import Foundation

/// The open-source parts Huefin for iPhone, iPad and Apple TV is built with, and their licences.
/// Shown in Settings → Open-source licences. Keep in step with THIRD-PARTY-NOTICES.md at the top of the repository.
/// The full licence texts are the OSL-*.txt files next to this one (copied into the app).
struct OpenSourceComponent: Identifiable, Hashable {
    let name: String
    let version: String
    let license: String
    let copyright: String
    let url: String
    /// Where the exact source code of the version in Huefin can be downloaded (LGPL parts).
    var source: String? = nil
    /// Anything else worth knowing (what it does in Huefin, how it was built).
    var note: String? = nil
    /// Licence-text files in the app bundle (OSL-*.txt without the extension), shown one after another.
    let texts: [String]
    var iPhoneOnly = false
    var id: String { name }

    /// The full text shown when the entry is opened.
    var fullText: String {
        var parts: [String] = []
        var head = "\(name) \(version)\nLicence: \(license)\n\(copyright)\n\(url)"
        if let source { head += "\n\nSource code: \(source)" }
        if let note { head += "\n\n\(note)" }
        parts.append(head)
        for file in texts {
            if let path = Bundle.main.url(forResource: file, withExtension: "txt"),
               let text = try? String(contentsOf: path, encoding: .utf8) {
                parts.append(text)
            } else if file == "GoogleTerms" {
                parts.append("The Google Cast SDK is not open-source software. It is provided by Google under the Google APIs Terms of Service: https://developers.google.com/terms/")
            }
        }
        return parts.joined(separator: "\n\n────────────────────\n\n")
    }

    /// The full text in paragraphs, so long licences scroll smoothly (and, on Apple TV, a paragraph at a time).
    var paragraphs: [String] {
        fullText.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .newlines) }
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

enum OpenSourceLicenses {
    static let header = "Huefin © 2026 DaGoobter · PolyForm Noncommercial 1.0.0"
    static let intro = "Huefin's own code may be read, built and used for any noncommercial purpose (PolyForm Noncommercial 1.0.0); it may not be sold, and the Huefin name and logo are reserved. It is built with the open-source parts below, each under its own licence. Nothing in Huefin's licence limits the rights these licences give you. For the LGPL libraries (mpv, FFmpeg and others) you may modify them and use your modified version with Huefin, and reverse-engineer Huefin to debug such changes."
    static let trademarks = "Dolby, Dolby Vision, Dolby Atmos and the double-D symbol are trademarks of Dolby Laboratories Licensing Corporation; DTS is a trademark of DTS, Inc. Huefin is not made, endorsed or certified by Dolby or DTS. It names these formats only to tell you what a file contains and how your device will play it."

    private static let mpvkitRelease = "https://github.com/mpvkit/MPVKit/releases/tag/1.1.0-n9.0.2"
    private static let viaMPVKit = "Built for Huefin by MPVKit 1.1.0-n9.0.2 (https://github.com/mpvkit/MPVKit), its standard LGPL edition (not MPVKit-GPL)."

    /// Everything in this app (Apple TV leaves out the iPhone and iPad-only parts).
    static var components: [OpenSourceComponent] {
        var list = all
        #if os(tvOS)
        list.removeAll { $0.iPhoneOnly }
        if Bundle.main.url(forResource: "BricolageGrotesque", withExtension: "ttf") != nil {
            list.append(OpenSourceComponent(
                name: "Bricolage Grotesque", version: "(Google Fonts)", license: "SIL Open Font License 1.1",
                copyright: "Copyright 2022 The Bricolage Grotesque Project Authors",
                url: "https://github.com/ateliertriay/bricolage", texts: ["OSL-BricolageGrotesque"]))
        }
        #endif
        return list
    }

    private static let all: [OpenSourceComponent] = [
        OpenSourceComponent(
            name: "mpv (libmpv)", version: "0.41.0", license: "GNU LGPL 2.1 or later",
            copyright: "Copyright the mpv developers, and MPlayer and mplayer2 contributors",
            url: "https://mpv.io",
            source: "https://github.com/mpv-player/mpv/releases/tag/v0.41.0, with MPVKit's three small patches and build scripts in \(mpvkitRelease)",
            note: "The Huefin Engine's player. Built with -Dgpl=false (the LGPL build). " + viaMPVKit,
            texts: ["OSL-mpv", "OSL-LGPL-2.1"]),
        OpenSourceComponent(
            name: "FFmpeg", version: "n9.0.2", license: "GNU LGPL 3 or later",
            copyright: "Copyright the FFmpeg developers",
            url: "https://ffmpeg.org",
            source: "https://github.com/FFmpeg/FFmpeg/releases/tag/n9.0.2 (also https://ffmpeg.org/releases/), with the build settings in \(mpvkitRelease)",
            note: "libavcodec, libavformat, libavutil, libavfilter, libavdevice, libswresample and libswscale. Built without --enable-gpl and with --enable-version3 (so LGPL 3). " + viaMPVKit,
            texts: ["OSL-FFmpeg", "OSL-LGPL-3.0", "OSL-GPL-3.0"]),
        OpenSourceComponent(
            name: "MPVKit", version: "1.1.0-n9.0.2", license: "GNU LGPL 3",
            copyright: "Copyright the MPVKit contributors",
            url: "https://github.com/mpvkit/MPVKit",
            source: mpvkitRelease,
            note: "Packages mpv, FFmpeg and the libraries below for Apple devices.",
            texts: ["OSL-LGPL-3.0", "OSL-GPL-3.0"]),
        OpenSourceComponent(
            name: "libplacebo", version: "7.360.1", license: "GNU LGPL 2.1 or later",
            copyright: "Copyright Niklas Haas and the libplacebo contributors",
            url: "https://code.videolan.org/videolan/libplacebo",
            source: "https://github.com/haasn/libplacebo/releases/tag/v7.360.1 (built by https://github.com/mpvkit/libplacebo-build/releases/tag/7.360.1)",
            texts: ["OSL-LGPL-2.1"]),
        OpenSourceComponent(
            name: "FriBidi", version: "1.0.16", license: "GNU LGPL 2.1 or later",
            copyright: "Copyright Behdad Esfahbod, Dov Grobgeld and the FriBidi contributors",
            url: "https://github.com/fribidi/fribidi",
            source: "https://github.com/fribidi/fribidi/releases/tag/v1.0.16 (built by https://github.com/mpvkit/libass-build/releases/tag/0.17.5)",
            texts: ["OSL-LGPL-2.1"]),
        OpenSourceComponent(
            name: "libbluray", version: "1.4.0", license: "GNU LGPL 2.1 or later",
            copyright: "Copyright the libbluray authors (VideoLAN)",
            url: "https://www.videolan.org/developers/libbluray.html",
            source: "https://code.videolan.org/videolan/libbluray/-/tags/1.4.0 (built by https://github.com/mpvkit/libbluray-build/releases/tag/1.4.0)",
            texts: ["OSL-LGPL-2.1"]),
        OpenSourceComponent(
            name: "GnuTLS", version: "3.8.11", license: "GNU LGPL 2.1 or later",
            copyright: "Copyright the Free Software Foundation, Inc. and the GnuTLS authors",
            url: "https://gnutls.org",
            source: "https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/ (built by https://github.com/mpvkit/gnutls-build/releases/tag/3.8.11)",
            texts: ["OSL-LGPL-2.1"]),
        OpenSourceComponent(
            name: "Nettle (with hogweed)", version: "3.10", license: "GNU LGPL 3 or later (Nettle is offered under LGPL 3+ or GPL 2+; Huefin uses it under LGPL 3+)",
            copyright: "Copyright Niels Möller and the Nettle contributors",
            url: "https://www.lysator.liu.se/~nisse/nettle/",
            source: "https://ftp.gnu.org/gnu/nettle/ (built by https://github.com/mpvkit/gnutls-build/releases/tag/3.8.11)",
            texts: ["OSL-LGPL-3.0", "OSL-GPL-3.0"]),
        OpenSourceComponent(
            name: "GNU MP (GMP)", version: "6.2.1", license: "GNU LGPL 3 or later (GMP is offered under LGPL 3+ or GPL 2+; Huefin uses it under LGPL 3+)",
            copyright: "Copyright the Free Software Foundation, Inc.",
            url: "https://gmplib.org",
            source: "https://gmplib.org/download/gmp/ (built by https://github.com/mpvkit/gnutls-build/releases/tag/3.8.11)",
            texts: ["OSL-LGPL-3.0", "OSL-GPL-3.0"]),
        OpenSourceComponent(
            name: "uchardet", version: "0.0.8", license: "GNU LGPL 2.1 or later (uchardet is offered under MPL 1.1, GPL 2+ or LGPL 2.1+; Huefin uses it under LGPL 2.1+)",
            copyright: "Copyright Netscape Communications Corporation and the uchardet contributors",
            url: "https://www.freedesktop.org/wiki/Software/uchardet/",
            source: "https://gitlab.freedesktop.org/uchardet/uchardet/-/tags/v0.0.8 (built by https://github.com/mpvkit/libuchardet-build/releases/tag/0.0.8)",
            texts: ["OSL-LGPL-2.1"]),
        OpenSourceComponent(
            name: "libass", version: "0.17.5", license: "ISC License",
            copyright: "Copyright (C) 2006-2016 libass contributors",
            url: "https://github.com/libass/libass", texts: ["OSL-libass"]),
        OpenSourceComponent(
            name: "FreeType", version: "2.14.3", license: "The FreeType License (FTL)",
            copyright: "Portions of this software are copyright © 2025 The FreeType Project (https://freetype.org). All rights reserved.",
            url: "https://freetype.org", note: "FreeType is offered under the FreeType License or GPL 2; Huefin uses it under the FreeType License.",
            texts: ["OSL-FreeType"]),
        OpenSourceComponent(
            name: "HarfBuzz", version: "14.2.0", license: "\"Old MIT\" License",
            copyright: "Copyright © 2010-2022 Google, Inc. and the other HarfBuzz authors",
            url: "https://github.com/harfbuzz/harfbuzz", texts: ["OSL-HarfBuzz"]),
        OpenSourceComponent(
            name: "libunibreak", version: "6.1", license: "zlib License",
            copyright: "Copyright (C) Wu Yongwei, Tom Hacohen, Petr Filipsky, Andreas Röver",
            url: "https://github.com/adah1972/libunibreak", texts: ["OSL-libunibreak"]),
        OpenSourceComponent(
            name: "dav1d", version: "1.5.3", license: "BSD 2-Clause License",
            copyright: "Copyright © 2018-2025, VideoLAN and dav1d authors",
            url: "https://code.videolan.org/videolan/dav1d", texts: ["OSL-dav1d"]),
        OpenSourceComponent(
            name: "uavs3d", version: "1.0", license: "BSD 3-Clause License",
            copyright: "Copyright (c) 2018-2022 Peking University Shenzhen Graduate School, Peng Cheng Laboratory, and Guangdong Bohua UHD Innovation Corporation",
            url: "https://github.com/uavs3/uavs3d", texts: ["OSL-uavs3d"]),
        OpenSourceComponent(
            name: "libdovi", version: "3.3.2", license: "MIT License",
            copyright: "Copyright (c) 2025 quietvoid",
            url: "https://github.com/quietvoid/dovi_tool",
            note: "Written in Rust; the compiled library also contains parts of the Rust standard library and Rust packages, which are under the MIT and/or Apache 2.0 licences.",
            texts: ["OSL-libdovi", "OSL-Apache-2.0"]),
        OpenSourceComponent(
            name: "Little CMS (lcms2)", version: "2.17", license: "MIT License",
            copyright: "Copyright (c) 2023 Marti Maria Saguer",
            url: "https://www.littlecms.com", texts: ["OSL-lcms2"]),
        OpenSourceComponent(
            name: "MoltenVK", version: "1.4.2", license: "Apache License 2.0",
            copyright: "Copyright (c) 2015-2025 The Brenwill Workshop Ltd. and The Khronos Group Inc.",
            url: "https://github.com/KhronosGroup/MoltenVK",
            note: "Includes SPIRV-Cross and the Vulkan headers (The Khronos Group Inc., Apache 2.0).",
            texts: ["OSL-Apache-2.0"]),
        OpenSourceComponent(
            name: "shaderc", version: "2025.5", license: "Apache License 2.0",
            copyright: "Copyright Google Inc. and The Khronos Group Inc.",
            url: "https://github.com/google/shaderc",
            note: "Includes glslang (The Khronos Group Inc., 3Dlabs, LunarG, Google and others: BSD 3-Clause and other licences, below) and SPIRV-Tools (The Khronos Group Inc., Apache 2.0).",
            texts: ["OSL-Apache-2.0", "OSL-glslang"]),
        OpenSourceComponent(
            name: "OpenSSL", version: "3.3.5", license: "Apache License 2.0",
            copyright: "Copyright (c) 1998-2025 The OpenSSL Project Authors",
            url: "https://www.openssl.org", texts: ["OSL-Apache-2.0"]),
        OpenSourceComponent(
            name: "ZIPFoundation", version: "0.9", license: "MIT License",
            copyright: "Copyright (c) 2017-2026 Thomas Zoechling",
            url: "https://github.com/weichsel/ZIPFoundation", texts: ["OSL-ZIPFoundation"], iPhoneOnly: true),
        OpenSourceComponent(
            name: "Google Cast SDK", version: "4.8", license: "Google APIs Terms of Service (not open source)",
            copyright: "Copyright Google LLC",
            url: "https://developers.google.com/cast",
            note: "Lets Huefin send video to Chromecast devices. Packaged for Swift by SRG SSR (https://github.com/SRGSSR/google-cast-sdk).",
            texts: ["GoogleTerms"], iPhoneOnly: true),
        OpenSourceComponent(
            name: "Sora", version: "2.0", license: "SIL Open Font License 1.1",
            copyright: "Copyright 2019 The Sora Project Authors",
            url: "https://github.com/sora-xor/sora-font", note: "Huefin's typeface.",
            texts: ["Sora-OFL"]),
    ]
}
