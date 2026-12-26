import Foundation

/// Decides who plays a video: Apple's player (best for HDR, Dolby Vision, AirPlay, PiP) or the
/// Huefin Engine (mpv + libplacebo), which plays nearly any file as-is with HDR and Dolby Vision shown as intended.
enum PlaybackEngine: String, CaseIterable, Identifiable {
    case auto, apple, prism
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: return "Automatic"
        case .apple: return "Apple player only"
        case .prism: return "Huefin Engine always"
        }
    }
    static var current: PlaybackEngine {
        PlaybackEngine(rawValue: UserDefaults.standard.string(forKey: PlaybackPrefs.keys.engine) ?? "") ?? .auto
    }
}

struct Playability: Equatable {
    enum Kind: Equatable { case original, repackaged, prismEngine, converted, unknown }
    let kind: Kind
    let detail: String
    /// The server's reasons it couldn't send the original.
    var reasons: [String] = []
    /// The Huefin Engine's native core can play this file itself (real Dolby Vision, Atmos, PiP, no server work).
    var nativeOK = false

    var title: String {
        switch kind {
        case .original: return "Plays original"
        case .repackaged: return "Plays original quality"
        case .prismEngine: return "Plays original with Huefin Engine"
        case .converted: return "Server converts"
        case .unknown: return "Checking…"
        }
    }
    var symbol: String {
        switch kind {
        case .original, .repackaged: return "checkmark.seal.fill"
        case .prismEngine: return "sparkles"
        case .converted: return "arrow.triangle.2.circlepath"
        case .unknown: return "questionmark.circle"
        }
    }
}

enum EngineDecider {
    /// The server's reasons that mean "the original is too big for this connection".
    static let bitrateReasons: Set<String> = ["ContainerBitrateExceedsLimit", "VideoBitrateNotSupported", "AudioBitrateNotSupported"]

    /// Reasons the Huefin Engine can fix by playing the file itself. Bitrate limits need the server.
    static let engineFixable: Set<String> = [
        "ContainerNotSupported", "VideoCodecNotSupported", "AudioCodecNotSupported",
        "SubtitleCodecNotSupported", "VideoProfileNotSupported", "VideoLevelNotSupported",
        "AudioChannelsNotSupported", "AudioProfileNotSupported", "VideoRangeTypeNotSupported",
        "AnamorphicVideoNotSupported", "InterlacedVideoNotSupported", "VideoCodecTagNotSupported",
        "AudioSampleRateNotSupported", "AudioBitDepthNotSupported", "UnknownVideoStreamInfo",
        "UnknownAudioStreamInfo", "VideoFramerateNotSupported", "VideoBitDepthNotSupported",
        "RefFramesNotSupported", "VideoResolutionNotSupported",
    ]

    static func reasons(_ src: MediaSource) -> [String] {
        guard let t = src.transcodingUrl,
              let comps = URLComponents(string: "http://x" + (t.hasPrefix("/") ? t : "/" + t)) else { return [] }
        let raw = comps.queryItems?.first { $0.name.lowercased() == "transcodereasons" }?.value ?? ""
        return raw.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func friendly(_ reason: String) -> String {
        switch reason {
        case "ContainerNotSupported": return "file type"
        case "VideoCodecNotSupported", "VideoCodecTagNotSupported": return "video format"
        case "AudioCodecNotSupported", "AudioProfileNotSupported": return "audio format"
        case "SubtitleCodecNotSupported": return "subtitles"
        case "VideoRangeTypeNotSupported": return "HDR type"
        case "AudioChannelsNotSupported": return "surround channels"
        case "ContainerBitrateExceedsLimit", "VideoBitrateNotSupported", "AudioBitrateNotSupported":
            return "too big for your quality limit"
        case "VideoProfileNotSupported", "VideoLevelNotSupported", "VideoBitDepthNotSupported": return "video profile"
        case "VideoResolutionNotSupported": return "resolution"
        default: return reason.replacingOccurrences(of: "NotSupported", with: "").lowercased()
        }
    }

    /// The server's view of how this phone would play the item, plus whether the Huefin Engine helps.
    @MainActor private static var recent: [String: (Playability, Date)] = [:]

    static func playability(for item: BaseItem, client: JellyfinClient, maxBitrate: Int,
                            mediaSourceId: String? = nil) async -> Playability {
        // The item page already asked; pressing Play reuses that answer for two minutes instead of asking again.
        let key = "\(item.id)|\(mediaSourceId ?? "")|\(maxBitrate)|\(client.baseURL.absoluteString)"
        if let (p, at) = await MainActor.run(body: { recent[key] }), Date().timeIntervalSince(at) < 120 { return p }
        var p = await askServer(item: item, client: client, maxBitrate: maxBitrate, mediaSourceId: mediaSourceId)
        #if os(tvOS)
        // Apple TV prefers Apple's player when the picture can pass through untouched (see useEngine).
        let picture: Set<String> = ["VideoRangeTypeNotSupported", "VideoCodecNotSupported", "VideoCodecTagNotSupported",
                                    "VideoProfileNotSupported", "VideoLevelNotSupported", "VideoBitDepthNotSupported",
                                    "VideoResolutionNotSupported", "UnknownVideoStreamInfo", "InterlacedVideoNotSupported"]
        if p.kind == .prismEngine, PlaybackEngine.current == .auto, picture.isDisjoint(with: p.reasons) {
            let audio = p.reasons.contains { $0.hasPrefix("Audio") }
            p = Playability(kind: .repackaged,
                            detail: audio ? "Same picture, repackaged by the server; the sound is converted for Apple's player."
                                          : "Same picture and sound, just repackaged on the fly (light work for the server).",
                            reasons: p.reasons, nativeOK: p.nativeOK)
        }
        #endif
        if p.kind != .unknown { await MainActor.run { recent[key] = (p, Date()) } }
        return p
    }

    private static func askServer(item: BaseItem, client: JellyfinClient, maxBitrate: Int,
                                  mediaSourceId: String?) async -> Playability {
        guard let info = try? await client.playbackInfo(itemId: item.id, maxBitrate: maxBitrate,
                                                        subtitleStreamIndex: nil, mediaSourceId: mediaSourceId),
              let src = info.mediaSources.first(where: { $0.id == mediaSourceId }) ?? info.mediaSources.first
        else { return Playability(kind: .unknown, detail: "") }
        if let sid = info.playSessionId { Task { await client.stopEncoding(playSessionId: sid) } }
        var native = false
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        native = NativeCore.canPlay(src) && PlaybackEngine.current != .apple
        #endif
        if src.supportsDirectPlay == true {
            return Playability(kind: .original, detail: "Streams the file untouched.")
        }
        let why = reasons(src)
        if src.supportsDirectStream == true {
            if native {
                return Playability(kind: .prismEngine, detail: "Huefin plays the original file itself, in true Dolby Vision / HDR with the original sound, so the server doesn't repackage it.", nativeOK: true)
            }
            return Playability(kind: .repackaged, detail: "Same picture and sound, just repackaged on the fly (light work for the server).")
        }
        let names = Array(Set(why.map(friendly))).sorted().joined(separator: ", ")
        if !why.isEmpty, why.allSatisfy({ engineFixable.contains($0) }), PlaybackEngine.current != .apple {
            return Playability(kind: .prismEngine,
                               detail: "Apple's player can't handle the \(names), so Huefin plays it with its own engine instead of making the server convert it.",
                               reasons: why, nativeOK: native)
        }
        return Playability(kind: .converted, detail: names.isEmpty ? "The server converts it for this device." : "Because of the \(names).",
                           reasons: why)
    }

    /// Whether to open the Huefin Engine for this request.
    static func useEngine(for request: PlaybackRequest, client: JellyfinClient?, maxBitrate: Int) async -> Bool {
        let mode = PlaybackEngine.current
        if mode == .apple || request.item.isLiveChannel || request.item.isAudio { return false }
        if let local = request.localDownload {
            let ext = local.localURL?.pathExtension.lowercased() ?? ""
            return mode == .prism || !["mp4", "m4v", "mov", "movpkg", ""].contains(ext)
        }
        guard let client else { return false }
        // Too big for the connection (away from home, on mobile data, or the server's limit for people outside the
        // home network): the server's lighter stream, whatever the player setting. Sending the untouched file there
        // either never started or stuttered.
        let check = await playability(for: request.item, client: client, maxBitrate: maxBitrate,
                                      mediaSourceId: request.mediaSourceId)
        if !Self.bitrateReasons.isDisjoint(with: check.reasons) { return false }
        if mode == .prism { return true }
        #if os(iOS)
        // iPhone/iPad: Apple's player on Automatic, so swiping home floats the video in Picture in Picture; the
        // server repackages what Apple can't open directly. The one exception: when the server would have to
        // re-encode the *picture* (Dolby Vision Profile 7, an HDR type or codec Apple can't decode), which would
        // lose HDR / Dolby Vision. Those play in the Huefin Engine so they look as intended.
        let p = await playability(for: request.item, client: client, maxBitrate: maxBitrate,
                                  mediaSourceId: request.mediaSourceId)
        let picture: Set<String> = ["VideoRangeTypeNotSupported", "VideoCodecNotSupported", "VideoCodecTagNotSupported",
                                    "VideoProfileNotSupported", "VideoLevelNotSupported", "VideoBitDepthNotSupported",
                                    "VideoResolutionNotSupported", "UnknownVideoStreamInfo", "InterlacedVideoNotSupported"]
        // The native core plays the original itself with real Picture in Picture, so it can take everything it handles.
        return p.kind == .prismEngine && (p.nativeOK || !picture.isDisjoint(with: p.reasons))
        #else
        // Apple TV on Automatic: files Apple's player opens directly (MP4/MOV the server streams untouched) play
        // there. Anything the server would otherwise have to repackage (MKV, including Dolby Vision) plays in the
        // Huefin Engine's native core instead: the original file straight from the server, Apple's own decoder
        // (true Dolby Vision / HDR), the original sound (TrueHD, DTS untouched), frames lined up with the TV's
        // refreshes. The engine also takes over when the server would have to re-encode the picture (Dolby Vision
        // Profile 7, an HDR type or codec Apple can't decode). "Huefin Engine always" still plays everything in it.
        let p = await playability(for: request.item, client: client, maxBitrate: maxBitrate,
                                  mediaSourceId: request.mediaSourceId)
        let picture: Set<String> = ["VideoRangeTypeNotSupported", "VideoCodecNotSupported", "VideoCodecTagNotSupported",
                                    "VideoProfileNotSupported", "VideoLevelNotSupported", "VideoBitDepthNotSupported",
                                    "VideoResolutionNotSupported", "UnknownVideoStreamInfo", "InterlacedVideoNotSupported"]
        return p.kind == .prismEngine && (p.nativeOK || !picture.isDisjoint(with: p.reasons))
        #endif
    }
}

/// The Quality choice inside the player (iPhone, iPad, Apple TV; the other Huefin apps show the same list).
/// A pick lasts for this player session (the episodes after it too) and never changes Settings.
enum PlayerQuality {
    /// "Maximum (original file)": no limit, the same as Maximum in Settings.
    static let maximum = 200_000_000
    static let choices: [(label: String, bitrate: Int)] = [
        ("Maximum (original file)", maximum), ("40 Mbps", 40_000_000), ("20 Mbps", 20_000_000),
        ("10 Mbps", 10_000_000), ("8 Mbps", 8_000_000), ("4 Mbps", 4_000_000), ("2 Mbps", 2_000_000),
    ]

    struct Row: Identifiable, Hashable {
        let label: String
        /// nil: the "Settings: N Mbps" row (go back to the limit from Settings).
        let bitrate: Int?
        let on: Bool
        var id: String { label }
    }

    static func mbps(_ bitrate: Int) -> String {
        let m = Double(bitrate) / 1_000_000
        return m >= 10 ? "\(Int(m.rounded())) Mbps" : String(format: "%g Mbps", (m * 10).rounded() / 10)
    }

    /// The menu's rows, with a checkmark on the one in effect. Nothing picked yet: the Settings limit is marked; when
    /// it isn't one of the choices (Automatic quality measured, say, 13 Mbps), it has its own "Settings: N Mbps" row.
    static func rows(pick: Int?, settings: Int) -> [Row] {
        let inEffect = pick ?? settings
        let settingsListed = settings >= maximum || choices.contains { $0.bitrate == settings }
        var rows = choices.map { c in
            Row(label: c.label, bitrate: c.bitrate,
                on: (pick != nil || settingsListed) && (c.bitrate == maximum ? inEffect >= maximum : c.bitrate == inEffect))
        }
        if !settingsListed {
            rows.append(Row(label: "Settings: \(mbps(settings))", bitrate: nil, on: pick == nil))
        }
        return rows
    }

    /// Short name of the quality in effect, for the menu's title.
    static func label(pick: Int?, settings: Int) -> String {
        let b = pick ?? settings
        if b >= maximum { return "Maximum" }
        return mbps(b)
    }
}
