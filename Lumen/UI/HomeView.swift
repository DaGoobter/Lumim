import SwiftUI

struct LatestRow: Identifiable, Codable {
    let library: BaseItem
    let items: [BaseItem]
    var id: String { library.id }
}

struct HomeView: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var resume: [BaseItem] = []
    @State private var nextUp: [BaseItem] = []
    @State private var latest: [LatestRow] = []
    @State private var myList: [BaseItem] = []
    @State private var collections: [BaseItem] = []
    @State private var error: String?
    @State private var loaded = false
    @State private var playRequest: PlaybackRequest?
    @State private var detailItem: BaseItem?
    @State private var featuredIndex = 0
    @State private var heroColor: ArtColor?
    @State private var studios = StudioCatalog.shared
    @AppStorage(HuefinLayoutPrefs.recentTwoRowKey) private var recentTwoRow = true

    /// Apple TV–style featured banner: what you're watching, then the newest additions.
    private var featured: [BaseItem] {
        var out: [BaseItem] = []
        var seen = Set<String>()
        let candidates = Array(resume.prefix(2)) + latest.flatMap { Array($0.items.prefix(3)) }
        for item in candidates where !seen.contains(item.id) {
            seen.insert(item.id)
            out.append(item)
        }
        return Array(out.prefix(7))
    }

    private var currentFeatured: BaseItem? {
        featured.indices.contains(featuredIndex) ? featured[featuredIndex] : featured.first
    }

    var body: some View {
        GeometryReader { geo in
            let landscape = verticalSizeClass == .compact
            // Portrait: a tall, edge-to-edge hero with the title and buttons laid over the bottom of the picture.
            let artHeight = landscape
                ? geo.size.height * 0.82
                : min(geo.size.width * (sizeClass == .regular ? 0.75 : 1.12), geo.size.height * (sizeClass == .regular ? 0.62 : 0.68))
            ScrollView {
                VStack(alignment: .leading, spacing: 34) {
                    if !featured.isEmpty {
                        FeaturedCarousel(items: featured, index: $featuredIndex, width: geo.size.width,
                                         artHeight: artHeight, landscape: landscape) { item in Task { await play(item) } }
                    } else {
                        Spacer(minLength: 100)
                    }

                    if let error {
                        ErrorBanner(message: error) { Task { await load() } }
                        NavigationLink { DownloadsView().sectionHue(Theme.downloads) } label: {
                            Label("Open Downloads", systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(SecondaryButtonStyle())
                    }

                    if let y = RewindSeason.featuredYear() {
                        RewindBanner(year: y).padding(.horizontal, 18)
                    }

                    if !resume.isEmpty {
                        Shelf("Continue Watching") {
                            ForEach(resume) { item in playableCard(item) }
                        }
                    }

                    if !nextUp.isEmpty {
                        Shelf("Up Next") {
                            ForEach(nextUp) { item in playableCard(item) }
                        }
                    }

                    if !myList.isEmpty {
                        Shelf("My List") {
                            ForEach(myList) { item in
                                NavigationLink(value: item) { PosterCard(item: item) }
                                    .buttonStyle(CardPressStyle())
                            }
                        }
                    }

                    ForEach(latest) { row in
                        VStack(alignment: .leading, spacing: 14) {
                            NavigationLink(value: row.library) {
                                ShelfTitle("New in \(row.library.name ?? "Library")", showChevron: true)
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 18)

                            if recentTwoRow && row.items.count >= 4 {
                                let columns = stride(from: 0, to: row.items.count, by: 2).map { i in
                                    Array(row.items[i..<min(i + 2, row.items.count)])
                                }
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(alignment: .top, spacing: 14) {
                                        ForEach(Array(columns.enumerated()), id: \.offset) { _, pair in
                                            VStack(alignment: .leading, spacing: 14) {
                                                ForEach(pair) { item in
                                                    NavigationLink(value: item) { PosterCard(item: item) }
                                                        .buttonStyle(CardPressStyle())
                                                }
                                            }
                                        }
                                    }
                                    .scrollTargetLayout()
                                    .padding(.horizontal, 18)
                                }
                                .scrollTargetBehavior(.viewAligned)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 14) {
                                        ForEach(row.items) { item in
                                            NavigationLink(value: item) { PosterCard(item: item) }
                                                .buttonStyle(CardPressStyle())
                                        }
                                    }
                                    .scrollTargetLayout()
                                    .padding(.horizontal, 18)
                                }
                                .scrollTargetBehavior(.viewAligned)
                            }
                        }
                    }

                    if !collections.isEmpty {
                        Shelf("Collections") {
                            ForEach(collections) { item in
                                NavigationLink(value: item) { PosterCard(item: item) }
                                    .buttonStyle(CardPressStyle())
                            }
                        }
                    }

                    // Studios and networks, biggest first; a tile opens everything from that studio or network.
                    ForEach([StudioBrand.Kind.studio, .network], id: \.self) { kind in
                        let brands = Array(studios.brands.filter { $0.kind == kind }.prefix(14))
                        if !brands.isEmpty {
                            Shelf(kind == .studio ? "Studios" : "Networks") {
                                ForEach(brands) { brand in
                                    NavigationLink(value: brand) { StudioHomeCard(brand: brand) }
                                        .buttonStyle(CardPressStyle())
                                }
                            }
                        }
                    }

                    if !loaded && error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 40)
            }
            // Artwork runs to the very top, under the Dynamic Island.
            .ignoresSafeArea(edges: .top)
            // A soft shade behind the clock so text scrolling up under it stays out of the way of the time and battery.
            .overlay(alignment: .top) {
                LinearGradient(colors: [Theme.background.opacity(0.9), Theme.background.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
                    .ignoresSafeArea(edges: .top)
                    .allowsHitTesting(false)
            }
            .background(alignment: .top) {
                ZStack(alignment: .top) {
                    TintedBackdrop(color: heroColor)
                    AmbientGlow(url: currentFeatured.flatMap { app.client?.backdropURL(for: $0, width: 600) },
                                size: geo.size)
                }
            }
        }
        .background(Theme.background)
        .overlay(alignment: .topTrailing) {
            // iPad: bigger, and up in the corner level with the floating tab bar (iPhone keeps them small under the clock).
            if sizeClass == .regular {
                HStack(spacing: 12) { DownloadsButton(size: 48); AccountButton(size: 48) }
                    .padding(.trailing, 24).padding(.top, 20)
                    .ignoresSafeArea(edges: .top)
            } else {
                HStack(spacing: 10) { DownloadsButton(); AccountButton() }.padding(.trailing, 18).padding(.top, 6)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await load() }
        .task { if !loaded { await load() } }
        .artColor(from: currentFeatured.flatMap { app.client?.backdropURL(for: $0, width: 400) }, into: $heroColor)
        .onChange(of: featured.count) { _, count in if featuredIndex >= count { featuredIndex = 0 } }
        .navigationDestination(for: BaseItem.self) { ItemRouter(item: $0) }
        .navigationDestination(for: StudioBrand.self) { StudioBrandView(brand: $0) }
        .navigationDestination(item: $detailItem) { ItemRouter(item: $0) }
        .fullScreenCover(item: $playRequest, onDismiss: { Task { await load() } }) { PlayerScreen(request: $0) }
    }

    /// Tap plays immediately; long-press offers details.
    private func playableCard(_ item: BaseItem) -> some View {
        Button { Task { await play(item) } } label: { LandscapeCard(item: item, titleArt: true) }
            .buttonStyle(CardPressStyle())
            .contextMenu {
                Button { Task { await play(item) } } label: { Label("Play", systemImage: "play.fill") }
                Button { detailItem = item } label: { Label("Details", systemImage: "info.circle") }
            }
    }

    /// Movies/episodes play directly; a show plays its next episode.
    private func play(_ item: BaseItem) async {
        if item.isSeries {
            guard let client = app.client,
                  let next = await client.firstEpisode(seriesId: item.id) else {
                detailItem = item
                return
            }
            playRequest = PlaybackRequest(item: next, startTicks: next.resumeTicks)
        } else if item.isPlayable {
            playRequest = PlaybackRequest(item: item, startTicks: item.resumeTicks)
        } else {
            detailItem = item
        }
    }

    /// What Home showed last time, saved so it appears instantly on launch (then refreshes).
    private struct SavedHome: Codable { var resume, nextUp, myList, collections: [BaseItem]; var latest: [LatestRow] }
    private var savedKey: String { "home-ios-" + (app.client?.userId ?? "") }

    private func load() async {
        guard let client = app.client else { return }
        if !loaded, let saved = ScreenCache.load(SavedHome.self, savedKey) {
            resume = saved.resume; nextUp = saved.nextUp; myList = saved.myList; collections = saved.collections; latest = saved.latest
            loaded = true
        }
        do {
            async let r = client.resume()
            async let n = client.nextUp()
            async let v = client.userViews()
            async let fav = client.favorites()
            async let col = client.collections()
            let (resumeItems, nextItems, views) = try await (r, n, v)
            resume = resumeItems
            nextUp = nextItems.filter { next in !resumeItems.contains { $0.id == next.id } }
            Task.detached(priority: .utility) { await ShelfPublisher.publish(resume: resumeItems, nextUp: nextItems, client: client) }

            // Every library's "Latest" at the same time (it used to fetch them one after another), kept in library order.
            let skip: Set<String> = ["music", "books", "playlists", "livetv", "photos", "boxsets"]
            let libs = views.filter { !skip.contains($0.collectionType ?? "") }
            let fetched = await withTaskGroup(of: (Int, [BaseItem]).self) { group in
                for (i, lib) in libs.enumerated() { group.addTask { (i, (try? await client.latest(parentId: lib.id)) ?? []) } }
                var all: [Int: [BaseItem]] = [:]
                for await (i, items) in group { all[i] = items }
                return all
            }
            latest = libs.enumerated().compactMap { i, lib in
                guard let items = fetched[i], !items.isEmpty else { return nil }
                return LatestRow(library: lib, items: items)
            }
            (myList, collections) = await (fav, col)
            ScreenCache.save(SavedHome(resume: resume, nextUp: nextUp, myList: myList, collections: collections, latest: latest), savedKey)
            await studios.load(client)
            error = nil
        } catch {
            self.error = app.homeAddressOnly
                ? "Huefin only has your server's home address, so it can't connect away from home. Add the outside address in Settings → Connection. Downloads still work offline."
                : "Can't reach your server. Downloads still work offline."
        }
        loaded = true
    }
}

/// Swipeable, auto-advancing banner.
struct FeaturedCarousel: View {
    let items: [BaseItem]
    @Binding var index: Int
    let width: CGFloat
    let artHeight: CGFloat
    var landscape = false
    let onPlay: (BaseItem) -> Void

    var body: some View {
        TabView(selection: $index) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                HeroView(item: item, width: width, artHeight: artHeight, landscape: landscape,
                         page: i, pageCount: items.count) { onPlay(item) }
                    .tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: landscape ? artHeight + 16 : artHeight)
        // Advance every 8 seconds; swiping restarts the timer.
        .task(id: index) {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, items.count > 1 else { return }
            withAnimation(.easeInOut(duration: 0.6)) { index = (index + 1) % items.count }
        }
    }
}

/// Which page of the banner you're on, in a small frosted pill.
struct PageDots: View {
    let page: Int
    let count: Int
    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == page ? Color.white : Color.white.opacity(0.4))
                    .frame(width: i == page ? 18 : 7, height: 7)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .huefinGlass(in: Capsule())
        .accessibilityHidden(true)
    }
}

struct HeroView: View {
    @Environment(AppState.self) private var app
    @Environment(\.colorScheme) private var scheme
    @AppStorage(Accent.key) private var accentId = Accent.defaultID
    let item: BaseItem
    let width: CGFloat
    let artHeight: CGFloat
    var landscape = false
    var page = 0
    var pageCount = 1
    let onPlay: () -> Void

    private var meta: String? {
        if let ep = item.episodeLabel { return [ep, item.name].compactMap { $0 }.joined(separator: " · ") }
        return item.heroMetaLine
    }

    private var badges: [String] {
        Array((item.mediaSources?.first?.badges ?? []).prefix(3))
    }

    private var playTitle: String {
        if item.progress != nil { return item.timeLeftText.map { "Resume · \($0)" } ?? "Resume" }
        return "Play"
    }

    private var info: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.progress != nil ? "CONTINUE WATCHING" : "FEATURED")
                .font(.sora(.caption2).weight(.bold))
                .tracking(1.1)
                .foregroundStyle(Accent.color(for: accentId))
            LogoOrTitle(url: app.client?.logoURL(for: item), title: item.displayTitle, maxHeight: landscape ? 70 : 96)
                .padding(.bottom, 2)
            if let meta {
                Text(meta).font(.sora(.subheadline).weight(.semibold)).foregroundStyle(onArt.opacity(0.8)).lineLimit(1)
            }
            if !badges.isEmpty {
                HStack(spacing: 6) {
                    ForEach(badges, id: \.self) { badge in
                        Badge(text: badge)
                    }
                }
            }
            if let overview = item.overview, !overview.isEmpty {
                Text(overview).font(.sora(.subheadline)).foregroundStyle(onArt.opacity(0.85))
                    .lineLimit(landscape ? 3 : 2).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                Button(action: onPlay) {
                    Label(playTitle, systemImage: "play.fill").lineLimit(1)
                }
                .buttonStyle(PlayButtonStyle())
                NavigationLink(value: item) {
                    Image(systemName: "info")
                }
                .buttonStyle(GlassCircleButtonStyle(size: 46))
                .accessibilityLabel("Details for \(item.displayTitle)")
                Spacer(minLength: 0)
                if pageCount > 1 { PageDots(page: page, count: pageCount) }
            }
            .padding(.top, 6)
        }
    }

    /// Text sits on the picture (white) except beside it on the paper look's landscape layout.
    private var onArt: Color { landscape && scheme == .light ? .primary : .white }

    var body: some View {
        if landscape {
            // Phone landscape: info on the left, artwork on the right — everything fits on one screen.
            HStack(alignment: .center, spacing: 24) {
                info.frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(onArt)
                NavigationLink(value: item) {
                    ArtHeader(url: app.client?.backdropURL(for: item, width: 1920), width: width * 0.56, maxHeight: artHeight)
                }
                .buttonStyle(CardPressStyle())
            }
            .padding(.leading, 24)
            .padding(.top, 12)
            .frame(width: width, height: artHeight + 16, alignment: .leading)
        } else if scheme == .light {
            // Huefin look: the picture is a big sticker card with the title on it.
            ZStack(alignment: .bottomLeading) {
                NavigationLink(value: item) {
                    Color.clear
                        .overlay { RemoteImage(url: app.client?.backdropURL(for: item, width: 1920)) }
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: .clear, location: 0.3),
                                .init(color: .black.opacity(0.6), location: 0.75),
                                .init(color: .black.opacity(0.8), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                }
                .buttonStyle(.plain)
                info
                    .foregroundStyle(.white)
                    .padding(18)
            }
            .frame(width: width - 32, height: artHeight - 24)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .outlined(24, line: 1.75)
            .frame(width: width, height: artHeight, alignment: .center)
        } else {
            ZStack(alignment: .bottomLeading) {
                // Edge-to-edge picture that melts into the page; tap it for details.
                NavigationLink(value: item) {
                    Color.clear
                        .frame(width: width, height: artHeight)
                        .overlay { RemoteImage(url: app.client?.backdropURL(for: item, width: 1920)) }
                        .clipped()
                        .overlay {
                            LinearGradient(stops: [
                                .init(color: .black.opacity(0.45), location: 0),
                                .init(color: .clear, location: 0.22),
                                .init(color: .clear, location: 0.42),
                                .init(color: .black.opacity(0.62), location: 0.78),
                                .init(color: .black.opacity(0.86), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        }
                        .mask(
                            LinearGradient(stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.78),
                                .init(color: .black.opacity(0), location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                        )
                }
                .buttonStyle(.plain)
                info
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }
            .frame(width: width, height: artHeight)
        }
    }
}
