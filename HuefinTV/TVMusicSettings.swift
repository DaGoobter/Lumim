import SwiftUI

// MARK: Music

/// Music on Apple TV: a Home page to start from (the DJ, or what's playing, plus everything you'd reach for),
/// then the whole library by Albums, Artists, Songs, Playlists and Genres.
struct TVMusicView: View {
    var library: BaseItem? = nil
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var lib: BaseItem?
    @State private var tab: TVMusicTab = .home
    @State private var home = MusicHome()
    @State private var loaded = false
    @State private var starting: String?
    @State private var nowPlaying = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 56) {
                HStack(spacing: 30) {
                    Picker("Music", selection: $tab) {
                        ForEach(TVMusicTab.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    NavigationLink { TVMusicSearchView(libraryId: lib?.id) } label: {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                }
                .padding(.horizontal, 80)

                if tab == .home {
                    homeBody
                } else if let lib {
                    TVMusicLibraryGrid(library: lib, tab: tab) { start($0) }
                }
            }
            .padding(.vertical, 40)
        }
        .itemDestinations()
        .fullScreenCover(isPresented: $nowPlaying) { TVNowPlaying().environment(\.colorScheme, .dark) }
        .task {
            guard let c = app.client, !loaded else { return }
            let views = (try? await c.userViews()) ?? []
            lib = library ?? views.first { $0.collectionType == "music" }
            home = await MusicHome.load(client: c, libraryId: lib?.id)
            loaded = true
        }
    }

    // MARK: Home

    @ViewBuilder private var homeBody: some View {
        // Hero: what's playing (so you can jump straight back in) or, on a fresh open, the DJ. Recents beside it.
        HStack(alignment: .top, spacing: 50) {
            VStack(spacing: 30) {
                if let cur = audio.current {
                    nowPlayingHero(cur)
                    djButton(compact: true)
                } else {
                    djButton(compact: false)
                }
            }
            .frame(width: 820)
            VStack(alignment: .leading, spacing: 20) {
                Text("Jump back in").font(.sora(.title3).weight(.bold))
                LazyVGrid(columns: [GridItem(.fixed(420), spacing: 30), GridItem(.fixed(420), spacing: 30)], spacing: 30) {
                    Button { start(Stations.favorites(libraryId: lib?.id)) } label: {
                        quickTile("Liked Songs", art: nil, colors: [Theme.red, Theme.violet], symbol: "heart.fill")
                    }.buttonStyle(.card)
                    ForEach(home.recent.prefix(5)) { item in
                        NavigationLink(value: item) {
                            quickTile(item.name ?? "", art: app.client?.albumArtURL(for: item, width: 240), colors: [], symbol: nil)
                        }.buttonStyle(.card)
                    }
                }
            }
        }
        .padding(.horizontal, 80)

        row("Your stations") {
            station("Heavy Rotation", "Your most played", "flame.fill", [Theme.orange, Theme.red]) { Stations.heavyRotation(libraryId: lib?.id) }
            station("Favorites Mix", "Songs you've hearted", "heart.fill", [Theme.red, Theme.violet]) { Stations.favorites(libraryId: lib?.id) }
            station("Throwbacks", "Not played in a while", "clock.arrow.circlepath", [Theme.green, Theme.blue]) { Stations.throwbacks(libraryId: lib?.id) }
            station("Discover", "Never played yet", "sparkles", [Theme.yellow, Theme.green]) { Stations.discover(libraryId: lib?.id) }
            station("Shuffle All", "Your whole library", "shuffle", [Theme.blue, Theme.violet]) { Stations.shuffleAll(libraryId: lib?.id) }
        }

        if !home.mixes.isEmpty {
            row("Made for you") {
                ForEach(Array(home.mixes.enumerated()), id: \.element.id) { i, mix in
                    VStack(alignment: .leading, spacing: 14) {
                        Button { start(Stations.radio(name: mix.title, seedId: mix.seed.id)) } label: {
                            ZStack(alignment: .bottomLeading) {
                                TVImage(url: app.client?.imageURL(mix.seed.id, maxWidth: 600)).opacity(0.6)
                                LinearGradient(colors: [mixColors(i).0.opacity(0.85), mixColors(i).1.opacity(0.95)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                Text(mix.title).font(.sora(.title3).weight(.heavy)).foregroundStyle(.white).lineLimit(2).padding(24)
                                if starting == mix.title { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                            }
                            .frame(width: 300, height: 300)
                        }.buttonStyle(.card)
                        Text(mix.subtitle).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(2).frame(width: 300, alignment: .leading)
                    }
                }
            }
        }

        if !home.recentlyAdded.isEmpty {
            row("Recently added") {
                ForEach(home.recentlyAdded) { album in albumCard(album) }
            }
        }

        if !home.topArtistItems.isEmpty {
            row("Your top artists") {
                ForEach(home.topArtistItems) { artist in
                    VStack(spacing: 14) {
                        NavigationLink(value: artist) {
                            TVImage(url: app.client?.imageURL(artist.id, maxWidth: 400)).frame(width: 220, height: 220)
                        }
                        .buttonStyle(.card).clipShape(Circle())
                        Text(artist.name ?? "").font(.sora(.caption).bold()).lineLimit(1).frame(width: 220)
                    }
                }
            }
        }

        if !home.genres.isEmpty {
            row("Genres") {
                ForEach(home.genres) { genre in
                    let name = "\(genre.name ?? "Genre") Radio"
                    Button { start(Stations.radio(name: name, seedId: genre.id)) } label: {
                        HStack {
                            Text(genre.name ?? "").font(.sora(.headline).weight(.heavy)).lineLimit(1)
                            Spacer()
                            if starting == name { ProgressView() } else { Image(systemName: "dot.radiowaves.left.and.right") }
                        }
                        .foregroundStyle(.white).padding(28).frame(width: 360, height: 130)
                        .background(TVMusicLibraryGrid.genreGradient(genre.name ?? ""))
                    }.buttonStyle(.card)
                }
            }
        }

        if !loaded { ProgressView().frame(maxWidth: .infinity) }
    }

    private func nowPlayingHero(_ cur: BaseItem) -> some View {
        Button { nowPlaying = true } label: {
            HStack(spacing: 36) {
                TVImage(url: app.client?.albumArtURL(for: cur, width: 500)).frame(width: 240, height: 240)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                VStack(alignment: .leading, spacing: 10) {
                    Text(audio.station.map { "PLAYING FROM \($0.name.uppercased())" } ?? "NOW PLAYING")
                        .font(.sora(.caption).weight(.heavy)).foregroundStyle(Theme.violet).lineLimit(1)
                    Text(cur.name ?? "").font(.sora(.title2).weight(.heavy)).lineLimit(2)
                    Text(cur.artistLine ?? "").font(.sora(.headline)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    Label(audio.isPlaying ? "Jump back in" : "Resume", systemImage: audio.isPlaying ? "waveform" : "play.fill")
                        .font(.sora(.headline).weight(.bold))
                }
                Spacer(minLength: 0)
            }
            .padding(30).frame(width: 820, height: 300, alignment: .leading)
            .background(LinearGradient(colors: [Theme.card, Theme.violet.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
        }.buttonStyle(.card)
    }

    /// The Huefin DJ card: big on a fresh open, a slim bar once something's already playing.
    private func djButton(compact: Bool) -> some View {
        let busy = starting == "Huefin DJ"
        let live = audio.station?.name == "Huefin DJ"
        return Button { start(Stations.dj(libraryId: lib?.id)) } label: {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Theme.violet, Theme.red, Theme.orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "waveform").font(.system(size: compact ? 90 : 260, weight: .bold))
                    .foregroundStyle(.white.opacity(0.18)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 40)
                VStack(alignment: .leading, spacing: compact ? 4 : 12) {
                    Text("HUEFIN DJ").font(.sora(.caption).weight(.heavy)).opacity(0.85)
                    Text(live ? "The DJ is on" : (compact ? "Switch to the DJ" : "Your music, with a voice between sets"))
                        .font(.sora(compact ? .headline : .title2).weight(.heavy)).lineLimit(2)
                    if !compact {
                        Label(busy ? "Starting…" : "Start the DJ", systemImage: "play.fill")
                            .font(.sora(.headline).weight(.bold)).padding(.horizontal, 28).padding(.vertical, 14)
                            .background(.white.opacity(0.22), in: Capsule()).padding(.top, 16)
                    }
                }
                .foregroundStyle(.white).padding(compact ? 26 : 44)
                if busy && compact { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .frame(width: 820, height: compact ? 130 : 460)
        }.buttonStyle(.card)
    }

    private func quickTile(_ title: String, art: URL?, colors: [Color], symbol: String?) -> some View {
        HStack(spacing: 20) {
            ZStack {
                if let art { TVImage(url: art) } else { LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing) }
                if let symbol { Image(systemName: symbol).font(.sora(.title3)).foregroundStyle(.white) }
            }
            .frame(width: 110, height: 110).clipped()
            Text(title).font(.sora(.callout).weight(.bold)).lineLimit(2).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(width: 420, height: 110)
        .background(Theme.card)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.sora(.title3).weight(.bold)).padding(.horizontal, 80)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) { content() }
                    .padding(.horizontal, 80).padding(.vertical, 30)
            }
            .scrollClipDisabled()
        }
    }

    private func albumCard(_ a: BaseItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: a) { TVImage(url: app.client?.albumArtURL(for: a, width: 400)).frame(width: 240, height: 240) }.buttonStyle(.card)
            Text(a.name ?? "").font(.sora(.caption).bold()).lineLimit(1)
            Text(a.artistLine ?? "").font(.sora(.caption2)).foregroundStyle(.secondary).lineLimit(1)
        }.frame(width: 240)
    }

    private func station(_ title: String, _ sub: String, _ icon: String, _ colors: [Color], make: @escaping () -> Station) -> some View {
        Button { start(make()) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon).font(.sora(.title2))
                    Spacer()
                    if starting == title { ProgressView() }
                }
                Spacer()
                Text(title).font(.sora(.headline).weight(.heavy))
                Text(sub).font(.sora(.caption)).opacity(0.8)
            }
            .foregroundStyle(Theme.ink).padding(26).frame(width: 340, height: 200, alignment: .leading)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
        }.buttonStyle(.card)
    }

    private func mixColors(_ i: Int) -> (Color, Color) {
        [(Theme.blue, Theme.violet), (Theme.green, Theme.blue), (Theme.red, Theme.violet), (Theme.orange, Theme.red)][i % 4]
    }

    private func start(_ station: Station) {
        guard let c = app.client, starting == nil else { return }
        starting = station.name
        Task {
            await audio.play(station: station, client: c)
            starting = nil
            if audio.current != nil { nowPlaying = true }
        }
    }
}

enum TVMusicTab: String, CaseIterable, Identifiable {
    case home = "Home", albums = "Albums", artists = "Artists", songs = "Songs", playlists = "Playlists", genres = "Genres"
    var id: String { rawValue }
}

/// One library tab on Apple TV: a big poster grid (or a song list), loading more as you scroll.
struct TVMusicLibraryGrid: View {
    let library: BaseItem
    let tab: TVMusicTab
    let startStation: (Station) -> Void
    @Environment(AppState.self) private var app
    @State private var items: [BaseItem] = []
    @State private var total = Int.max
    @State private var loading = false

    var body: some View {
        Group {
            switch tab {
            case .songs:
                VStack(alignment: .leading, spacing: 30) {
                    HStack(spacing: 30) {
                        Button { startStation(Stations.shuffleAll(libraryId: library.id)) } label: { Label("Shuffle all", systemImage: "shuffle").padding(.horizontal, 20) }
                    }
                    LazyVStack(spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, song in
                            Button { AudioPlayer.shared.play(items, startAt: i, client: app.client) } label: {
                                HStack(spacing: 24) {
                                    TVImage(url: app.client?.albumArtURL(for: song, width: 120)).frame(width: 70, height: 70).clipShape(RoundedRectangle(cornerRadius: 8))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(song.name ?? "").font(.sora(.callout).weight(.semibold)).lineLimit(1)
                                        Text([song.artistLine, song.album].compactMap { $0 }.joined(separator: " · ")).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                            .onAppear { if song.id == items.last?.id { Task { await loadMore() } } }
                        }
                    }
                }
                .padding(.horizontal, 80)
            case .genres:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 360, maximum: 360), spacing: 40)], spacing: 40) {
                    ForEach(items) { genre in
                        Button { startStation(Stations.radio(name: "\(genre.name ?? "Genre") Radio", seedId: genre.id)) } label: {
                            Text(genre.name ?? "").font(.sora(.headline).weight(.heavy)).lineLimit(1).foregroundStyle(.white)
                                .padding(28).frame(width: 360, height: 160, alignment: .bottomLeading)
                                .background(Self.genreGradient(genre.name ?? ""))
                        }.buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 80)
            default:
                let round = tab == .artists
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240, maximum: 240), spacing: 40)], spacing: 50) {
                    ForEach(items) { item in
                        VStack(alignment: round ? .center : .leading, spacing: 10) {
                            NavigationLink(value: item) {
                                TVImage(url: round ? app.client?.imageURL(item.id, maxWidth: 400) : app.client?.albumArtURL(for: item, width: 400))
                                    .frame(width: 240, height: 240)
                            }
                            .buttonStyle(.card)
                            .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 12)))
                            Text(item.name ?? "").font(.sora(.caption).bold()).lineLimit(1)
                            if !round { Text(item.artistLine ?? "").font(.sora(.caption2)).foregroundStyle(.secondary).lineLimit(1) }
                        }
                        .frame(width: 240)
                        .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
                    }
                }
                .padding(.horizontal, 80)
            }
            if loading { ProgressView().frame(maxWidth: .infinity) }
        }
        .task(id: tab) { items = []; total = .max; await loadMore() }
    }

    private func loadMore() async {
        guard let client = app.client, !loading, items.count < total else { return }
        loading = true
        defer { loading = false }
        let start = String(items.count)
        var r: ItemsResult?
        switch tab {
        case .albums:
            r = try? await client.browse(["parentId": library.id, "includeItemTypes": "MusicAlbum", "recursive": "true", "sortBy": "SortName", "startIndex": start, "limit": "100"])
        case .artists:
            r = try? await client.get("Artists/AlbumArtists", query: ["userId": client.userId, "parentId": library.id, "sortBy": "SortName",
                                                                      "startIndex": start, "limit": "100", "fields": "PrimaryImageAspectRatio"])
        case .songs:
            r = try? await client.browse(["parentId": library.id, "includeItemTypes": "Audio", "recursive": "true",
                                          "sortBy": "Album,ParentIndexNumber,IndexNumber,SortName", "startIndex": start, "limit": "200"])
        case .playlists:
            r = try? await client.browse(["includeItemTypes": "Playlist", "recursive": "true", "mediaTypes": "Audio", "sortBy": "SortName", "startIndex": start, "limit": "100"])
        case .genres:
            if items.isEmpty { let g = (try? await client.musicGenres(parentId: library.id)) ?? []; items = g; total = g.count }
            return
        case .home:
            return
        }
        guard let r else { total = items.count; return }
        items += r.items
        total = r.totalRecordCount ?? items.count
    }

    static func genreGradient(_ name: String) -> LinearGradient {
        let hue = Double(abs(name.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) } % 360)) / 360
        return LinearGradient(colors: [Color(hue: hue, saturation: 0.75, brightness: 0.75),
                                       Color(hue: (hue + 0.08).truncatingRemainder(dividingBy: 1), saturation: 0.8, brightness: 0.5)],
                              startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct TVAlbumView: View {
    let album: BaseItem
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var tracks: [BaseItem] = []
    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            VStack(alignment: .leading, spacing: 20) {
                TVImage(url: app.client?.albumArtURL(for: album, width: 900)).frame(width: 420, height: 420).clipShape(RoundedRectangle(cornerRadius: 20))
                Text(album.name ?? "").font(.sora(.title3).bold())
                Text(album.artistLine ?? "").foregroundStyle(Theme.violet)
                HStack(spacing: 24) {
                    Button { audio.play(tracks, client: app.client) } label: { Label("Play", systemImage: "play.fill") }.hueAction(primary: true, hue: Theme.violet)
                    Button { audio.play(tracks, shuffle: true, client: app.client) } label: { Label("Shuffle", systemImage: "shuffle") }.hueAction()
                    Button { if let c = app.client { Task { await audio.play(station: Stations.radio(name: "\(album.name ?? "Album") Radio", seedId: album.id), client: c) } } } label: { Image(systemName: "dot.radiowaves.left.and.right") }.hueAction()
                }
            }
            .frame(width: 540, alignment: .leading)   // room for Play, Shuffle and Radio side by side under the cover
            .frame(maxHeight: .infinity, alignment: .top)
            // One focus area for the whole left column: pressing left from any song (not just the ones level
            // with the buttons) jumps to Play / Shuffle / Radio.
            .focusSection()
            List {
                ForEach(Array(tracks.enumerated()), id: \.element.id) { n, t in
                    Button { audio.play(tracks, startAt: n, client: app.client) } label: {
                        HStack {
                            Text(t.trackNumber.map(String.init) ?? "").foregroundStyle(.secondary).frame(width: 50, alignment: .leading)
                            Text(t.trackTitle)
                            Spacer()
                            Text(t.runtimeText ?? "").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(80)
        .task { if !tracks.isEmpty { return }; tracks = (try? await (album.type == "Playlist" ? app.client?.playlistItems(album.id) : app.client?.albumTracks(album.id))) ?? [] }
    }
}

struct TVArtistView: View {
    let artist: BaseItem
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @State private var albums: [BaseItem] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                HStack(spacing: 40) {
                    Text(artist.name ?? "").font(.sora(.title2).bold())
                    Button { if let c = app.client { Task { await audio.play(station: Stations.radio(name: "\(artist.name ?? "Artist") Radio", seedId: artist.id), client: c) } } } label: {
                        Label("Artist Radio", systemImage: "dot.radiowaves.left.and.right")
                    }.hueAction(primary: true, hue: Theme.violet)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 200), spacing: 40)], spacing: 44) {
                    ForEach(albums) { a in
                        VStack(alignment: .leading) {
                            NavigationLink(value: a) { TVImage(url: app.client?.albumArtURL(for: a, width: 400)).frame(width: 200, height: 200) }.buttonStyle(.card)
                            Text(a.name ?? "").font(.sora(.caption).bold()).lineLimit(1)
                        }.frame(width: 200)
                    }
                }
            }.padding(80)
        }
        .task { if albums.isEmpty { albums = (try? await app.client?.artistAlbums(artist.id)) ?? [] } }
    }
}

/// Full-screen Now Playing: the artwork, song, artist and album, a progress bar with times, the transport buttons,
/// the DJ's line, and the lyrics (lit up line by line when they're synced).
struct TVNowPlaying: View {
    @Environment(AppState.self) private var app
    @Environment(AudioPlayer.self) private var audio
    @Environment(\.dismiss) private var dismiss
    @State private var lyrics: Lyrics?
    @State private var showLyrics = true
    @State private var showQueue = false
    @State private var quality: AudioQuality?
    @FocusState private var focused: Control?
    private enum Control: Hashable { case shuffle, previous, playPause, next, repeatMode, heart, lyrics, queue }

    var body: some View {
        ZStack {
            if let cur = audio.current {
                // The artwork's colours, blurred, behind everything.
                TVImage(url: app.client?.albumArtURL(for: cur, width: 600))
                    .scaleEffect(1.4).blur(radius: 90).opacity(0.75).ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.55), .black.opacity(0.92)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    if showLyrics, let lyrics {
                        HStack(alignment: .top, spacing: 90) {
                            VStack(alignment: .leading, spacing: 22) {
                                artwork(cur, size: 420)
                                Text(cur.trackTitle).font(.system(size: 42, weight: .heavy)).lineLimit(2)
                                Text(cur.artistLine ?? "").font(.sora(.title3)).foregroundStyle(.secondary).lineLimit(1)
                                if let quality { badges(quality) }
                            }
                            .frame(width: 520, alignment: .leading)
                            LyricsView(lyrics: lyrics, time: audio.currentTime, duration: audio.duration, fontSize: 52, lineSpacing: 28)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, 100).padding(.top, 70)
                    } else {
                        HStack(alignment: .center, spacing: 90) {
                            artwork(cur, size: 580)
                            details(cur).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 110).padding(.top, 80)
                        .frame(maxHeight: .infinity)
                    }
                    progress.padding(.horizontal, 110).padding(.top, 20)
                    transport.padding(.top, 26).padding(.bottom, 50)
                }

                if showQueue { queuePanel.transition(.move(edge: .trailing)) }
            } else {
                Text("Nothing playing").font(.sora(.title2)).foregroundStyle(.secondary)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: showQueue)
        .animation(.easeInOut(duration: 0.35), value: showLyrics)
        .animation(.easeInOut(duration: 0.4), value: audio.djLine)
        .background(Theme.background.ignoresSafeArea())
        .onPlayPauseCommand { audio.togglePlay() }
        // Menu/Back closes the queue panel first; otherwise it leaves Now Playing. The music keeps going —
        // AudioPlayer lives for the whole app, so you can browse Music, the rest of Huefin, or the Apple TV Home screen.
        .onExitCommand {
            if showQueue { showQueue = false; focused = .queue } else { dismiss() }
        }
        .task(id: audio.current?.id) { await loadDetails() }
        .onAppear { focused = .playPause }
    }

    private func artwork(_ cur: BaseItem, size: CGFloat) -> some View {
        TVImage(url: app.client?.albumArtURL(for: cur, width: 1000))
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 28))
            .shadow(color: .black.opacity(0.55), radius: 40, y: 20)
            .scaleEffect(audio.isPlaying ? 1 : 0.94)
            .animation(.spring(response: 0.5, dampingFraction: 0.75), value: audio.isPlaying)
    }

    private func details(_ cur: BaseItem) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 16) {
                if let s = audio.station {
                    Label("PLAYING FROM \(s.name.uppercased())", systemImage: "waveform")
                        .font(.sora(.caption).weight(.heavy))
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .background(Theme.violet.opacity(0.32), in: Capsule())
                }
                if let quality { badges(quality) }
            }
            Text(cur.trackTitle).font(.system(size: 72, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.7)
            if let artist = cur.artistLine, !artist.isEmpty {
                Text(artist).font(.sora(.title2).weight(.semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
            let albumLine = [cur.album, cur.productionYear.map(String.init)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            if !albumLine.isEmpty {
                Text(albumLine).font(.sora(.headline)).foregroundStyle(.secondary).lineLimit(1)
            }
            // What the DJ just said; it fades away once it's been said.
            if let line = audio.djLine {
                HStack(alignment: .top, spacing: 18) {
                    Image(systemName: "mic.fill").font(.system(size: 22, weight: .bold))
                        .frame(width: 52, height: 52)
                        .background(LinearGradient(colors: [Theme.violet, Theme.red], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
                    Text(line).font(.sora(.callout)).lineLimit(3)
                }
                .padding(24)
                .background(Theme.card.opacity(0.8), in: RoundedRectangle(cornerRadius: 24))
                .transition(.opacity)
                .padding(.top, 8)
            }
        }
    }

    private func badges(_ q: AudioQuality) -> some View {
        HStack(spacing: 12) {
            if let b = q.badge {
                Text(b).font(.sora(.caption).weight(.heavy))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .overlay(Capsule().stroke(.white.opacity(0.45), lineWidth: 2))
            }
            if let d = q.detail {
                Text(d).font(.sora(.caption).weight(.bold))
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.white.opacity(0.12), in: Capsule())
            }
        }
    }

    private var transport: some View {
        let fav = audio.current.map { audio.isFavorite($0) } ?? false
        return HStack(spacing: 30) {
            Button { audio.toggleShuffle() } label: { Image(systemName: "shuffle").foregroundStyle(audio.isShuffled ? Theme.green : .white) }
                .hueAction().focused($focused, equals: .shuffle)
            Button { audio.previous() } label: { Image(systemName: "backward.fill") }
                .hueAction().focused($focused, equals: .previous)
            Button { audio.togglePlay() } label: { Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill") }
                .hueAction(primary: true, hue: Theme.violet).focused($focused, equals: .playPause)
            Button { audio.next() } label: { Image(systemName: "forward.fill") }
                .hueAction().disabled(!audio.hasNext).focused($focused, equals: .next)
            Button { audio.cycleRepeat() } label: {
                Image(systemName: audio.repeatMode == .one ? "repeat.1" : "repeat").foregroundStyle(audio.repeatMode == .off ? .white : Theme.green)
            }
            .hueAction().focused($focused, equals: .repeatMode)
            Spacer().frame(width: 40)
            Button { if let c = audio.current { audio.toggleFavorite(c) } } label: {
                Image(systemName: fav ? "heart.fill" : "heart").foregroundStyle(fav ? Theme.red : .white)
            }
            .hueAction().focused($focused, equals: .heart)
            if lyrics != nil {
                Button { showLyrics.toggle() } label: { Label("Lyrics", systemImage: "quote.bubble") }
                    .hueAction(primary: showLyrics, hue: Theme.violet).focused($focused, equals: .lyrics)
            }
            Button { showQueue = true } label: { Label("Up Next", systemImage: "list.bullet") }
                .hueAction().focused($focused, equals: .queue)
        }
    }

    private var progress: some View {
        let total = max(audio.duration, 0)
        let now = min(max(0, audio.currentTime), total > 0 ? total : max(0, audio.currentTime))
        return VStack(spacing: 12) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.22))
                    Capsule().fill(Color.white).frame(width: total > 0 ? max(10, g.size.width * CGFloat(now / total)) : 0)
                }
            }
            .frame(height: 10)
            HStack {
                Text(Self.clock(now))
                Spacer()
                Text(total > 0 ? "-" + Self.clock(total - now) : "")
            }
            .font(.sora(.caption).weight(.semibold).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    /// Up Next slides in from the right; pick a song to jump to it.
    private var queuePanel: some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 24) {
                Text("Up Next").font(.sora(.title2).weight(.heavy))
                if let s = audio.station {
                    Text("Playing from \(s.name). Keeps going with more music.").font(.sora(.callout)).foregroundStyle(.secondary)
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(audio.upcoming) { entry in
                            Button { audio.jump(to: entry); showQueue = false } label: {
                                HStack(spacing: 22) {
                                    TVImage(url: app.client?.albumArtURL(for: entry.item, width: 160)).frame(width: 80, height: 80)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(entry.item.trackTitle).font(.sora(.callout).weight(.semibold)).lineLimit(1)
                                        Text(entry.item.artistLine ?? "").font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        if audio.upcoming.isEmpty {
                            Text("Nothing queued after this song.").foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 20)
                }
                Button(role: .destructive) { audio.stop() } label: { Label("Stop music", systemImage: "stop.fill") }
            }
            .padding(60)
            .frame(width: 820)
            .frame(maxHeight: .infinity)
            .background(.ultraThinMaterial)
        }
        .ignoresSafeArea()
    }

    private static func clock(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    private func loadDetails() async {
        lyrics = nil
        guard let cur = audio.current else { return }
        quality = AudioQuality(item: cur)
        guard !cur.isAudiobook, let client = app.client else { return }
        async let foundLyrics = client.lyrics(itemId: cur.id)
        async let full = try? await client.item(cur.id)
        let (l, f) = await (foundLyrics, full)
        guard !Task.isCancelled, audio.current?.id == cur.id else { return }
        withAnimation(.easeInOut(duration: 0.3)) { lyrics = l }
        if let f, let q = AudioQuality(item: f) { quality = q }
    }
}

// MARK: Settings

struct TVSettingsView: View {
    @Environment(AppState.self) private var app
    @State private var adding = false
    @AppStorage(Appearance.key) private var appearance = "huefin"
    @State private var pinTask: ProfilePINTask?
    @State private var pinTick = 0
    @State private var groups: [SyncPlayManager.GroupInfo] = []
    @State private var sync = SyncPlayManager.shared
    @AppStorage(PlaybackPrefs.keys.autoIntro) private var autoIntro = false
    @AppStorage(SubtitleStyle.keys.size) private var subSize = "medium"
    @AppStorage(SubtitleStyle.keys.color) private var subColor = "white"
    @AppStorage(SubtitleStyle.keys.background) private var subBackground = "shadow"
    @AppStorage(SubtitleStyle.keys.position) private var subPosition = "bottom"
    @AppStorage(PlaybackPrefs.keys.autoCredits) private var autoCredits = false
    @AppStorage("prism.askWhoIsWatching") private var askWho = true
    @AppStorage(EnginePrefs.nativeKey) private var nativeEngine = true
    @AppStorage(UpscalePrefs.key) private var upscale = true
    @AppStorage(PlaybackPrefs.keys.engine) private var engine = PlaybackEngine.auto.rawValue
    @AppStorage("huefin.presentMode") private var presentMode = "decoded"
    @AppStorage("huefin.dvDecoded.v2") private var dvDecoded = true
    @AppStorage(Accent.key) private var accent = "sky"

    var body: some View {
        @Bindable var app = app
        List {
            Section {
                NavigationLink { TVRewindView() } label: {
                    Label("Huefin Rewind — your year of watching", systemImage: "sparkles.tv")
                }
            }
            Section {
                Picker("Accent colour", selection: $accent) {
                    ForEach(Accent.choices) { c in
                        Label { Text(c.name) } icon: { Image(systemName: "circle.fill").foregroundStyle(c.color) }.tag(c.id)
                    }
                }
            } footer: { Text("Used for progress bars and the playhead.") }
            Section("Who's watching") {
                ForEach(app.accounts, id: \.key) { a in
                    Button {
                        if a.key != app.session?.key, ProfileLock.hasPIN(a.key) { pinTask = .init(kind: .open, account: a) }
                        else { app.switchTo(a) }
                    } label: {
                        HStack {
                            if ProfileLock.hasPIN(a.key) { Image(systemName: "lock.fill").foregroundStyle(.secondary) }
                            Text(a.userName).bold()
                            Text(a.serverName ?? a.serverURL).foregroundStyle(.secondary)
                            Spacer()
                            if a.key == app.session?.key { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green) }
                        }
                    }
                    .contextMenu { Button("Sign out \(a.userName)", role: .destructive) {
                        if ProfileLock.hasPIN(a.key) { pinTask = .init(kind: .remove, account: a) } else { Task { await app.remove(a) } }
                    } }
                }
                Button("Add someone") { adding = true }
                if let me = app.session {
                    let locked = ProfileLock.hasPIN(me.key)
                    Button(locked ? "Remove PIN from \(me.userName)" : "Add a PIN to \(me.userName)") {
                        pinTask = .init(kind: locked ? .clear : .set, account: me)
                    }
                    .id(pinTick)
                    if let limit = ProfileLock.limitLabel(me.key) {
                        Text("Kids' limit: up to \(limit) · set per user on your Jellyfin server").foregroundStyle(.secondary)
                    }
                }
                Toggle("Ask who's watching when Huefin opens", isOn: $askWho)
            }
            Section("Watch Together") {
                if sync.groupId != nil {
                    Text("In \(sync.groupName ?? "a group") with \(sync.participants.joined(separator: ", "))")
                    Button("Leave group", role: .destructive) { Task { await sync.leave() } }
                } else {
                    ForEach(groups) { g in
                        Button("Join \(g.name)") { if let c = app.client { Task { try? await sync.join(client: c, group: g, model: nil) } } }
                    }
                    Button("Look for groups") { Task { if let c = app.client { groups = await sync.listGroups(client: c) } } }
                    Text("Someone starts a group from Huefin on their phone or PC (or Jellyfin's web app); join it here and play, pause and seeking are shared.")
                        .font(.sora(.caption)).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Audio language", selection: Binding(get: { app.trackPrefs.audioLanguage }, set: { app.trackPrefs.audioLanguage = $0 })) {
                    Text("File default").tag("")
                    ForEach(Languages.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                .pickerStyle(.menu)
                Picker("Subtitles", selection: Binding(get: { app.trackPrefs.subtitleMode }, set: { app.trackPrefs.subtitleMode = $0 })) {
                    ForEach(SubtitleMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("Subtitle language", selection: Binding(get: { app.trackPrefs.subtitleLanguage }, set: { app.trackPrefs.subtitleLanguage = $0 })) {
                    ForEach(Languages.all, id: \.code) { Text($0.name).tag($0.code) }
                }
                .pickerStyle(.menu)
            } header: {
                Text("Audio & Subtitles")
            } footer: {
                Text("Used for everything you play, on every device you sign in to. Change tracks in the player for one show and Huefin remembers that show's choice.")
                    .font(.sora(.caption)).foregroundStyle(.secondary)
            }
            Section("Subtitle look") {
                Picker("Size", selection: $subSize) { ForEach(SubtitleStyle.sizes, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Color", selection: $subColor) { ForEach(SubtitleStyle.colors, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Background", selection: $subBackground) { ForEach(SubtitleStyle.backgrounds, id: \.id) { Text($0.name).tag($0.id) } }
                Picker("Position", selection: $subPosition) { ForEach(SubtitleStyle.positions, id: \.id) { Text($0.name).tag($0.id) } }
            }
            Section("Playback") {
                Toggle("Automatic quality", isOn: Binding(get: { app.autoQuality }, set: { app.autoQuality = $0; app.persistSettings() }))
                Button {
                    app.checkSpeed(force: true)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Connection · test again")
                        Text(app.speedStatus).font(.sora(.caption)).foregroundStyle(.secondary)
                    }
                }
                Picker(app.autoQuality ? "Never more than" : "Streaming quality", selection: $app.maxBitrate) {
                    ForEach([200, 120, 80, 40, 20, 10], id: \.self) { m in Text(m == 200 ? "Maximum" : "\(m) Mbps").tag(m * 1_000_000) }
                }
                .onChange(of: app.maxBitrate) { _, _ in app.persistSettings() }
                Toggle("Skip intros automatically", isOn: $autoIntro)
                Toggle("Go straight to the next episode at the credits", isOn: $autoCredits)
                Picker("Player", selection: $engine) {
                    Text("Automatic (Apple's player when it can)").tag(PlaybackEngine.auto.rawValue)
                    Text("Huefin Engine always").tag(PlaybackEngine.prism.rawValue)
                    Text("Apple's player only").tag(PlaybackEngine.apple.rawValue)
                }
                if engine == PlaybackEngine.prism.rawValue {
                    Picker("Engine picture timing (test)", selection: $presentMode) {
                        Text("A · follows the sound's clock").tag("sync")
                        Text("B · own clock, kept centred").tag("centred")
                        Text("C · decoded ahead by Huefin (recommended)").tag("decoded")
                    }
                    if presentMode == "decoded" {
                        Toggle("Dolby Vision through C too", isOn: $dvDecoded)
                    }
                }
                Toggle("Native Dolby Vision engine (beta)", isOn: $nativeEngine)
                Toggle("Huefin Sharp: sharper SD and 720p", isOn: $upscale)
            }
            Section("Connection") {
                LabeledContent("Using", value: app.route == .local ? "Home network" : "Remote address")
                Toggle("Send problem reports to my server", isOn: Binding(
                    get: { PlaybackDiary.enabled },
                    set: { UserDefaults.standard.set($0, forKey: PlaybackDiary.enabledKey) }))
                LabeledContent("Top Shelf", value: WatchShelf.folder != nil ? "Connected"
                               : WatchShelf.keychainWorks ? "Connected (keychain)"
                               : WatchShelf.profile == nil ? "Not set up (no install profile found)"
                               : "Not set up (keychain: \(WatchShelf.keychainGroups.first ?? "none allowed"))")
                LabeledContent("Server", value: app.session?.serverURL ?? "")
                Button("Check connection") { Task { await app.recheckConnection() } }
            }
            Section("About") {
                if let c = app.client {
                    NavigationLink { FeedbackView(client: c) } label: {
                        Label("Send feedback", systemImage: "bubble.left.and.text.bubble.right")
                    }
                }
                NavigationLink { TVLicensesView() } label: {
                    Label("Open-source licences", systemImage: "doc.text")
                }
            }
            Section {
                Button("Sign out", role: .destructive) { Task { await app.logout() } }
            } footer: { Text("Huefin for Apple TV \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")") }
        }
        .frame(maxWidth: 1300)
        .fullScreenCover(isPresented: $adding) { TVLoginView(adding: true) { adding = false } }
        .fullScreenCover(item: $pinTask) { ProfilePINScreen(task: $0) { pinTask = nil; pinTick += 1 } }
    }
}

struct TVProfilePicker: View {
    /// Opened because the last profile is locked: even that profile needs its PIN.
    var atLaunch = false
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var unlocking: LockedProfile?
    private let hues = [Theme.red, Theme.blue, Theme.orange, Theme.green, Theme.violet]
    var body: some View {
        VStack(spacing: 70) {
            Text("Who's watching?").font(.system(size: 52, weight: .heavy))
            HStack(spacing: 70) {
                ForEach(Array(app.accounts.enumerated()), id: \.element.key) { n, a in
                    Button {
                        if (a.key != app.session?.key || atLaunch) && ProfileLock.hasPIN(a.key) { unlocking = LockedProfile(account: a) }
                        else { app.switchTo(a); dismiss() }
                    } label: {
                        VStack(spacing: 20) {
                            Text(String(a.userName.prefix(1)).uppercased()).font(.system(size: 72, weight: .black)).foregroundStyle(Theme.ink)
                                .frame(width: 180, height: 180).background(hues[n % hues.count])
                                .overlay(alignment: .bottomTrailing) {
                                    if ProfileLock.hasPIN(a.key) {
                                        Image(systemName: "lock.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.white)
                                            .padding(12).background(.black.opacity(0.6), in: Circle()).padding(10)
                                    }
                                }
                        }
                    }.buttonStyle(.card)
                    .overlay(alignment: .bottom) {
                        VStack(spacing: 4) {
                            Text(a.userName).font(.sora(.title3).bold())
                            if let limit = ProfileLock.limitLabel(a.key) {
                                Text("Kids · up to \(limit)").font(.sora(.caption).bold()).foregroundStyle(Theme.green)
                            }
                        }.offset(y: 75)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background.ignoresSafeArea())
        .interactiveDismissDisabled(atLaunch)
        .fullScreenCover(item: $unlocking) { locked in
            PINPad(title: "Enter \(locked.account.userName)'s PIN", submit: { pin in
                guard ProfileLock.check(pin, for: locked.account.key) else { return false }
                unlocking = nil
                let a = locked.account
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { app.switchTo(a); dismiss() }
                return true
            }, cancel: { unlocking = nil })
        }
    }
}


/// Search inside Music: artists, albums and songs, as you type.
struct TVMusicSearchView: View {
    let libraryId: String?
    @Environment(AppState.self) private var app
    @State private var query = ""
    @State private var artists: [BaseItem] = []
    @State private var albums: [BaseItem] = []
    @State private var songs: [BaseItem] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                if !artists.isEmpty { TVShelf(title: "Artists") { ForEach(artists) { TVPosterCard(item: $0) } } }
                if !albums.isEmpty { TVShelf(title: "Albums") { ForEach(albums) { TVPosterCard(item: $0) } } }
                if !songs.isEmpty {
                    TVShelf(title: "Songs") {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                            TVLandscapeCard(item: song, width: 300) { AudioPlayer.shared.play(songs, startAt: i, client: app.client) }
                        }
                    }
                }
            }.padding(.vertical, 40)
        }
        .searchable(text: $query, prompt: "Songs, albums, artists")
        .itemDestinations()
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2, let c = app.client else { artists = []; albums = []; songs = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            async let ar = try? c.browse(["searchTerm": q, "includeItemTypes": "MusicArtist", "recursive": "true", "limit": "20"])
            async let al = try? c.browse(["searchTerm": q, "parentId": libraryId, "includeItemTypes": "MusicAlbum", "recursive": "true", "limit": "30"])
            async let so = try? c.browse(["searchTerm": q, "parentId": libraryId, "includeItemTypes": "Audio", "recursive": "true", "limit": "60"])
            let (a, b, d) = await (ar, al, so)
            guard !Task.isCancelled else { return }
            artists = a?.items ?? []; albums = b?.items ?? []; songs = d?.items ?? []
        }
    }
}
