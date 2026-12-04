import SwiftUI

struct ItemDetailView: View {
    @Environment(AppState.self) private var app
    @Environment(DownloadManager.self) private var downloads
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var landscape: Bool { verticalSizeClass == .compact }

    let itemId: String
    let preview: BaseItem?

    @State private var item: BaseItem?
    @State private var seasons: [BaseItem] = []
    @State private var selectedSeason: String?
    @State private var episodes: [BaseItem] = []
    @State private var playRequest: PlaybackRequest?
    @State private var error: String?
    @State private var artColor: ArtColor?
    @State private var favorite: Bool?
    @State private var playOn: BaseItem?
    @State private var similar: [BaseItem] = []
    @State private var extras: [BaseItem] = []
    @State private var parts: [BaseItem] = []
    @State private var version: String?
    @State private var playability: Playability?
    @State private var isAdmin = false
    @State private var editingMetadata = false

    private var shown: BaseItem? { item ?? preview }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                if let it = shown {
                    VStack(alignment: .leading, spacing: 0) {
                        if landscape {
                            // Phone landscape: info on the left, full artwork on the right.
                            HStack(alignment: .center, spacing: 24) {
                                VStack(alignment: .leading, spacing: 14) {
                                    titleBlock(it)
                                    metaLine(it)
                                    badges(it)
                                    actions(it)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                ArtHeader(url: app.client?.backdropURL(for: it, width: 1920),
                                          width: geo.size.width * 0.55, maxHeight: geo.size.height * 0.8)
                            }
                            .padding(.leading, 20)
                            .padding(.top, 48)
                        } else {
                            // Art runs edge to edge, up under the Dynamic Island.
                            ArtHeader(url: app.client?.backdropURL(for: it, width: 1920),
                                      width: geo.size.width, maxHeight: geo.size.height * 0.55)
                        }
                        VStack(alignment: .leading, spacing: 18) {
                            if !landscape {
                                titleBlock(it)
                                metaLine(it)
                                badges(it)
                                actions(it)
                            }
                            if let error { Text(error).font(.sora(.footnote)).foregroundStyle(.red) }
                            if let overview = it.overview {
                                Text(overview).font(.sora(.callout)).foregroundStyle(.primary.opacity(0.85))
                            }
                            if let genres = it.genres, !genres.isEmpty {
                                Text(genres.joined(separator: " · ")).font(.sora(.caption)).foregroundStyle(.secondary)
                            }
                            if it.isSeries { seasonSection }
                            if let src = it.mediaSources?.first, it.isPlayable { TechSpecs(source: src) }
                        }
                        .padding()
                        .frame(maxWidth: 900, alignment: .leading)
                        if !parts.isEmpty || !extras.isEmpty {
                            Shelf(parts.isEmpty ? "Extras" : "Parts & Extras") {
                                ForEach(parts + extras) { x in
                                    Button { playRequest = PlaybackRequest(item: x, startTicks: x.resumeTicks) } label: {
                                        LandscapeCard(item: x)
                                    }
                                    .buttonStyle(CardPressStyle())
                                }
                            }
                            .padding(.top, 20)
                        }
                        if !similar.isEmpty {
                            Shelf("More Like This") {
                                ForEach(similar) { s in
                                    NavigationLink(value: s) { PosterCard(item: s) }.buttonStyle(CardPressStyle())
                                }
                            }
                            .padding(.vertical, 20)
                        }
                    }
                } else {
                    ProgressView().padding(.top, 200).frame(maxWidth: .infinity)
                }
            }
            .ignoresSafeArea(edges: .top)
            .background(alignment: .top) {
                ZStack(alignment: .top) {
                    TintedBackdrop(color: artColor)
                    AmbientGlow(url: shown.flatMap { app.client?.backdropURL(for: $0, width: 600) },
                                size: geo.size)
                }
            }
        }
        .background(Theme.background)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $playOn) { PlayOnSheet(item: $0) }
        .toolbar {
            if isAdmin, app.client != nil, shown != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editingMetadata = true } label: {
                        Image(systemName: "pencil")
                    }
                    .accessibilityLabel("Edit metadata")
                }
            }
        }
        .sheet(isPresented: $editingMetadata, onDismiss: { Task { await load() } }) {
            if let client = app.client {
                MetadataEditorSheet(client: client, itemId: itemId, itemType: shown?.type,
                                    title: shown?.name ?? "Edit metadata") {
                    Task { await load() }
                }
            }
        }
        .task { await load() }
        .task {
            // Only administrators may change a title's details, so only they see the pencil.
            if let client = app.client { isAdmin = await client.adminIsAdministrator() }
        }
        .task(id: version) {
            guard let client = app.client, let it = shown, it.isPlayable, !it.isLiveChannel else { return }
            if downloads.records[it.id]?.state == .completed {
                playability = Playability(kind: .original, detail: "Downloaded to this device.")
                return
            }
            playability = await EngineDecider.playability(for: it, client: client, maxBitrate: app.playbackBitrate,
                                                          mediaSourceId: version)
            // Instant Play: when the Huefin Engine will play this, open the file now so Play starts right away.
            // (Not on cellular data, which would spend a few MB on a movie you might not play.)
            #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
            if let p = playability, p.kind == .prismEngine, p.nativeOK, !app.onCellular,
               it.type == "Movie" || it.type == "Episode" {
                NativeCore.prewarm(url: EnginePlayerModel.sourceURL(for: it, mediaSourceId: version, client: client),
                                   start: Double(it.resumeTicks) / 10_000_000)
            }
            #endif
        }
        .artColor(from: shown.flatMap { app.client?.backdropURL(for: $0, width: 400) }, into: $artColor)
        .fullScreenCover(item: $playRequest, onDismiss: { Task { await load() } }) { PlayerScreen(request: $0) }
    }

    // MARK: Sections

    @ViewBuilder
    private func badges(_ it: BaseItem) -> some View {
        if let src = it.mediaSources?.first, !src.badges.isEmpty {
            HStack(spacing: 6) { ForEach(src.badges, id: \.self) { Badge(text: $0) } }
        }
    }

    private func titleBlock(_ it: BaseItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LogoOrTitle(url: app.client?.logoURL(for: it), title: it.displayTitle)
            if let ep = it.episodeLabel { Text(ep).font(.sora(.headline)).foregroundStyle(.secondary) }
        }
        .padding(.top, 4)
    }

    private func metaLine(_ it: BaseItem) -> some View {
        let parts: [String] = [
            it.productionYear.map(String.init),
            it.officialRating,
            it.runtimeText,
            it.communityRating.map { String(format: "★ %.1f", $0) },
        ].compactMap { $0 }
        return Text(parts.joined(separator: "  ·  ")).font(.sora(.subheadline)).foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func actions(_ it: BaseItem) -> some View {
        HStack(spacing: 12) {
            Button { Task { await play(it) } } label: {
                Label(it.progress != nil ? "Resume \(remaining(it))" : "Play", systemImage: "play.fill")
            }
            .buttonStyle(PlayButtonStyle())

            if it.isPlayable && !it.isLiveChannel { DownloadButton(item: it) }

            if it.isPlayable {
                Button { playOn = it } label: {
                    Image(systemName: "tv.and.mediabox").font(.sora(.title3)).frame(width: 22, height: 22)
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel("Play on another device")
            }

            if !it.isLiveChannel, app.client != nil {
                let on = favorite ?? it.userData?.isFavorite ?? false
                Button {
                    Task {
                        guard let client = app.client else { return }
                        favorite = !on
                        if !(await client.setFavorite(it.id, !on)) { favorite = on }
                    }
                } label: {
                    Image(systemName: on ? "heart.fill" : "heart")
                        .font(.sora(.title3)).frame(width: 22, height: 22)
                        .foregroundStyle(on ? Theme.red : .primary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(SecondaryButtonStyle())
                .accessibilityLabel(on ? "Remove from My List" : "Add to My List")
                .sensoryFeedback(.impact, trigger: on)
            }
        }
        if let p = it.progress { ProgressBar(value: p).frame(maxWidth: 260) }
        if it.isPlayable, !it.isLiveChannel, let pl = playability, pl.kind != .unknown {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: pl.symbol)
                    .foregroundStyle(pl.kind == .converted ? AnyShapeStyle(Theme.orange) : AnyShapeStyle(Theme.spectrum))
                VStack(alignment: .leading, spacing: 2) {
                    Text(pl.title).font(.sora(.subheadline).weight(.semibold))
                    Text(pl.detail).font(.sora(.caption)).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
        }
        if let sources = it.mediaSources, sources.count > 1 {
            Menu {
                Picker("Version", selection: Binding(get: { version ?? sources[0].id }, set: { version = $0 })) {
                    ForEach(sources, id: \.id) { src in
                        Text(versionLabel(src)).tag(src.id)
                    }
                }
            } label: {
                Label("Version: \(versionLabel(sources.first { $0.id == (version ?? sources[0].id) } ?? sources[0]))",
                      systemImage: "square.stack.3d.up")
                    .font(.sora(.subheadline).weight(.semibold))
            }
            .buttonStyle(SecondaryButtonStyle())
        }
    }

    private func versionLabel(_ src: MediaSource) -> String {
        var parts: [String] = []
        if let n = src.name, !n.isEmpty { parts.append(n) }
        if let v = src.videoStream, let h = v.height { parts.append(h >= 2000 ? "4K" : h >= 1000 ? "1080p" : "\(h)p") }
        if let size = src.size { parts.append(formatBytes(size)) }
        return parts.isEmpty ? "Version" : parts.joined(separator: " · ")
    }

    private var seasonSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(seasons) { season in
                        let selected = season.id == selectedSeason
                        Button(season.name ?? "Season") {
                            selectedSeason = season.id
                            Task { await loadEpisodes() }
                        }
                        .font(.sora(.subheadline).weight(.semibold))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(selected ? AnyShapeStyle(Theme.gradient) : AnyShapeStyle(Theme.card), in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.outline.opacity(0.9), lineWidth: 1.25))
                        .foregroundStyle(selected ? Color.white : Color.primary)
                    }
                }
            }
            if !episodes.isEmpty, let client = app.client {
                let pending = episodes.filter { downloads.records[$0.id] == nil }
                Button {
                    Task { await downloads.startAll(pending, client: client) }
                } label: {
                    Label(pending.isEmpty ? "Season downloaded" : "Download season (\(pending.count))",
                          systemImage: pending.isEmpty ? "checkmark.circle.fill" : "arrow.down.circle")
                        .font(.sora(.subheadline).weight(.semibold))
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(pending.isEmpty)
            }
            if let series = shown, app.client != nil {
                let rule = downloads.smartRules[series.id]
                Menu {
                    Picker("Smart downloads", selection: Binding(
                        get: { rule?.count ?? 0 },
                        set: { downloads.setSmart(seriesId: series.id, name: series.name ?? "Show", count: $0) })) {
                        Text("Off").tag(0)
                        ForEach([1, 2, 3, 5, 10], id: \.self) { n in
                            Text("Next \(n) unwatched").tag(n)
                        }
                    }
                } label: {
                    Label(rule.map { "Smart: keeping next \($0.count)" } ?? "Smart downloads",
                          systemImage: rule == nil ? "sparkles" : "sparkles.rectangle.stack.fill")
                        .font(.sora(.subheadline).weight(.semibold))
                }
                .buttonStyle(SecondaryButtonStyle())
                Text("Smart downloads keep the next unwatched episodes on this device and remove ones you've finished.")
                    .font(.sora(.caption2)).foregroundStyle(.secondary)
            }
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(episodes) { ep in EpisodeRow(episode: ep) { playRequest = PlaybackRequest(item: ep, startTicks: ep.resumeTicks) } }
            }
        }
    }

    // MARK: Logic

    private func remaining(_ it: BaseItem) -> String {
        guard let total = it.runTimeTicks else { return "" }
        let left = total - it.resumeTicks
        return left > 0 ? "· \(formatTicks(left)) left" : ""
    }

    private func play(_ it: BaseItem) async {
        if it.isSeries {
            guard let client = app.client else { return }
            let next = await client.firstEpisode(seriesId: it.id) ?? episodes.first
            if let next { playRequest = PlaybackRequest(item: next, startTicks: next.resumeTicks) }
            return
        }
        if let local = downloads.records[it.id], local.state == .completed {
            playRequest = PlaybackRequest(item: it, startTicks: local.needsSync == true ? local.resumeTicks : it.resumeTicks,
                                          localDownload: local)
        } else {
            var req = PlaybackRequest(item: it, startTicks: it.resumeTicks)
            req.mediaSourceId = version
            playRequest = req
        }
    }

    /// Highest resolution (then HDR, then an MP4 that Apple's player opens directly) whose bitrate fits.
    static func bestVersion(_ sources: [MediaSource], maxBitrate: Int) -> MediaSource? {
        func score(_ s: MediaSource) -> Double {
            let v = s.videoStream
            var x = Double(v?.height ?? 0)
            if let b = s.bitrate, b > maxBitrate { x -= 10_000 }                       // too heavy for this connection
            let range = (v?.videoRangeType ?? v?.videoRange ?? "").uppercased()
            if range.contains("DOVI") || range.contains("HDR") { x += 50 }
            if ["mp4", "m4v", "mov"].contains((s.container ?? "").lowercased()) { x += 10 }
            return x
        }
        return sources.max { score($0) < score($1) }
    }

    private func load() async {
        guard let client = app.client else {
            item = downloads.records[itemId]?.item
            return
        }
        do {
            let full = try await client.item(itemId)
            item = full
            error = nil
            // Several versions (e.g. a 1080p MKV and a 4K MP4): start with the best one this connection can carry,
            // instead of whichever the server happens to list first.
            if version == nil, let sources = full.mediaSources, sources.count > 1 {
                version = Self.bestVersion(sources, maxBitrate: app.playbackBitrate)?.id
            }
            if similar.isEmpty, full.type == "Movie" || full.isSeries { similar = await client.similar(full.id) }
            if full.type == "Movie" || full.isSeries || full.type == "Episode" {
                async let x = client.specialFeatures(full.id)
                async let p: [BaseItem] = full.type == "Movie" ? client.additionalParts(full.id) : []
                (extras, parts) = await (x, p)
            }
            if full.isSeries {
                seasons = (try? await client.seasons(seriesId: full.id)) ?? []
                if selectedSeason == nil {
                    let next = try? await client.nextUp(seriesId: full.id).first
                    selectedSeason = next?.seasonId ?? seasons.first?.id
                }
                await loadEpisodes()
            }
        } catch {
            if item == nil, let offline = downloads.records[itemId]?.item { item = offline }
            self.error = error.localizedDescription
        }
    }

    private func loadEpisodes() async {
        guard let client = app.client, let seriesId = shown?.id else { return }
        if let season = selectedSeason {
            episodes = (try? await client.episodes(seriesId: seriesId, seasonId: season)) ?? []
        }
        // Odd folder layouts can leave a season with nothing in it: show every episode instead of a blank page.
        if episodes.isEmpty { episodes = (try? await client.episodes(seriesId: seriesId, seasonId: nil)) ?? [] }
    }
}

struct EpisodeRow: View {
    @Environment(AppState.self) private var app
    let episode: BaseItem
    let onPlay: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onPlay) {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(width: 150)
                    .overlay { RemoteImage(url: app.client?.imageURL(episode.id, maxWidth: 400, tag: episode.imageTag("primary"))) }
                    .overlay { Image(systemName: "play.circle.fill").font(.sora(.title)).foregroundStyle(.white.opacity(0.9)) }
                    .overlay(alignment: .bottom) { if let p = episode.progress { ProgressBar(value: p).padding(6) } }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(CardPressStyle())

            NavigationLink(value: episode) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(episode.indexNumber.map { "\($0). " } ?? "")\(episode.name ?? "")")
                        .font(.sora(.subheadline).weight(.semibold)).lineLimit(2)
                    HStack(spacing: 6) {
                        if let rt = episode.runtimeText { Text(rt) }
                        if episode.userData?.played == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
                    }
                    .font(.sora(.caption)).foregroundStyle(.secondary)
                    if let o = episode.overview { Text(o).font(.sora(.caption)).foregroundStyle(.secondary).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(CardPressStyle())
        }
    }
}

struct DownloadButton: View {
    @Environment(AppState.self) private var app
    @Environment(DownloadManager.self) private var downloads
    let item: BaseItem

    var body: some View {
        let record = downloads.records[item.id]
        Button {
            guard let client = app.client else { return }
            if record?.state == .failed {
                Task { await downloads.retry(item.id, client: client) }
            } else if record?.state == .paused {
                downloads.resume(item.id)
            } else if record?.state == .downloading || record?.state == .queued {
                downloads.pause(item.id)
            } else if record == nil {
                Task { await downloads.start(item: item, client: client) }
            }
        } label: {
            Group {
            switch record?.state {
            case .completed?:
                Image(systemName: "checkmark.circle.fill")
            case .downloading?:
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.2), lineWidth: 3)
                    Circle().trim(from: 0, to: record?.progress ?? 0)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 20, height: 20)
            case .queued?:
                Image(systemName: "clock")
            case .paused?:
                Image(systemName: "pause.circle")
            case .failed?:
                Image(systemName: "exclamationmark.arrow.circlepath")
            case nil:
                Image(systemName: "arrow.down.circle")
            }
            }
            .font(.sora(.title3))
            .frame(width: 22, height: 22)
        }
        .buttonStyle(SecondaryButtonStyle())
        .accessibilityLabel("Download")
    }
}

struct TechSpecs: View {
    let source: MediaSource

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Media").font(.sora(.headline))
            if let v = source.videoStream {
                spec("Video", v.displayTitle ?? v.codec ?? "")
                if let range = v.videoRangeType { spec("Range", range + (v.dvProfile.map { " (DV Profile \($0))" } ?? "")) }
            }
            ForEach(Array(source.audioStreams.enumerated()), id: \.offset) { i, a in
                spec(i == 0 ? "Audio" : "", a.displayTitle ?? a.codec ?? "")
            }
            spec("Container", source.container ?? "")
            if let size = source.size { spec("Size", formatBytes(size)) }
            if let b = source.bitrate { spec("Bitrate", String(format: "%.1f Mbps", Double(b) / 1_000_000)) }
            if !source.subtitleStreams.isEmpty { spec("Subtitles", "\(source.subtitleStreams.count) tracks") }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func spec(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label).foregroundStyle(.secondary).frame(width: 84, alignment: .leading)
            Text(value)
        }
        .font(.sora(.caption))
    }
}
