import Foundation

/// Everything the Music home page shows, loaded together for the iPhone, iPad and Apple TV.
/// One place to start in music: the DJ, what you played last, stations, mixes made from your listening,
/// what's new, your top artists and genres.
struct MusicHome {
    /// Albums and playlists you played most recently ("Jump back in").
    var recent: [BaseItem] = []
    /// Your music playlists, newest first.
    var playlists: [BaseItem] = []
    var recentlyAdded: [BaseItem] = []
    /// The artists you play most, from your most played songs.
    var topArtists: [NameId] = []
    /// The same artists as full items, for their pages and pictures.
    var topArtistItems: [BaseItem] = []
    var genres: [BaseItem] = []
    /// Mixes made for you: one per top artist, with the next few artists named so you know what's in it.
    var mixes: [Mix] = []

    struct Mix: Identifiable {
        let seed: NameId
        let others: [String]
        var id: String { seed.id }
        var title: String { "\(seed.name ?? "Artist") Mix" }
        var subtitle: String {
            let names = [seed.name].compactMap { $0 } + others
            return names.prefix(3).joined(separator: ", ") + (names.count > 1 ? " and more" : "")
        }
    }

    var isEmpty: Bool { recent.isEmpty && recentlyAdded.isEmpty && topArtists.isEmpty && genres.isEmpty }

    @MainActor
    static func load(client: JellyfinClient, libraryId: String?) async -> MusicHome {
        async let recentSongs = client.songs(parentId: libraryId, sortBy: "DatePlayed", filters: "IsPlayed", limit: 80)
        async let topSongs = client.songs(parentId: libraryId, sortBy: "PlayCount", filters: "IsPlayed", limit: 120)
        async let added = (try? await client.items(parentId: libraryId, types: "MusicAlbum", recursive: true,
                                                   sortBy: "DateCreated", sortOrder: "Descending", start: 0, limit: 24))?.items
        async let lists = (try? await client.browse(["includeItemTypes": "Playlist", "recursive": "true", "mediaTypes": "Audio",
                                                     "sortBy": "DateCreated", "sortOrder": "Descending", "limit": "12"]))?.items
        async let genres = try? await client.musicGenres(parentId: libraryId)

        var home = MusicHome()
        home.playlists = await lists ?? []
        home.recentlyAdded = await added ?? []
        home.genres = Array(((await genres) ?? []).prefix(16))

        // Jump back in: the albums of the songs you played last, in that order, then a couple of playlists.
        var seenAlbums = Set<String>()
        let albumIds = (await recentSongs).compactMap(\.albumId).filter { seenAlbums.insert($0).inserted }.prefix(10)
        var albums: [BaseItem] = []
        if !albumIds.isEmpty, let found = try? await client.browse(["ids": albumIds.joined(separator: ",")]).items {
            let byId = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            albums = albumIds.compactMap { byId[$0] }
        }
        home.recent = Array(albums.prefix(8)) + Array(home.playlists.prefix(2))

        // Top artists, by how often their songs come up in your most played.
        var counts: [String: (NameId, Int)] = [:]
        for song in (await topSongs) {
            for a in song.artistItems ?? [] { counts[a.id, default: (a, 0)].1 += max(1, song.userData?.playCount ?? 1) }
        }
        let top = Array(counts.values.sorted { $0.1 > $1.1 }.map(\.0).prefix(12))
        home.topArtists = top
        if !top.isEmpty, let found = try? await client.browse(["ids": top.map(\.id).joined(separator: ",")]).items {
            let byId = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            home.topArtistItems = top.compactMap { byId[$0.id] }
        }
        home.mixes = top.prefix(4).enumerated().map { i, a in
            Mix(seed: a, others: top.dropFirst(4 + i * 2).prefix(2).compactMap(\.name))
        }
        return home
    }
}
