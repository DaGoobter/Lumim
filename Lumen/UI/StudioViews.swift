import SwiftUI

/// Remembers the brand list per server for this launch so switching tabs is instant.
@MainActor @Observable
final class StudioCatalog {
    static let shared = StudioCatalog()
    private(set) var brands: [StudioBrand] = []
    private(set) var loadedFor: String?
    var error: String?

    func load(_ client: JellyfinClient, force: Bool = false) async {
        let key = client.baseURL.absoluteString + (client.userId ?? "")
        guard force || loadedFor != key else { return }
        do {
            async let images = client.studioImages()
            let items = try await client.studioIndex()
            brands = StudioBrands.build(from: items, images: await images)
            loadedFor = key
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

extension Theme {
    static let spectrumColors: [Color] = [red, orange, yellow, green, blue, violet]
}

/// Grid of studio or network brands, with a search box.
struct StudioGridView: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    let kind: StudioBrand.Kind
    @State private var catalog = StudioCatalog.shared
    @State private var search = ""

    private var shown: [StudioBrand] {
        let list = catalog.brands.filter { $0.kind == kind }
        guard !search.isEmpty else { return list }
        return list.filter { b in
            b.name.localizedCaseInsensitiveContains(search) || b.members.contains { $0.name.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(kind == .studio ? "Find a studio" : "Find a network", text: $search)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if !search.isEmpty {
                    Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 14).frame(height: 44)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if let error = catalog.error, catalog.brands.isEmpty {
                ErrorBanner(message: error) { Task { if let c = app.client { await catalog.load(c, force: true) } } }
            } else if catalog.loadedFor == nil {
                ProgressView().padding(.top, 60)
            } else if shown.isEmpty {
                ContentUnavailableView(search.isEmpty ? "Nothing here yet" : "No matches",
                                       systemImage: kind == .studio ? "film.stack" : "tv",
                                       description: Text(search.isEmpty
                                           ? "Your server hasn't tagged any \(kind == .studio ? "studios" : "networks") yet."
                                           : "Try another name."))
                    .padding(.top, 40)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 220 : 150), spacing: 12)], spacing: 12) {
                    ForEach(shown) { brand in
                        NavigationLink(value: brand) { StudioTile(brand: brand) }
                            .buttonStyle(CardPressStyle())
                    }
                }
            }
        }
        .padding(.horizontal)
        .task { if let c = app.client { await catalog.load(c) } }
    }
}

/// A brand card: the studio's picture (its own artwork, or a backdrop from one of its titles) over two spectrum
/// colours, with the name and count.
struct StudioTile: View {
    let brand: StudioBrand

    var body: some View {
        let (a, b) = brand.hues
        ZStack(alignment: .bottomLeading) {
            Theme.card
            RadialGradient(colors: [Theme.spectrumColors[a].opacity(0.28), .clear], center: UnitPoint(x: 0.25, y: 0.2),
                           startRadius: 0, endRadius: 170)
            RadialGradient(colors: [Theme.spectrumColors[b].opacity(0.20), .clear], center: UnitPoint(x: 0.85, y: 0.95),
                           startRadius: 0, endRadius: 160)
            StudioArt(brand: brand, width: 500, logoPadding: 12, logoBottom: 50)
            LinearGradient(colors: [.clear, .black.opacity(brand.art == nil || brand.art?.isLogo == true ? 0.55 : 0.8)],
                           startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(brand.name).font(.sora(.title3).weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7)
                Text(brand.countText).font(.sora(.caption).weight(.semibold)).foregroundStyle(.white.opacity(0.82))
            }
            .foregroundStyle(.white)
            .padding(14)
        }
        .frame(height: 104)
        .frame(maxWidth: .infinity)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .outlined(18)
        .accessibilityElement(children: .combine)
    }
}

/// A studio or network on Home, shaped like the other Home cards: the studio's own picture from the server when
/// it has one, otherwise a glow tile with the name. Name and count underneath.
struct StudioHomeCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    let brand: StudioBrand

    var body: some View {
        let width: CGFloat = sizeClass == .regular ? 260 : 200
        let (a, b) = brand.hues
        VStack(alignment: .leading, spacing: 3) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .background {
                    ZStack {
                        Theme.card
                        RadialGradient(colors: [Theme.spectrumColors[a].opacity(0.28), .clear], center: UnitPoint(x: 0.25, y: 0.2),
                                       startRadius: 0, endRadius: 150)
                        RadialGradient(colors: [Theme.spectrumColors[b].opacity(0.20), .clear], center: UnitPoint(x: 0.85, y: 0.95),
                                       startRadius: 0, endRadius: 140)
                        if brand.art == nil {
                            Text(brand.name).font(.sora(.headline).weight(.heavy)).foregroundStyle(.white)
                                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7).padding(.horizontal, 12)
                                .shadow(color: .black.opacity(0.4), radius: 6)
                        }
                    }
                }
                .overlay { StudioArt(brand: brand, width: 600, logoPadding: 22, logoBottom: 22) }
                .overlay(alignment: .bottomLeading) {
                    // A backdrop from one of its titles doesn't say which studio it is: name it on the picture.
                    if brand.art?.isBackdrop == true {
                        ZStack(alignment: .bottomLeading) {
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                            Text(brand.name).font(.sora(.headline).weight(.heavy)).foregroundStyle(.white)
                                .lineLimit(1).minimumScaleFactor(0.7).padding(10)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .outlined(16)
                .padding(.bottom, 8)
            Text(brand.name).font(.sora(.subheadline).weight(.bold)).lineLimit(1)
            Text(brand.countText).font(.sora(.caption).weight(.semibold)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(width: width)
        .accessibilityElement(children: .combine)
    }
}

/// The brand's picture: the studio's own card or a title's backdrop fill the space; a studio logo is shown whole.
struct StudioArt: View {
    @Environment(AppState.self) private var app
    let brand: StudioBrand
    var width = 600
    var logoPadding: CGFloat = 20
    /// Room left under a logo (for the name drawn there).
    var logoBottom: CGFloat = 20

    var body: some View {
        if let art = brand.art, let client = app.client {
            AsyncImage(url: art.url(client, width: width), transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                if case .success(let image) = phase {
                    if art.isLogo {
                        image.resizable().scaledToFit()
                            .padding(.horizontal, logoPadding).padding(.top, logoPadding).padding(.bottom, logoBottom)
                            .shadow(color: .black.opacity(0.35), radius: 6)
                    } else {
                        image.resizable().scaledToFill()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .allowsHitTesting(false)
        }
    }
}

/// Everything from one studio or network: chips for its companies, All/Movies/Shows, and sorting.
struct StudioBrandView: View {
    @Environment(AppState.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    let brand: StudioBrand

    enum Show: String, CaseIterable, Identifiable { case all = "All", movies = "Movies", shows = "Shows"; var id: String { rawValue } }

    @State private var member: StudioBrand.Member?
    @State private var show: Show = .all
    @State private var sort: LibraryGridView.Sort = .added
    @State private var items: [BaseItem] = []
    @State private var total = Int.max
    @State private var loading = false
    @State private var error: String?
    @State private var generation = 0

    private var types: String {
        switch show {
        case .all: return brand.movieCount > 0 && brand.showCount > 0 ? "Movie,Series" : (brand.showCount > 0 ? "Series" : "Movie")
        case .movies: return "Movie"
        case .shows: return "Series"
        }
    }

    var body: some View {
        let (a, b) = brand.hues
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(brand.kind == .studio ? "STUDIO" : "NETWORK")
                    .font(.sora(.footnote).weight(.bold)).tracking(1.2).foregroundStyle(.secondary)
                Text(brand.name).font(.system(size: 44, weight: .heavy)).lineLimit(2).minimumScaleFactor(0.6)
                Text(brand.countText).font(.sora(.subheadline).weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal).padding(.top, 8)

            if brand.members.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("All", on: member == nil) { member = nil }
                        ForEach(brand.members, id: \.self) { m in
                            chip(m.name, on: member == m) { member = m }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.top, 12)
            }

            HStack {
                if brand.movieCount > 0 && brand.showCount > 0 {
                    Picker("Show", selection: $show) {
                        ForEach(Show.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).frame(maxWidth: 240)
                }
                Spacer()
                Menu {
                    Picker("Sort", selection: $sort) {
                        ForEach(LibraryGridView.Sort.allCases) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label(sort == .added ? "Recently added" : sort.rawValue, systemImage: "chevron.down")
                        .labelStyle(TrailingIconLabel()).font(.sora(.footnote).weight(.semibold)).foregroundStyle(.secondary)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal).padding(.top, 10)

            if let error { ErrorBanner(message: error) { Task { await reload() } } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 150 : 104), spacing: 12)], spacing: 18) {
                ForEach(items) { item in
                    NavigationLink(value: item) { PosterCard(item: item, fixedWidth: false) }
                        .buttonStyle(CardPressStyle())
                        .onAppear { if item.id == items.last?.id { Task { await loadMore() } } }
                }
            }
            .padding()
            if loading { ProgressView().padding() }
        }
        .background(alignment: .top) {
            ZStack {
                Theme.background
                RadialGradient(colors: [Theme.spectrumColors[a].opacity(0.22), .clear], center: UnitPoint(x: 0.2, y: 0),
                               startRadius: 0, endRadius: 320)
                RadialGradient(colors: [Theme.spectrumColors[b].opacity(0.16), .clear], center: UnitPoint(x: 1, y: 0.15),
                               startRadius: 0, endRadius: 280)
            }
            .frame(height: 320)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Theme.background)
            .ignoresSafeArea()
        }
        .navigationTitle(brand.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { if items.isEmpty { await loadMore() } }
        .onChange(of: member) { Task { await reload() } }
        .onChange(of: show) { Task { await reload() } }
        .onChange(of: sort) { Task { await reload() } }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.sora(.footnote).weight(.bold)).lineLimit(1)
                .padding(.horizontal, 14).frame(height: 36)
                .background(on ? Color.primary : Color.clear, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.hairline))
                .foregroundStyle(on ? Theme.background : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func reload() async {
        generation += 1
        items = []; total = Int.max; loading = false
        await loadMore()
    }

    private func loadMore() async {
        guard let client = app.client, !loading, items.count < total else { return }
        loading = true
        let gen = generation
        let (by, order) = sort.api
        do {
            let r = try await client.browse([
                "studioIds": member?.id ?? brand.studioIds, "includeItemTypes": types, "recursive": "true",
                "sortBy": by, "sortOrder": order, "startIndex": String(items.count), "limit": "60",
                "enableImageTypes": "Primary,Backdrop,Thumb",
            ])
            guard gen == generation else { return }
            items += r.items
            total = r.totalRecordCount ?? items.count
            error = nil
        } catch {
            if gen == generation { self.error = error.localizedDescription }
        }
        if gen == generation { loading = false }
    }
}

struct TrailingIconLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.title; configuration.icon.imageScale(.small) }
    }
}
