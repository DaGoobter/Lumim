import SwiftUI
import AVKit
import Combine

/// Plays one video (and the next episodes) with Apple TV's own player: the original file when the
/// Apple TV can play it, otherwise the server repackages it (video untouched, so HDR and Dolby Vision stay).
@MainActor @Observable
final class PlayerModel {
    static weak var active: PlayerModel?
    static func requestClose() { active?.close() }

    let player = AVPlayer()
    private(set) var item: BaseItem
    private(set) var isLoading = true
    private(set) var errorMessage: String?
    private(set) var segments: [MediaSegment] = []
    private(set) var nextEpisode: BaseItem?
    /// Story and cast (paused screen), the previous episode and the season's episodes (player menu).
    let extras = EpisodeExtras()
    /// Paused for a few seconds: the story and cast show over the picture.
    private(set) var showPausedInfo = false
    @ObservationIgnored private var pausedInfoTask: Task<Void, Never>?
    private(set) var currentTime: Double = 0
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored var onActionsChanged: (() -> Void)?
    /// Paused: the player shows ⏮ Previous / ⏭ Next episode as buttons on screen.
    @ObservationIgnored var pausedForActions = false
    /// The video is ready: the screen can put Apple's player up.
    @ObservationIgnored var onReadyForPicture: (() -> Void)?
    @ObservationIgnored var playerOnScreen: (() -> Bool)?
    /// "Are you still watching?" after 3 episodes in a row or 3 hours of live TV with no remote input.
    let stillWatching = StillWatching()
    /// Pause after some minutes, or stop at the end of this episode / video (player menu → Sleep timer).
    let sleepTimer = SleepTimer()

    @ObservationIgnored private let app: AppState
    @ObservationIgnored private var client: JellyfinClient? { app.client }
    @ObservationIgnored private var playSessionId: String?
    // Sound but no picture (e.g. HEVC tagged 'hev1'): after 4 s of direct play with no frame, use the server's stream.
    @ObservationIgnored private var pictureProbe: AVPlayerItemVideoOutput?
    @ObservationIgnored private var pictureWaitTicks = 0
    @ObservationIgnored private var forceServerStream = false
    /// This stream asked the server to keep HDR; if it fails, ask once more for the normal one.
    @ObservationIgnored private var askedForHDR = false
    @ObservationIgnored private var hdrStreamFailed = false
    @ObservationIgnored private var mediaSourceId: String?
    /// The version picked on the title's page (4K, 1080p, ...); only for that title, not the episodes after it.
    @ObservationIgnored private var preferredSource: (itemId: String, sourceId: String)?
    @ObservationIgnored private var liveStreamId: String?
    @ObservationIgnored private var method = "DirectPlay"
    @ObservationIgnored private var audioIndex: Int?
    @ObservationIgnored private var subtitleIndex: Int = -1
    @ObservationIgnored private var pendingSeek: Int64 = 0
    @ObservationIgnored private var reportedStart = false
    @ObservationIgnored private var lastReport = Date.distantPast
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var cancellables: Set<AnyCancellable> = []
    @ObservationIgnored private var autoNextDisabled = false
    @ObservationIgnored private var skipped: Set<Double> = []
    @ObservationIgnored private var closed = false
    @ObservationIgnored private var lastSkipLabel: String?
    /// When the last stream failed. tvOS closes its own player when a stream fails; that isn't the person leaving.
    @ObservationIgnored private(set) var lastFailure: Date?
    @ObservationIgnored private(set) var reconnecting = false
    @ObservationIgnored private var liveReconnects: [Date] = []
    @ObservationIgnored private var errorLogNotes = 0
    /// True right after a failure or while reconnecting, when a closing player should be put back, not left.
    var playerClosedByFailure: Bool {
        reconnecting || (lastFailure.map { Date().timeIntervalSince($0) < 3 } ?? false)
    }

    // MARK: Subtitles drawn by Huefin (in sync, original file keeps playing, adjustable timing)
    private(set) var drawnSubtitle: EngineSubtitle?
    private(set) var subtitleDelay: Double = 0
    /// The text subtitle Huefin is drawing (-1 = off).
    private(set) var drawnIndex: Int = -1
    private(set) var textSubtitles: [MediaStream] = []
    @ObservationIgnored private var appSubs: AppSubtitles?
    @ObservationIgnored private var subtitleObserver: Any?
    @ObservationIgnored private var source: MediaSource?

    func chooseSubtitle(_ index: Int) {
        drawnIndex = index
        // Remember for the rest of this show.
        if let s = source?.subtitleStreams.first(where: { $0.index == index }) {
            ShowTrackChoice.remember(seriesId: item.seriesId ?? item.id, subtitle: ShowTrackChoice.pick(of: s))
        } else if index < 0 {
            ShowTrackChoice.remember(seriesId: item.seriesId ?? item.id, subtitle: .init(off: true))
        }
        Task { await loadDrawnSubtitles() }
        onActionsChanged?()
    }
    func setSubtitleDelay(_ seconds: Double) {
        subtitleDelay = (seconds * 10).rounded() / 10
        UserDefaults.standard.set(subtitleDelay, forKey: "huefin.subDelay.\(item.id)")
        updateDrawnSubtitle()
        onActionsChanged?()
    }
    private func loadDrawnSubtitles() async {
        subtitleDelay = UserDefaults.standard.double(forKey: "huefin.subDelay.\(item.id)")
        guard drawnIndex >= 0, let client, let src = source, let mid = mediaSourceId,
              let s = src.subtitleStreams.first(where: { $0.index == drawnIndex }) else { appSubs = nil; drawnSubtitle = nil; return }
        if appSubs?.streamIndex == drawnIndex { return }
        appSubs = nil; drawnSubtitle = nil
        let wanted = drawnIndex, itemId = item.id
        let loaded = await AppSubtitles.load(client: client, itemId: itemId, mediaSourceId: mid, stream: s)
        guard wanted == drawnIndex, itemId == item.id else { return }
        appSubs = loaded
        updateDrawnSubtitle()
    }
    private func updateDrawnSubtitle() {
        guard let appSubs else { if drawnSubtitle != nil { drawnSubtitle = nil }; return }
        let t = player.currentTime().seconds - subtitleDelay
        guard t.isFinite else { return }
        let size = player.currentItem?.presentationSize ?? .zero
        let next = appSubs.subtitle(at: t, videoWidth: Int(size.width), videoHeight: Int(size.height))
        if next != drawnSubtitle { drawnSubtitle = next }
    }
    var videoAspect: Double {
        let size = player.currentItem?.presentationSize ?? .zero
        return size.width > 0 && size.height > 0 ? Double(size.width / size.height) : 16.0 / 9.0
    }

    var isPlaying: Bool { player.rate != 0 }
    var positionTicks: Int64 { Int64(max(0, currentTime) * 10_000_000) }
    var isLive: Bool { item.isLiveChannel }

    // MARK: Quality (the player's Quality menu)
    /// Picked in the player's Quality menu for this session (nil = Settings). Settings itself is left alone.
    private(set) var qualityPick: Int?
    /// The quality limit from Settings.
    var settingsBitrate: Int { app.playbackBitrate }
    /// The limit this player asks the server for.
    private var bitrate: Int { qualityPick ?? settingsBitrate }
    /// The Huefin Engine handed over because a lower Quality was picked: Maximum goes back to the usual player.
    @ObservationIgnored private let qualityHandoff: Bool

    /// Restart this video at the same moment with the new limit (a new PlaybackInfo: the server's lighter stream, or
    /// the original again). Kept for the next episodes; Settings stay as they are.
    func setQuality(_ pick: Int?) async {
        guard !closed else { return }
        let before = bitrate
        qualityPick = pick
        onActionsChanged?()
        trace("quality picked in the player: \(PlayerQuality.label(pick: pick, settings: settingsBitrate))")
        if qualityHandoff, !isLive, pick.map({ $0 >= PlayerQuality.maximum }) ?? true {
            // Back to the usual choice of player (the engine, for a file it plays) from this moment.
            var next = PlaybackRequest(item: item, startTicks: positionTicks,
                                       mediaSourceId: preferredSource?.itemId == item.id ? preferredSource?.sourceId : nil)
            next.qualityPick = pick
            close()
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))   // let this player finish closing first
                AppRouter.shared.playRequest = next
            }
            return
        }
        guard bitrate != before, let client else { return }
        let now = player.currentTime().seconds
        let spot = !isLoading && now.isFinite && now > 0 ? Int64(now * 10_000_000) : pendingSeek
        if let ps = playSessionId { await client.stopEncoding(playSessionId: ps) }
        if let live = liveStreamId { await client.closeLiveStream(live); liveStreamId = nil }
        await load(item, startTicks: isLive ? 0 : spot)
    }

    init(request: PlaybackRequest, app: AppState) {
        self.item = request.item
        self.app = app
        self.qualityPick = request.qualityPick
        self.qualityHandoff = request.qualityHandoff
        diary = PlaybackDiary(player: "Apple's player", title: request.item.name ?? "")
        pendingSeek = request.startTicks
        if let s = request.mediaSourceId { preferredSource = (request.item.id, s) }
        PlayerModel.active = self
        stillWatching.onNote = { [weak self] in self?.trace($0) }
        // Nobody answered: stop properly (server told, live tuner closed) and leave the player.
        stillWatching.onTimeout = { [weak self] in self?.close() }
        sleepTimer.onFire = { [weak self] in
            guard let self, !self.closed else { return }
            self.trace("sleep timer: paused")
            self.player.pause()
            self.onActionsChanged?()
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            Task { @MainActor in self?.tick(t.seconds) }
        }
        subtitleObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateDrawnSubtitle() }
        }
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
            .sink { [weak self] n in
                Task { @MainActor in
                    guard let self, (n.object as? AVPlayerItem) === self.player.currentItem else { return }
                    self.trace("played to end")
                    await self.finished()
                }
            }.store(in: &cancellables)
        player.publisher(for: \.timeControlStatus).sink { [weak self] _ in
            Task { @MainActor in
                if let self {
                    let paused = self.player.timeControlStatus == .paused
                    if paused != self.pausedForActions { self.pausedForActions = paused; self.onActionsChanged?() }
                }
                self?.updatePausedInfo()
                await self?.report("Sessions/Playing/Progress", force: true)
            }
        }.store(in: &cancellables)
    }

    /// Paused (not loading or waiting) for 5 s: show the story and cast; playing again hides them.
    private func updatePausedInfo() {
        pausedInfoTask?.cancel()
        guard player.timeControlStatus == .paused, !isLoading, errorMessage == nil, !isLive else {
            showPausedInfo = false; return
        }
        pausedInfoTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, !Task.isCancelled, self.player.timeControlStatus == .paused, !self.isLoading else { return }
            self.showPausedInfo = true
        }
    }

    /// For pictures in Huefin's overlays (cast photos).
    var imageClient: JellyfinClient? { client }

    // MARK: Problem report (sent to the person's own server when playback goes wrong)
    @ObservationIgnored private var diary: PlaybackDiary
    func trace(_ s: String) { diary.note(s) }

    /// "Send a playback report" from Apple's player.
    func sendReport(_ info: String) {
        diary.sendNow(client: client, extra: info + " · " + PlaybackDiary.describe(player.currentItem, player: player))
    }

    func react(_ emoji: String) {
        guard let client else { return }
        let me = app.session?.userName ?? "Someone"
        Task { await SyncPlayManager.shared.react(emoji, client: client, me: me) }
    }

    func start() async {
        trace("start")
        await load(item, startTicks: pendingSeek)
        await SyncPlayManager.shared.playerOpened(self)
    }

    // MARK: Loading

    private func load(_ target: BaseItem, startTicks: Int64) async {
        guard let client else { errorMessage = "Not connected to your server."; return }
        isLoading = true; errorMessage = nil; reportedStart = false; skipped = []
        item = target; pendingSeek = startTicks; askedForHDR = false
        do {
            trace("load \(target.name ?? "") live=\(target.isLiveChannel)")
            let version = preferredSource?.itemId == target.id ? preferredSource?.sourceId : nil
            // In a task of its own: closing the player cancels this one, and the answer (with the id needed to close
            // the channel again, below) would be lost while the server still opened the channel.
            let bitrate = self.bitrate
            var info = try await Task {
                try await client.playbackInfo(itemId: target.id, maxBitrate: bitrate, startTicks: startTicks, mediaSourceId: version)
            }.value
            if closed {
                // The player was closed while the server was still tuning (a channel can take several seconds):
                // let that tuning go, or the server keeps the channel open for hours.
                trace("closed while loading · letting the server's stream go")
                if let live = info.mediaSources.first?.liveStreamId { await client.closeLiveStream(live) }
                if let ps = info.playSessionId { await client.stopEncoding(playSessionId: ps) }
                return
            }
            guard var src = info.mediaSources.first(where: { $0.id == version }) ?? info.mediaSources.first else { throw URLError(.fileDoesNotExist) }
            trace("playbackInfo ok: sources=\(info.mediaSources.count) direct=\(src.supportsDirectPlay == true) transcodingUrl=\(src.transcodingUrl ?? "nil") liveStreamId=\(src.liveStreamId ?? "nil")")
            // The person's default audio and subtitle languages (Settings).
            let choice = app.trackPrefs.choose(for: src, seriesId: target.seriesId ?? target.id)
            audioIndex = choice.audio; subtitleIndex = choice.subtitle
            // Text subtitles are drawn by Huefin (in sync, adjustable); only picture subtitles need the server's stream.
            textSubtitles = target.isLiveChannel ? [] : src.subtitleStreams.filter(AppSubtitles.isText)
            drawnIndex = -1
            if !target.isLiveChannel, subtitleIndex >= 0,
               let s = src.subtitleStreams.first(where: { $0.index == subtitleIndex }), AppSubtitles.isText(s) {
                drawnIndex = subtitleIndex; subtitleIndex = -1
            }
            var custom = (choice.audio != nil && choice.audio != src.defaultAudioStreamIndex) || subtitleIndex >= 0 || forceServerStream
            // MP4s whose video hides its setup data (hev1/avc3) show black in Apple's player: use the server's stream.
            if !custom, !target.isLiveChannel, src.supportsDirectPlay == true,
               ["mp4", "m4v", "mov"].contains(where: { (src.container ?? "").lowercased().contains($0) }),
               await MP4Probe.needsServerStream(itemId: target.id,
                                                url: client.directPlayURL(itemId: target.id, mediaSourceId: src.id, container: src.container),
                                                authorization: client.authorizationHeader) {
                custom = true; forceServerStream = true
            }
            // When the server has to repackage the file (MKV and friends), have it re-encode the audio too.
            // Copying the audio track as-is into Apple's stream format lets sound drift out of sync with the picture.
            let repackaged = !target.isLiveChannel && (custom || src.supportsDirectPlay != true)
            if repackaged {
                info = try await client.playbackInfo(itemId: target.id, maxBitrate: bitrate, startTicks: startTicks,
                                                     audioStreamIndex: audioIndex, subtitleStreamIndex: subtitleIndex,
                                                     mediaSourceId: src.id, allowAudioCopy: false)
                src = info.mediaSources.first(where: { $0.id == src.id }) ?? info.mediaSources.first ?? src
            }
            playSessionId = info.playSessionId; mediaSourceId = src.id; liveStreamId = src.liveStreamId
            source = src
            appSubs = nil; drawnSubtitle = nil
            Task { await loadDrawnSubtitles() }
            let url: URL
            if target.isLiveChannel {
                if let t = src.transcodingUrl, t.lowercased().contains(".m3u8"), let u = client.absoluteURL(serverRelative: t) {
                    url = JellyfinClient.tuningLiveURL(u)
                } else {
                    url = client.liveHLSURL(channelId: target.id, mediaSourceId: src.id, liveStreamId: src.liveStreamId,
                                            playSessionId: info.playSessionId, maxBitrate: bitrate, audioIndex: audioIndex)
                }
                method = "Transcode"
            } else if src.supportsDirectPlay == true && !custom {
                url = client.directPlayURL(itemId: target.id, mediaSourceId: src.id, container: src.container)
                method = "DirectPlay"
            } else if let t = src.transcodingUrl, let u = client.absoluteURL(serverRelative: t, allowSubtitleBurnIn: subtitleIndex >= 0) {
                if !hdrStreamFailed, subtitleIndex < 0, let hdr = DeviceCapabilities.askingForHDR(u, source: src) {
                    url = hdr
                    askedForHDR = true
                } else {
                    url = u
                }
                method = "Transcode"
            } else { throw URLError(.fileDoesNotExist) }

            trace("url \(method): \(url.absoluteString.prefix(300))")
            let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": client.authorizationHeader]])
            let playerItem = AVPlayerItem(asset: asset)
            playerItem.externalMetadata = metadata(for: target)
            pictureProbe = nil; pictureWaitTicks = 0
            if method == "DirectPlay" && !target.isLiveChannel {
                let probe = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                playerItem.add(probe)
                pictureProbe = probe
            }
            if target.isLiveChannel {
                playerItem.automaticallyPreservesTimeOffsetFromLive = true
                playerItem.configuredTimeOffsetFromLive = CMTime(seconds: 9, preferredTimescale: 1)
            }
            playerItem.publisher(for: \.status).sink { [weak self, weak playerItem] status in
                Task { @MainActor in
                    guard let self, let playerItem, playerItem === self.player.currentItem else { return }
                    self.trace("item status \(status.rawValue) \(playerItem.error.map { "\($0)" } ?? "")")
                    switch status {
                    case .readyToPlay:
                        guard self.isLoading else { return }
                        self.isLoading = false
                        if self.pendingSeek > 0 && !self.isLive {
                            await self.player.seek(to: CMTime(seconds: Double(self.pendingSeek) / 10_000_000, preferredTimescale: 600),
                                                   toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
                        }
                        // Huefin draws the subtitles: keep the player's own subtitle display off so nothing shows twice.
                        if self.drawnIndex >= 0 || !self.textSubtitles.isEmpty,
                           let group = try? await playerItem.asset.loadMediaSelectionGroup(for: .legible), self.subtitleIndex < 0 {
                            playerItem.select(nil, in: group)
                        }
                        if !SyncPlayManager.shared.controls(self) { self.player.play() }
                        await self.report("Sessions/Playing", force: true)
                        self.reportedStart = true
                        self.diary.playing()
                        self.onReadyForPicture?()
                        // Evidence for the problem report: sound playing but still no picture after 8 s.
                        Task { @MainActor [weak self, weak playerItem] in
                            try? await Task.sleep(for: .seconds(8))
                            guard let self, let playerItem, playerItem === self.player.currentItem,
                                  self.player.timeControlStatus == .playing, playerItem.presentationSize == .zero else { return }
                            self.diary.stalled("sound but no picture 8 s after starting (live=\(self.isLive), player on screen: \(self.playerOnScreen?() ?? false))")
                        }
                    case .failed:
                        self.lastFailure = Date()
                        if self.isLive {
                            self.diary.stalled("live stream failed: " + PlaybackDiary.describe(playerItem, player: self.player))
                            if await self.reconnectLive() { return }
                            self.errorMessage = "This channel isn't sending a picture right now. Try again in a moment, or pick another channel."
                            self.diary.failed("live: gave up after several reconnects")
                            self.isLoading = false
                            return
                        }
                        if self.askedForHDR, !self.hdrStreamFailed, !self.closed {
                            // The server couldn't make the HDR version after all: carry on with the normal one.
                            self.hdrStreamFailed = true
                            self.trace("HDR stream failed; asking for the normal one")
                            let now = self.player.currentTime().seconds
                            let spot = !self.isLoading && now.isFinite && now > 0 ? Int64(now * 10_000_000) : self.pendingSeek
                            if let old = self.playSessionId, let client = self.client { await client.stopEncoding(playSessionId: old) }
                            await self.load(target, startTicks: spot)
                            return
                        }
                        self.errorMessage = playerItem.error?.localizedDescription ?? "This couldn't be played."
                        self.diary.failed(PlaybackDiary.describe(playerItem, player: self.player))
                        self.isLoading = false
                    default: break
                    }
                }
            }.store(in: &cancellables)
            // Each problem Apple's player runs into while loading (HTTP errors, bad playlists) goes in the diary.
            NotificationCenter.default.publisher(for: AVPlayerItem.newErrorLogEntryNotification, object: playerItem)
                .sink { [weak self, weak playerItem] _ in
                    Task { @MainActor in
                        guard let self, let playerItem, let ev = playerItem.errorLog()?.events.last else { return }
                        // The server let go of the channel (it does that the moment this device's connection to
                        // it blips): the playlist now answers 404. Apple's player often just freezes on that
                        // instead of failing, so reopen the channel right away rather than leave a frozen picture.
                        if self.isLive, ev.errorStatusCode == 404, ev.uri?.contains("live.m3u8") == true,
                           playerItem === self.player.currentItem, !self.reconnecting, !self.closed {
                            self.diary.stalled("live channel closed on the server (playlist 404)")
                            _ = await self.reconnectLive()
                            return
                        }
                        guard self.errorLogNotes < 12 else { return }
                        self.errorLogNotes += 1
                        self.trace("player error log: \(ev.errorStatusCode) \(ev.errorDomain) \(ev.errorComment ?? "") \(ev.uri.map { String($0.prefix(200)) } ?? "")")
                    }
                }.store(in: &cancellables)
            player.replaceCurrentItem(with: playerItem)
            segments = target.isLiveChannel ? [] : await client.mediaSegments(itemId: target.id)
            nextEpisode = target.type == "Episode" ? await client.episodeAfter(target) : nil
            onActionsChanged?()
            await extras.load(target, client: client, withChapters: !target.isLiveChannel)
            // Chapters the way tvOS shows them: marks on the scrubber and a Chapters list in the player's info panel.
            if playerItem === player.currentItem {
                playerItem.navigationMarkerGroups = chapterMarkers(extras.chapters, runtime: target.runTimeTicks.map { Double($0) / 10_000_000 })
            }
            onActionsChanged?()
            // The other seasons' episodes, so the Episodes menu can offer the whole show.
            await extras.loadWholeShow(client: client)
            onActionsChanged?()
        } catch {
            trace("load failed: \(error)")
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            errorMessage = error.localizedDescription
            diary.failed(error.localizedDescription)
            isLoading = false
        }
    }

    /// Reopens a live channel cleanly (closing the old tuner session first). Gives up after 4 tries in 2 minutes.
    private func reconnectLive() async -> Bool {
        guard isLive, !closed, let client else { return false }
        guard !reconnecting else { return true }
        let now = Date()
        liveReconnects = liveReconnects.filter { now.timeIntervalSince($0) < 120 } + [now]
        guard liveReconnects.count <= 4 else { return false }
        reconnecting = true
        defer { reconnecting = false }
        trace("live reconnect #\(liveReconnects.count)")
        if let ps = playSessionId { await client.stopEncoding(playSessionId: ps) }
        if let live = liveStreamId { await client.closeLiveStream(live); liveStreamId = nil }
        try? await Task.sleep(for: .seconds(1))
        guard !closed else { return true }
        await load(item, startTicks: 0)
        return true
    }

    /// Each chapter as a titled stretch of the video, from its start to the next one's (the last runs to the end).
    private func chapterMarkers(_ chapters: [ChapterMarker], runtime: Double?) -> [AVNavigationMarkersGroup] {
        guard chapters.count > 1 else { return [] }
        let marks: [AVTimedMetadataGroup] = chapters.enumerated().map { i, ch -> AVTimedMetadataGroup in
            let next = i + 1 < chapters.count ? chapters[i + 1].start : (runtime ?? 0)
            let end = max(next, ch.start + 1)
            let title = AVMutableMetadataItem()
            title.identifier = .commonIdentifierTitle
            title.value = (ch.name?.isEmpty == false ? ch.name! : "Chapter \(i + 1)") as NSString
            title.extendedLanguageTag = "und"
            let range = CMTimeRange(start: CMTime(seconds: ch.start, preferredTimescale: 600),
                                    end: CMTime(seconds: end, preferredTimescale: 600))
            return AVTimedMetadataGroup(items: [title], timeRange: range)
        }
        return [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: marks)]
    }

    private func metadata(for item: BaseItem) -> [AVMetadataItem] {
        func meta(_ id: AVMetadataIdentifier, _ value: String?) -> AVMetadataItem? {
            guard let value, !value.isEmpty else { return nil }
            let m = AVMutableMetadataItem(); m.identifier = id; m.value = value as NSString; m.extendedLanguageTag = "und"
            return m.copy() as? AVMetadataItem
        }
        var out = [meta(.commonIdentifierTitle, item.type == "Episode" ? item.name : item.displayTitle),
                   meta(.iTunesMetadataTrackSubTitle, item.type == "Episode" ? [item.seriesName, item.episodeLabel].compactMap { $0 }.joined(separator: " · ") : item.productionYear.map(String.init)),
                   meta(.commonIdentifierDescription, item.overview)].compactMap { $0 }
        if let c = client, let data = try? Data(contentsOf: c.posterURL(for: item, width: 600)) {
            let art = AVMutableMetadataItem(); art.identifier = .commonIdentifierArtwork; art.value = data as NSData
            art.dataType = kCMMetadataBaseDataType_JPEG as String; art.extendedLanguageTag = "und"
            if let a = art.copy() as? AVMetadataItem { out.append(a) }
        }
        return out
    }

    // MARK: Progress, skipping, up next

    private func checkPicture() {
        guard let probe = pictureProbe, let current = player.currentItem, player.timeControlStatus == .playing else { return }
        let now = player.currentTime()
        if probe.hasNewPixelBuffer(forItemTime: now) || probe.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) != nil {
            pictureProbe = nil; current.remove(probe); return
        }
        pictureWaitTicks += 1
        guard pictureWaitTicks >= 8 else { return }
        pictureProbe = nil; current.remove(probe)
        forceServerStream = true
        MP4Probe.remember(item.id, needsServerStream: true)
        let ticks = Int64((now.seconds.isFinite ? now.seconds : 0) * 10_000_000)
        Task { await load(item, startTicks: ticks) }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite else { return }
        currentTime = seconds
        Task { await report("Sessions/Playing/Progress") }
        checkPicture()
        if activeSkip?.start != nil, PlaybackPrefs.autoSkipIntro, isPlaying, let s = activeSkip, !skipped.contains(s.start), !SyncPlayManager.shared.controls(self) {
            skipSegment()
        }
        if PlaybackPrefs.autoSkipCredits, !autoNextDisabled, !sleepTimer.atEnd, nextEpisode != nil, let outro = segments.first(where: { $0.type == "Outro" }),
           seconds >= outro.start, seconds < outro.end - 1, isPlaying, !SyncPlayManager.shared.controls(self) {
            autoNextDisabled = true
            Task { await playNext(automatic: true) }
        }
        stillWatching.check(live: isLive && isPlaying)
        let label = activeSkip == nil ? nil : skipLabel
        let upNext = showUpNext
        let key = "\(label ?? "")|\(upNext)|\(sleepTimer.label(episode: true))"
        if key != lastSkipLabel { lastSkipLabel = key; onActionsChanged?() }
    }

    var activeSkip: MediaSegment? {
        segments.first { ["Intro", "Recap", "Preview", "Commercial"].contains($0.type ?? "") && currentTime >= $0.start && currentTime < $0.end - 1 }
    }
    var skipLabel: String {
        switch activeSkip?.type { case "Recap": return "Skip Recap"; case "Preview": return "Skip Preview"; case "Commercial": return "Skip Ad"; default: return "Skip Intro" }
    }
    var showUpNext: Bool {
        guard nextEpisode != nil, !isLive, !sleepTimer.atEnd else { return false }
        let duration = player.currentItem?.duration.seconds ?? 0
        if let outro = segments.first(where: { $0.type == "Outro" }) { return currentTime >= outro.start }
        return duration.isFinite && duration > 0 && currentTime >= duration - 40
    }

    func skipSegment() {
        guard let s = activeSkip else { return }
        skipped.insert(s.start)
        seek(to: s.end)
    }

    func seek(to seconds: Double) {
        if SyncPlayManager.shared.controls(self) {
            Task { await SyncPlayManager.shared.request(.seek(Int64(seconds * 10_000_000))) }
            return
        }
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: Live TV: swipe or click up / down to change channel, like any TV

    @ObservationIgnored private var channelList: [BaseItem] = []
    @ObservationIgnored private var channelTarget: BaseItem?
    @ObservationIgnored private var channelTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    /// "7 · PBS Kids · Curious George", shown over the picture while changing channel.
    var channelBanner: String?

    /// Up = the next channel in the guide (higher number), down = the one before. Presses in a row add up, and
    /// it tunes once they stop.
    func changeChannel(_ step: Int) {
        guard isLive, let client else { return }
        Task {
            if channelList.isEmpty { channelList = (try? await client.liveChannels()) ?? [] }
            let n = channelList.count
            guard n > 0 else { return }
            let from = channelTarget ?? item
            let i = channelList.firstIndex { $0.id == from.id } ?? 0
            let target = channelList[((i + step) % n + n) % n]
            channelTarget = target
            let banner = [target.channelNumber, target.name, target.currentProgram?.name].compactMap { $0 }.joined(separator: "  ·  ")
            channelBanner = banner
            // Never longer than 5 seconds after the last press, even if the channel is slow to tune.
            bannerTask?.cancel()
            bannerTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, self.channelBanner == banner else { return }
                self.channelBanner = nil
            }
            trace("channel \(step > 0 ? "up" : "down") → \(target.name ?? "")")
            channelTask?.cancel()
            channelTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(800))
                guard let self, !Task.isCancelled else { return }
                self.channelTarget = nil
                if target.id != self.item.id {
                    await self.report("Sessions/Playing/Stopped", force: true)
                    // Stop the old channel completely first: otherwise Apple's player keeps refreshing its
                    // playlist (live.m3u8) while the new channel tunes, and its server stream stays open.
                    self.player.pause()
                    self.player.replaceCurrentItem(with: nil)
                    if let client = self.client {
                        if let ps = self.playSessionId { await client.stopEncoding(playSessionId: ps) }
                        if let live = self.liveStreamId { await client.closeLiveStream(live); self.liveStreamId = nil }
                    }
                    guard !Task.isCancelled, !self.closed else { return }
                    await self.load(target, startTicks: 0)
                }
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { self.channelBanner = nil }
            }
        }
    }

    /// Another episode (previous, or one picked from the season list), from where it was left unless finished.
    func playEpisode(_ ep: BaseItem) async {
        guard ep.id != item.id else { return }
        showPausedInfo = false
        await report("Sessions/Playing/Stopped", force: true)
        let start = (ep.progress ?? 0) < 0.9 ? ep.resumeTicks : 0
        await load(ep, startTicks: start)
        stillWatching.userActed()
    }

    /// `automatic`: started by itself (credits skipped or the end reached), not by pressing Next Episode.
    func playNext(automatic: Bool = false) async {
        guard let next = nextEpisode else { return }
        await report("Sessions/Playing/Stopped", force: true)
        let start = (next.progress ?? 0) < 0.9 ? next.resumeTicks : 0
        await load(next, startTicks: start)
        if automatic { stillWatching.episodeAutoplayed() } else { stillWatching.userActed() }
    }

    private func finished() async {
        await report("Sessions/Playing/Stopped", force: true)
        // Sleep timer set to the end of this episode / video: stop here (the Apple TV can then go to sleep).
        if !isLive, sleepTimer.takeEndOfVideo() { trace("sleep timer: stopping at the end"); close(); return }
        if isLive { if await reconnectLive() { return }; close(); return }
        if nextEpisode != nil && !autoNextDisabled && !SyncPlayManager.shared.controls(self) { await playNext(automatic: true) } else if !SyncPlayManager.shared.controls(self) { close() }
    }

    private func report(_ path: String, force: Bool = false) async {
        guard let client, reportedStart || path == "Sessions/Playing" else { return }
        if !force && Date().timeIntervalSince(lastReport) < 10 { return }
        lastReport = Date()
        var body: [String: Any] = ["ItemId": item.id, "PositionTicks": positionTicks, "IsPaused": player.rate == 0,
                                   "PlayMethod": method, "CanSeek": !isLive]
        if let mediaSourceId { body["MediaSourceId"] = mediaSourceId }
        if let playSessionId { body["PlaySessionId"] = playSessionId }
        if let liveStreamId { body["LiveStreamId"] = liveStreamId }
        if let audioIndex { body["AudioStreamIndex"] = audioIndex }
        body["SubtitleStreamIndex"] = subtitleIndex
        await client.reportPlayback(path, body: body)
    }

    // MARK: Watch Together hooks

    func syncPlay() { player.play() }
    func syncPause() { player.pause() }
    func syncSeek(ticks: Int64) async {
        currentTime = Double(ticks) / 10_000_000
        await player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func disableAutoNext() { autoNextDisabled = true }
    func waitUntilReady() async {
        for _ in 0..<225 { if !isLoading || closed { return }; try? await Task.sleep(for: .milliseconds(200)) }
    }
    func switchItem(_ next: BaseItem, startTicks: Int64) async {
        await report("Sessions/Playing/Stopped", force: true)
        await load(next, startTicks: startTicks)
    }

    func close() {
        guard !closed else { return }
        closed = true
        AppRouter.shared.lastPlayed = item
        stillWatching.cancel()
        sleepTimer.cancel()
        // Closed before the picture ever started: say what Apple's player knew at that moment.
        if !diary.hasPlayed { diary.note("closing before the picture started · " + PlaybackDiary.describe(player.currentItem, player: player)) }
        diary.end(client: client)
        SyncPlayManager.shared.unbind(self)
        if PlayerModel.active === self { PlayerModel.active = nil }
        let c = client, ps = playSessionId, live = liveStreamId
        // Let go of the stream before telling the server to stop: a paused live channel keeps refreshing its
        // playlist, which started the server's conversion again after it was stopped and kept the channel tuned
        // for another minute or so.
        player.pause()
        player.replaceCurrentItem(with: nil)
        Task {
            await report("Sessions/Playing/Stopped", force: true)
            if let ps { await c?.stopEncoding(playSessionId: ps) }
            if let live { await c?.closeLiveStream(live) }
        }
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let subtitleObserver { player.removeTimeObserver(subtitleObserver) }
        subtitleObserver = nil
        appSubs = nil; drawnSubtitle = nil
        onClose?()
    }
}

/// Apple TV's own full-screen player (Siri Remote scrubbing, audio and subtitle menus, the info panel)
/// with Huefin's Skip Intro and Next Episode buttons on top.
/// Apple's player, shown the standard tvOS way (presented full screen) so the Menu / Back button
/// first closes whatever is open inside it (Subtitles, Audio, info panels) and only then leaves the movie.
/// Placed inside a SwiftUI screen instead, Menu went straight to that screen and quit playback.
final class TVPlayerHost: UIViewController {
    let player = HuefinAVPlayerController()
    /// Apple's player screen goes up only once the video is ready (tvOS closes it by itself if the stream fails
    /// while it's showing, which left live channels playing sound with no picture and nothing on screen).
    var isReady: () -> Bool = { false }
    /// The player couldn't be put back on screen: stop instead of playing on invisibly.
    var onCantShow: (() -> Void)?
    private var appeared = false
    private let spinner = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        spinner.color = .white
        spinner.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(spinner)
        NSLayoutConstraint.activate([spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                                     spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        spinner.startAnimating()
        // Over the screen, not instead of it: a full-screen presentation takes the screen underneath out of view,
        // which tvOS reports as that screen disappearing, and Huefin took that as you leaving (live channels opened
        // and closed at once).
        player.modalPresentationStyle = .overFullScreen
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
        showPlayerIfReady()
    }
    var isShowingPlayer: Bool { player.presentingViewController != nil }

    /// Puts Apple's player up when the video is ready and nothing is in the way.
    func showPlayerIfReady(attempt: Int = 0) {
        guard appeared, isReady(), !isShowingPlayer else { return }
        guard view.window != nil, presentedViewController == nil, !isBeingDismissed, !player.isBeingDismissed else {
            // Mid-transition: try again shortly; after ~3 s give up rather than play on with nothing on screen.
            if attempt < 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.showPlayerIfReady(attempt: attempt + 1) }
            } else { onCantShow?() }
            return
        }
        player.closingOnPurpose = false
        present(player, animated: false)
    }
    func reopenPlayer() {
        player.closingOnPurpose = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.showPlayerIfReady() }
    }
    /// Takes the player away without leaving (to show an error underneath).
    func hidePlayer() {
        guard player.presentingViewController != nil else { return }
        player.closingOnPurpose = true
        player.dismiss(animated: false)
    }
}

final class HuefinAVPlayerController: AVPlayerViewController {
    /// Called when tvOS closes the player because Menu was pressed with nothing open.
    var onGone: (() -> Void)?
    var closingOnPurpose = false
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed && !closingOnPurpose { onGone?() }
    }
}

struct TVPlayerView: UIViewControllerRepresentable {
    let model: PlayerModel

    func makeUIViewController(context: Context) -> TVPlayerHost {
        let host = TVPlayerHost()
        let vc = host.player
        let model = model
        vc.onGone = { [weak host] in
            // A failing stream makes tvOS close its player by itself. Put it back while Huefin reconnects,
            // instead of treating it as the person pressing Menu.
            if model.playerClosedByFailure, model.errorMessage == nil, let host {
                model.trace("Apple's player closed itself after a stream error; reopening it")
                host.reopenPlayer()
                return
            }
            model.trace("Apple's player was dismissed"); model.onClose?()
        }
        model.onReadyForPicture = { [weak host] in host?.showPlayerIfReady() }
        // Any click or swipe on the remote means someone is watching; the question shows over the player.
        vc.view.addGestureRecognizer(InputSpyRecognizer { [weak model] in model?.stillWatching.userActed() })
        model.stillWatching.onAsk = { [weak vc, weak model] in
            guard let vc, let model else { return }
            StillWatchingAlert.present(from: vc, watching: model.stillWatching)
        }
        model.playerOnScreen = { [weak host] in host?.isShowingPlayer ?? false }
        host.isReady = { [weak model] in model.map { !$0.isLoading && $0.errorMessage == nil } ?? false }
        host.onCantShow = { [weak model] in model?.trace("couldn't put the player back on screen; stopping"); model?.close() }
        vc.player = model.player
        vc.appliesPreferredDisplayCriteriaAutomatically = true   // match frame rate and HDR / Dolby Vision
        if model.isLive {
            // Live TV: up and down change channel (clicks on the remote's edge, swipes, or an HDMI TV remote's arrows).
            // Apple's info panel normally opens with a swipe down, so it's left out for channels.
            vc.playbackControlsIncludeInfoViews = false
            let c = context.coordinator
            c.model = model
            for (press, sel) in [(UIPress.PressType.upArrow, #selector(Coordinator.channelUp)), (.downArrow, #selector(Coordinator.channelDown))] {
                let tap = UITapGestureRecognizer(target: c, action: sel)
                tap.allowedPressTypes = [NSNumber(value: press.rawValue)]
                vc.view.addGestureRecognizer(tap)
            }
            for (dir, sel) in [(UISwipeGestureRecognizer.Direction.up, #selector(Coordinator.channelUp)), (.down, #selector(Coordinator.channelDown))] {
                let swipe = UISwipeGestureRecognizer(target: c, action: sel)
                swipe.direction = dir
                vc.view.addGestureRecognizer(swipe)
            }
        }
        model.onActionsChanged = { [weak vc] in
            guard let vc else { return }
            Task { @MainActor in update(vc) }
        }
        // Huefin's own subtitles, drawn over the picture.
        if let overlay = vc.contentOverlayView {
            let host = UIHostingController(rootView: TVDrawnSubtitles(model: model))
            host.view.backgroundColor = .clear
            host.view.isUserInteractionEnabled = false
            host.view.translatesAutoresizingMaskIntoConstraints = false
            overlay.addSubview(host.view)
            NSLayoutConstraint.activate([host.view.leadingAnchor.constraint(equalTo: overlay.leadingAnchor),
                                         host.view.trailingAnchor.constraint(equalTo: overlay.trailingAnchor),
                                         host.view.topAnchor.constraint(equalTo: overlay.topAnchor),
                                         host.view.bottomAnchor.constraint(equalTo: overlay.bottomAnchor)])
            context.coordinator.host = host
        }
        update(vc)
        return host
    }

    func updateUIViewController(_ host: TVPlayerHost, context: Context) {
        if model.errorMessage != nil { host.hidePlayer() }
        else if !model.isLoading { host.showPlayerIfReady() }
    }

    final class Coordinator: NSObject {
        var host: UIViewController?
        weak var model: PlayerModel?
        @MainActor @objc func channelUp() { model?.changeChannel(1) }
        @MainActor @objc func channelDown() { model?.changeChannel(-1) }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor private func update(_ vc: AVPlayerViewController) {
        var actions: [UIAction] = []
        if model.activeSkip != nil {
            actions.append(UIAction(title: model.skipLabel, image: UIImage(systemName: "forward.fill")) { _ in model.skipSegment() })
        }
        if model.showUpNext, let next = model.nextEpisode {
            actions.append(UIAction(title: "Next Episode · \(next.episodeLabel ?? next.name ?? "")", image: UIImage(systemName: "forward.end.fill")) { _ in
                Task { await model.playNext() }
            })
        } else if model.pausedForActions, model.item.type == "Episode", !model.isLive, model.activeSkip == nil {
            // Paused on an episode: Previous / Next episode as buttons on screen, where they're easy to find.
            if let prev = model.extras.previous {
                actions.append(UIAction(title: "Previous Episode", image: UIImage(systemName: "backward.end.fill")) { _ in
                    Task { await model.playEpisode(prev) }
                })
            }
            if model.nextEpisode != nil {
                actions.append(UIAction(title: "Next Episode", image: UIImage(systemName: "forward.end.fill")) { _ in
                    Task { await model.playNext() }
                })
            }
        }
        vc.contextualActions = actions
        let report = UIAction(title: "Send a playback report", image: UIImage(systemName: "paperplane")) { [weak vc] _ in
            let m = vc?.view.window?.avDisplayManager
            let item = model.player.currentItem
            var info = "Apple's player · TV refresh \(UIScreen.main.maximumFramesPerSecond) Hz · Match Content \(m?.isDisplayCriteriaMatchingEnabled == true ? "on" : "off")"
            if let c = m?.preferredDisplayCriteria { info += " · asked the TV for a matching mode (\(c))" }
            else { info += " · asked the TV for nothing (no frame-rate switch)" }
            if let item {
                info += " · picture \(Int(item.presentationSize.width))×\(Int(item.presentationSize.height))"
                if let ev = item.accessLog()?.events.last {
                    info += String(format: " · dropped frames %d · stream %.1f Mbps", ev.numberOfDroppedVideoFrames, ev.indicatedBitrate / 1_000_000)
                }
            }
            model.sendReport(info)
        }
        // Previous / Next episode come first so they're always in view; the rarely used extras share one "More" menu,
        // because tvOS hides buttons when the bar gets crowded.
        let more = UIMenu(title: "More", image: UIImage(systemName: "ellipsis.circle"),
                          children: reactionMenu() + [qualityMenu(), sleepMenu(), report])
        vc.transportBarCustomMenuItems = episodeMenus() + subtitleMenus() + [more]
    }

    /// Episodes: previous and next episode buttons, and the season's episodes to pick from.
    @MainActor private func episodeMenus() -> [UIMenuElement] {
        guard model.item.type == "Episode", !model.isLive else { return [] }
        var out: [UIMenuElement] = []
        if let prev = model.extras.previous {
            out.append(UIAction(title: "Previous Episode · \(prev.episodeLabel ?? prev.name ?? "")", image: UIImage(systemName: "backward.end.fill")) { _ in
                Task { await model.playEpisode(prev) }
            })
        }
        if let next = model.nextEpisode {
            out.append(UIAction(title: "Next Episode · \(next.episodeLabel ?? next.name ?? "")", image: UIImage(systemName: "forward.end.fill")) { _ in
                Task { await model.playNext() }
            })
        }
        func actions(_ eps: [BaseItem]) -> [UIMenuElement] {
            eps.map { ep -> UIMenuElement in
                let title = [ep.indexNumber.map { "\($0)." }, ep.name].compactMap { $0 }.joined(separator: " ")
                return UIAction(title: title, subtitle: ep.userData?.played == true ? "Watched" : ep.runtimeText,
                                state: ep.id == model.item.id ? .on : .off) { _ in
                    Task { await model.playEpisode(ep) }
                }
            }
        }
        let season = model.extras.season
        let seasons = model.extras.seasons
        let name = model.item.parentIndexNumber.map { "Season \($0)" } ?? "Episodes"
        if seasons.count > 1 {
            // The whole show: the season playing comes first and open, then every other season as its own list.
            var children: [UIMenuElement] = []
            if !season.isEmpty {
                let title = seasons.first(where: { $0.id == model.item.seasonId })?.name ?? name
                children.append(UIMenu(title: title, options: .displayInline, children: actions(season)))
            }
            let others: [UIMenuElement] = seasons.filter { $0.id != model.item.seasonId }.map { s -> UIMenuElement in
                let eps = model.extras.episodes(inSeason: s.id)
                var kids = eps.map(actions) ?? []
                if kids.isEmpty {
                    kids = [UIAction(title: eps == nil ? "Loading…" : "No episodes", attributes: .disabled) { _ in }]
                }
                return UIMenu(title: s.name ?? s.indexNumber.map { "Season \($0)" } ?? "Season",
                              image: UIImage(systemName: "rectangle.stack"), children: kids)
            }
            if !others.isEmpty { children.append(UIMenu(title: "Other seasons", options: .displayInline, children: others)) }
            out.append(UIMenu(title: "Episodes · \(name)", image: UIImage(systemName: "list.bullet"), children: children))
        } else if !season.isEmpty {
            out.append(UIMenu(title: "Episodes · \(name)", image: UIImage(systemName: "list.bullet"), children: actions(season)))
        }
        return out
    }

    /// Quality: restart the video at the same moment with a lower (or the full) streaming quality, for this session.
    @MainActor private func qualityMenu() -> UIMenuElement {
        let rows = PlayerQuality.rows(pick: model.qualityPick, settings: model.settingsBitrate)
        let items: [UIMenuElement] = rows.map { row -> UIMenuElement in
            UIAction(title: row.label, state: row.on ? .on : .off) { _ in
                Task { await model.setQuality(row.bitrate) }
            }
        }
        return UIMenu(title: "Quality · \(PlayerQuality.label(pick: model.qualityPick, settings: model.settingsBitrate))",
                      image: UIImage(systemName: "slider.horizontal.3"), children: items)
    }

    /// Sleep timer: pause after 15–90 minutes, or stop at the end of this episode / video.
    @MainActor private func sleepMenu() -> UIMenuElement {
        let timer = model.sleepTimer
        let episode = model.item.type == "Episode"
        var items: [UIMenuElement] = [UIAction(title: "Off", state: timer.isOn ? .off : .on) { _ in
            timer.set(minutes: nil); model.onActionsChanged?()
        }]
        for m in SleepTimer.minuteChoices {
            items.append(UIAction(title: "\(m) minutes") { _ in timer.set(minutes: m); model.onActionsChanged?() })
        }
        if !model.isLive {
            items.append(UIAction(title: "End of this \(episode ? "episode" : "video")", state: timer.atEnd ? .on : .off) { _ in
                timer.setAtEnd(); model.onActionsChanged?()
            })
        }
        return UIMenu(title: timer.label(episode: episode), image: UIImage(systemName: timer.isOn ? "moon.zzz.fill" : "moon.zzz"),
                      children: items)
    }

    /// Watch Together: send a reaction to the group.
    @MainActor private func reactionMenu() -> [UIMenuElement] {
        guard SyncPlayManager.shared.groupId != nil else { return [] }
        let items = SyncPlayManager.reactionChoices.map { e in UIAction(title: e) { _ in model.react(e) } }
        return [UIMenu(title: "React", image: UIImage(systemName: "face.smiling"), children: items)]
    }

    /// "Subtitles" (drawn by Huefin) and "Subtitle timing" in the player's top bar.
    @MainActor private func subtitleMenus() -> [UIMenuElement] {
        guard !model.textSubtitles.isEmpty else { return [] }
        var tracks: [UIMenuElement] = [UIAction(title: "Off", state: model.drawnIndex < 0 ? .on : .off) { _ in model.chooseSubtitle(-1) }]
        for s in model.textSubtitles {
            guard let i = s.index else { continue }
            tracks.append(UIAction(title: s.displayTitle ?? s.language ?? "Subtitle \(i)", state: model.drawnIndex == i ? .on : .off) { _ in
                model.chooseSubtitle(i)
            })
        }
        let subs = UIMenu(title: "Subtitles", image: UIImage(systemName: "captions.bubble"), children: tracks)
        guard model.drawnIndex >= 0 else { return [subs] }
        let d = model.subtitleDelay
        let now = d == 0 ? "in sync" : String(format: "%@%.1f s %@", d > 0 ? "+" : "−", abs(d), d > 0 ? "later" : "earlier")
        func step(_ title: String, _ by: Double) -> UIAction {
            let a = UIAction(title: title) { _ in model.setSubtitleDelay(by == 0 ? 0 : model.subtitleDelay + by) }
            if #available(tvOS 16.0, *) { a.attributes = .keepsMenuPresented }
            return a
        }
        let timing = UIMenu(title: "Subtitle timing · \(now)", image: UIImage(systemName: "timer"),
                            children: [step("Later +0.5 s", 0.5), step("Later +0.1 s", 0.1), step("Reset", 0),
                                       step("Earlier −0.1 s", -0.1), step("Earlier −0.5 s", -0.5)])
        return [subs, timing]
    }
}

/// Full-screen playback, closed with the Menu / Back button.
/// Apple's player for files the Apple TV plays natively (best for HDR and Dolby Vision).
struct TVApplePlayerScreen: View {
    let request: PlaybackRequest
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model: PlayerModel?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let model {
                TVPlayerView(model: model).ignoresSafeArea()
                if let e = model.errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 60)).foregroundStyle(Theme.yellow)
                        Text("Couldn't play this").font(.sora(.title2).bold())
                        Text(e).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 900)
                        Button("Close") { dismiss() }.hueAction()
                    }
                    .padding(60).background(Theme.card, in: RoundedRectangle(cornerRadius: 30))
                }
            }
        }
        .task {
            AudioPlayer.shared.pause()
            let m = PlayerModel(request: request, app: app)
            var closed = false
            m.onClose = { if !closed { closed = true; dismiss() } }
            model = m
            await m.start()
        }
        .onDisappear {
            // Covered by Apple's player isn't leaving.
            if model?.playerOnScreen?() == true { model?.trace("screen covered by the player (not closing)"); return }
            model?.trace("screen disappeared"); model?.close()
        }
    }
}

/// Huefin's subtitles over Apple TV's player, lined up with the picture.
struct TVDrawnSubtitles: View {
    let model: PlayerModel
    var body: some View {
        ZStack {
            if model.showPausedInfo, let details = model.extras.details {
                PausedInfoView(details: details, client: model.imageClient)
            }
            EngineSubtitleView(subtitle: model.drawnSubtitle, aspect: model.videoAspect)
            PlayerOverlayNotices()
            if let banner = model.channelBanner {
                VStack {
                    HStack {
                        Text(banner).font(.sora(.title3).weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 28).padding(.vertical, 16)
                            .background(.black.opacity(0.6), in: Capsule())
                        Spacer()
                    }
                    Spacer()
                }
                .padding(.top, 60).padding(.leading, 80)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: model.showPausedInfo)
    }
}

