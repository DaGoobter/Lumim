import UIKit
import AVFoundation
import Combine
import MediaPlayer
import Observation

struct PlaybackRequest: Identifiable {
    let id = UUID()
    let item: BaseItem
    let startTicks: Int64
    var localDownload: DownloadRecord? = nil
    /// A specific version (e.g. 4K vs 1080p, Director's Cut) to play.
    var mediaSourceId: String? = nil
    /// Use Apple's player even for files the Huefin Engine would normally take (needed for Picture in Picture).
    var forceApple = false
    /// Pop straight into Picture in Picture once the video is ready.
    var startPiP = false
    /// Show this subtitle (the server's track number; -1 = off) instead of the usual choice: the Huefin Engine handing
    /// over to Apple's player for Picture in Picture keeps the subtitle you were watching with.
    var subtitleIndex: Int? = nil
    /// Carry subtitles inside the server's stream from the start (Picture in Picture shows only the video, not what
    /// Huefin draws on top of it).
    var subtitlesInStream = false
    /// Picked in the player's Quality menu (bits per second; nil = the limit from Settings). Lasts for this player.
    var qualityPick: Int? = nil
    /// The Huefin Engine handed over to Apple's player because a lower Quality was picked (the engine always plays
    /// the original file); picking Maximum again goes back to the usual choice of player.
    var qualityHandoff = false
}

/// What is actually being played and why — shown in the player's info panel.
struct StreamDiagnostics {
    var playMethod = "—"
    var container = "—"
    var videoCodec = "—"
    var resolution = "—"
    var videoRange = "—"
    var dolbyVisionProfile = "—"
    var bitrate = "—"
    var audio = "—"
    var subtitles = "Off"
    var transcodeReasons = "—"
    var decodedFormat = "—"
    var serverVideo = "—"
    var serverAudio = "—"
    var connection = "—"

    static func from(source: MediaSource, usingHLS: Bool, audioIndex: Int?, subtitleIndex: Int) -> StreamDiagnostics {
        var d = StreamDiagnostics()
        d.container = source.container ?? "—"
        if let v = source.videoStream {
            d.videoCodec = [v.codec?.uppercased(), v.profile].compactMap { $0 }.joined(separator: " ")
            d.resolution = "\(v.width ?? 0)×\(v.height ?? 0)" + (v.bitDepth.map { " · \($0)-bit" } ?? "")
            d.videoRange = v.videoRangeType ?? v.videoRange ?? "—"
            if let p = v.dvProfile { d.dolbyVisionProfile = "Profile \(p)" }
        }
        if let b = source.bitrate { d.bitrate = String(format: "%.1f Mbps", Double(b) / 1_000_000) }
        let wantedAudio = audioIndex ?? source.defaultAudioStreamIndex
        let audio = source.audioStreams.first { $0.index == wantedAudio } ?? source.audioStreams.first
        if let audio { d.audio = audio.displayTitle ?? audio.codec ?? "—" }
        if subtitleIndex >= 0, let sub = source.subtitleStreams.first(where: { $0.index == subtitleIndex }) {
            d.subtitles = sub.displayTitle ?? sub.language ?? "On"
        }

        if usingHLS {
            let reasons = source.transcodingUrl
                .flatMap { URLComponents(string: "http://x\($0)")?.queryItems }?
                .first { $0.name.lowercased() == "transcodereasons" }?.value ?? ""
            d.transcodeReasons = reasons.isEmpty ? "—" : reasons.replacingOccurrences(of: ",", with: ", ")
            d.playMethod = "Server stream (checking…)"
            d.serverVideo = "Checking…"
            d.serverAudio = "Checking…"
        } else {
            d.playMethod = "Direct Play (original file)"
            d.serverVideo = "Original file"
            d.serverAudio = "Original file"
        }
        return d
    }
}

extension MediaStream {
    /// Picture-based subtitles can't be sent as text; the server has to burn them into the video.
    var isImageSubtitle: Bool {
        ["pgssub", "pgs", "hdmv_pgs_subtitle", "dvdsub", "dvd_subtitle", "vobsub", "dvbsub", "dvb_subtitle"]
            .contains((codec ?? "").lowercased())
    }
}

@MainActor @Observable
final class PlayerModel {
    /// The player on screen right now (for remote control from a parent's device).
    static weak var active: PlayerModel?
    /// Closes the player screen; set by PlayerScreen.
    static var closeAction: (() -> Void)?
    static func requestClose() { closeAction?() }

    let player = AVPlayer()
    var isLoading = true
    var errorMessage: String?
    @ObservationIgnored private var reconnecting = false
    /// Live TV: the server closed the channel (its playlist answers 404), so it has to be opened again to play on.
    @ObservationIgnored private var liveChannelGone = false
    /// Live TV: the stream stalled and we're waiting for it (or reconnecting).
    var liveStatus: String?
    var diagnostics = StreamDiagnostics()

    // Live playback state for the custom controls.
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var videoSize: CGSize = .zero

    /// The file being played (for the track picker).
    private(set) var source: MediaSource?
    /// nil = server default.
    private(set) var audioIndex: Int?
    /// -1 = subtitles off.
    private(set) var subtitleIndex: Int = -1

    // MARK: Subtitles drawn by Huefin (text subtitles stay in sync and keep the original file playing)
    /// The subtitle on screen right now (drawn over the video by the player screen).
    private(set) var drawnSubtitle: EngineSubtitle?
    /// Subtitle timing (seconds; positive = later), remembered per title.
    private(set) var subtitleDelay: Double = 0
    @ObservationIgnored private var appSubs: AppSubtitles?
    @ObservationIgnored private var subtitleObserver: Any?
    /// Huefin draws text subtitles itself, except offline, on AirPlay (the TV draws them) and on live TV.
    private var drawsSubtitles: Bool { request.localDownload == nil && !airPlayMode && !pipSubtitles && !isLive }
    private func stream(_ index: Int, in src: MediaSource?) -> MediaStream? {
        guard index >= 0 else { return nil }
        return src?.subtitleStreams.first { $0.index == index }
    }
    /// The subtitle the server has to put into its stream: only picture subtitles (or when Huefin can't draw).
    private func serverSubtitle(in src: MediaSource?) -> Int {
        guard drawsSubtitles, let s = stream(subtitleIndex, in: src) else { return subtitleIndex }
        return AppSubtitles.isText(s) ? -1 : subtitleIndex
    }
    var subtitlesDrawnByApp: Bool { drawsSubtitles && stream(subtitleIndex, in: source).map(AppSubtitles.isText) == true }

    func setSubtitleDelay(_ seconds: Double) {
        let v = (seconds * 10).rounded() / 10
        subtitleDelay = v
        UserDefaults.standard.set(v, forKey: "huefin.subDelay.\(request.item.id)")
        updateDrawnSubtitle()
    }

    /// Downloads the chosen text subtitle (once) or clears it.
    private func refreshAppSubtitles() async {
        subtitleDelay = UserDefaults.standard.double(forKey: "huefin.subDelay.\(request.item.id)")
        guard drawsSubtitles, let client, let src = source, let mid = mediaSourceId,
              let s = stream(subtitleIndex, in: src), AppSubtitles.isText(s) else {
            appSubs = nil; drawnSubtitle = nil; return
        }
        if appSubs?.streamIndex == subtitleIndex { return }
        appSubs = nil; drawnSubtitle = nil
        let itemId = request.item.id, wanted = subtitleIndex
        let loaded = await AppSubtitles.load(client: client, itemId: itemId, mediaSourceId: mid, stream: s)
        guard wanted == subtitleIndex, itemId == request.item.id else { return }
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

    var isOffline: Bool { request.localDownload != nil }
    var isLive: Bool { request.item.isLiveChannel }
    /// What's on now (live channels).
    var liveProgramTitle: String? { request.item.currentProgram?.title }

    @ObservationIgnored private var request: PlaybackRequest
    /// What's playing now (changes when the next episode starts).
    private(set) var item: BaseItem

    // Skip Intro / Credits and the next-episode countdown.
    private(set) var segments: [MediaSegment] = []
    private(set) var chapters: [ChapterMarker] = []
    private(set) var nextEpisode: BaseItem?
    /// Scrubbing thumbnails, when the server has generated them.
    private(set) var trickplay: TrickplayInfo?
    @ObservationIgnored private var trickplaySourceId: String?
    @ObservationIgnored private var trickplayTiles: [Int: UIImage] = [:]
    /// Seconds left before the next episode starts by itself; nil when the card isn't showing.
    private(set) var upNextCountdown: Int?
    @ObservationIgnored private var upNextDismissed = false
    @ObservationIgnored private var upNextShownAt: Date?
    @ObservationIgnored private var vodEndObserver: NSObjectProtocol?
    static let upNextSeconds = 10
    @ObservationIgnored private let client: JellyfinClient?
    /// The quality limit from Settings when the player opened.
    @ObservationIgnored let settingsBitrate: Int
    /// Picked in the player's Quality menu for this session (nil = Settings). Settings itself is left alone.
    private(set) var qualityPick: Int?
    private var maxBitrate: Int { qualityPick ?? settingsBitrate }
    @ObservationIgnored private let prefs: TrackPreferences
    @ObservationIgnored private var appliedPreferences = false
    @ObservationIgnored private var mediaSourceId: String?
    @ObservationIgnored private var playSessionId: String?
    @ObservationIgnored private var liveStreamId: String?
    @ObservationIgnored private var reportedMethod = "DirectPlay"
    /// Sent to the person's own server only when playback goes wrong (see PlaybackDiary).
    @ObservationIgnored private var diary: PlaybackDiary

    /// "Send a playback report" from the player menu: everything about this playback, sent to your server now.
    private(set) var reportSent = false
    func sendReport() {
        reportSent = true
        diary.sendNow(client: client, extra: "report requested at \(Int(currentTime)) s · \(diagnostics.playMethod) · "
                      + PlaybackDiary.describe(player.currentItem, player: player))
    }
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var uiTimeObserver: Any?
    @ObservationIgnored private var remoteTargets: [Any] = []
    @ObservationIgnored private var statusCancellable: AnyCancellable?
    @ObservationIgnored private var errorLogCancellable: AnyCancellable?
    @ObservationIgnored private var errorLogNotes = 0
    @ObservationIgnored private var liveWatchdog: Task<Void, Never>?
    @ObservationIgnored private var liveReconnects: [Date] = []
    @ObservationIgnored private var liveEndObserver: NSObjectProtocol?
    @ObservationIgnored private var pendingSeekTicks: Int64 = 0
    @ObservationIgnored private var itemReady = false
    @ObservationIgnored private var reportedStart = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var loadGeneration = 0
    // Picture check: some files play their sound but Apple's decoder never produces a picture (e.g. HEVC tagged
    // 'hev1', whose setup data sits inside the video). If no frame appears within a few seconds of direct play,
    // ask the server for a repackaged stream instead, which fixes the file on the way.
    @ObservationIgnored private var pictureProbe: AVPlayerItemVideoOutput?
    @ObservationIgnored private var pictureWaitTicks = 0
    @ObservationIgnored private var forceServerStream = false
    /// This stream asked the server to keep HDR; if it fails, ask once more for the normal one.
    @ObservationIgnored private var askedForHDR = false
    @ObservationIgnored private var hdrStreamFailed = false
    /// Apple's player refused the server's stream list because two subtitles share a name ("duplicate name ... for
    /// rendition group subs"): ask again with the chosen subtitle drawn into the picture instead of listed.
    @ObservationIgnored private var hlsSubtitlesFailed = false
    @ObservationIgnored private var externalCancellable: AnyCancellable?
    /// True while video is going to an AirPlay screen (car, TV); we then send a stream any receiver can decode.
    private(set) var airPlayMode = false
    /// True while the video floats in Picture in Picture with subtitles carried in the server's stream: the little
    /// window shows only the video, so subtitles Huefin draws on top would disappear there.
    @ObservationIgnored private var pipSubtitles = false
    /// Picture in Picture is showing the file's own copy of the subtitle (no new stream needed).
    @ObservationIgnored private var pipUsesFileSubtitle = false

    // MARK: Speed & sleep timer
    private(set) var speed: Float = 1
    /// When the sleep timer pauses playback (nil = off).
    private(set) var sleepAt: Date?
    /// Pause when this episode/movie ends instead of playing the next one.
    private(set) var sleepAtEnd = false
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    /// "Are you still watching?" after 3 episodes in a row or 3 hours of live TV with no input.
    let stillWatching = StillWatching()

    func setSpeed(_ value: Float) {
        speed = value
        player.defaultRate = value
        if player.rate != 0 { player.rate = value }
    }

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        sleepAtEnd = false
        guard let minutes, minutes > 0 else { sleepAt = nil; return }
        let at = Date().addingTimeInterval(Double(minutes) * 60)
        sleepAt = at
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Double(minutes) * 60))
            guard !Task.isCancelled else { return }
            self?.player.pause()
            self?.sleepAt = nil
        }
    }

    func setSleepAtEnd() {
        sleepTask?.cancel()
        sleepAt = nil
        sleepAtEnd = true
    }

    init(request: PlaybackRequest, client: JellyfinClient?, maxBitrate: Int, prefs: TrackPreferences) {
        self.request = request
        self.item = request.item
        self.client = client
        self.settingsBitrate = maxBitrate
        self.qualityPick = request.qualityPick
        self.prefs = prefs
        self.diary = PlaybackDiary(player: "Apple's player", title: request.item.name ?? "")
        self.pipSubtitles = request.subtitlesInStream
    }

    /// Your languages from Settings (or what you last picked for this show), unless the request names a subtitle.
    private func chooseTracks(for src: MediaSource) -> (audio: Int?, subtitle: Int) {
        let c = prefs.choose(for: src, seriesId: request.item.seriesId ?? request.item.id)
        return (c.audio, request.subtitleIndex ?? c.subtitle)
    }

    var itemId: String { request.item.id }
    /// For handing playback to a Chromecast.
    var castClient: JellyfinClient? { client }

    func start() async {
        PlayerModel.active = self
        stillWatching.onNote = { [weak self] in self?.diary.note($0) }
        stillWatching.onTimeout = { [weak self] in
            Task { @MainActor [weak self] in await self?.stopForNobodyWatching() }
        }
        AudioPlayer.shared.stop()   // video takes over from any music/audiobook
        try? AVAudioSession.sharedInstance().setActive(true)
        uiTimeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                        queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.refreshClock() }
        }
        subtitleObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
                                                          queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updateDrawnSubtitle() }
        }
        setupRemoteCommands()
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        externalCancellable = player.publisher(for: \.isExternalPlaybackActive)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] active in
                Task { @MainActor [weak self] in await self?.externalPlaybackChanged(active) }
            }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 10, preferredTimescale: 1),
                                                      queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in await self?.report(.progress) }
        }
        vodEndObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            Task { @MainActor [weak self] in
                guard let self, !self.isLive, (note.object as? AVPlayerItem) === self.player.currentItem else { return }
                if self.sleepAtEnd { self.sleepAtEnd = false; return }
                if self.nextEpisode != nil, !self.upNextDismissed { await self.playNextEpisode(automatic: true) }
            }
        }
        await load(startTicks: request.startTicks)
        await loadEpisodeExtras()
    }

    // MARK: Skip & next episode

    /// The intro / recap / preview the playhead is inside right now, if any.
    var activeSkip: MediaSegment? {
        guard !isLive else { return nil }
        return segments.first { ["Intro", "Recap", "Preview"].contains($0.type ?? "") &&
            currentTime >= $0.start && currentTime < $0.end - 1 }
    }

    var skipLabel: String {
        switch activeSkip?.type {
        case "Recap": return "Skip Recap"
        case "Preview": return "Skip Preview"
        default: return "Skip Intro"
        }
    }

    func skipSegment() {
        guard let s = activeSkip else { return }
        autoSkipIn = nil
        seek(to: s.end)
    }

    // MARK: Auto-skip

    /// Seconds until an intro/recap is skipped automatically (shown on the Skip button).
    private(set) var autoSkipIn: Int?
    @ObservationIgnored private var autoSkipSegment: Double?
    @ObservationIgnored private var autoSkipSince: Date?
    @ObservationIgnored private var autoSkipDeclined: Set<Double> = []

    /// "Watch it": don't auto-skip this segment.
    func cancelAutoSkip() {
        if let start = activeSkip?.start { autoSkipDeclined.insert(start) }
        autoSkipIn = nil
    }

    private func updateAutoSkip() {
        guard let seg = activeSkip, itemReady, isPlaying, !SyncPlayManager.shared.controls(self) else {
            if activeSkip == nil { autoSkipIn = nil; autoSkipSegment = nil }
            return
        }
        let wanted = seg.type == "Recap" ? PlaybackPrefs.autoSkipRecap : PlaybackPrefs.autoSkipIntro
        guard wanted, !autoSkipDeclined.contains(seg.start) else { autoSkipIn = nil; return }
        if autoSkipSegment != seg.start { autoSkipSegment = seg.start; autoSkipSince = Date() }
        let left = PlaybackPrefs.autoSkipDelay - Int(Date().timeIntervalSince(autoSkipSince ?? Date()))
        if left <= 0 {
            autoSkipDeclined.insert(seg.start)
            skipSegment()
        } else {
            autoSkipIn = left
        }
    }

    /// When the credits start: the server's Outro marker if it has one, otherwise 30 seconds before the end.
    /// The server's Outro (credits) marker, when it has one.
    private var outroStart: Double? {
        if let outro = segments.first(where: { $0.type == "Outro" }), outro.start > 0 { return outro.start }
        return nil
    }
    /// When the Up Next card appears: the server's Outro marker, otherwise the last 15 seconds. Without a marker
    /// Huefin can't know where the credits are, so the next episode only starts once this one has really ended.
    private var creditsStart: Double? {
        if let o = outroStart { return o }
        guard duration > 120 else { return nil }
        return duration - 15
    }

    private func loadEpisodeExtras() async {
        guard let client, !isLive else {
            segments = []; chapters = []; nextEpisode = nil; return
        }
        async let segs = client.mediaSegments(itemId: item.id)
        async let extras = client.playbackExtras(itemId: item.id)
        async let next: BaseItem? = item.type == "Episode" ? client.episodeAfter(item)
            : (item.type == "Movie" ? client.additionalParts(item.id).first : nil)
        let (s1, x1, n1) = await (segs, extras, next)
        segments = s1
        chapters = x1.chapters
        nextEpisode = n1
        trickplayTiles = [:]
        // Pick this file's thumbnails, preferring a width that looks sharp in the preview.
        let bySource = x1.trickplay[mediaSourceId ?? ""] ?? x1.trickplay.values.first
        if let sizes = bySource {
            trickplaySourceId = mediaSourceId ?? x1.trickplay.keys.first
            let sorted = sizes.values.sorted { ($0.width ?? 0) < ($1.width ?? 0) }
            trickplay = sorted.first { ($0.width ?? 0) >= 320 } ?? sorted.last
        } else {
            trickplay = nil
        }
    }

    private func updateUpNext() {
        guard let next = nextEpisode, !upNextDismissed, !sleepAtEnd, let start = creditsStart, currentTime >= start, itemReady else {
            if upNextCountdown != nil && (currentTime < (creditsStart ?? .infinity)) { upNextCountdown = nil; upNextShownAt = nil }
            return
        }
        _ = next.id
        if PlaybackPrefs.autoSkipCredits, isPlaying, outroStart != nil {
            Task { await playNextEpisode(automatic: true) }
            return
        }
        if upNextShownAt == nil { upNextShownAt = Date() }
        guard isPlaying else { return }   // the countdown waits while paused
        let left = outroStart != nil
            ? Self.upNextSeconds - Int(Date().timeIntervalSince(upNextShownAt ?? Date()))
            : Int((duration - currentTime).rounded(.up))   // no credits marker: count down to the real end
        upNextCountdown = max(0, left)
        if left <= 0 { Task { await playNextEpisode(automatic: true) } }
    }

    /// The chapter the given time falls in.
    func chapter(at seconds: Double) -> ChapterMarker? {
        chapters.last { $0.start <= seconds }
    }

    /// The scrubbing thumbnail for a time, cut out of its sprite sheet.
    func thumbnail(at seconds: Double) async -> UIImage? {
        guard let info = trickplay, let client, let sourceId = trickplaySourceId,
              let width = info.width, let interval = info.interval, interval > 0,
              let tw = info.tileWidth, let th = info.tileHeight, tw > 0, th > 0 else { return nil }
        let perTile = tw * th
        let count = info.thumbnailCount ?? Int.max
        let frame = min(max(0, Int(seconds * 1000) / interval), max(0, count - 1))
        let tileIndex = frame / perTile
        let tile: UIImage
        if let cached = trickplayTiles[tileIndex] {
            tile = cached
        } else {
            let url = client.trickplayTileURL(itemId: item.id, width: width, index: tileIndex, mediaSourceId: sourceId)
            var req = URLRequest(url: url)
            req.setValue(client.authorizationHeader, forHTTPHeaderField: "Authorization")
            guard let (data, _) = try? await URLSession.shared.data(for: req), let img = UIImage(data: data) else { return nil }
            trickplayTiles[tileIndex] = img
            tile = img
        }
        guard let cg = tile.cgImage else { return nil }
        let cellW = cg.width / tw, cellH = cg.height / th
        let inTile = frame % perTile
        let rect = CGRect(x: (inTile % tw) * cellW, y: (inTile / tw) * cellH, width: cellW, height: cellH)
        guard let cut = cg.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cut)
    }

    func dismissUpNext() {
        upNextDismissed = true
        upNextCountdown = nil
    }

    /// Ends this episode (saving progress) and starts the next one in the same player.
    /// `automatic`: started by itself (countdown, credits skipped, end reached), not by a tap.
    func playNextEpisode(automatic: Bool = false) async {
        guard let next = nextEpisode, !stopped else { return }
        await switchItem(next, startTicks: 0)
        if automatic { stillWatching.episodeAutoplayed() } else { stillWatching.userActed() }
    }

    /// Plays another episode (previous, or one picked from the season list) in the same player.
    func playEpisode(_ ep: BaseItem, startTicks: Int64 = 0) async {
        guard !stopped, ep.id != item.id else { return }
        await switchItem(ep, startTicks: startTicks)
        stillWatching.userActed()
    }

    /// Nobody answered "Are you still watching?": stop properly (server told, live tuner closed) and leave the player.
    private func stopForNobodyWatching() async {
        guard !stopped else { return }
        if PiPSession.shared.owns(self) { await PiPSession.shared.endForNewVideo(); return }
        if PlayerModel.active === self { PlayerModel.requestClose() }
        await stop()
    }

    /// Swap what's playing without closing the player (next episode, or Watch Together changing the video).
    func switchItem(_ next: BaseItem, startTicks: Int64) async {
        guard !stopped else { return }
        nextEpisode = nil
        upNextCountdown = nil
        autoSkipDeclined = []
        autoSkipIn = nil
        upNextShownAt = nil
        upNextDismissed = false
        player.pause()
        if reportedStart { await report(.stop) }
        if let playSessionId, let client { await client.stopEncoding(playSessionId: playSessionId) }
        playSessionId = nil
        mediaSourceId = nil
        reportedStart = false
        segments = []
        chapters = []
        trickplay = nil
        trickplayTiles = [:]
        currentTime = 0
        duration = 0
        // Keep the same audio/subtitle choices by language, not by track number.
        appliedPreferences = false
        audioIndex = nil
        subtitleIndex = -1
        let dm = DownloadManager.shared
        let local = dm.localFile(for: next.id) != nil ? dm.records[next.id] : nil
        request = PlaybackRequest(item: next, startTicks: startTicks, localDownload: local)
        item = next
        await load(startTicks: startTicks)
        await loadEpisodeExtras()
    }

    // MARK: Transport

    func togglePlay() {
        let wantsPlay = player.timeControlStatus == .paused
        // In a Watch Together group the server decides when everyone plays or pauses.
        if SyncPlayManager.shared.controls(self) {
            Task { await SyncPlayManager.shared.request(wantsPlay ? .unpause : .pause) }
            return
        }
        if wantsPlay { player.play() } else { player.pause() }
        refreshClock()
    }

    func skip(by seconds: Double) {
        seek(to: max(0, min(duration > 0 ? duration : .greatestFiniteMagnitude, currentTime + seconds)))
    }

    func seek(to seconds: Double) {
        if SyncPlayManager.shared.controls(self) {
            currentTime = seconds
            Task { await SyncPlayManager.shared.request(.seek(Int64(seconds * 10_000_000))) }
            return
        }
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    // MARK: Watch Together (applied locally, bypassing the group)

    var positionTicks: Int64 {
        let t = player.currentTime().seconds
        return t.isFinite ? Int64(t * 10_000_000) : 0
    }

    func syncPlay() { player.play(); refreshClock() }
    func syncPause() { player.pause(); refreshClock() }

    func syncSeek(ticks: Int64) async {
        let seconds = Double(ticks) / 10_000_000
        currentTime = seconds
        _ = await player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                              toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Waits until the current video can play (up to 45 seconds).
    func waitUntilReady() async {
        for _ in 0..<225 where !itemReady && !stopped {
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    func disableAutoNext() { upNextDismissed = true; upNextCountdown = nil }

    private func refreshClock() {
        let t = player.currentTime().seconds
        if t.isFinite { currentTime = t }
        if isLive {
            duration = 0
        } else if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 {
            duration = d
        } else if let ticks = request.item.runTimeTicks {
            duration = Double(ticks) / 10_000_000
        }
        isPlaying = player.timeControlStatus != .paused
        stillWatching.check(live: isLive && isPlaying)
        if let size = player.currentItem?.presentationSize, size != .zero { videoSize = size }
        checkPicture()
        updateNowPlaying()
        updateUpNext()
        updateAutoSkip()
    }

    /// MP4/MOV files whose video keeps its setup inside the stream (hev1/avc3) show black in Apple's player.
    private static func hasHiddenSetup(_ src: MediaSource, itemId: String, client: JellyfinClient) async -> Bool {
        let containers = (src.container ?? "").lowercased()
        guard ["mp4", "m4v", "mov"].contains(where: { containers.contains($0) }) else { return false }
        let codec = src.mediaStreams?.first(where: { $0.type == "Video" })?.codec?.lowercased() ?? ""
        guard codec == "hevc" || codec == "h264" else { return false }
        let url = client.directPlayURL(itemId: itemId, mediaSourceId: src.id, container: src.container)
        return await MP4Probe.needsServerStream(itemId: itemId, url: url, authorization: client.authorizationHeader)
    }

    /// Sound but no picture after 4 seconds of direct play: switch to the server's repackaged stream.
    private func checkPicture() {
        guard let probe = pictureProbe, let item = player.currentItem, player.timeControlStatus == .playing else { return }
        let now = player.currentTime()
        if probe.hasNewPixelBuffer(forItemTime: now) || probe.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) != nil {
            pictureProbe = nil                       // the picture is fine; stop checking
            item.remove(probe)
            return
        }
        // Counted in clock ticks (every half second while playing), so seeking doesn't skew it.
        pictureWaitTicks += 1
        guard pictureWaitTicks >= 8 else { return }
        let t = now.seconds.isFinite ? now.seconds : 0
        pictureProbe = nil
        item.remove(probe)
        forceServerStream = true
        MP4Probe.remember(request.item.id, needsServerStream: true)   // next time, skip straight to the server's stream
        let ticks = Int64(t * 10_000_000)
        Task { [weak self] in
            guard let self else { return }
            if let old = self.playSessionId, let client = self.client { await client.stopEncoding(playSessionId: old) }
            await self.load(startTicks: ticks)
        }
    }

    // MARK: Lock screen / Control Center

    private func setupRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        // Headphone, lock screen and Control Center buttons count as someone being there.
        remoteTargets = [
            center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stillWatching.userActed(); self?.player.play() }; return .success },
            center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stillWatching.userActed(); self?.player.pause() }; return .success },
            center.togglePlayPauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stillWatching.userActed(); self?.togglePlay() }; return .success },
            center.skipForwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stillWatching.userActed(); self?.skip(by: 10) }; return .success },
            center.skipBackwardCommand.addTarget { [weak self] _ in Task { @MainActor in self?.stillWatching.userActed(); self?.skip(by: -10) }; return .success },
            center.changePlaybackPositionCommand.addTarget { [weak self] event in
                if let e = event as? MPChangePlaybackPositionCommandEvent {
                    let pos = e.positionTime
                    Task { @MainActor in self?.stillWatching.userActed(); self?.seek(to: pos) }
                }
                return .success
            },
        ]
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.preferredIntervals = [10]
    }

    private func updateNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: isLive ? (liveProgramTitle ?? request.item.displayTitle)
                : (request.item.episodeLabel ?? request.item.displayTitle),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if request.item.type == "Episode" { info[MPMediaItemPropertyArtist] = request.item.seriesName }
        if isLive {
            info[MPMediaItemPropertyArtist] = request.item.name
            info[MPNowPlayingInfoPropertyIsLiveStream] = true
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func clearRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        for cmd in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.skipForwardCommand,
                    center.skipBackwardCommand, center.changePlaybackPositionCommand] as [MPRemoteCommand] {
            cmd.removeTarget(nil)
        }
        remoteTargets = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// AirPlay screens (especially cars) can't decode 4K HEVC, Dolby Vision or surround formats and end up
    /// playing sound only. When video moves to one, switch to a 1080p H.264 stream; switch back when it returns.
    private func externalPlaybackChanged(_ active: Bool) async {
        guard client != nil, active != airPlayMode else { return }
        if !active {
            // Ignore a momentary blip while the receiver swaps streams.
            try? await Task.sleep(for: .seconds(1.5))
            guard !player.isExternalPlaybackActive, airPlayMode else { return }
        }
        airPlayMode = active
        let seconds = player.currentTime().seconds
        let ticks = seconds.isFinite ? Int64(seconds * 10_000_000) : request.startTicks
        if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
        if let live = liveStreamId, let client { await client.closeLiveStream(live); liveStreamId = nil }
        await load(startTicks: isLive ? 0 : ticks)
    }

    /// Picture in Picture shows only the video, not what Huefin draws on top of it, so subtitles vanished there.
    /// While floating, show subtitles that travel with the video instead: the file's own copy in the same language
    /// if it has one (instant), otherwise the server's stream with the subtitle inside (one quick reload). Back in
    /// the full-screen player, Huefin draws them again.
    func pictureInPictureChanged(_ active: Bool) async {
        if active {
            guard subtitlesDrawnByApp, !pipSubtitles, !pipUsesFileSubtitle, client != nil,
                  let item = player.currentItem else { return }
            let lang = stream(subtitleIndex, in: source)?.language ?? ""
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
               let option = group.options.first(where: { o in
                   !o.hasMediaCharacteristic(.containsOnlyForcedSubtitles) && Languages.matches(o.extendedLanguageTag ?? o.locale?.identifier, lang)
               }) {
                item.select(option, in: group)
                pipUsesFileSubtitle = true
                diary.note("Picture in Picture: showing the file's own subtitle")
                return
            }
            pipSubtitles = true
            diary.note("Picture in Picture: switching to the server's stream with the subtitle inside")
            let wasPlaying = player.rate > 0
            let seconds = player.currentTime().seconds
            let ticks = seconds.isFinite ? Int64(seconds * 10_000_000) : request.startTicks
            if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
            await load(startTicks: ticks)
            if wasPlaying, player.rate == 0 { player.play() }
        } else {
            if pipUsesFileSubtitle {
                pipUsesFileSubtitle = false
                // Huefin's own copy is still loaded: hide the file's copy and draw ours again.
                if let item = player.currentItem, let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                    item.select(nil, in: group)
                }
                updateDrawnSubtitle()
                return
            }
            guard pipSubtitles else { return }
            pipSubtitles = false
            // Keep the stream that's playing (no reload on the way back); Huefin's own copy takes over once loaded.
            if let item = player.currentItem { await applySubtitleSelection(item) }
        }
    }

    /// A track picked by hand is remembered for the rest of the show.
    private func rememberForShow(audio: Int?, subtitle: Int) {
        guard let src = source ?? request.item.mediaSources?.first else { return }
        let seriesId = request.item.seriesId ?? request.item.id   // a show (every episode) or this movie
        var a: ShowTrackChoice.Pick?, s: ShowTrackChoice.Pick?
        if audio != audioIndex {
            let idx = audio ?? src.defaultAudioStreamIndex
            if let st = src.audioStreams.first(where: { $0.index == idx }) { a = ShowTrackChoice.pick(of: st) }
        }
        if subtitle != subtitleIndex {
            if subtitle < 0 { s = .init(off: true) }
            else if let st = src.subtitleStreams.first(where: { $0.index == subtitle }) { s = ShowTrackChoice.pick(of: st) }
        }
        ShowTrackChoice.remember(seriesId: seriesId, audio: a, subtitle: s)
    }

    /// Switch audio and/or subtitle track. Reloads the stream at the current position.
    func selectTracks(audio: Int?, subtitle: Int) async {
        guard audio != audioIndex || subtitle != subtitleIndex else { return }
        rememberForShow(audio: audio, subtitle: subtitle)
        // Only switching between text subtitles (or off) that Huefin draws: instant, no reload.
        let before = serverSubtitle(in: source)
        let oldSub = subtitleIndex
        subtitleIndex = subtitle
        if audio == audioIndex && before == serverSubtitle(in: source) && drawsSubtitles && oldSub != subtitle {
            if let item = player.currentItem { await applySubtitleSelection(item) } else { await refreshAppSubtitles() }
            return
        }
        audioIndex = audio
        let seconds = player.currentTime().seconds
        let ticks = seconds.isFinite ? Int64(seconds * 10_000_000) : request.startTicks
        if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
        if let live = liveStreamId, let client { await client.closeLiveStream(live); liveStreamId = nil }
        await load(startTicks: isLive ? 0 : ticks)
    }

    /// The player's Quality menu: restart this video at the same moment with the new limit (a new PlaybackInfo, so
    /// the server sends a lighter stream, or the original again). Kept for the next episodes; Settings stay as they are.
    func setQuality(_ pick: Int?) async {
        let before = maxBitrate
        qualityPick = pick
        guard maxBitrate != before, !stopped, !isOffline, client != nil else { return }
        diary.note("quality picked in the player: \(PlayerQuality.label(pick: pick, settings: settingsBitrate))")
        let seconds = player.currentTime().seconds
        let ticks = seconds.isFinite ? Int64(seconds * 10_000_000) : request.startTicks
        if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
        if let live = liveStreamId, let client { await client.closeLiveStream(live); liveStreamId = nil }
        await load(startTicks: isLive ? 0 : ticks)
    }

    /// After the server downloads a subtitle, wait for it to appear on the item, then switch to it.
    func useDownloadedSubtitle(knownIndexes: Set<Int>, language: String) async -> Bool {
        guard let client else { return false }
        for delay in [1.5, 2.0, 3.0, 4.0, 5.0] {
            try? await Task.sleep(for: .seconds(delay))
            guard !stopped,
                  let info = try? await client.playbackInfo(itemId: request.item.id, maxBitrate: maxBitrate,
                                                            enableDirectPlay: false),
                  let src = info.mediaSources.first else { continue }
            if let sid = info.playSessionId { await client.stopEncoding(playSessionId: sid) }
            let fresh = src.subtitleStreams.filter { s in s.index.map { !knownIndexes.contains($0) } ?? false }
            let pick = fresh.first { $0.isExternal == true && Languages.matches($0.language, language) }
                ?? fresh.first { $0.isExternal == true } ?? fresh.first
            if let index = pick?.index {
                source = src
                await selectTracks(audio: audioIndex, subtitle: index)
                return true
            }
        }
        return false
    }

    private func load(startTicks: Int64) async {
        loadGeneration += 1
        let generation = loadGeneration
        isLoading = true
        errorMessage = nil
        itemReady = false
        pendingSeekTicks = startTicks
        askedForHDR = false
        do {
            let asset: AVURLAsset
            if let local = request.localDownload, let url = local.localURL, !(airPlayMode && client != nil) {
                asset = AVURLAsset(url: url)
                mediaSourceId = local.mediaSourceId
                if let src = local.item.mediaSources?.first {
                    source = src
                    diagnostics = StreamDiagnostics.from(source: src, usingHLS: false, audioIndex: nil, subtitleIndex: -1)
                }
                diagnostics.playMethod = "Offline · \(local.kind.label)"
                diagnostics.connection = "Offline (on this device)"
            } else {
                guard let client else { throw JellyfinError.noMediaSource }
                // A non-default track needs the server's stream, which carries exactly the chosen tracks.
                // The video is still copied, so Dolby Vision/HDR is kept.
                // Text subtitles are drawn by Huefin, so only picture subtitles need the server's stream.
                // Default languages: when the video's tracks are already known, choose before asking the server, so it's
                // asked once (asking, then asking again with the chosen tracks, made starting slower).
                if !appliedPreferences,
                   let known = request.item.mediaSources?.first(where: { $0.id == request.mediaSourceId }) ?? request.item.mediaSources?.first,
                   !known.audioStreams.isEmpty {
                    appliedPreferences = true
                    let choice = chooseTracks(for: known)
                    audioIndex = choice.audio
                    subtitleIndex = choice.subtitle
                    if source == nil { source = known }
                }
                let serverSub = serverSubtitle(in: source ?? request.item.mediaSources?.first)
                let customTracks = serverSub >= 0 || audioIndex != nil || forceServerStream
                // In a task of its own: closing the player cancels this one, and the answer (with the id needed to
                // close the channel again, below) would be lost while the server still opened the channel.
                let info = try await Task {
                    try await client.playbackInfo(itemId: self.request.item.id, maxBitrate: self.maxBitrate,
                                                  startTicks: startTicks, audioStreamIndex: self.audioIndex,
                                                  subtitleStreamIndex: serverSub,
                                                  enableDirectPlay: !customTracks,
                                                  forAirPlay: self.airPlayMode,
                                                  mediaSourceId: self.request.mediaSourceId)
                }.value
                guard generation == loadGeneration, !stopped else {
                    // Another channel was picked, or the player closed, while the server was still tuning this one:
                    // let that tuning go, or the server keeps the channel open for hours.
                    if isLive, let live = info.mediaSources.first?.liveStreamId { await client.closeLiveStream(live) }
                    if let ps = info.playSessionId { await client.stopEncoding(playSessionId: ps) }
                    return
                }
                guard let src = info.mediaSources.first(where: { $0.id == request.mediaSourceId }) ?? info.mediaSources.first
                else { throw JellyfinError.noMediaSource }

                // First load: apply the user's default languages, then ask again with those tracks.
                if !appliedPreferences {
                    appliedPreferences = true
                    let choice = chooseTracks(for: src)
                    if choice.audio != audioIndex || choice.subtitle != subtitleIndex {
                        source = src
                        let before = serverSub, audioBefore = audioIndex
                        audioIndex = choice.audio
                        subtitleIndex = choice.subtitle
                        // A text subtitle alone doesn't change what the server sends: carry on without asking again.
                        if choice.audio != audioBefore || serverSubtitle(in: src) != before {
                            await load(startTicks: startTicks)
                            return
                        }
                    }
                }

                source = src
                mediaSourceId = src.id
                playSessionId = info.playSessionId
                liveStreamId = src.liveStreamId

                let url: URL
                if isLive {
                    // Live TV: always HLS (iOS can't play the raw MPEG-TS stream the server offers).
                    if let t = src.transcodingUrl, t.lowercased().contains(".m3u8"),
                       let u = client.absoluteURL(serverRelative: t) {
                        url = JellyfinClient.tuningLiveURL(u)
                    } else {
                        url = client.liveHLSURL(channelId: request.item.id, mediaSourceId: src.id,
                                                liveStreamId: src.liveStreamId, playSessionId: info.playSessionId,
                                                maxBitrate: maxBitrate, audioIndex: audioIndex)
                    }
                    reportedMethod = "Transcode"
                    diagnostics = StreamDiagnostics.from(source: src, usingHLS: true,
                                                         audioIndex: audioIndex, subtitleIndex: subtitleIndex)
                    diagnostics.playMethod = "Live stream (HLS)"
                } else if src.supportsDirectPlay == true && !customTracks && !airPlayMode,
                          !(await Self.hasHiddenSetup(src, itemId: request.item.id, client: client)) {
                    url = client.directPlayURL(itemId: request.item.id, mediaSourceId: src.id, container: src.container)
                    reportedMethod = "DirectPlay"
                    diagnostics = StreamDiagnostics.from(source: src, usingHLS: false,
                                                         audioIndex: audioIndex, subtitleIndex: subtitleIndex)
                } else if src.supportsDirectPlay == true && !customTracks && !airPlayMode && !forceServerStream {
                    // The file hides its video setup (hev1/avc3): ask again for the server's repackaged stream.
                    forceServerStream = true
                    await load(startTicks: startTicks)
                    return
                } else if let t = src.transcodingUrl,
                          let u = client.absoluteURL(serverRelative: t, allowSubtitleBurnIn: serverSub >= 0) {
                    if !airPlayMode, !hdrStreamFailed, serverSub < 0, let hdr = DeviceCapabilities.askingForHDR(u, source: src) {
                        url = hlsSubtitlesFailed ? JellyfinClient.withoutHLSSubtitleList(hdr) : hdr
                        askedForHDR = true
                    } else if hlsSubtitlesFailed {
                        url = JellyfinClient.withoutHLSSubtitleList(u)
                    } else {
                        url = u
                    }
                    reportedMethod = "Transcode"
                    diagnostics = StreamDiagnostics.from(source: src, usingHLS: true,
                                                         audioIndex: audioIndex, subtitleIndex: subtitleIndex)
                } else {
                    throw JellyfinError.noMediaSource
                }
                if airPlayMode { diagnostics.playMethod = "AirPlay (1080p H.264 for the receiver)" }
                diagnostics.connection = client.baseURL.host ?? client.baseURL.absoluteString
                diary.note("\(diagnostics.playMethod) · \(url.absoluteString.prefix(400))")
                asset = AVURLAsset(url: url, options: [
                    "AVURLAssetHTTPHeaderFieldsKey": ["Authorization": client.authorizationHeader],
                ])
            }

            let item = AVPlayerItem(asset: asset)
            pictureProbe = nil
            pictureWaitTicks = 0
            if reportedMethod == "DirectPlay" && !isLive && request.item.mediaType != "Audio" {
                let probe = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
                item.add(probe)
                pictureProbe = probe
            }
            if isLive {
                // Sit a few seconds behind the live edge and stay there, so a slow segment doesn't freeze the picture.
                item.automaticallyPreservesTimeOffsetFromLive = true
                item.configuredTimeOffsetFromLive = CMTime(seconds: Double(JellyfinClient.liveSegmentLength * 3),
                                                           preferredTimescale: 1)
                item.canUseNetworkResourcesForLiveStreamingWhilePaused = true
            }
            observe(item, generation: generation)
            player.replaceCurrentItem(with: item)
        } catch {
            guard generation == loadGeneration else { return }
            // A request cut short by a reconnect or by closing the player isn't a real failure.
            if error is CancellationError || (error as? URLError)?.code == .cancelled || (error as NSError).code == NSURLErrorCancelled { return }
            diary.note("load error: \(error)")
            if isLive, !reconnecting, await reconnectLive(reason: "Reconnecting to the channel…") { return }
            errorMessage = error.localizedDescription
            diary.failed(error.localizedDescription)
            isLoading = false
        }
    }

    private func observe(_ item: AVPlayerItem, generation: Int) {
        liveChannelGone = false
        statusCancellable = item.publisher(for: \.status)
            .sink { [weak self] status in
                Task { @MainActor [weak self] in
                    guard let self, generation == self.loadGeneration else { return }
                    await self.handle(status: status, item: item)
                }
            }
        // Each problem Apple's player runs into while loading (HTTP errors, bad playlists) goes in the diary.
        errorLogCancellable = NotificationCenter.default.publisher(for: AVPlayerItem.newErrorLogEntryNotification, object: item)
            .sink { [weak self, weak item] _ in
                Task { @MainActor [weak self, weak item] in
                    guard let self, let item, let ev = item.errorLog()?.events.last else { return }
                    // The server lets go of a channel the moment this device's connection to it drops (a locked phone,
                    // Wi-Fi to cellular). Apple's player often just freezes on the 404 instead of failing, so the
                    // watchdog reopens the channel: right away while playing, or on Play if it's paused.
                    // (-12938 is Apple's own code for "HTTP 404".)
                    if self.isLive, item === self.player.currentItem, ev.uri?.contains("live.m3u8") == true,
                       ev.errorStatusCode == 404 || ev.errorStatusCode == -12938 {
                        self.liveChannelGone = true
                    }
                    guard self.errorLogNotes < 12 else { return }
                    self.errorLogNotes += 1
                    self.diary.note("player error log: \(ev.errorStatusCode) \(ev.errorDomain) \(ev.errorComment ?? "") \(ev.uri.map { String($0.prefix(200)) } ?? "")")
                }
            }
    }

    private func handle(status: AVPlayerItem.Status, item: AVPlayerItem) async {
        switch status {
        case .readyToPlay:
            guard !itemReady else { return }
            itemReady = true
            diary.playing()
            isLoading = false
            liveStatus = nil
            errorMessage = nil
            if pendingSeekTicks > 0 && !isLive {
                let t = CMTime(seconds: Double(pendingSeekTicks) / 10_000_000, preferredTimescale: 600)
                player.seek(to: t, toleranceBefore: .zero, toleranceAfter: .positiveInfinity) { _ in }
            }
            player.play()
            if !reportedStart {
                reportedStart = true
                Task { await report(.start) }
            }
            Task { await applySubtitleSelection(item) }
            Task { await inspectDecodedFormat(item) }
            if reportedMethod == "Transcode" { Task { await checkServerSession() } }
            if isLive { startLiveWatchdog(item) }
        case .failed:
            if let e = item.error as NSError?, e.code == NSURLErrorCancelled { return }
            let detail = PlaybackDiary.describe(item, player: player)
            if isLive, await reconnectLive(reason: "The channel dropped. Reconnecting…") { diary.stalled(detail); return }
            if !hlsSubtitlesFailed, !stopped, !isLive, detail.contains("EXT-X-MEDIA"), detail.contains("duplicate name") {
                // Two subtitles in the file have the same name, and Apple's player rejects the whole stream for it.
                hlsSubtitlesFailed = true
                diary.note("subtitle list refused (\(detail.prefix(200))); asking with the subtitle drawn into the picture")
                let now = player.currentTime().seconds
                let spot = itemReady && now.isFinite && now > 0 ? Int64(now * 10_000_000) : pendingSeekTicks
                if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
                await load(startTicks: spot)
                return
            }
            if askedForHDR, !hdrStreamFailed, !stopped {
                // The server couldn't make the HDR version after all: carry on from here with the normal one.
                hdrStreamFailed = true
                diary.note("HDR stream failed (\(detail)); asking for the normal one")
                let now = player.currentTime().seconds
                let spot = itemReady && now.isFinite && now > 0 ? Int64(now * 10_000_000) : pendingSeekTicks
                if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
                await load(startTicks: spot)
                return
            }
            errorMessage = item.error?.localizedDescription ?? "Playback failed."
            diary.failed(detail)
            isLoading = false
        default:
            break
        }
    }

    /// The server's stream carries only the chosen subtitle; make sure the player shows (or hides) it.
    private func applySubtitleSelection(_ item: AVPlayerItem) async {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else {
            await refreshAppSubtitles(); return
        }
        if subtitlesDrawnByApp {
            // Until Huefin's copy has downloaded (the first time can take a minute on a huge file), let the player
            // show the file's own subtitle in the same language; then switch to Huefin's, which can be adjusted.
            let lang = stream(subtitleIndex, in: source)?.language
            let interim = appSubs == nil ? group.options.first { o in
                !o.hasMediaCharacteristic(.containsOnlyForcedSubtitles) && Languages.matches(o.extendedLanguageTag ?? o.locale?.identifier, lang ?? "")
            } : nil
            item.select(interim, in: group)
            await refreshAppSubtitles()
            if appSubs != nil, item === player.currentItem { item.select(nil, in: group) }
            return
        }
        await refreshAppSubtitles()
        if subtitleIndex >= 0 {
            let option = group.options.first { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) } ?? group.options.first
            item.select(option, in: group)
        } else {
            item.select(nil, in: group)
        }
    }

    /// Reads the actual track format AVFoundation is decoding (e.g. "dvh1" = Dolby Vision, "hvc1" = HEVC).
    private func inspectDecodedFormat(_ item: AVPlayerItem) async {
        if let track = try? await item.asset.loadTracks(withMediaType: .video).first {
            let formats = (try? await track.load(.formatDescriptions)) ?? []
            let chars = (try? await track.load(.mediaCharacteristics)) ?? []
            let codec = formats.first.map { fourCC(CMFormatDescriptionGetMediaSubType($0)) } ?? "?"
            diagnostics.decodedFormat = "\(codec) · " + (chars.contains(.containsHDRVideo) ? "HDR" : "SDR")
        } else {
            let size = item.presentationSize
            diagnostics.decodedFormat = "HLS stream · \(Int(size.width))×\(Int(size.height))"
        }
    }

    /// Asks the server what it is actually doing (copying vs re-encoding) instead of guessing.
    private func checkServerSession() async {
        guard let client else { return }
        let generation = loadGeneration
        for delay in [3.0, 6.0, 10.0] {
            try? await Task.sleep(for: .seconds(delay))
            guard !stopped, generation == loadGeneration else { return }
            guard let info = try? await client.currentSession()?.transcodingInfo else { continue }
            let videoDirect = info.isVideoDirect == true
            let audioDirect = info.isAudioDirect == true
            let hw = info.hardwareAccelerationType.flatMap { $0.lowercased() == "none" ? nil : $0 }
            diagnostics.serverVideo = videoDirect
                ? "Copied (original, untouched)"
                : "Re-encoded → \((info.videoCodec ?? "?").uppercased())" + (hw.map { " · \($0)" } ?? " · software")
            diagnostics.serverAudio = audioDirect
                ? "Copied (original)"
                : "Converted → \((info.audioCodec ?? "?").uppercased())" + (info.audioChannels.map { " \($0)ch" } ?? "")
            switch (videoDirect, audioDirect) {
            case (true, true): diagnostics.playMethod = "Direct Stream (remux only, full quality)"
            case (true, false): diagnostics.playMethod = "Direct Stream (video untouched, audio converted)"
            default: diagnostics.playMethod = "Transcode (video re-encoded)"
            }
            return
        }
        diagnostics.serverVideo = "Unknown (server didn't report)"
        diagnostics.serverAudio = "Unknown"
        diagnostics.playMethod = "Server stream"
    }

    enum ReportKind { case start, progress, stop }

    private func report(_ kind: ReportKind) async {
        let seconds = player.currentTime().seconds
        let ticks = seconds.isFinite ? Int64(seconds * 10_000_000) : 0
        // Offline: remember the position on the device; it syncs to the server when back online.
        if let local = request.localDownload {
            if kind != .start, ticks > 0 { DownloadManager.shared.recordOfflineProgress(local.itemId, ticks: ticks) }
            return
        }
        guard let client else { return }
        var body: [String: Any] = [
            "ItemId": request.item.id,
            "PositionTicks": ticks,
            "IsPaused": player.rate == 0,
            "PlayMethod": reportedMethod,
            "CanSeek": true,
        ]
        if let mediaSourceId { body["MediaSourceId"] = mediaSourceId }
        if let playSessionId { body["PlaySessionId"] = playSessionId }
        if let liveStreamId { body["LiveStreamId"] = liveStreamId }
        if let audioIndex { body["AudioStreamIndex"] = audioIndex }
        body["SubtitleStreamIndex"] = subtitleIndex
        let path: String
        switch kind {
        case .start: path = "Sessions/Playing"
        case .progress: path = "Sessions/Playing/Progress"
        case .stop: path = "Sessions/Playing/Stopped"
        }
        await client.reportPlayback(path, body: body)
    }

    // MARK: Live TV resilience

    /// Watches a live channel: shows "Buffering" during a stall, and if the stream is stuck or ends
    /// (the channel source restarted, the server dropped it), quietly reopens it at the live edge.
    private func startLiveWatchdog(_ item: AVPlayerItem) {
        liveWatchdog?.cancel()
        if let liveEndObserver { NotificationCenter.default.removeObserver(liveEndObserver) }
        liveEndObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in _ = await self?.reconnectLive(reason: "Reconnecting to the channel…") }
        }
        liveWatchdog = Task { @MainActor [weak self] in
            var stalledFor = 0
            var lastTime = -1.0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled, !self.stopped else { return }
                if self.liveChannelGone, self.player.timeControlStatus != .paused {
                    self.liveChannelGone = false
                    self.reopenFromWatchdog("live channel closed on the server (playlist 404)")
                    return
                }
                let waiting = self.player.timeControlStatus == .waitingToPlayAtSpecifiedRate
                let t = self.player.currentTime().seconds
                // Playing but the clock isn't moving counts as stuck too.
                let frozen = self.player.timeControlStatus == .playing && t.isFinite && abs(t - lastTime) < 0.01
                lastTime = t
                if waiting || frozen {
                    stalledFor += 1
                    if stalledFor >= 2 { self.liveStatus = "Buffering…" }
                    if stalledFor >= 12 {
                        stalledFor = 0
                        self.reopenFromWatchdog("live stream stuck")
                        return
                    }
                } else {
                    stalledFor = 0
                    if self.liveStatus != nil { self.liveStatus = nil }
                }
            }
        }
    }

    /// Reconnecting cancels the watchdog, and a cancelled task can't ask the server for anything (every request fails
    /// as "cancelled", leaving the picture frozen), so the reopening runs in a task of its own.
    private func reopenFromWatchdog(_ why: String) {
        diary.stalled(why)
        Task { @MainActor [weak self] in _ = await self?.reconnectLive(reason: "Reconnecting to the channel…") }
    }

    /// Reopens the live stream. Gives up (returns false) after a few tries in a short time.
    private func reconnectLive(reason: String) async -> Bool {
        guard isLive, !stopped, client != nil else { return false }
        // The stall watchdog and the end-of-stream notice can both fire; only reconnect once at a time.
        guard !reconnecting else { return true }
        reconnecting = true
        defer { reconnecting = false }
        let now = Date()
        liveReconnects = liveReconnects.filter { now.timeIntervalSince($0) < 120 } + [now]
        guard liveReconnects.count <= 4 else {
            liveStatus = nil
            return false
        }
        liveStatus = reason
        liveWatchdog?.cancel()
        if let old = playSessionId, let client { await client.stopEncoding(playSessionId: old) }
        if let live = liveStreamId, let client { await client.closeLiveStream(live); liveStreamId = nil }
        await load(startTicks: 0)
        return true
    }

    func stop() async {
        guard !stopped else { return }
        stopped = true
        // Closed before the picture ever started: say what Apple's player knew at that moment.
        if !diary.hasPlayed { diary.note("closing before the picture started · " + PlaybackDiary.describe(player.currentItem, player: player)) }
        diary.end(client: client)
        if PlayerModel.active === self { PlayerModel.active = nil }
        sleepTask?.cancel()
        stillWatching.cancel()
        SyncPlayManager.shared.unbind(self)
        liveWatchdog?.cancel()
        if let vodEndObserver { NotificationCenter.default.removeObserver(vodEndObserver) }
        if let liveEndObserver { NotificationCenter.default.removeObserver(liveEndObserver) }
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        if let uiTimeObserver { player.removeTimeObserver(uiTimeObserver) }
        uiTimeObserver = nil
        if let subtitleObserver { player.removeTimeObserver(subtitleObserver) }
        subtitleObserver = nil
        appSubs = nil; drawnSubtitle = nil
        clearRemoteCommands()
        statusCancellable = nil
        errorLogCancellable = nil
        player.pause()
        if reportedStart { await report(.stop) }
        player.replaceCurrentItem(with: nil)
        if let playSessionId, let client { await client.stopEncoding(playSessionId: playSessionId) }
        if let liveStreamId, let client { await client.closeLiveStream(liveStreamId) }
        if item.type == "Episode" { await DownloadManager.shared.runSmartDownloads(force: true) }
    }
}
