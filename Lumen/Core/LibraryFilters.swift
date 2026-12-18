import Foundation

/// The extra library filters (age rating, stars, decade), shared by every Apple screen that browses a library.
enum AgeRatingFilter: String, CaseIterable, Identifiable {
    case any = "Any age rating", kids = "Kids (G / TV-Y)", family = "Family (up to PG)", teens = "Teens (up to PG-13)", mature = "Mature (R and up)"
    var id: String { rawValue }
    var short: String {
        switch self {
        case .any: return "Any"
        case .kids: return "Kids"
        case .family: return "Up to PG"
        case .teens: return "Up to PG-13"
        case .mature: return "R and up"
        }
    }
    /// Jellyfin compares ratings by age level, so "up to PG" also covers TV-PG and the like.
    var query: [String: String?] {
        switch self {
        case .any: return [:]
        case .kids: return ["maxOfficialRating": "G"]
        case .family: return ["maxOfficialRating": "PG"]
        case .teens: return ["maxOfficialRating": "PG-13"]
        case .mature: return ["minOfficialRating": "R"]
        }
    }
}

enum StarsFilter: Double, CaseIterable, Identifiable {
    case any = 0, six = 6, seven = 7, eight = 8
    var id: Double { rawValue }
    var label: String { self == .any ? "Any rating" : "★ \(Int(rawValue))+" }
    var query: [String: String?] { self == .any ? [:] : ["minCommunityRating": String(Int(rawValue))] }
}

enum DecadeFilter: Int, CaseIterable, Identifiable {
    case any = 0, d2020 = 2020, d2010 = 2010, d2000 = 2000, d1990 = 1990, d1980 = 1980, d1970 = 1970, older = 1
    var id: Int { rawValue }
    var label: String {
        switch self {
        case .any: return "Any year"
        case .older: return "Before 1970"
        default: return "\(rawValue)s"
        }
    }
    var query: [String: String?] {
        switch self {
        case .any: return [:]
        case .older: return ["years": (1900..<1970).map(String.init).joined(separator: ",")]
        default: return ["years": (rawValue..<rawValue + 10).map(String.init).joined(separator: ",")]
        }
    }
}

struct ExtraLibraryFilters: Equatable {
    var age: AgeRatingFilter = .any
    var stars: StarsFilter = .any
    var decade: DecadeFilter = .any
    var isActive: Bool { age != .any || stars != .any || decade != .any }
    var key: String { "\(age.rawValue)|\(stars.rawValue)|\(decade.rawValue)" }
    var query: [String: String?] { age.query.merging(stars.query) { a, _ in a }.merging(decade.query) { a, _ in a } }
    mutating func clear() { self = ExtraLibraryFilters() }
}
