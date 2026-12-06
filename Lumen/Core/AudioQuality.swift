import Foundation

/// What Now Playing says about a song's sound: "Lossless · 24-bit / 44.1 kHz", "MP3 · 320 kbps", "Dolby Atmos".
struct AudioQuality: Equatable {
    /// Short badge, e.g. "HI-RES LOSSLESS", "LOSSLESS", "DOLBY ATMOS". Nil for ordinary lossy files.
    let badge: String?
    /// Detail, e.g. "24-bit / 96 kHz" or "MP3 · 320 kbps".
    let detail: String?

    init?(item: BaseItem) {
        let source = item.mediaSources?.first
        guard let stream = (source?.mediaStreams ?? item.mediaStreams)?.first(where: { $0.type == "Audio" }) else { return nil }
        let codec = (stream.codec ?? source?.container ?? "").lowercased()
        let lossless = ["flac", "alac", "wav", "aiff", "pcm", "ape", "wavpack", "truehd"].contains { codec.hasPrefix($0) }
        let spatial = (stream.audioSpatialFormat ?? "").lowercased().contains("atmos") || (stream.profile ?? "").lowercased().contains("atmos")
        let rate = stream.sampleRate.map { r -> String in
            let k = Double(r) / 1000
            return k == k.rounded() ? "\(Int(k)) kHz" : String(format: "%.1f kHz", k)
        }
        if lossless {
            let hiRes = (stream.bitDepth ?? 16) > 16 || (stream.sampleRate ?? 44100) > 48000
            badge = spatial ? "DOLBY ATMOS" : (hiRes ? "HI-RES LOSSLESS" : "LOSSLESS")
            detail = [stream.bitDepth.map { "\($0)-bit" }, rate].compactMap { $0 }.joined(separator: " / ").nilIfEmpty
        } else {
            badge = spatial ? "DOLBY ATMOS" : nil
            let kbps = (stream.bitRate ?? source?.bitrate).map { "\(Int((Double($0) / 1000).rounded())) kbps" }
            detail = [codec.isEmpty ? nil : codec.uppercased(), kbps].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
        }
        if badge == nil && detail == nil { return nil }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
