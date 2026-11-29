import Foundation

/// Huefin Rewind: a personal recap of what this profile watched in a year, worked out
/// from the server's own play history (played items and their last-played dates).
struct Rewind {
    struct Pick: Identifiable { let item: BaseItem; let detail: String; var id: String { item.id } }
    struct Count: Identifiable { let name: String; let count: Int; var id: String { name } }

    var year: Int
    var hours: Double = 0
    var movies = 0
    var episodes = 0
    var shows: [Count] = []          // most-watched series (by episodes)
    var genres: [Count] = []
    var months: [Int] = Array(repeating: 0, count: 12)   // titles finished per month
    var firstOfYear: BaseItem?
    var latest: BaseItem?
    var topMovies: [Pick] = []
    var longestDay: (date: Date, count: Int)?
    var showIds: [String: String] = [:]   // series name → series id, for artwork

    var titles: Int { movies + episodes }
    var busiestMonth: Int? {
        guard let m = months.indices.max(by: { months[$0] < months[$1] }), months[m] > 0 else { return nil }
        return m
    }

    /// A one-line personality from the mix, just for fun.
    var persona: String {
        if titles == 0 { return "A fresh start" }
        if episodes > movies * 4 { return "The Binger" }
        if movies > episodes { return "The Cinephile" }
        if let g = genres.first?.name.lowercased() {
            if g.contains("horror") || g.contains("thriller") { return "The Night Owl" }
            if g.contains("comedy") { return "The Laugh Chaser" }
            if g.contains("animation") || g.contains("family") { return "The Kid at Heart" }
            if g.contains("documentary") { return "The Curious One" }
        }
        return "The All-Rounder"
    }

    static func parse(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        // Jellyfin sometimes sends 7 fractional digits, which ISO8601DateFormatter refuses.
        if let dot = s.firstIndex(of: ".") {
            let tail = s[dot...].drop(while: { $0 == "." || $0.isNumber })
            return parse(String(s[..<dot]) + String(tail))
        }
        return nil
    }

    static func build(year: Int, items: [BaseItem]) -> Rewind {
        var r = Rewind(year: year)
        let cal = Calendar.current
        var showCount: [String: Int] = [:], genreCount: [String: Int] = [:], dayCount: [Date: Int] = [:]
        var dated: [(BaseItem, Date)] = []
        for item in items {
            guard let d = parse(item.userData?.lastPlayedDate), cal.component(.year, from: d) == year else { continue }
            dated.append((item, d))
            let plays = max(1, item.userData?.playCount ?? 1)
            if let t = item.runTimeTicks { r.hours += Double(t) / 36_000_000_000 * Double(plays) }
            if item.type == "Episode" {
                r.episodes += 1
                if let s = item.seriesName {
                    showCount[s, default: 0] += 1
                    if let id = item.seriesId { r.showIds[s] = id }
                }
            } else {
                r.movies += 1
            }
            for g in item.genres ?? [] { genreCount[g, default: 0] += 1 }
            r.months[cal.component(.month, from: d) - 1] += 1
            dayCount[cal.startOfDay(for: d), default: 0] += 1
        }
        let sorted = dated.sorted { $0.1 < $1.1 }
        r.firstOfYear = sorted.first?.0
        r.latest = sorted.last?.0
        r.shows = showCount.map { Count(name: $0.key, count: $0.value) }.sorted { $0.count > $1.count }
        r.genres = genreCount.map { Count(name: $0.key, count: $0.value) }.sorted { $0.count > $1.count }
        r.topMovies = dated.filter { $0.0.type == "Movie" }
            .sorted { ($0.0.userData?.playCount ?? 1, $0.1) > ($1.0.userData?.playCount ?? 1, $1.1) }
            .prefix(5)
            .map { pair in
                let n = pair.0.userData?.playCount ?? 1
                return Pick(item: pair.0, detail: n > 1 ? "Watched \(n) times" : pair.1.formatted(.dateTime.month(.abbreviated).day()))
            }
        if let best = dayCount.max(by: { $0.value < $1.value }), best.value > 1 { r.longestDay = (best.key, best.value) }
        return r
    }
}

extension JellyfinClient {
    /// Everything this profile has finished, with play dates, for Rewind.
    func rewind(year: Int) async -> Rewind {
        var all: [BaseItem] = []
        var start = 0
        while start < 20_000 {
            guard let page = try? await browse([
                "recursive": "true", "includeItemTypes": "Movie,Episode", "filters": "IsPlayed",
                "sortBy": "DatePlayed", "sortOrder": "Descending",
                "fields": "Genres", "enableImages": "true",
                "startIndex": String(start), "limit": "500",
            ]) else { break }
            all += page.items
            // Sorted newest first: once a page ends before this year, stop paging.
            if page.items.count < 500 { break }
            if let last = Rewind.parse(page.items.last?.userData?.lastPlayedDate),
               Calendar.current.component(.year, from: last) < year { break }
            start += 500
        }
        return Rewind.build(year: year, items: all)
    }
}
