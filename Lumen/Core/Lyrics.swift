import Foundation

/// A song's lyrics from the server (Jellyfin 10.9+: GET /Audio/{id}/Lyrics, from .lrc/.txt files next to the song
/// or a lyrics plugin). Synced lyrics carry a start time per line; plain ones don't.
struct Lyrics: Equatable {
    struct Line: Identifiable, Equatable {
        let id: Int
        let text: String
        /// Seconds into the song (synced lyrics only).
        let time: Double?
    }

    let lines: [Line]
    /// Every line has a start time: highlight and follow the current one.
    let isSynced: Bool

    init(lines: [Line]) {
        self.lines = lines
        isSynced = !lines.isEmpty && lines.allSatisfy { $0.time != nil }
    }

    /// Some music files carry an uploader's web address where the lyrics should be ("www.example.com/music"): not lyrics.
    static func isWebAddress(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !t.contains(where: \.isWhitespace) && ["http://", "https://", "www.", "t.me/"].contains { t.hasPrefix($0) }
    }

    /// The line being sung at this moment (synced lyrics), nil before the first one.
    func currentIndex(at seconds: Double) -> Int? {
        guard isSynced else { return nil }
        // A touch early, so the line lights up as it starts rather than just after.
        let t = seconds + 0.25
        var found: Int?
        for (i, line) in lines.enumerated() {
            guard let start = line.time else { continue }
            if start <= t { found = i } else { break }
        }
        return found
    }
}

private struct LyricsResponse: Decodable {
    struct Line: Decodable {
        let text: String?
        /// Ticks (10,000,000 a second).
        let start: Int64?
    }
    let lyrics: [Line]?
}

extension JellyfinClient {
    /// The song's lyrics, or nil when it has none (the server answers 404) or they couldn't be loaded.
    func lyrics(itemId: String) async -> Lyrics? {
        guard let r: LyricsResponse = try? await get("Audio/\(itemId)/Lyrics"), let raw = r.lyrics, !raw.isEmpty else { return nil }
        var lines = raw.enumerated().map { i, l in
            Lyrics.Line(id: i, text: (l.text ?? "").trimmingCharacters(in: .whitespaces), time: l.start.map { Double($0) / 10_000_000 })
        }
        lines.removeAll { Lyrics.isWebAddress($0.text) }
        // Plain lyrics: no blank lines at the very start or end.
        while let first = lines.first, first.text.isEmpty, first.time == nil { lines.removeFirst() }
        while let last = lines.last, last.text.isEmpty, last.time == nil { lines.removeLast() }
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        return Lyrics(lines: lines)
    }
}
