import SwiftUI

/// What the player needs beyond the video itself: the full details of what's playing (story and cast, for the
/// paused screen), the episode before it, and the rest of its season (for the Episodes list). Shared by every
/// player on iPhone, iPad and Apple TV; each player screen keeps one and loads it whenever the item changes.
@MainActor @Observable
final class EpisodeExtras {
    private(set) var details: BaseItem?
    private(set) var previous: BaseItem?
    private(set) var season: [BaseItem] = []
    @ObservationIgnored private var loadedFor: String?

    func load(_ item: BaseItem, client: JellyfinClient?) async {
        guard item.id != loadedFor else { return }
        loadedFor = item.id
        details = nil; previous = nil; season = []
        guard let client, !item.isLiveChannel else { return }
        let full = try? await client.item(item.id)
        guard loadedFor == item.id else { return }
        details = full
        guard item.type == "Episode", let seriesId = item.seriesId else { return }
        let b = await client.episodeBefore(item)
        var r: [BaseItem] = []
        if let seasonId = item.seasonId { r = await client.seasonEpisodes(seriesId: seriesId, seasonId: seasonId) }
        guard loadedFor == item.id else { return }
        previous = b
        season = r
    }

    /// Where to start a picked episode: where it was left, unless it was finished.
    static func resumeTicks(_ ep: BaseItem) -> Int64 {
        guard ep.userData?.played != true else { return 0 }
        return ep.userData?.playbackPositionTicks ?? 0
    }
}

/// Paused, once the controls fade: what's playing, its story and its cast, over a dark wash on the left.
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

    var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(stops: [.init(color: .black.opacity(0.88), location: 0), .init(color: .black.opacity(0.6), location: 0.5),
                                   .init(color: .clear, location: 0.85)], startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: lineSize * 0.55) {
                Text("PAUSED").font(.system(size: lineSize * 0.7, weight: .bold)).tracking(3).foregroundStyle(.white.opacity(0.55))
                if details.type == "Episode" {
                    Text(details.seriesName ?? "").font(.system(size: titleSize, weight: .heavy)).lineLimit(2)
                    if let label = details.episodeLabel {
                        Text(label).font(.system(size: lineSize, weight: .semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
                    }
                } else {
                    Text(details.name ?? "").font(.system(size: titleSize, weight: .heavy)).lineLimit(2)
                }
                let meta = [details.productionYear.map(String.init), details.officialRating, details.runtimeText].compactMap { $0 }
                if !meta.isEmpty {
                    Text(meta.joined(separator: "  ·  ")).font(.system(size: bodySize * 0.9)).foregroundStyle(.white.opacity(0.6))
                }
                if let overview = details.overview, !overview.isEmpty {
                    Text(overview).font(.system(size: bodySize)).foregroundStyle(.white.opacity(0.88)).lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !cast.isEmpty {
                    HStack(alignment: .top, spacing: face * 0.25) {
                        ForEach(cast, id: \.self) { p in
                            VStack(spacing: 4) {
                                Circle().fill(.white.opacity(0.12)).frame(width: face, height: face)
                                    .overlay {
                                        if let id = p.id, let tag = p.primaryImageTag, let client {
                                            CachedImage(url: client.imageURL(id, type: "Primary", maxWidth: Int(face * 3), tag: tag))
                                                .clipShape(Circle())
                                        }
                                    }
                                Text(p.name ?? "").font(.system(size: bodySize * 0.78, weight: .semibold)).lineLimit(2)
                                    .multilineTextAlignment(.center)
                                if let role = p.role, !role.isEmpty {
                                    Text(role).font(.system(size: bodySize * 0.7)).foregroundStyle(.white.opacity(0.55)).lineLimit(2)
                                        .multilineTextAlignment(.center)
                                }
                            }
                            .frame(width: face * 1.3)
                        }
                    }
                    .padding(.top, lineSize * 0.4)
                }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: width, alignment: .leading)
            .padding(.leading, lead)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// The current season's episodes; picking one plays it.
struct PlayerEpisodeList: View {
    let item: BaseItem
    let episodes: [BaseItem]
    let client: JellyfinClient?
    let onPick: (BaseItem) -> Void

    #if os(tvOS)
    private let thumbWidth: CGFloat = 260
    #else
    private let thumbWidth: CGFloat = 120
    #endif

    var body: some View {
        NavigationStack {
            Group {
                if episodes.isEmpty {
                    ProgressView()
                } else {
                    ScrollViewReader { proxy in
                        List(episodes) { ep in
                            Button { onPick(ep) } label: { row(ep) }
                                .disabled(ep.id == item.id)
                                .id(ep.id)
                        }
                        .onAppear { proxy.scrollTo(item.id, anchor: .center) }
                    }
                }
            }
            .navigationTitle([item.seriesName, item.parentIndexNumber.map { "Season \($0)" }].compactMap { $0 }.joined(separator: " · "))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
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
