import SwiftUI

struct LibrariesView: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass

    enum Tab: String, CaseIterable, Identifiable {
        case movies = "Movies", shows = "Shows", books = "Books"
        var id: String { rawValue }
    }

    enum BrowseSort: String, CaseIterable, Identifiable {
        case name = "Name"
        case added = "Date Added"
        case released = "Release Date"
        case rating = "Rating"
        case brand = "Brand"

        var id: String { rawValue }

        func label(for tab: Tab) -> String {
            guard self == .brand else { return rawValue }
            return tab == .shows ? "Networks" : "Studios"
        }

        static func choices(for tab: Tab) -> [BrowseSort] {
            tab == .books ? [.name, .added, .released, .rating] : allCases
        }

        var api: (String, String) {
            switch self {
            case .name, .brand: return ("SortName", "Ascending")
            case .added: return ("DateCreated,SortName", "Descending")
            case .released: return ("PremiereDate,SortName", "Descending")
            case .rating: return ("CommunityRating,SortName", "Descending")
            }
        }
    }

    /// Movies, Shows, or Books; remembered between launches.
    @AppStorage("huefin.libraryTab") private var tabRaw = Tab.movies.rawValue
    @State private var sort: BrowseSort = .name
    @State private var filter: LibraryGridView.Filter = .all
    @State private var genre: String?
    @State private var genreList: [String] = []
    @State private var more = ExtraLibraryFilters()
    @State private var items: [BaseItem] = []
    @State private var total = Int.max
    @State private var loading = false
    @State private var error: String?
    @State private var generation = 0

    private var tab: Tab { Tab(rawValue: tabRaw) ?? .movies }

    private var tabBinding: Binding<Tab> {
        Binding(
            get: { tab },
            set: { next in
                tabRaw = next.rawValue
                if next == .books {
                    if sort == .brand { sort = .name }
                    filter = .all
                    genre = nil
                    more.clear()
                }
            }
        )
    }

    private var filtering: Bool {
        tab != .books && sort != .brand && (filter != .all || genre != nil || more.isActive)
    }

    private var itemTypes: String {
        switch tab {
        case .movies: return "Movie"
        case .shows: return "Series"
        case .books: return "Book,AudioBook"
        }
    }

    private var queryKey: String {
        "\(tab.rawValue)|\(sort.rawValue)|\(filter.rawValue)|\(genre ?? "")|\(more.key)"
    }

    var body: some View {
        ScrollView {
            Picker("Library", selection: tabBinding) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal).padding(.top, 4)

            if sort == .brand && tab != .books {
                activeChipBar {
                    activeChip("Sorted by \(tab == .shows ? "Networks" : "Studios")") { sort = .name }
                }
                StudioGridView(kind: tab == .movies ? .studio : .network)
                    .padding(.vertical, 8)
            } else {
                if filtering {
                    activeChipBar {
                        if filter != .all { activeChip(filter.rawValue) { filter = .all } }
                        if let genre { activeChip(genre) { self.genre = nil } }
                        if more.age != .any { activeChip(more.age.short) { more.age = .any } }
                        if more.stars != .any { activeChip(more.stars.label) { more.stars = .any } }
                        if more.decade != .any { activeChip(more.decade.label) { more.decade = .any } }
                    }
                }
                if let error { ErrorBanner(message: error) { Task { await reload() } }.padding(.top) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 150 : 104), spacing: 12)],
                          spacing: 18) {
                    ForEach(items) { item in
                        NavigationLink(value: item) { PosterCard(item: item, fixedWidth: false) }
                            .buttonStyle(CardPressStyle())
                            .overlay(alignment: .topLeading) {
                                if tab == .books && item.isAudiobook {
                                    Image(systemName: "headphones").font(.sora(.caption).bold())
                                        .foregroundStyle(.white)
                                        .padding(6).huefinGlass(in: Circle()).padding(6)
                                }
                            }
                            .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
                    }
                }
                .padding()
                if loading { ProgressView().padding() }
                if !loading && items.isEmpty && error == nil {
                    ContentUnavailableView(
                        filtering ? "Nothing matches" : "No \(tab.rawValue.lowercased()) found",
                        systemImage: filtering ? "line.3.horizontal.decrease.circle" : (tab == .books ? "books.vertical" : "film.stack"),
                        description: Text(filtering ? "Try a different filter." : "Add \(tab.rawValue.lowercased()) on your Jellyfin server to browse them here.")
                    )
                    .padding(.top, 60)
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Library")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(BrowseSort.choices(for: tab)) { choice in
                            Text(choice.label(for: tab)).tag(choice)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down.circle")
                }
                .accessibilityLabel("Sort \(tab.rawValue)")
            }
            if tab != .books && sort != .brand {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Show", selection: $filter) {
                            ForEach(LibraryGridView.Filter.allCases) { Text($0.rawValue).tag($0) }
                        }
                        if !genreList.isEmpty {
                            Picker("Genre", selection: $genre) {
                                Text("Any genre").tag(String?.none)
                                ForEach(genreList, id: \.self) { Text($0).tag(String?.some($0)) }
                            }
                            .pickerStyle(.menu)
                        }
                        ExtraFilterPickers(more: $more)
                    } label: {
                        Image(systemName: filtering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filter \(tab.rawValue)")
                }
            }
            ToolbarItem(placement: .topBarTrailing) { DownloadsButton() }
            ToolbarItem(placement: .topBarTrailing) { AccountButton() }
        }
        .task(id: queryKey) {
            if sort == .brand && tab != .books {
                if let c = app.client { await StudioCatalog.shared.load(c) }
            } else {
                await reload()
            }
        }
        .task { if genreList.isEmpty, let client = app.client { genreList = await client.genres(parentId: nil) } }
        .refreshable {
            if sort == .brand && tab != .books, let c = app.client {
                await StudioCatalog.shared.load(c, force: true)
            } else {
                await reload()
            }
        }
        .navigationDestination(for: BaseItem.self) { ItemRouter(item: $0) }
        .navigationDestination(for: StudioBrand.self) { StudioBrandView(brand: $0) }
    }

    private func activeChipBar<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                content()
            }
            .padding(.horizontal).padding(.top, 6)
        }
    }

    private func activeChip(_ text: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: 6) {
                Text(text)
                Image(systemName: "xmark").font(.sora(.caption2).weight(.bold))
                    .foregroundStyle(Accent.current)
            }
            .font(.sora(.footnote).weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .huefinGlass(in: Capsule(), interactive: true)
            .overlay(Capsule().strokeBorder(Accent.current.opacity(0.45), lineWidth: 0.75))
            .foregroundStyle(.primary)
        }
    }

    private func reload() async {
        generation += 1
        items = []
        total = Int.max
        loading = false
        await loadMore()
    }

    private func loadMore() async {
        guard let client = app.client, !loading, items.count < total else { return }
        loading = true
        let gen = generation
        defer { if gen == generation { loading = false } }
        do {
            let (sortBy, order) = sort.api
            let r = try await client.items(parentId: nil, types: itemTypes,
                                           recursive: true,
                                           sortBy: sortBy, sortOrder: order, start: items.count, limit: 100,
                                           filters: filtering ? filter.api : nil,
                                           genres: filtering ? genre : nil,
                                           extra: filtering ? more.query : [:])
            guard gen == generation else { return }
            items += r.items
            total = r.totalRecordCount ?? items.count
            error = nil
        } catch {
            guard gen == generation else { return }
            self.error = error.localizedDescription
            total = items.count
        }
    }
}

/// A library card washed in its artwork's own color.
struct LibraryTile: View {
    @Environment(AppState.self) private var app
    let library: BaseItem
    @State private var color: ArtColor?
    /// Covers from inside the library, for one without its own picture (music and book libraries often).
    @State private var covers: [URL] = []

    var body: some View {
        let hasOwn = library.imageTag("primary") != nil
        let url = hasOwn ? app.client?.imageURL(library.id, maxWidth: 700, tag: library.imageTag("primary")) : covers.first
        Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if hasOwn || covers.isEmpty {
                    RemoteImage(url: hasOwn ? url : nil)
                } else {
                    CoverStrip(urls: covers)
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.45), (color?.background ?? Theme.card).opacity(0.78)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(library.name ?? "").font(Theme.display(24, .heavy, relativeTo: .title2)).padding(16)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .outlined(20)
            .artColor(from: url, into: $color)
            .task(id: library.id) {
                guard !hasOwn, covers.isEmpty, let c = app.client else { return }
                covers = await c.libraryCovers(library)
            }
    }
}

/// Up to three covers side by side, filling a library card that has no picture of its own.
struct CoverStrip: View {
    let urls: [URL]
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(urls, id: \.self) { u in
                    RemoteImage(url: u)
                        .frame(width: (geo.size.width - CGFloat(urls.count - 1) * 2) / CGFloat(urls.count), height: geo.size.height)
                        .clipped()
                }
            }
        }
    }
}

struct LibraryGridView: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    let parent: BaseItem

    enum Sort: String, CaseIterable, Identifiable {
        case name = "Name", added = "Date Added", released = "Release Date", rating = "Rating"
        var id: String { rawValue }
        var api: (String, String) {
            switch self {
            case .name: return ("SortName", "Ascending")
            case .added: return ("DateCreated,SortName", "Descending")
            case .released: return ("PremiereDate,SortName", "Descending")
            case .rating: return ("CommunityRating,SortName", "Descending")
            }
        }
    }

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", unwatched = "Unwatched", watched = "Watched", favorites = "Favorites", inProgress = "In Progress"
        var id: String { rawValue }
        var api: String? {
            switch self {
            case .all: return nil
            case .unwatched: return "IsUnplayed"
            case .watched: return "IsPlayed"
            case .favorites: return "IsFavorite"
            case .inProgress: return "IsResumable"
            }
        }
    }

    @State private var items: [BaseItem] = []
    @State private var total = Int.max
    @State private var loading = false
    @State private var sort: Sort = .name
    @State private var filter: Filter = .all
    @State private var genre: String?
    @State private var genreList: [String] = []
    @State private var more = ExtraLibraryFilters()
    @State private var error: String?
    @State private var generation = 0

    private var filtering: Bool { filter != .all || genre != nil || more.isActive }

    private var query: (types: String?, recursive: Bool) {
        switch parent.collectionType ?? "" {
        case "movies": return ("Movie", true)
        case "tvshows": return ("Series", true)
        case "boxsets": return ("BoxSet", true)
        default: return (nil, false)
        }
    }

    var body: some View {
        ScrollView {
            if let error { ErrorBanner(message: error) { Task { await reload() } }.padding(.top) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 150 : 104), spacing: 12)],
                      spacing: 18) {
                ForEach(items) { item in
                    NavigationLink(value: item) { PosterCard(item: item, fixedWidth: false) }
                        .buttonStyle(CardPressStyle())
                        .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
                }
            }
            .padding()
            if loading { ProgressView().padding() }
            if !loading && items.isEmpty && filtering && error == nil {
                ContentUnavailableView("Nothing matches", systemImage: "line.3.horizontal.decrease.circle",
                                       description: Text("Try a different filter."))
                    .padding(.top, 60)
            }
        }
        .background(Theme.background)
        .navigationTitle(parent.name ?? "Library")
        .safeAreaInset(edge: .top, spacing: 0) {
            if filtering {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        if filter != .all { chip(filter.rawValue) { filter = .all } }
                        if let genre { chip(genre) { self.genre = nil } }
                        if more.age != .any { chip(more.age.short) { more.age = .any } }
                        if more.stars != .any { chip(more.stars.label) { more.stars = .any } }
                        if more.decade != .any { chip(more.decade.label) { more.decade = .any } }
                    }
                    .padding(.horizontal).padding(.vertical, 8)
                }
                .background(.ultraThinMaterial)
            }
        }
        .toolbar {
            Menu {
                Picker("Sort", selection: $sort) {
                    ForEach(Sort.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down.circle")
            }
            Menu {
                Picker("Show", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                if !genreList.isEmpty {
                    Picker("Genre", selection: $genre) {
                        Text("Any genre").tag(String?.none)
                        ForEach(genreList, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .pickerStyle(.menu)
                }
                ExtraFilterPickers(more: $more)
            } label: {
                Image(systemName: filtering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
        }
        .task { if items.isEmpty { await loadMore() } }
        .task { if genreList.isEmpty, let client = app.client { genreList = await client.genres(parentId: parent.id) } }
        .onChange(of: sort) { Task { await reload() } }
        .onChange(of: filter) { Task { await reload() } }
        .onChange(of: genre) { Task { await reload() } }
        .onChange(of: more) { Task { await reload() } }
    }

    private func chip(_ text: String, clear: @escaping () -> Void) -> some View {
        Button(action: clear) {
            HStack(spacing: 6) {
                Text(text)
                Image(systemName: "xmark").font(.sora(.caption2).weight(.bold))
                    .foregroundStyle(Accent.current)
            }
            .font(.sora(.footnote).weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .huefinGlass(in: Capsule(), interactive: true)
            .overlay(Capsule().strokeBorder(Accent.current.opacity(0.45), lineWidth: 0.75))
            .foregroundStyle(.primary)
        }
    }

    private func reload() async {
        generation += 1
        items = []
        total = Int.max
        loading = false
        await loadMore()
    }

    private func loadMore() async {
        guard let client = app.client, !loading, items.count < total else { return }
        loading = true
        let gen = generation
        defer { if gen == generation { loading = false } }
        do {
            let (sortBy, order) = sort.api
            // Filters apply to what's inside folders too, so search recursively when filtering.
            let r = try await client.items(parentId: parent.id, types: query.types,
                                           recursive: query.recursive || filtering,
                                           sortBy: sortBy, sortOrder: order, start: items.count, limit: 100,
                                           filters: filter.api, genres: genre, extra: more.query)
            guard gen == generation else { return }
            items += r.items
            total = r.totalRecordCount ?? items.count
            error = nil
        } catch {
            self.error = error.localizedDescription
            total = items.count
        }
    }
}


/// Age rating, stars and decade, as pickers inside a library's filter menu.
struct ExtraFilterPickers: View {
    @Binding var more: ExtraLibraryFilters
    var body: some View {
        Picker("Age rating", selection: $more.age) {
            ForEach(AgeRatingFilter.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.menu)
        Picker("Rating", selection: $more.stars) {
            ForEach(StarsFilter.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.menu)
        Picker("Decade", selection: $more.decade) {
            ForEach(DecadeFilter.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.menu)
    }
}
