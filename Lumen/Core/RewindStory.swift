import Foundation

/// Huefin Rewind as the server (Huefin DJ plugin) works it out: every app shows the same recap. When the plugin isn't
/// installed, Huefin falls back to what it can work out itself from last-played dates (fewer slides, no sharing).
struct RewindData: Decodable, Equatable {
    struct Top: Decodable, Equatable, Hashable { var id: String; var name: String; var count: Int; var minutes: Int }
    struct Genre: Decodable, Equatable, Hashable { var name: String; var count: Int }
    struct Day: Decodable, Equatable { var date: String; var minutes: Int; var titles: Int }
    struct Binge: Decodable, Equatable { var id: String; var name: String; var episodes: Int; var date: String }
    struct Ref: Decodable, Equatable, Hashable { var id: String; var name: String; var date: String? }
    struct Persona: Decodable, Equatable { var name: String; var blurb: String }
    struct Server: Decodable, Equatable { var people: Int; var hours: Int; var topShow: Ref?; var topMovie: Ref? }
    struct Twin: Decodable, Equatable { var name: String; var shared: Int; var titles: [Ref] }
    struct Award: Decodable, Equatable, Hashable { var title: String; var name: String; var detail: String; var you: Bool }

    var year: Int
    var estimatedBefore: String?
    var minutes: Int
    var titles: Int
    var movies: Int
    var episodes: Int
    var shows: Int
    var rewatches: Int
    var liveMinutes: Int
    var months: [Int]
    var topShows: [Top]
    var topMovies: [Top]
    var topGenres: [Genre]
    var busiestDay: Day?
    var binge: Binge?
    var first: Ref?
    var lateNightPercent: Int
    var favoriteDevice: String?
    var persona: Persona
    var percentile: Int?
    var sharing: Bool
    var sharers: Int
    var server: Server
    var twin: Twin?
    var awards: [Award]
    /// Worked out on this device because the server doesn't have the Huefin DJ plugin.
    var offline: Bool = false

    enum CodingKeys: String, CodingKey {
        case year, estimatedBefore, minutes, titles, movies, episodes, shows, rewatches, liveMinutes, months, topShows, topMovies,
             topGenres, busiestDay, binge, first, lateNightPercent, favoriteDevice, persona, percentile, sharing, sharers, server, twin, awards
    }

    var hours: Int { Int((Double(minutes) / 60).rounded()) }

    /// "Numbers before October 4 are estimates", when part of the year only has last-played dates.
    var estimateNote: String? {
        if offline { return "Worked out on this device. Ask your server's admin to install the Huefin DJ plugin for the full recap." }
        guard let s = estimatedBefore, let d = Self.day(s) else { return nil }
        let jan1 = Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)) ?? d
        if d <= jan1 { return nil }
        return "Before \(d.formatted(.dateTime.month(.wide).day())), Huefin only knows the last time you played each title, so those months are estimates."
    }

    static func day(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    static func monthName(_ i: Int) -> String { Calendar.current.monthSymbols[max(0, min(11, i))] }

    var busiestMonth: Int? {
        guard let m = months.indices.max(by: { months[$0] < months[$1] }), months[m] > 0 else { return nil }
        return m
    }

    /// The slides of the story, in order; ones without anything to say are left out.
    var slides: [RewindSlide] {
        var s: [RewindSlide] = [.intro, .hours]
        if busiestMonth != nil { s.append(.months) }
        if !topShows.isEmpty { s.append(.topShows) }
        if !topMovies.isEmpty { s.append(.topMovies) }
        if !topGenres.isEmpty { s.append(.genres) }
        if binge != nil || busiestDay != nil { s.append(.bigDays) }
        if first != nil || favoriteDevice != nil || rewatches > 0 { s.append(.littleThings) }
        s.append(.persona)
        if !offline && server.people >= 2 { s.append(.together) }
        s.append(.summary)
        return s
    }
}

enum RewindSlide: String, CaseIterable, Identifiable {
    case intro, hours, months, topShows, topMovies, genres, bigDays, littleThings, persona, together, summary
    var id: String { rawValue }
}

/// When Rewind is out: all of December and January (January shows the year that just ended). Past years stay in Settings.
enum RewindSeason {
    static let firstYear = 2026

    static func featuredYear(_ now: Date = .now) -> Int? {
        let c = Calendar.current.dateComponents([.year, .month], from: now)
        guard let y = c.year, let m = c.month else { return nil }
        if m == 12 { return y }
        if m == 1, y - 1 >= firstYear { return y - 1 }
        return nil
    }

    /// Years to offer in Settings, newest first: this year's Rewind (in season) and every finished one since 2026.
    static func years(_ now: Date = .now) -> [Int] {
        let y = Calendar.current.component(.year, from: now)
        var list = Array((firstYear..<y).reversed())
        if let f = featuredYear(now), !list.contains(f) { list.insert(f, at: 0) }
        return list
    }
}

extension JellyfinClient {
    /// This profile's Rewind: from the server when it has the Huefin DJ plugin, otherwise worked out here.
    func rewindStory(year: Int) async -> RewindData? {
        if let data = try? await send("HuefinDJ/Rewind/\(year)", method: "GET"),
           let r = try? JSONDecoder().decode(RewindData.self, from: data) {
            return r
        }
        let local = await rewind(year: year)
        guard local.titles > 0 else { return nil }
        return RewindData(local: local)
    }

    func setRewindSharing(_ share: Bool) async -> Bool {
        (try? await send("HuefinDJ/Rewind/Sharing", query: ["share": share ? "true" : "false"])) != nil
    }
}

extension RewindData {
    /// The recap Huefin works out on its own (last-played dates only).
    init(local r: Rewind) {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        year = r.year
        estimatedBefore = nil
        minutes = Int(r.hours * 60)
        titles = r.titles
        movies = r.movies
        episodes = r.episodes
        shows = r.shows.count
        rewatches = r.topMovies.filter { ($0.item.userData?.playCount ?? 1) > 1 }.count
        liveMinutes = 0
        months = r.months
        topShows = r.shows.prefix(5).map { Top(id: r.showIds[$0.name] ?? "", name: $0.name, count: $0.count, minutes: 0) }
        topMovies = r.topMovies.map { Top(id: $0.item.id, name: $0.item.name ?? "", count: $0.item.userData?.playCount ?? 1, minutes: 0) }
        topGenres = r.genres.prefix(5).map { Genre(name: $0.name, count: $0.count) }
        busiestDay = r.longestDay.map { Day(date: fmt.string(from: $0.date), minutes: 0, titles: $0.count) }
        binge = nil
        first = r.firstOfYear.map { f in Ref(id: f.seriesId ?? f.id, name: f.seriesName.map { "\($0): \(f.name ?? "")" } ?? (f.name ?? ""), date: nil) }
        lateNightPercent = 0
        favoriteDevice = nil
        persona = Persona(name: r.persona, blurb: "")
        percentile = nil
        sharing = false
        sharers = 0
        server = Server(people: 0, hours: 0, topShow: nil, topMovie: nil)
        twin = nil
        awards = []
        offline = true
    }
}
