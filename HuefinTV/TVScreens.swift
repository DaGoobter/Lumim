import SwiftUI

// MARK: Sign in

struct TVLoginView: View {
    @Environment(AppState.self) private var app
    var adding = false
    var done: (() -> Void)? = nil
    @AppStorage("tv.lastServer") private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @State private var code: String?
    @State private var qcTask: Task<Void, Never>?
    @State private var found: [ServerDiscovery.Found] = []
    @State private var searching = false

    var body: some View {
        HStack(alignment: .center, spacing: 140) {
            // Brand side.
            VStack(alignment: .leading, spacing: 34) {
                Image("Mark").resizable().scaledToFit().frame(width: 164, height: 164)
                    .clipShape(RoundedRectangle(cornerRadius: 38, style: .continuous))
                HuefinWordmark(size: 96)
                Text(adding ? "Add someone to this Apple TV" : "Connect to your Jellyfin server")
                    .font(.sora(.title3)).foregroundStyle(.secondary)
                if let code {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("On your phone: Huefin → Settings → Quick Connect, and enter").font(.sora(.title3)).foregroundStyle(.secondary)
                        Text(code).font(.system(size: 100, weight: .heavy, design: .monospaced)).foregroundStyle(Theme.green)
                        HStack(spacing: 16) { ProgressView(); Text("Waiting for approval…").foregroundStyle(.secondary) }
                    }.padding(.top, 20)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Form side.
            VStack(alignment: .leading, spacing: 30) {
                // Servers found on this network: choose one instead of typing with the remote.
                Color.clear.frame(height: 0).task {
                    guard !searching, found.isEmpty else { return }
                    searching = true
                    found = await ServerDiscovery.scan()
                    searching = false
                    if found.count == 1, server.isEmpty { server = found[0].address }
                }
                if searching && found.isEmpty {
                    HStack(spacing: 16) { ProgressView(); Text("Looking for servers on your network…").foregroundStyle(.secondary) }
                }
                ForEach(found) { f in
                    Button { server = f.address } label: {
                        HStack(spacing: 18) {
                            Image(systemName: server == f.address ? "checkmark.circle.fill" : "server.rack")
                            VStack(alignment: .leading, spacing: 4) {
                                Text(f.name).bold()
                                Text(f.address).font(.sora(.caption)).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(TVHueButtonStyle())
                }
                field("Server", "e.g. 192.168.1.20:8096") {
                    TextField("Server address", text: $server)
                        .textContentType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
                }
                field("Username", nil) {
                    TextField("Username", text: $username).textContentType(.username).autocorrectionDisabled().textInputAutocapitalization(.never)
                }
                field("Password", nil) { SecureField("Password", text: $password).textContentType(.password) }
                Button { signIn() } label: {
                    HStack(spacing: 16) { if busy && code == nil { ProgressView() }; Text("Sign In").bold() }
                }
                .buttonStyle(TVHueButtonStyle(filled: true))
                .disabled(busy || server.isEmpty || username.isEmpty)
                if code == nil {
                    Button { quickConnect() } label: { Label("Sign in with Quick Connect", systemImage: "qrcode") }
                        .buttonStyle(TVHueButtonStyle())
                        .disabled(busy || server.isEmpty)
                } else {
                    Button { qcTask?.cancel(); code = nil; busy = false } label: { Text("Cancel Quick Connect") }
                        .buttonStyle(TVHueButtonStyle())
                }
                if adding { Button { done?() } label: { Text("Cancel") }.buttonStyle(TVHueButtonStyle()) }
                if let error { Text(error).foregroundStyle(Theme.red).font(.sora(.title3)) }
            }
            .frame(width: 780)
        }
        .padding(.horizontal, 120)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            ZStack {
                Theme.background
                RadialGradient(colors: [Theme.violet.opacity(0.45), .clear], center: .topLeading, startRadius: 0, endRadius: 1300)
                RadialGradient(colors: [Theme.red.opacity(0.32), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 1300)
            }
            .ignoresSafeArea()
        )
        .ignoresSafeArea()
        .onDisappear { qcTask?.cancel() }
    }

    private func field<F: View>(_ label: String, _ hint: String?, @ViewBuilder _ content: () -> F) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(label).font(.sora(.headline)).foregroundStyle(.secondary)
                if let hint { Text(hint).font(.sora(.callout)).foregroundStyle(.tertiary) }
            }
            content()
        }
    }

    private func signIn() {
        busy = true; error = nil
        Task {
            do { try await app.login(server: server.trimmingCharacters(in: .whitespaces), username: username.trimmingCharacters(in: .whitespaces), password: password); done?() }
            catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func quickConnect() {
        busy = true; error = nil
        qcTask = Task {
            do {
                let start = try await app.quickConnectStart(server: server.trimmingCharacters(in: .whitespaces))
                code = start.code; busy = false
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(3))
                    let state = try await start.client.quickConnectState(secret: start.secret)
                    if state.authenticated == true {
                        try await app.quickConnectFinish(client: start.client, info: start.info, secret: start.secret)
                        done?(); return
                    }
                }
            } catch is CancellationError {
            } catch { self.error = error.localizedDescription; code = nil; busy = false }
        }
    }
}

// MARK: Home

struct TVHomeView: View {
    @Environment(AppState.self) private var app
    @State private var resume: [BaseItem] = []
    @State private var nextUp: [BaseItem] = []
    @State private var myList: [BaseItem] = []
    @State private var latest: [(BaseItem, [BaseItem])] = []
    @State private var featured: BaseItem?
    @State private var loaded = false
    @State private var studios = TVStudioCatalog.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                if let f = featured { hero(f) }
                if !resume.isEmpty {
                    TVShelf(title: "Continue Watching") {
                        ForEach(resume) { i in TVLandscapeCard(item: i) { play(i) } }
                    }
                }
                if !nextUp.isEmpty {
                    TVShelf(title: "Up Next") { ForEach(nextUp) { i in TVLandscapeCard(item: i) { play(i) } } }
                }
                if let y = RewindSeason.featuredYear() {
                    RewindBanner(year: y).padding(.horizontal, 80)
                }
                if !myList.isEmpty {
                    TVShelf(title: "My List") { ForEach(myList) { TVPosterCard(item: $0) } }
                }
                ForEach(latest, id: \.0.id) { lib, items in
                    TVShelf(title: "New in \(lib.name ?? "Library")") {
                        ForEach(items) { TVPosterCard(item: $0) }
                    }
                }
                // Studios and networks, biggest first; a tile opens everything from that studio or network.
                ForEach([StudioBrand.Kind.studio, .network], id: \.self) { kind in
                    let brands = Array(studios.brands.filter { $0.kind == kind }.prefix(14))
                    if !brands.isEmpty {
                        TVShelf(title: kind == .studio ? "Studios" : "Networks") {
                            ForEach(brands) { TVStudioHomeCard(brand: $0) }
                        }
                    }
                }
                if !loaded { ProgressView().frame(maxWidth: .infinity).padding(100) }
            }.padding(.bottom, 80)
        }
        .ignoresSafeArea(edges: [.horizontal, .top])   // the artwork runs up behind the tabs
        .itemDestinations()
        .navigationDestination(for: StudioBrand.self) { TVStudioBrandView(brand: $0) }
        .task { if !loaded { await load() } }
        // After watching something, quietly refresh Continue Watching and Up Next (your place on screen stays).
        .onChange(of: AppRouter.shared.playerClosedAt) { _, _ in Task { await load() } }
    }

    private func hero(_ f: BaseItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            TVImage(url: app.client?.backdropURL(for: f, width: 1920)).frame(maxWidth: .infinity).frame(height: 680)
            LinearGradient(colors: [.clear, Theme.background], startPoint: .center, endPoint: .bottom)
            LinearGradient(colors: [Theme.background.opacity(0.9), .clear], startPoint: .leading, endPoint: .center)
            VStack(alignment: .leading, spacing: 18) {
                if let logo = app.client?.logoURL(for: f) { TVImage(url: logo, contentMode: .fit).frame(maxWidth: 460, maxHeight: 130, alignment: .leading) }
                else { Text(f.displayTitle).font(.system(size: 50, weight: .black)) }
                Text([f.episodeLabel, f.productionYear.map(String.init), f.officialRating, f.runtimeText].compactMap { $0 }.joined(separator: "  ·  "))
                    .foregroundStyle(.secondary)
                Text(f.overview ?? "").font(.sora(.callout)).lineLimit(3).frame(maxWidth: 820, alignment: .leading)
                HStack(spacing: 30) {
                    Button { play(f) } label: { Label((f.progress ?? 0) > 0 ? "Resume" : "Play", systemImage: "play.fill") }.hueAction(primary: true)
                    NavigationLink(value: f) { Label("Details", systemImage: "info.circle") }.hueAction()
                }
            }.padding(.horizontal, 80).padding(.bottom, 40)
        }
    }

    private func play(_ i: BaseItem) { AppRouter.shared.playRequest = PlaybackRequest(item: i, startTicks: i.resumeTicks) }

    /// What Home showed last time, saved so it appears instantly on launch (then refreshes).
    private struct SavedHome: Codable { var resume, nextUp, myList: [BaseItem]; var latestLibs: [BaseItem]; var latestItems: [[BaseItem]] }
    private var savedKey: String { "home-tv-" + (app.client?.userId ?? "") }

    private func load() async {
        guard let c = app.client else { return }
        if !loaded, let saved = ScreenCache.load(SavedHome.self, savedKey) {
            resume = saved.resume; nextUp = saved.nextUp; myList = saved.myList
            latest = Array(zip(saved.latestLibs, saved.latestItems))
            featured = resume.first ?? latest.first?.1.first { $0.backdropImageTags?.isEmpty == false }
            loaded = true
        }
        async let r = (try? await c.resume()) ?? []
        async let n = (try? await c.nextUp()) ?? []
        async let fav = c.favorites()
        let views = ((try? await c.userViews()) ?? []).filter { ["movies", "tvshows", "homevideos", "mixed", nil].contains($0.collectionType) }
        // Every library's "Latest" at the same time (it used to fetch them one after another), kept in library order.
        let fetched = await withTaskGroup(of: (Int, [BaseItem]).self) { group in
            for (i, v) in views.enumerated() { group.addTask { (i, (try? await c.latest(parentId: v.id)) ?? []) } }
            var all: [Int: [BaseItem]] = [:]
            for await (i, items) in group { all[i] = items }
            return all
        }
        let out: [(BaseItem, [BaseItem])] = views.enumerated().compactMap { i, v in
            guard let l = fetched[i], !l.isEmpty else { return nil }
            return (v, l)
        }
        resume = await r; nextUp = await n; myList = await fav; latest = out
        ScreenCache.save(SavedHome(resume: resume, nextUp: nextUp, myList: myList, latestLibs: out.map(\.0), latestItems: out.map(\.1)), savedKey)
        // Posters for the rows below the screen start loading now, so they're ready when you scroll down.
        ImagePipeline.shared.prefetch(out.flatMap { $0.1.prefix(8) }.map { c.posterURL(for: $0, width: 400) })
        let (rr, nn) = (resume, nextUp)
        Task.detached(priority: .utility) { await ShelfPublisher.publish(resume: rr, nextUp: nn, client: c) }
        featured = resume.first ?? out.first?.1.first { $0.backdropImageTags?.isEmpty == false }
        loaded = true
        await studios.load(c)
    }
}

// MARK: Library

struct TVLibrariesView: View {
    @Environment(AppState.self) private var app
    @State private var views: [BaseItem] = []
    @AppStorage("huefin.libraryMode") private var mode = "libraries"
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                HStack(spacing: 20) {
                    ForEach([("libraries", "Libraries"), ("studios", "Studios"), ("networks", "Networks")], id: \.0) { tag, title in
                        Button(title) { mode = tag }.buttonStyle(TVHueButtonStyle(filled: mode == tag, hue: Theme.blue, expand: false))
                    }
                }
                switch mode {
                case "studios": TVStudioGrid(kind: .studio)
                case "networks": TVStudioGrid(kind: .network)
                default:
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40), count: 4), spacing: 44) {
                        ForEach(views) { lib in
                            NavigationLink(value: lib) {
                                ZStack(alignment: .bottomLeading) {
                                    TVLibraryArt(library: lib)
                                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
                                    Text(lib.name ?? "").font(.sora(.headline)).padding(20)
                                }.frame(height: 200)
                            }.buttonStyle(.card)
                        }
                    }
                }
            }.padding(80)
        }
        .itemDestinations()
        .navigationDestination(for: StudioBrand.self) { TVStudioBrandView(brand: $0) }
        .task { if views.isEmpty { views = (try? await app.client?.userViews()) ?? [] } }
    }
}

struct TVItemRoute: View {
    let item: BaseItem
    var body: some View {
        switch item.type {
        case "CollectionFolder", "UserView":
            if item.collectionType == "music" { TVMusicView(library: item) }
            else if item.collectionType == "livetv" { TVLiveView() }
            else { TVGrid(parent: item) }
        case "Folder", "BoxSet": TVGrid(parent: item)
        case "Playlist": if item.mediaType == "Audio" { TVAlbumView(album: item) } else { TVGrid(parent: item) }
        case "MusicAlbum": TVAlbumView(album: item)
        case "MusicArtist": TVArtistView(artist: item)
        case "Book": VStack(spacing: 20) { Image(systemName: "book").font(.system(size: 80)); Text("Read books in Huefin on your phone, tablet or PC.").font(.sora(.title3)) }
        default: TVDetailView(start: item)
        }
    }
}

struct TVGrid: View {
    let parent: BaseItem
    @Environment(AppState.self) private var app
    @State private var items: [BaseItem] = []
    @State private var total = Int.max
    @State private var loading = false
    @State private var sort = "SortName"
    @State private var loadedSort: String?
    @State private var show: LibraryShow = .all
    @State private var more = ExtraLibraryFilters()

    enum LibraryShow: String, CaseIterable, Identifiable {
        case all = "Everything", unwatched = "Unwatched", favorites = "Favorites", inProgress = "In progress"
        var id: String { rawValue }
        var api: String? { self == .unwatched ? "IsUnplayed" : self == .favorites ? "IsFavorite" : self == .inProgress ? "IsResumable" : nil }
    }
    private var queryKey: String { "\(sort)|\(show.rawValue)|\(more.key)" }

    private var types: (String?, Bool) {
        switch parent.collectionType {
        case "movies": return ("Movie", true)
        case "tvshows": return ("Series", true)
        case "boxsets": return ("BoxSet", true)
        case "books": return ("AudioBook", true)
        default: return (nil, false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                HStack(spacing: 20) {
                    Text(parent.name ?? "").font(.sora(.title2).bold())
                    Spacer()
                    Picker("Sort", selection: $sort) {
                        Text("Name").tag("SortName"); Text("Recently added").tag("DateCreated,SortName")
                        Text("Release date").tag("PremiereDate,ProductionYear,SortName"); Text("Rating").tag("CommunityRating,SortName")
                    }.pickerStyle(.menu)
                    Picker("Show", selection: $show) { ForEach(LibraryShow.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
                    Picker("Age", selection: $more.age) { ForEach(AgeRatingFilter.allCases) { Text($0.short == "Any" ? "Any age" : $0.short).tag($0) } }.pickerStyle(.menu)
                    Picker("Stars", selection: $more.stars) { ForEach(StarsFilter.allCases) { Text($0.label).tag($0) } }.pickerStyle(.menu)
                    Picker("Decade", selection: $more.decade) { ForEach(DecadeFilter.allCases) { Text($0.label).tag($0) } }.pickerStyle(.menu)
                }
                if !loading && items.isEmpty && (show != .all || more.isActive) {
                    Text("Nothing matches these filters.").font(.sora(.callout)).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 200), spacing: 40)], spacing: 44) {
                    ForEach(items) { i in
                        TVPosterCard(item: i).onAppear { if i.id == items.last?.id { Task { await loadMore() } } }
                    }
                }
                if loading { ProgressView().frame(maxWidth: .infinity) }
            }.padding(80)
        }
        .task(id: queryKey) {
            // Coming back from a title keeps the list (and your place); only a new sort or filter reloads it.
            if loadedSort == queryKey && !items.isEmpty { return }
            loadedSort = queryKey; items = []; total = .max; await loadMore()
        }
    }

    private func loadMore() async {
        guard let c = app.client, !loading, items.count < total else { return }
        loading = true
        let order = sort == "SortName" ? "Ascending" : "Descending"
        let filtering = show != .all || more.isActive
        if let r = try? await c.items(parentId: parent.id, types: types.0, recursive: types.1 || filtering, sortBy: sort, sortOrder: order,
                                      start: items.count, limit: 120, filters: show.api, extra: more.query) {
            items += r.items; total = r.totalRecordCount ?? items.count
        } else { total = items.count }
        loading = false
    }
}

// MARK: Detail

struct TVDetailView: View {
    let start: BaseItem
    @Environment(AppState.self) private var app
    @State private var item: BaseItem?
    @State private var seasons: [BaseItem] = []
    @State private var season: BaseItem?
    @State private var episodes: [BaseItem] = []
    @State private var similar: [BaseItem] = []
    /// The version Play uses when the server has more than one (4K and 1080p, say).
    @State private var version: String?

    private var i: BaseItem { item ?? start }
    private var source: MediaSource? { i.mediaSources?.first(where: { $0.id == version }) ?? i.mediaSources?.first }
    private func versionLabel(_ s: MediaSource) -> String {
        var parts: [String] = []
        if let n = s.name, !n.isEmpty { parts.append(n) }
        if let h = s.videoStream?.height { let r = h >= 2000 ? "4K" : h >= 1000 ? "1080p" : "\(h)p"; if !parts.contains(where: { $0.contains(r) }) { parts.append(r) } }
        if let size = s.size { parts.append(String(format: "%.1f GB", Double(size) / 1_073_741_824)) }
        return parts.isEmpty ? "Version" : parts.joined(separator: " · ")
    }
    private var showId: String? { i.isSeries ? i.id : (i.type == "Season" ? i.seriesId : nil) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 50) {
                ZStack(alignment: .bottomLeading) {
                    TVImage(url: app.client?.backdropURL(for: i, width: 1920)).frame(maxWidth: .infinity).frame(height: 720)
                    LinearGradient(colors: [.clear, Theme.background], startPoint: .center, endPoint: .bottom)
                    LinearGradient(colors: [Theme.background.opacity(0.92), .clear], startPoint: .leading, endPoint: .center)
                    VStack(alignment: .leading, spacing: 18) {
                        if let logo = app.client?.logoURL(for: i), i.type != "Episode" { TVImage(url: logo, contentMode: .fit).frame(maxWidth: 480, maxHeight: 140, alignment: .leading) }
                        else { Text(i.displayTitle).font(.system(size: 50, weight: .black)) }
                        if let e = i.episodeLabel { Text(e).font(.sora(.headline)) }
                        Text(([i.productionYear.map(String.init), i.officialRating, i.runtimeText, i.communityRating.map { String(format: "★ %.1f", $0) }].compactMap { $0 } + (source?.badges ?? [])).joined(separator: "  ·  "))
                            .foregroundStyle(.secondary)
                        Text(i.overview ?? "").font(.sora(.callout)).lineLimit(4).frame(maxWidth: 900, alignment: .leading)
                        HStack(spacing: 30) {
                            if i.isPlayable || i.isSeries {
                                Button { Task { await play() } } label: { Label((i.progress ?? 0) > 0 ? "Resume" : "Play", systemImage: "play.fill") }.hueAction(primary: true)
                            }
                            if (i.progress ?? 0) > 0 {
                                Button { AppRouter.shared.playRequest = PlaybackRequest(item: i, startTicks: 0, mediaSourceId: version) } label: { Label("From Start", systemImage: "arrow.counterclockwise") }.hueAction()
                            }
                            if i.isPlayable, let sources = i.mediaSources, sources.count > 1, let current = source {
                                Menu {
                                    ForEach(sources, id: \.id) { s in
                                        Button { version = s.id } label: {
                                            if s.id == current.id { Label(versionLabel(s), systemImage: "checkmark") } else { Text(versionLabel(s)) }
                                        }
                                    }
                                } label: { Label(versionLabel(current), systemImage: "film.stack") }
                            }
                            Button { Task { await toggleWatched() } } label: {
                                Image(systemName: i.userData?.played == true ? "checkmark.circle.fill" : "checkmark.circle")
                            }.hueAction()
                            Button { Task { _ = await app.client?.setFavorite(i.id, !(i.userData?.isFavorite ?? false)); await reload() } } label: {
                                Image(systemName: i.userData?.isFavorite == true ? "heart.fill" : "heart")
                            }.hueAction()
                        }
                        if let p = i.progress { TVProgress(value: p).frame(width: 400) }
                    }.padding(.horizontal, 80).padding(.bottom, 30)
                }
                if !seasons.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 20) {
                            ForEach(seasons) { s in
                                Button(s.name ?? "Season") { season = s }
                                    .hueAction(primary: s.id == season?.id, hue: Theme.blue)
                            }
                        }.padding(.horizontal, 80).padding(.vertical, 20)
                    }
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 44) {
                            ForEach(episodes) { e in
                                TVLandscapeCard(item: e, width: 340, subtitle: "\(e.indexNumber.map { "\($0). " } ?? "")\(e.name ?? "")") {
                                    AppRouter.shared.playRequest = PlaybackRequest(item: e, startTicks: e.resumeTicks)
                                }
                            }
                        }.padding(.horizontal, 80).padding(.vertical, 30)
                    }.scrollClipDisabled()
                }
                if !similar.isEmpty { TVShelf(title: "More Like This") { ForEach(similar) { TVPosterCard(item: $0) } } }
            }.padding(.bottom, 80)
        }
        .ignoresSafeArea(edges: [.horizontal, .top])
        .task(id: start.id) { if item == nil { await reload() } }
        .onChange(of: AppRouter.shared.playerClosedAt) { _, _ in
            // Watched on into later episodes? Come back on the last one played, so Back never lands you
            // (and Play never sends you) on an episode you've already finished.
            if i.type == "Episode", let last = AppRouter.shared.lastPlayed, last.type == "Episode",
               last.seriesId == i.seriesId, last.id != i.id { item = last }
            // A moment's wait so the player's "stopped here" reaches the server first (or Resume shows the old spot).
            do { Task { try? await Task.sleep(for: .seconds(1.2)); await reload(); if let s = season, let sid = showId { episodes = (try? await app.client?.episodes(seriesId: sid, seasonId: s.id)) ?? episodes } } }
        }
        .task(id: season?.id) {
            guard let s = season, let sid = showId, episodes.first?.seasonId != s.id else { return }
            episodes = (try? await app.client?.episodes(seriesId: sid, seasonId: s.id)) ?? []
            if episodes.isEmpty { episodes = (try? await app.client?.episodes(seriesId: sid, seasonId: nil)) ?? [] }
        }
    }

    private func reload() async {
        guard let c = app.client else { return }
        // The page, its seasons and "More Like This" all at once (they used to load one after another).
        let needSeasons = seasons.isEmpty, needSimilar = similar.isEmpty
        let sid = showId, simId = start.seriesId ?? start.id
        async let fresh = try? await c.item(i.id)
        async let ss: [BaseItem] = (needSeasons && sid != nil) ? ((try? await c.seasons(seriesId: sid!)) ?? []) : []
        async let sim: [BaseItem] = needSimilar ? await c.similar(simId) : []
        item = await fresh
        if needSeasons, sid != nil {
            seasons = await ss
            season = i.type == "Season" ? seasons.first { $0.id == i.id }
                : seasons.first { ($0.userData?.unplayedItemCount ?? 0) > 0 && ($0.indexNumber ?? 0) > 0 } ?? seasons.first
        }
        if needSimilar { similar = await sim; ImagePipeline.shared.prefetch(similar.map { c.posterURL(for: $0, width: 400) }) }
        await instantPlay(c)
    }

    /// Instant Play: when the Huefin Engine will play this, open the file now so Play starts right away.
    private func instantPlay(_ c: JellyfinClient) async {
        let it = i
        guard it.type == "Movie" || it.type == "Episode" else { return }
        let p = await EngineDecider.playability(for: it, client: c, maxBitrate: app.playbackBitrate)
        guard p.kind == .prismEngine, p.nativeOK else { return }
        NativeCore.prewarm(url: EnginePlayerModel.sourceURL(for: it, mediaSourceId: nil, client: c),
                           start: Double(it.resumeTicks) / 10_000_000)
    }

    private func toggleWatched() async {
        guard let c = app.client else { return }
        if i.userData?.played == true { _ = try? await c.send("UserPlayedItems/\(i.id)", method: "DELETE") }
        else { await c.markPlayed(i.id) }
        await reload()
    }

    private func play() async {
        if i.isSeries {
            let next = await app.client?.firstEpisode(seriesId: i.id) ?? episodes.first
            if let next { AppRouter.shared.playRequest = PlaybackRequest(item: next, startTicks: next.resumeTicks) }
        } else { AppRouter.shared.playRequest = PlaybackRequest(item: i, startTicks: i.resumeTicks, mediaSourceId: version) }
    }
}

// MARK: Search

struct TVSearchView: View {
    @Environment(AppState.self) private var app
    @State private var query = ""
    @State private var results: [BaseItem] = []
    @State private var requests: [Seerr.Result] = []
    @State private var requested: Set<Int> = []
    @State private var picked: Seerr.Result?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 40) {
                ForEach([("Movies", ["Movie"]), ("Shows", ["Series"]), ("Episodes", ["Episode"]), ("Channels", ["TvChannel"]), ("Music", ["MusicAlbum", "MusicArtist", "Audio"])], id: \.0) { title, types in
                    let list = results.filter { types.contains($0.type ?? "") }
                    if !list.isEmpty {
                        TVShelf(title: title) {
                            ForEach(list) { r in
                                if r.type == "Episode" { TVLandscapeCard(item: r, width: 340) }
                                else if r.isLiveChannel || r.type == "Audio" { TVLandscapeCard(item: r, width: 300) { _ = open(r, app: app) } }
                                else { TVPosterCard(item: r) }
                            }
                        }
                    }
                }
                if !requests.isEmpty {
                    TVShelf(title: "Not on your server? Request it") {
                        ForEach(requests) { r in
                            VStack(alignment: .leading, spacing: 10) {
                                Button { picked = r } label: {
                                    ZStack(alignment: .bottom) {
                                        TVImage(url: r.posterURL)
                                        Text(requested.contains(r.id) ? "Requested ✓" : (r.statusText ?? "Request"))
                                            .font(.sora(.caption).bold()).padding(8).frame(maxWidth: .infinity).background(Theme.violet.opacity(0.9))
                                    }.frame(width: 200, height: 300)
                                }.buttonStyle(.card)
                                Text(r.title).font(.sora(.caption)).lineLimit(1).frame(width: 200, alignment: .leading)
                            }
                        }
                    }
                }
            }.padding(.vertical, 40)
        }
        .searchable(text: $query, prompt: "Movies, shows, channels, music")
        .onChange(of: AppRouter.shared.remoteText, initial: true) { _, t in
            if let t { query = t; AppRouter.shared.remoteText = nil }
        }
        .sheet(item: $picked) { r in TVSeerrDetail(result: r, alreadyRequested: requested.contains(r.id)) { requested.insert(r.id) } }
        .itemDestinations()
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2 else { results = []; requests = []; return }
            try? await Task.sleep(for: .milliseconds(350))
            results = (try? await app.client?.search(q)) ?? []
            await Seerr.shared.activate(accountKey: app.session?.key, jellyfinURL: app.session?.serverURL, client: app.client)
            if Seerr.shared.isConfigured {
                let have = Set(results.compactMap { $0.name?.lowercased() })
                requests = await Seerr.shared.search(q).filter { $0.status != 5 && !have.contains($0.title.lowercased()) }
            }
        }
    }
}

// MARK: Live TV

struct TVLiveView: View {
    @Environment(AppState.self) private var app
    @State private var channels: [BaseItem] = []
    @State private var guide: [String: [ProgramInfo]] = [:]
    @State private var loaded = false

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 40), GridItem(.flexible(), spacing: 40)], spacing: 40) {
                ForEach(channels) { ch in
                    let now = guide[ch.id]?.first { ($0.start ?? .distantFuture) <= Date() && ($0.end ?? .distantPast) > Date() } ?? ch.currentProgram
                    let next = guide[ch.id]?.first { ($0.start ?? .distantPast) > Date() }
                    Button { AppRouter.shared.playRequest = PlaybackRequest(item: ch, startTicks: 0) } label: {
                        HStack(spacing: 22) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14).fill(Theme.wash)
                                Text(String((ch.name ?? "TV").prefix(3)).uppercased()).font(.sora(.headline)).foregroundStyle(.secondary)
                                if ch.imageTag("Primary") != nil { TVImage(url: app.client?.imageURL(ch.id, maxWidth: 300, tag: ch.imageTag("Primary")), contentMode: .fit).padding(10) }
                            }.frame(width: 150, height: 90)
                            VStack(alignment: .leading, spacing: 6) {
                                Text([ch.channelNumber, ch.name].compactMap { $0 }.joined(separator: "  ")).font(.sora(.caption)).foregroundStyle(Theme.orange)
                                Text(now?.title ?? ch.name ?? "Live").font(.sora(.callout).weight(.semibold)).lineLimit(1)
                                if let next, let s = next.start { Text("Next \(s.formatted(date: .omitted, time: .shortened)) · \(next.title)").font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            Spacer()
                        }.padding(16)
                    }.buttonStyle(.card)
                }
            }.padding(80)
            if !loaded { ProgressView() } else if channels.isEmpty { Text("No Live TV on this server.").foregroundStyle(.secondary) }
        }
        .task {
            guard !loaded else { return }
            channels = (try? await app.client?.liveChannels()) ?? []
            guide = (try? await app.client?.liveGuide(hours: 4)) ?? [:]
            loaded = true
        }
    }
}

/// A library's picture, or (for one without its own, like music and book libraries often are) up to three covers
/// from inside it side by side.
struct TVLibraryArt: View {
    let library: BaseItem
    @Environment(AppState.self) private var app
    @State private var covers: [URL] = []

    var body: some View {
        let own = library.imageTag("Primary")
        Group {
            if own != nil || covers.isEmpty {
                TVImage(url: own != nil ? app.client?.imageURL(library.id, maxWidth: 900, tag: own) : nil)
            } else {
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        ForEach(covers, id: \.self) { u in
                            TVImage(url: u)
                                .frame(width: (geo.size.width - CGFloat(covers.count - 1) * 3) / CGFloat(covers.count), height: geo.size.height)
                        }
                    }
                }
            }
        }
        .task(id: library.id) {
            guard own == nil, covers.isEmpty, let c = app.client else { return }
            covers = await c.libraryCovers(library)
        }
    }
}
