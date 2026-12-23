import SwiftUI

/// What the player needs beyond the video itself: the full details of what's playing (story and cast, for the
/// paused screen), the episode before it, the rest of its season and the show's other seasons (for the Episodes
/// list), and its chapters. Shared by every player on iPhone, iPad and Apple TV; each player screen keeps one and
/// loads it whenever the item changes.
@MainActor @Observable
final class EpisodeExtras {
    private(set) var details: BaseItem?
    private(set) var previous: BaseItem?
    private(set) var season: [BaseItem] = []
    /// Every season of the show, so the Episodes list can show the whole series, not only this season.
    private(set) var seasons: [BaseItem] = []
    /// Each season's episodes once loaded, by season id (the playing season's is filled in by load).
    private(set) var seasonEpisodes: [String: [BaseItem]] = [:]
    /// Where each chapter starts (only loaded when asked for: Apple's player on iPhone/iPad loads its own).
    private(set) var chapters: [ChapterMarker] = []
    @ObservationIgnored private var loadedFor: String?
    @ObservationIgnored private var seriesId: String?
    @ObservationIgnored private var seasonsLoading: Set<String> = []

    func load(_ item: BaseItem, client: JellyfinClient?, withChapters: Bool = false) async {
        guard item.id != loadedFor else { return }
        loadedFor = item.id
        details = nil; previous = nil; season = []; seasons = []; seasonEpisodes = [:]; chapters = []
        seriesId = item.seriesId; seasonsLoading = []
        guard let client, !item.isLiveChannel else { return }
        async let fullFetch = client.item(item.id)
        async let chapterFetch = Self.loadChapters(item.id, client: client, wanted: withChapters)
        let full = try? await fullFetch
        let marks = await chapterFetch
        guard loadedFor == item.id else { return }
        details = full
        chapters = marks
        guard item.type == "Episode", let seriesId = item.seriesId else { return }
        async let before = client.episodeBefore(item)
        async let allSeasons = client.seasons(seriesId: seriesId)
        var r: [BaseItem] = []
        if let seasonId = item.seasonId { r = await client.seasonEpisodes(seriesId: seriesId, seasonId: seasonId) }
        let b = await before
        let ss = (try? await allSeasons) ?? []
        guard loadedFor == item.id else { return }
        previous = b
        season = r
        seasons = ss
        if let seasonId = item.seasonId { seasonEpisodes[seasonId] = r }
    }

    private static func loadChapters(_ id: String, client: JellyfinClient, wanted: Bool) async -> [ChapterMarker] {
        guard wanted else { return [] }
        return await client.playbackExtras(itemId: id).chapters
    }

    /// A season's episodes if they're loaded yet (nil while they aren't).
    func episodes(inSeason id: String) -> [BaseItem]? { seasonEpisodes[id] }

    /// Loads another season's episodes when the person switches to it in the Episodes list; kept for next time.
    func loadSeason(_ id: String, client: JellyfinClient?) async {
        guard let client, let seriesId, seasonEpisodes[id] == nil, !seasonsLoading.contains(id) else { return }
        let key = loadedFor
        seasonsLoading.insert(id)
        let r = await client.seasonEpisodes(seriesId: seriesId, seasonId: id)
        guard loadedFor == key else { return }
        seasonsLoading.remove(id)
        seasonEpisodes[id] = r
    }

    /// Every season's episodes at once (one request for the whole show), for menus that can't load a season
    /// when it's opened (Apple TV's own player). Seasons the answer leaves out are asked for one by one.
    func loadWholeShow(client: JellyfinClient?) async {
        guard let client, let seriesId, seasons.count > 1 else { return }
        let key = loadedFor
        let all = await client.allEpisodes(seriesId: seriesId)
        guard loadedFor == key else { return }
        var bySeason: [String: [BaseItem]] = [:]
        for ep in all { if let s = ep.seasonId { bySeason[s, default: []].append(ep) } }
        for (id, eps) in bySeason where seasonEpisodes[id] == nil { seasonEpisodes[id] = eps }
        for s in seasons where seasonEpisodes[s.id] == nil {
            await loadSeason(s.id, client: client)
            guard loadedFor == key else { return }
        }
    }

    /// The chapter the given time falls in.
    func chapter(at seconds: Double) -> ChapterMarker? {
        chapters.last { $0.start <= seconds }
    }

    /// Where to start a picked episode: where it was left, unless it was finished.
    static func resumeTicks(_ ep: BaseItem) -> Int64 {
        guard ep.userData?.played != true else { return 0 }
        return ep.userData?.playbackPositionTicks ?? 0
    }
}

/// Paused, once the controls fade: what's playing, its story and its cast, over a dark wash (on the left, or along the bottom with the phone upright).
struct PausedInfoView: View {
    let details: BaseItem
    let client: JellyfinClient?

    #if os(tvOS)
    private let titleSize: CGFloat = 64, lineSize: CGFloat = 32, bodySize: CGFloat = 28, face: CGFloat = 120, width: CGFloat = 1000, lead: CGFloat = 110
    #else
    private let titleSize: CGFloat = 30, lineSize: CGFloat = 17, bodySize: CGFloat = 14, face: CGFloat = 58, width: CGFloat = 560, lead: CGFloat = 32
    #endif

    private var cast: [BaseItemPerson] {
        Array((details.people ?? []).filter { $0.type == "Actor" || $0.type == "GuestStar" }.prefix(6))
    }

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    /// A phone held upright: details along the bottom, a little smaller, with as many cast faces as fit.
    private var upright: Bool { hSize == .compact && vSize == .regular }
    #else
    private let upright = false
    #endif

    var body: some View {
        let scale: CGFloat = upright ? 0.88 : 1
        ZStack(alignment: upright ? .bottomLeading : .leading) {
            if upright {
                LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0), .init(color: .black.opacity(0.65), location: 0.45),
                                       .init(color: .clear, location: 0.8)], startPoint: .bottom, endPoint: .top)
                    .ignoresSafeArea()
            } else {
                LinearGradient(stops: [.init(color: .black.opacity(0.88), location: 0), .init(color: .black.opacity(0.6), location: 0.5),
                                       .init(color: .clear, location: 0.85)], startPoint: .leading, endPoint: .trailing)
                    .ignoresSafeArea()
            }
            infoBlock(scale: scale, faceSize: face * scale, castCount: upright ? 4 : cast.count, upright: upright)
                .frame(maxWidth: upright ? .infinity : width, alignment: .leading)
                .padding(.leading, upright ? 20 : lead)
                .padding(.trailing, upright ? 20 : 0)
                .padding(.bottom, upright ? 48 : 0)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    private func infoBlock(scale: CGFloat, faceSize: CGFloat, castCount: Int, upright: Bool) -> some View {
        let title = titleSize * scale, line = lineSize * scale, text = bodySize * scale
        return VStack(alignment: .leading, spacing: line * 0.55) {
            Text("PAUSED").font(.system(size: line * 0.7, weight: .bold)).tracking(3).foregroundStyle(.white.opacity(0.55))
            if details.type == "Episode" {
                Text(details.seriesName ?? "").font(.system(size: title, weight: .heavy)).lineLimit(2)
                if let label = details.episodeLabel {
                    Text(label).font(.system(size: line, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
                }
            } else {
                Text(details.name ?? "").font(.system(size: title, weight: .heavy)).lineLimit(2)
            }
            let meta = [details.productionYear.map(String.init), details.officialRating, details.runtimeText].compactMap { $0 }
            if !meta.isEmpty {
                Text(meta.joined(separator: "  ·  ")).font(.system(size: text * 0.9)).foregroundStyle(.white.opacity(0.6))
            }
            if let overview = details.overview, !overview.isEmpty {
                Text(overview).font(.system(size: text)).foregroundStyle(.white.opacity(0.88)).lineLimit(upright ? 6 : 5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if castCount > 0 {
                HStack(alignment: .top, spacing: faceSize * 0.25) {
                    ForEach(cast.prefix(castCount), id: \.self) { p in
                        VStack(spacing: 4) {
                            Circle().fill(.white.opacity(0.12)).frame(width: faceSize, height: faceSize)
                                .overlay {
                                    if let id = p.id, let tag = p.primaryImageTag, let client {
                                        CachedImage(url: client.imageURL(id, type: "Primary", maxWidth: Int(faceSize * 3), tag: tag))
                                            .clipShape(Circle())
                                    }
                                }
                            Text(p.name ?? "").font(.system(size: text * 0.78, weight: .semibold)).lineLimit(2)
                                .multilineTextAlignment(.center)
                            if let role = p.role, !role.isEmpty {
                                Text(role).font(.system(size: text * 0.7)).foregroundStyle(.white.opacity(0.55)).lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(width: faceSize * 1.3)
                    }
                }
                .padding(.top, line * 0.4)
            }
        }
        .foregroundStyle(.white)
    }
}

/// The whole show: a row of seasons (opening on the one playing) above that season's episodes; picking one plays it.
struct PlayerEpisodeList: View {
    let item: BaseItem
    let extras: EpisodeExtras
    let client: JellyfinClient?
    let onPick: (BaseItem) -> Void
    /// The season being looked at; nil = the one playing.
    @State private var shownSeason: String?

    #if os(tvOS)
    private let thumbWidth: CGFloat = 260
    #else
    private let thumbWidth: CGFloat = 120
    #endif

    private var seasonId: String? { shownSeason ?? item.seasonId }
    /// nil while the season is still loading.
    private var episodes: [BaseItem]? {
        guard let seasonId else { return extras.season.isEmpty ? nil : extras.season }
        return extras.episodes(inSeason: seasonId)
    }
    private var seasonName: String? {
        if let s = extras.seasons.first(where: { $0.id == seasonId }), let name = s.name { return name }
        return shownSeason == nil ? item.parentIndexNumber.map { "Season \($0)" } : nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if extras.seasons.count > 1 { seasonRow }
                Group {
                    if let episodes {
                        if episodes.isEmpty {
                            Text("No episodes").font(.sora(.subheadline)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollViewReader { proxy in
                                List(episodes) { ep in
                                    Button { onPick(ep) } label: { row(ep) }
                                        .disabled(ep.id == item.id)
                                        .id(ep.id)
                                }
                                .onAppear { proxy.scrollTo(item.id, anchor: .center) }
                            }
                            .id(seasonId)   // a fresh list (from the top) for each season
                        }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .navigationTitle([item.seriesName, seasonName].compactMap { $0 }.joined(separator: " · "))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        // Another season's episodes load the first time it's picked.
        .task(id: seasonId) { if let seasonId { await extras.loadSeason(seasonId, client: client) } }
    }

    /// Every season as a chip; the one shown is filled in.
    private var seasonRow: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(extras.seasons) { s in
                        let on = s.id == seasonId
                        Button { shownSeason = s.id } label: {
                            Text(s.name ?? s.indexNumber.map { "Season \($0)" } ?? "Season")
                                .font(.sora(.subheadline).weight(.semibold))
                                .lineLimit(1)
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .foregroundStyle(on ? Color(uiColor: .systemBackground) : Color.primary)
                                .background(on ? Color.primary : Color.primary.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(s.id)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
            }
            .onAppear { if let seasonId { proxy.scrollTo(seasonId, anchor: .center) } }
        }
    }

    private func row(_ ep: BaseItem) -> some View {
        let current = ep.id == item.id
        return HStack(spacing: 14) {
            Rectangle().fill(.white.opacity(0.08))
                .frame(width: thumbWidth, height: thumbWidth * 9 / 16)
                .overlay {
                    if let client {
                        CachedImage(url: client.imageURL(ep.id, type: "Primary", maxWidth: Int(thumbWidth * 2), tag: ep.imageTags?["Primary"]))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text([ep.indexNumber.map { "\($0)." }, ep.name].compactMap { $0 }.joined(separator: " "))
                    .font(.sora(.headline)).lineLimit(2)
                Text(current ? "Playing now" : [ep.runtimeText, ep.userData?.played == true ? "Watched" : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.sora(.caption)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if current { Image(systemName: "speaker.wave.2.fill").foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
    }
}
