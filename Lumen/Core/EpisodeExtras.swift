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

    var body: some View {
        GeometryReader { geo in
            // A phone held upright: the details sit across the bottom over a rising shade, sized to the screen.
            let upright = geo.size.height > geo.size.width
            #if os(tvOS)
            let scale: CGFloat = 1
            #else
            let scale: CGFloat = upright ? 0.88 : 1
            #endif
            let pad: CGFloat = upright ? 20 : lead
            let room = min(width * scale, geo.size.width - pad * 2)
            let faceSize = face * scale
            let slot = faceSize * 1.3, gap = faceSize * 0.25
            let fits = max(0, Int((room + gap) / (slot + gap)))
            ZStack(alignment: upright ? .bottomLeading : .leading) {
                Group {
                    if upright {
                        LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0), .init(color: .black.opacity(0.65), location: 0.45),
                                               .init(color: .clear, location: 0.8)], startPoint: .bottom, endPoint: .top)
                    } else {
                        LinearGradient(stops: [.init(color: .black.opacity(0.88), location: 0), .init(color: .black.opacity(0.6), location: 0.5),
                                               .init(color: .clear, location: 0.85)], startPoint: .leading, endPoint: .trailing)
                    }
                }
                .ignoresSafeArea()
                infoBlock(scale: scale, faceSize: faceSize, castCount: min(cast.count, fits), upright: upright)
                    .frame(width: room, alignment: .leading)
                    .padding(.leading, pad)
                    .padding(.bottom, upright ? 48 : 0)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: upright ? .bottomLeading : .leading)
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
