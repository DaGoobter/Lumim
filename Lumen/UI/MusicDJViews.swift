import SwiftUI

// MARK: - Queue actions (context menus & "…" menus)

/// Play Next / Add to Queue / Start Radio for a song, album, playlist or artist.
struct MusicItemMenuItems: View {
    @Environment(AppState.self) private var app
    let item: BaseItem

    var body: some View {
        Group {
            Button { Task { AudioPlayer.shared.playNext(await tracks(), client: app.client) } } label: {
                Label("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward")
            }
            Button { Task { AudioPlayer.shared.addToQueue(await tracks(), client: app.client) } } label: {
                Label("Add to Queue", systemImage: "text.line.last.and.arrowtriangle.forward")
            }
            Button { startRadio() } label: {
                Label("Start Radio", systemImage: "dot.radiowaves.left.and.right")
            }
        }
    }

    private func tracks() async -> [BaseItem] {
        guard let client = app.client else { return item.isAudio ? [item] : [] }
        switch item.type {
        case "Audio": return [item]
        case "MusicAlbum": return (try? await client.albumTracks(item.id)) ?? []
        case "Playlist": return (try? await client.playlistItems(item.id)) ?? []
        case "MusicArtist":
            return (try? await client.browse([
                "artistIds": item.id, "includeItemTypes": "Audio", "recursive": "true",
                "sortBy": "Album,ParentIndexNumber,IndexNumber", "limit": "300",
            ]).items) ?? []
        default: return []
        }
    }

    private func startRadio() {
        guard let client = app.client else { return }
        let station = Stations.radio(name: "\(item.name ?? "Song") Radio", seedId: item.id)
        Task {
            await AudioPlayer.shared.play(station: station, client: client)
            AudioPlayer.shared.showNowPlaying = true
        }
    }
}

struct MusicItemMenu: View {
    let item: BaseItem
    var compact = false

    var body: some View {
        Menu { MusicItemMenuItems(item: item) } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .bold))
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.15), in: Circle())
        }
        .accessibilityLabel("More")
    }
}

struct QueueRow: View {
    @Environment(AppState.self) private var app
    let entry: QueueEntry

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(url: DownloadManager.shared.records[entry.item.id]?.posterURL
                        ?? app.client?.albumArtURL(for: entry.item, width: 120))
                .frame(width: 40, height: 40)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.item.name ?? "").font(.sora(.subheadline).weight(.semibold)).lineLimit(1)
                Text(entry.item.artistLine ?? "").font(.sora(.caption)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
            Spacer()
        }
        .foregroundStyle(.white)
        .contentShape(Rectangle())
    }
}

// MARK: - For You (DJ + stations)

/// Music's home page: one place to start. The DJ (or, while something plays, what you were listening to),
/// your recent albums and playlists, stations, mixes made for you, downloads, what's new, top artists and genres.
struct ForYouView: View {
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    let library: BaseItem
    @State private var home = MusicHome()
    @State private var loaded = false
    @State private var starting: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            if let cur = audio.current {
                NowPlayingCard(item: cur, station: audio.station?.name, playing: audio.isPlaying) { audio.showNowPlaying = true }
                jumpBackIn
                DJCard(playing: audio.station?.name == "Huefin DJ", busy: starting == "Huefin DJ") { start(Stations.dj(libraryId: library.id)) }
            } else {
                DJCard(playing: false, busy: starting == "Huefin DJ") { start(Stations.dj(libraryId: library.id)) }
                jumpBackIn
            }
            section("Your stations") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        station("Heavy Rotation", "Your most played", "flame.fill", [Theme.orange, Theme.red]) { Stations.heavyRotation(libraryId: library.id) }
                        station("Favorites Mix", "Songs you've hearted", "heart.fill", [Theme.red, Theme.violet]) { Stations.favorites(libraryId: library.id) }
                        station("Throwbacks", "Not played in a while", "clock.arrow.circlepath", [Theme.green, Theme.blue]) { Stations.throwbacks(libraryId: library.id) }
                        station("Discover", "Never played yet", "sparkles", [Theme.yellow, Theme.green]) { Stations.discover(libraryId: library.id) }
                        station("Shuffle All", "Your whole library", "shuffle", [Theme.blue, Theme.violet]) { Stations.shuffleAll(libraryId: library.id) }
                    }
                }
            }
            if !home.mixes.isEmpty {
                section("Made for you") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(Array(home.mixes.enumerated()), id: \.element.id) { i, mix in
                                Button { start(Stations.radio(name: mix.title, seedId: mix.seed.id)) } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        ZStack(alignment: .bottomLeading) {
                                            RemoteImage(url: app.client?.imageURL(mix.seed.id, maxWidth: 400)).opacity(0.55)
                                            LinearGradient(colors: [mixColors(i).0.opacity(0.85), mixColors(i).1.opacity(0.95)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                            Text(mix.title).font(.sora(.headline).weight(.heavy)).lineLimit(2).padding(12)
                                            if starting == mix.title { ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) }
                                        }
                                        .frame(width: 160, height: 160)
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                        Text(mix.subtitle).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(2).frame(width: 160, alignment: .leading)
                                    }
                                    .foregroundStyle(.white)
                                }
                                .buttonStyle(CardPressStyle())
                            }
                        }
                    }
                }
            }
            if !downloaded.isEmpty {
                section("Downloaded", action: ("Shuffle", { AudioPlayer.shared.play(downloaded.flatMap(\.songs), shuffle: true, client: app.client) })) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(downloaded, id: \.id) { album in
                                Button { AudioPlayer.shared.play(album.songs, client: app.client) } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        RemoteImage(url: album.art)
                                            .frame(width: 130, height: 130)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            .overlay(alignment: .bottomTrailing) {
                                                Image(systemName: "arrow.down.circle.fill").font(.sora(.title3)).foregroundStyle(.white, Theme.green).padding(6)
                                            }
                                        Text(album.title).font(.sora(.subheadline).weight(.semibold)).lineLimit(1)
                                        Text("\(album.songs.count) songs").font(.sora(.caption)).foregroundStyle(.secondary)
                                    }
                                    .frame(width: 130, alignment: .leading)
                                }
                                .buttonStyle(CardPressStyle())
                            }
                        }
                    }
                }
            }
            if !home.recentlyAdded.isEmpty {
                section("Recently added") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(home.recentlyAdded) { album in
                                NavigationLink(value: album) { AlbumCard(album: album).frame(width: 140) }.buttonStyle(CardPressStyle())
                            }
                        }
                    }
                }
            }
            if !home.topArtistItems.isEmpty {
                section("Your top artists") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 14) {
                            ForEach(home.topArtistItems) { artist in
                                NavigationLink(value: artist) { ArtistCard(artist: artist).frame(width: 104) }.buttonStyle(CardPressStyle())
                            }
                        }
                    }
                }
            }
            if !home.genres.isEmpty {
                section("Genres") {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(home.genres) { genre in
                            Button { start(Stations.radio(name: "\(genre.name ?? "Genre") Radio", seedId: genre.id)) } label: {
                                HStack {
                                    Text(genre.name ?? "").font(.sora(.headline).weight(.heavy)).lineLimit(1)
                                    Spacer()
                                    if starting == "\(genre.name ?? "Genre") Radio" { ProgressView().tint(.white) }
                                }
                                .padding(14).frame(height: 68)
                                .background(genreGradient(genre.name ?? ""), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .foregroundStyle(.white)
                            }
                            .buttonStyle(CardPressStyle())
                        }
                    }
                }
            }
            if !loaded { ProgressView().frame(maxWidth: .infinity) }
        }
        .foregroundStyle(.primary)
        .padding()
        .task { await load() }
    }

    /// "Jump back in": Liked Songs, then the albums and playlists you played last, as quick tiles.
    @ViewBuilder private var jumpBackIn: some View {
        section("Jump back in") {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Button { start(Stations.favorites(libraryId: library.id)) } label: {
                    quickTile(title: "Liked Songs", art: nil, colors: [Theme.red, Theme.violet], symbol: "heart.fill")
                }.buttonStyle(CardPressStyle())
                ForEach(home.recent.prefix(5)) { item in
                    NavigationLink(value: item) { quickTile(title: item.name ?? "", art: app.client?.albumArtURL(for: item, width: 200), colors: [], symbol: nil) }
                        .buttonStyle(CardPressStyle())
                }
            }
        }
    }

    private func quickTile(title: String, art: URL?, colors: [Color], symbol: String?) -> some View {
        HStack(spacing: 10) {
            ZStack {
                if let art { RemoteImage(url: art) } else { LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing) }
                if let symbol { Image(systemName: symbol).font(.sora(.headline)).foregroundStyle(.white) }
            }
            .frame(width: 56, height: 56).clipped()
            Text(title).font(.sora(.footnote).weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(height: 56)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .foregroundStyle(.white)
    }

    private func section<Content: View>(_ title: String, action: (String, () -> Void)? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.sora(.title2).weight(.bold))
                Spacer()
                if let action { Button(action.0, action: action.1).font(.sora(.subheadline).weight(.semibold)).tint(Theme.violet) }
            }
            content()
        }
    }

    private func station(_ title: String, _ subtitle: String, _ symbol: String, _ colors: [Color], make: @escaping () -> Station) -> some View {
        StationTile(title: title, subtitle: subtitle, symbol: symbol, colors: colors, busy: starting == make().name) { start(make()) }
            .frame(width: 160)
    }

    private func mixColors(_ i: Int) -> (Color, Color) {
        [(Theme.blue, Theme.violet), (Theme.green, Theme.blue), (Theme.red, Theme.violet), (Theme.orange, Theme.red)][i % 4]
    }

    /// Downloaded songs, grouped by album, newest download first.
    private struct DownloadedAlbum { let id: String; let title: String; let art: URL?; let songs: [BaseItem] }
    private var downloaded: [DownloadedAlbum] {
        let songs = DownloadManager.shared.records.values
            .filter { $0.state == .completed && $0.item.type == "Audio" }
            .sorted { ($0.queuedAt ?? .distantPast) > ($1.queuedAt ?? .distantPast) }
        var order: [String] = []
        var groups: [String: [DownloadRecord]] = [:]
        for r in songs {
            let key = r.item.albumId ?? r.item.id
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(r)
        }
        return order.prefix(12).compactMap { key in
            guard let recs = groups[key], let first = recs.first else { return nil }
            let tracks = recs.map(\.item).sorted { ($0.indexNumber ?? 0) < ($1.indexNumber ?? 0) }
            return DownloadedAlbum(id: key, title: first.item.album ?? first.item.name ?? "Downloaded",
                                   art: first.posterURL ?? app.client?.albumArtURL(for: first.item, width: 300), songs: tracks)
        }
    }

    private func genreGradient(_ name: String) -> LinearGradient {
        let hue = Double(abs(name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) } % 360)) / 360
        return LinearGradient(colors: [Color(hue: hue, saturation: 0.75, brightness: 0.75),
                                       Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.5)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func start(_ station: Station) {
        guard let client = app.client, starting == nil else { return }
        starting = station.name
        Task {
            await audio.play(station: station, client: client)
            starting = nil
            if audio.current != nil { audio.showNowPlaying = true }
        }
    }

    private func load() async {
        guard let client = app.client, !loaded else { return }
        home = await MusicHome.load(client: client, libraryId: library.id)
        loaded = true
    }
}

/// While something plays, the home page leads with it: artwork, song and where it's playing from.
struct NowPlayingCard: View {
    @Environment(AppState.self) private var app
    @AppStorage(Accent.key) private var accentId = Accent.defaultID
    let item: BaseItem
    let station: String?
    let playing: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                RemoteImage(url: app.client?.albumArtURL(for: item, width: 400))
                    .frame(width: 110, height: 110)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 5) {
                    Text(station.map { "PLAYING FROM \($0.uppercased())" } ?? "NOW PLAYING")
                        .font(.sora(.caption2).weight(.heavy)).foregroundStyle(Accent.color(for: accentId)).lineLimit(1)
                    Text(item.name ?? "").font(.sora(.title3).weight(.heavy)).lineLimit(2)
                    Text(item.artistLine ?? "").font(.sora(.subheadline)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: playing ? "waveform" : "play.fill").font(.sora(.title2).weight(.bold))
                    .foregroundStyle(playing ? Accent.color(for: accentId) : .white)
                    .symbolEffect(.variableColor.iterative, isActive: playing)
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .foregroundStyle(.white)
        }
        .buttonStyle(CardPressStyle())
        .accessibilityLabel("Now playing: \(item.name ?? ""). Open the player.")
    }
}

/// The big, animated Huefin DJ card.
struct DJCard: View {
    let playing: Bool
    let busy: Bool
    let action: () -> Void
    @State private var animate = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomLeading) {
                Theme.card
                LinearGradient(colors: [Theme.violet, Theme.red, Theme.orange, Theme.blue],
                               startPoint: animate ? .topLeading : .bottomLeading,
                               endPoint: animate ? .bottomTrailing : .topTrailing)
                    .hueRotation(.degrees(animate ? 25 : -10))
                    .opacity(0.75)
                Circle().fill(.white.opacity(0.14)).frame(width: 220).blur(radius: 40)
                    .offset(x: animate ? 160 : 60, y: animate ? -40 : -90)
                VStack(alignment: .leading, spacing: 6) {
                    Label("HUEFIN DJ", systemImage: "waveform.and.mic").font(.sora(.caption).weight(.heavy))
                    Text("Your music, mixed for you").font(.sora(.title2).weight(.heavy))
                    Text("Heavy rotation, favorites, throwbacks and new finds, with a voice between sets.")
                        .font(.sora(.footnote).weight(.medium)).opacity(0.9).lineLimit(2)
                }
                .padding(18)
                .padding(.trailing, 70)
            }
            .frame(height: 180)
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(Theme.paper).frame(width: 54, height: 54)
                    if busy {
                        ProgressView().tint(.black)
                    } else {
                        Image(systemName: playing ? "waveform" : "play.fill")
                            .font(.sora(.title2).weight(.bold)).foregroundStyle(.black)
                            .symbolEffect(.variableColor.iterative, isActive: playing)
                    }
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 0.5))
            .solarEclipse(slot: .djCard, in: RoundedRectangle(cornerRadius: 24, style: .continuous), isActive: playing)
            .shadow(color: Theme.violet.opacity(0.28), radius: 16, y: 8)
        }
        .buttonStyle(CardPressStyle())
        .foregroundStyle(.white)
        .onAppear {
            withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { animate = true }
        }
        .accessibilityLabel(playing ? "Huefin DJ, playing" : "Play Huefin DJ")
    }
}

struct StationTile: View {
    let title: String
    let subtitle: String
    let symbol: String
    let colors: [Color]
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: symbol).font(.sora(.title3).weight(.bold))
                    Spacer()
                    if busy { ProgressView().tint(.white) } else { Image(systemName: "play.circle.fill").font(.sora(.title3)) }
                }
                Spacer(minLength: 10)
                Text(title).font(.sora(.headline).weight(.heavy)).lineLimit(1)
                Text(subtitle).font(.sora(.caption).weight(.medium)).opacity(0.85).lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .leading)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .foregroundStyle(.white)
        }
        .buttonStyle(CardPressStyle())
    }
}
