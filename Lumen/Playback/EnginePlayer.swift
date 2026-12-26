import SwiftUI
import AVFoundation
import AVKit
import Combine
#if canImport(Libmpv)

/// The Huefin Engine: plays MKV, AVI, DTS, TrueHD, PGS subtitles and other files that Apple's player can't,
/// straight from the original file, with HDR and Dolby Vision shown as intended.
///
/// It has two cores (see EngineCore): the native one (Apple's decoder and display: real Dolby Vision, Atmos,
/// Picture in Picture) for the files it can show as intended, and mpv for everything else. If the native core
/// can't show a file after all, mpv carries on from the same moment.
@MainActor @Observable
final class EnginePlayerModel {
    @ObservationIgnored private(set) var player: EngineCore
    /// Changes whenever the core (and so the video view) is swapped.
    private(set) var coreGeneration = 0
    @ObservationIgnored var onCoreChange: (() -> Void)?
    /// Subtitles drawn by the app (native core).
    private(set) var subtitle: EngineSubtitle?
    var usesNativeCore: Bool { player.engineName == "native" }
    private(set) var item: BaseItem
    /// Apple's own player keeps the screen saver (Apple TV) and auto-lock (iPhone/iPad) away while a video plays,
    /// but the engine draws the picture itself, so the system can't tell anything is playing. It says so here.
    private(set) var isPlaying = false {
        didSet { if isPlaying != oldValue, !stopped { UIApplication.shared.isIdleTimerDisabled = isPlaying } }
    }
    private(set) var isLoading = true
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var errorMessage: String? {
        didSet { if let e = errorMessage { diary.failed(e) } }
    }
    /// Sent to the person's own server only when playback goes wrong (see PlaybackDiary).
    @ObservationIgnored private let diary: PlaybackDiary
    struct Track: Hashable { let index: Int32; let name: String }
    private(set) var audioTracks: [Track] = []
    private(set) var subtitleTracks: [Track] = []
    private(set) var audioTrack: Int32 = -1
    private(set) var subtitleTrack: Int32 = -1
    private(set) var speed: Float = 1
    /// 100 = normal, up to 200 = boosted.
    private(set) var volume: Int32 = 100
    private(set) var segments: [MediaSegment] = []
    /// "Are you still watching?" after 3 episodes in a row start by themselves with no input.
    let stillWatching = StillWatching()
    /// Pause after some minutes, or at the end of this episode instead of playing the next.
    let sleepTimer = SleepTimer()
    /// Up Next: the following episode and the seconds left before it starts by itself.
    private(set) var nextEpisode: BaseItem?
    /// Story and cast (paused screen), the previous episode and the season's episodes.
    let extras = EpisodeExtras()
    private(set) var upNextCountdown: Int?
    @ObservationIgnored private var upNextShownAt: Date?
    @ObservationIgnored private var upNextDismissed = false
    @ObservationIgnored private var switching = false
    /// How the picture is being drawn ("Dolby Vision P5 → HDR (PQ) · hardware decode").
    private(set) var pictureInfo = ""
    @ObservationIgnored private var started = false
    @ObservationIgnored private var ended = false

    @ObservationIgnored private var request: PlaybackRequest
    @ObservationIgnored private let client: JellyfinClient?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var lastReport = Date.distantPast
    @ObservationIgnored private var startedReport = false
    @ObservationIgnored private var stopped = false
    @ObservationIgnored private var tracksLoaded = false

    /// The engine video on screen now (for the phone remote and parents' controls).
    static weak var active: EnginePlayerModel?
    /// Closes the player screen (the remote's Stop).
    @ObservationIgnored var closeScreen: (() -> Void)?

    // MARK: Quality (the player's Quality menu)
    /// The quality limit from Settings when the player opened.
    @ObservationIgnored let settingsBitrate: Int
    /// Picked in the player's Quality menu for this session (nil = Settings). Settings itself is left alone.
    private(set) var qualityPick: Int?
    /// The playing file's own bitrate, when the server says.
    @ObservationIgnored private(set) var sourceBitrate: Int?
    /// The engine always plays the original file. A limit below the file's own bitrate needs the server's lighter
    /// stream, which Apple's player plays (the same as away from home): the screen hands over with this pick.
    @ObservationIgnored var handToServer: ((Int?) -> Void)?
    var isOffline: Bool { request.localDownload != nil }
    /// The version of the title being played (4K, 1080p, ...), if one was picked.
    var playingSourceId: String? { request.mediaSourceId }

    /// True when this limit is below the file's own bitrate (or the file's bitrate isn't known and a limit was set).
    func needsServerStream(_ bitrate: Int) -> Bool {
        guard !isOffline, bitrate < PlayerQuality.maximum else { return false }
        guard let b = sourceBitrate, b > 0 else { return true }
        return bitrate < b
    }

    /// A Quality picked in the player: the original file keeps playing when it fits; otherwise the server's lighter
    /// stream takes over (in Apple's player), from this moment.
    func chooseQuality(_ pick: Int?) {
        qualityPick = pick
        diary.note("quality picked in the player: \(PlayerQuality.label(pick: pick, settings: settingsBitrate))")
        if !stopped, needsServerStream(pick ?? settingsBitrate) { handToServer?(pick) }
    }

    init(request: PlaybackRequest, client: JellyfinClient?, settingsBitrate: Int = PlayerQuality.maximum) {
        self.request = request
        self.item = request.item
        self.client = client
        self.settingsBitrate = settingsBitrate
        self.qualityPick = request.qualityPick
        self.diary = PlaybackDiary(player: "Huefin Engine", title: request.item.name ?? "")
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        player = EnginePrefs.nativeEnabled && request.localDownload == nil ? NativeCore() : MPVCore()
        #else
        player = MPVCore()
        #endif
    }

    /// Hooks the model up to whichever core is playing.
    private func wire() {
        #if canImport(Libmpv)
        (player as? MPVCore)?.view.onShapeChange = { [weak self] in self?.refitMPV() }
        #endif
        player.onPlaybackRestart = { [weak self] in
            guard let self else { return }
            self.isLoading = false
            self.diary.playing()
            self.pictureInfo = self.player.pictureDescription
            if !self.startedReport { self.startedReport = true; Task { await self.report("Sessions/Playing") } }
        }
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        (player as? NativeCore)?.onNote = { [weak self] note in self?.diary.note(note) }
        #if os(iOS)
        (player as? NativeCore)?.onReportWanted = { [weak self] in self?.diary.sendNow(client: self?.client, extra: "automatic report: Picture in Picture check") }
        (player as? NativeCore)?.watchBackground()
        #endif
        #endif
        player.onEnd = { [weak self] reason in
            guard let self, !self.stopped else { return }
            switch reason {
            case .finished: Task { await self.finished() }
            case .failed(let why):
                self.isLoading = false
                // Mid-movie (e.g. the server went away for good): say what happened, not "couldn't open".
                self.errorMessage = self.startedReport ? "\(why) Your place is saved; try again in a moment."
                                                       : "The Huefin Engine couldn't open this file (\(why))."
            case .fallback(let at):
                self.diary.note("native core handed over to mpv at \(Int(at)) s")
                self.switchToMPV(resumeAt: at)
            }
        }
    }

    /// Swaps in the mpv core (Level 3).
    private func useMPVCore() {
        guard player.engineName != "mpv" else { return }
        player.destroy()
        player = MPVCore()
        wire()
        subtitle = nil
        tracksLoaded = false
        coreGeneration += 1
        onCoreChange?()
    }

    /// Hands playback to mpv from the given moment (the native core couldn't show the file as intended).
    private func switchToMPV(resumeAt: Double) {
        guard player.engineName != "mpv", let url = currentURL else { return }
        useMPVCore()
        let m = player
        guard m.isReady else { errorMessage = "The Huefin Engine couldn't start on this device."; isLoading = false; return }
        isLoading = true
        m.load(url, start: resumeAt)
        if speed != 1 { m.speed = Double(speed) }
        for (u, title, lang) in externalSubs { m.addSubtitle(u, title: title, lang: lang) }
    }
    /// The phone or iPad turned while mpv was playing: move the picture onto a fresh surface at the new shape (the
    /// sound, the stream and the position carry on). While a video is still starting, and whenever a moment later
    /// there's no picture or it's still the wrong shape, it falls back to restarting the whole player.
    @ObservationIgnored private var refitCheck: Task<Void, Never>?
    private func refitMPV() {
        guard let m = player as? MPVCore, !stopped else { return }
        guard !isLoading, startedReport else { rebuildMPV(); return }
        guard m.hasVideo else { return }   // nothing to show (or the picture is off in the background)
        diary.note(String(format: "screen turned: picture refitted at %.0f s", currentTime))
        m.refitPicture()
        coreGeneration += 1   // shows the new surface in place of the old
        refitCheck?.cancel()
        refitCheck = Task { [weak self, weak m] in
            try? await Task.sleep(for: .milliseconds(2000))
            guard !Task.isCancelled, let self, let m, self.player === m, !self.stopped else { return }
            guard !m.pictureFitsView else { return }
            self.diary.note("screen turned: picture didn't refit, restarting the backup player")
            self.rebuildMPV()
        }
    }
    /// Fallback: start a fresh mpv at the new shape, from the same moment
    /// (mpv keeps the picture size it set up with, which left a portrait picture in a corner of a landscape screen).
    private func rebuildMPV() {
        guard player.engineName == "mpv", !stopped, let url = currentURL else { return }
        let at = currentTime, paused = player.isPaused
        diary.note(String(format: "screen turned: backup player restarted at the new size at %.0f s", at))
        player.destroy()
        player = MPVCore()
        wire()
        subtitle = nil
        tracksLoaded = false
        coreGeneration += 1
        onCoreChange?()
        let m = player
        guard m.isReady else { errorMessage = "The Huefin Engine couldn't start on this device."; isLoading = false; return }
        isLoading = true
        m.load(url, start: at)
        if speed != 1 { m.speed = Double(speed) }
        for (u, title, lang) in externalSubs { m.addSubtitle(u, title: title, lang: lang) }
        if paused { m.pause() }
    }
    @ObservationIgnored private var currentURL: URL?
    @ObservationIgnored private var externalSubs: [(URL, String, String?)] = []

    func start() async {
        AudioPlayer.shared.stop()
        try? AVAudioSession.sharedInstance().setActive(true)
        stillWatching.onNote = { [weak self] in self?.diary.note($0) }
        sleepTimer.onFire = { [weak self] in
            guard let self, !self.stopped else { return }
            self.diary.note("sleep timer: paused")
            self.player.pause()
            self.isPlaying = false
        }
        // Nobody answered: close the player the normal way (it reports the stop to the server).
        stillWatching.onTimeout = { [weak self] in
            guard let self, !self.stopped else { return }
            if let close = self.closeScreen { close() } else { Task { await self.stop() } }
        }
        poll = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self else { return }
                // Subtitles the app draws need a quick clock; everything else is fine twice a second.
                if !self.stopped { let sub = self.player.overlaySubtitle; if sub != self.subtitle { self.subtitle = sub } }
                n += 1
                if n % 5 == 0 { self.tick() }
                if n % 300 == 0 { self.checkFrames() }   // every 30 s
            }
        }
        guard player.isReady else { errorMessage = "The Huefin Engine couldn't start on this device."; isLoading = false; return }
        wire()
        await load()
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        tracksLoaded = false
        let url: URL
        if let local = request.localDownload?.localURL {
            url = local
            sourceBitrate = nil
        } else if let client {
            // The full item says what's inside the file, which decides the core.
            // Usually already known from the page you pressed Play on; only ask the server when it isn't.
            let full = item.mediaSources?.isEmpty == false ? item : ((try? await client.item(item.id)) ?? item)
            let src = full.mediaSources?.first(where: { $0.id == request.mediaSourceId }) ?? full.mediaSources?.first
            url = Self.sourceURL(for: full, mediaSourceId: request.mediaSourceId, client: client)
            sourceBitrate = src?.bitrate
            #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
            if usesNativeCore && !NativeCore.canPlay(src) { useMPVCore() }
            #endif
        } else {
            errorMessage = "Not connected to your server."
            return
        }
        currentURL = url
        externalSubs = []
        namesReady = false; memoryAudioDone = false; memorySubDone = false
        serverAudioStreams = []; serverSubStreams = []
        thumbs = nil
        if request.localDownload == nil, let client {
            let itemId = item.id, sourceId = request.mediaSourceId
            Task { [weak self] in
                let t = await TrickplayThumbs.load(client: client, itemId: itemId, mediaSourceId: sourceId)
                if self?.item.id == itemId { self?.thumbs = t }
            }
        }
        diary.note("\(player.engineName) · \(url.absoluteString.prefix(400))")
        player.load(url, start: Double(request.startTicks) / 10_000_000)
        restoreSubtitleDelay()
        if speed != 1 { player.speed = Double(speed) }
        // Intro markers and outside subtitle files load alongside the video, never holding it up.
        if let client {
            Task { [weak self] in
                guard let self else { return }
                await self.addExternalSubtitles(client)
                self.segments = await client.mediaSegments(itemId: self.item.id)
                if self.item.type == "Episode" { self.nextEpisode = await client.episodeAfter(self.item) }
                await self.extras.load(self.item, client: client, withChapters: true)
            }
        }
        // A Quality picked earlier in this session that this file (the next episode, say) is too big for.
        if let pick = qualityPick, needsServerStream(pick) { handToServer?(pick) }
    }

    /// Subtitles stored as separate files on the server (.srt, .ass) next to the video.
    private func addExternalSubtitles(_ client: JellyfinClient) async {
        defer { namesReady = true; if tracksLoaded { loadTracks() } }
        guard request.localDownload == nil, let full = try? await client.item(item.id),
              let src = full.mediaSources?.first(where: { $0.id == request.mediaSourceId }) ?? full.mediaSources?.first
        else { return }
        serverAudioStreams = src.audioStreams.filter { $0.isExternal != true }
        serverSubStreams = src.subtitleStreams.filter { $0.isExternal != true } + src.subtitleStreams.filter { $0.isExternal == true }
        // The server's names ("English - AC3 - 5.1"), in the same order the engine lists the tracks.
        serverAudioNames = src.audioStreams.filter { $0.isExternal != true }.map { $0.displayTitle ?? $0.language ?? "Audio" }
        serverSubNames = (src.subtitleStreams.filter { $0.isExternal != true } + src.subtitleStreams.filter { $0.isExternal == true })
            .map { $0.displayTitle ?? $0.title ?? $0.language ?? "Subtitles" }
        if tracksLoaded { loadTracks() }
        for s in src.subtitleStreams where s.isExternal == true {
            guard let idx = s.index else { continue }
            let codec = (s.codec ?? "srt").lowercased()
            let ext = ["ass", "ssa", "vtt", "srt"].contains(codec) ? codec : "srt"
            let u = client.url("Videos/\(item.id)/\(src.id)/Subtitles/\(idx)/0/Stream.\(ext)",
                               query: ["ApiKey": client.accessToken])
            let title = s.displayTitle ?? s.title ?? s.language ?? "Subtitles"
            externalSubs.append((u, title, s.language))
            player.addSubtitle(u, title: title, lang: s.language)
        }
    }

    @ObservationIgnored private var lastTickTime: Double = -1
    @ObservationIgnored private var serverAudioNames: [String] = []
    @ObservationIgnored private var serverSubNames: [String] = []

    /// The address of the original file the engine plays (the same one Instant Play opens ahead of time).
    static func sourceURL(for item: BaseItem, mediaSourceId: String?, client: JellyfinClient) -> URL {
        let src = item.mediaSources?.first(where: { $0.id == mediaSourceId }) ?? item.mediaSources?.first
        let sourceId = mediaSourceId ?? src?.id ?? item.id
        return client.directPlayURL(itemId: item.id, mediaSourceId: sourceId, container: src?.container)
    }

    /// Scrubbing preview pictures (when the server has made them for this file).
    private(set) var thumbs: TrickplayThumbs?

    /// Instant Play for the next episode: open it in the background during the last minute and a half.
    @ObservationIgnored private var nextWarmed = false
    private func warmNextEpisode() {
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        guard !nextWarmed, usesNativeCore, duration > 120, duration - currentTime < 90, currentTime > 30,
              item.type == "Episode", request.localDownload == nil, let client else { return }
        nextWarmed = true
        Task {
            guard let next = await client.episodeAfter(item), let full = try? await client.item(next.id) else { return }
            let src = full.mediaSources?.first
            guard NativeCore.canPlay(src) else { return }
            NativeCore.prewarm(url: Self.sourceURL(for: full, mediaSourceId: nil, client: client),
                               start: Double(full.resumeTicks) / 10_000_000)
        }
        #endif
    }

    private func tick() {
        guard !stopped else { return }
        warmNextEpisode()
        let t = player.time
        if t >= 0, !isLoading { currentTime = t }
        let len = player.duration
        if len > 0 { duration = len } else if let r = item.runTimeTicks { duration = Double(r) / 10_000_000 }
        isPlaying = player.isPlaying
        updateUpNext()
        if !isLoading {
            let subs = player.tracks("sub").count
            if !tracksLoaded || subs != subtitleTracks.filter({ $0.index >= 0 }).count { loadTracks() }
            if pictureInfo.isEmpty || Int(t) % 10 == 0 { pictureInfo = player.pictureDescription }
        }
        if Date().timeIntervalSince(lastReport) > 10, startedReport {
            lastReport = Date()
            Task { await report("Sessions/Playing/Progress") }
        }
    }

    private func loadTracks() {
        let audio = player.tracks("audio")
        audioTracks = audio.map { Track(index: $0.id, name: $0.name) }
        if audioTracks.count == serverAudioNames.count {
            audioTracks = zip(audioTracks, serverAudioNames).map { Track(index: $0.0.index, name: $0.1) }
        }
        let subs = player.tracks("sub")
        var named = subs.map { Track(index: $0.id, name: $0.name) }
        if !named.isEmpty, named.count <= serverSubNames.count {
            named = zip(named, serverSubNames).map { Track(index: $0.0.index, name: $0.1) }
        }
        subtitleTracks = [Track(index: -1, name: "Off")] + named
        audioTrack = audio.first(where: \.selected)?.id ?? -1
        subtitleTrack = subs.first(where: \.selected)?.id ?? -1
        tracksLoaded = !audioTracks.isEmpty || currentTime > 3
        applyShowMemory()
    }

    // MARK: Per-show track memory

    @ObservationIgnored private var namesReady = false
    @ObservationIgnored private var memoryAudioDone = false
    @ObservationIgnored private var memorySubDone = false
    @ObservationIgnored private var serverAudioStreams: [MediaStream] = []
    @ObservationIgnored private var serverSubStreams: [MediaStream] = []

    /// The engine track that matches a remembered pick: same name, otherwise same language.
    private func matchTrack(_ pick: ShowTrackChoice.Pick, _ tracks: [Track], _ streams: [MediaStream]) -> Int32? {
        let want = ShowTrackChoice.normalized(pick.name)
        if !want.isEmpty, let t = tracks.first(where: { ShowTrackChoice.normalized($0.name) == want }) { return t.index }
        guard streams.count == tracks.count, let idx = ShowTrackChoice.match(pick, in: streams),
              let pos = streams.firstIndex(where: { $0.index == idx }) else { return nil }
        return tracks[pos].index
    }

    /// The track in a given language: matched through the server's list when it lines up with the engine's tracks,
    /// otherwise by the language's name in the track name ("English - Dolby Digital 5.1").
    private func languageTrack(_ code: String, forced: Bool?, preferText: Bool = false, _ tracks: [Track], _ streams: [MediaStream]) -> Int32? {
        guard !code.isEmpty, !tracks.isEmpty else { return nil }
        if streams.count == tracks.count {
            var hits = zip(tracks, streams).filter { Languages.matches($0.1.language, code) && (forced == nil || ($0.1.isForced == true) == forced!) }
            if preferText, hits.contains(where: { !$0.1.isImageSubtitle }) { hits = hits.filter { !$0.1.isImageSubtitle } }
            return (hits.first { $0.1.isDefault == true } ?? hits.first)?.0.index
        }
        let name = Languages.name(for: code).lowercased()
        return tracks.first { t in
            let n = t.name.lowercased()
            return n.contains(name) && (forced == nil || n.contains("forced") == forced!)
        }?.index
    }

    /// Starts with the audio and subtitles last picked for this show; otherwise with your languages from Settings
    /// (Audio & Subtitles), the same on every device.
    private func applyShowMemory() {
        guard (namesReady || request.localDownload != nil), !(memoryAudioDone && memorySubDone) else { return }
        let memory = ShowTrackChoice.load(seriesId: item.seriesId ?? item.id)
        let prefs = TrackPreferences.load()
        if !memoryAudioDone, !audioTracks.isEmpty {
            memoryAudioDone = true
            var want: Int32?
            if let a = memory?.audio { want = matchTrack(a, audioTracks, serverAudioStreams) }
            else if !prefs.audioLanguage.isEmpty { want = languageTrack(prefs.audioLanguage, forced: nil, audioTracks, serverAudioStreams) }
            if let t = want, t != audioTrack { player.selectAudio(t); audioTrack = t }
        }
        if !memorySubDone {
            if let sp = memory?.subtitle {
                if sp.off {
                    memorySubDone = true
                    if subtitleTrack != -1 { player.selectSubtitle(-1); subtitleTrack = -1 }
                } else if let t = matchTrack(sp, Array(subtitleTracks.dropFirst()), serverSubStreams) {
                    memorySubDone = true
                    if t != subtitleTrack { player.selectSubtitle(t); subtitleTrack = t }
                } else if currentTime > 20 {
                    memorySubDone = true   // outside subtitle files have had time to show up; give up
                }
                return
            }
            let subs = Array(subtitleTracks.dropFirst())
            let lang = prefs.subtitleLanguage
            // The language of the sound that's playing (for "When audio isn't my language").
            var audioLang: String?
            if serverAudioStreams.count == audioTracks.count, let pos = audioTracks.firstIndex(where: { $0.index == audioTrack }) {
                audioLang = serverAudioStreams[pos].language
            }
            let forcedT = languageTrack(lang, forced: true, preferText: true, subs, serverSubStreams)
            let fullT = languageTrack(lang, forced: false, preferText: true, subs, serverSubStreams)
            let want: Int32?
            switch prefs.subtitleMode {
            case .off: want = -1
            case .forced: want = forcedT
            case .always: want = fullT ?? forcedT
            case .foreignAudio: want = Languages.matches(audioLang, lang) ? forcedT : (fullT ?? forcedT)
            }
            if let t = want {
                memorySubDone = true
                if t != subtitleTrack { player.selectSubtitle(t); subtitleTrack = t }
            } else if (namesReady && serverSubStreams.count == subs.count) || currentTime > 20 {
                memorySubDone = true
                // Nothing in your language: no subtitles rather than whatever the file turns on by itself.
                if prefs.subtitleMode != .always, subtitleTrack != -1 { player.selectSubtitle(-1); subtitleTrack = -1 }
            }
        }
    }

    /// The server's number for the subtitle showing now: -1 when off, nil when it can't be matched to the server's list.
    var serverSubtitleIndex: Int? {
        guard subtitleTrack >= 0 else { return -1 }
        let tracks = Array(subtitleTracks.dropFirst())
        guard let pos = tracks.firstIndex(where: { $0.index == subtitleTrack }) else { return nil }
        if serverSubStreams.count == tracks.count { return serverSubStreams[pos].index }
        // The lists don't line up (extra subtitle files, say): find it on the server by its name.
        return ShowTrackChoice.match(.init(name: tracks[pos].name), in: serverSubStreams)
    }

    private func pick(for index: Int32, in tracks: [Track], streams: [MediaStream]) -> ShowTrackChoice.Pick? {
        guard let pos = tracks.firstIndex(where: { $0.index == index }) else { return nil }
        if streams.count == tracks.count { var p = ShowTrackChoice.pick(of: streams[pos]); p.name = tracks[pos].name; return p }
        return .init(name: tracks[pos].name)
    }

    // MARK: Controls

    var activeSkip: MediaSegment? {
        segments.first { ["Intro", "Recap", "Preview"].contains($0.type ?? "") && currentTime >= $0.start && currentTime < $0.end - 1 }
    }

    func togglePlay() {
        if player.isPaused { player.play() } else { player.pause() }
        isPlaying.toggle()
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        player.seek(to: seconds)
    }

    func skip(by seconds: Double) { seek(to: min(max(0, currentTime + seconds), max(duration, 1))) }

    func setAudio(_ index: Int32) {
        player.selectAudio(index); audioTrack = index
        memoryAudioDone = true
        ShowTrackChoice.remember(seriesId: item.seriesId ?? item.id, audio: pick(for: index, in: audioTracks, streams: serverAudioStreams))
    }
    func setSubtitle(_ index: Int32) {
        player.selectSubtitle(index); subtitleTrack = index
        memorySubDone = true
        ShowTrackChoice.remember(seriesId: item.seriesId ?? item.id, subtitle: index < 0 ? .init(off: true)
            : pick(for: index, in: Array(subtitleTracks.dropFirst()), streams: serverSubStreams))
    }

    /// Subtitle timing (seconds; positive = later). Remembered per title, like Infuse.
    private(set) var subtitleDelay: Double = 0
    func setSubtitleDelay(_ seconds: Double) {
        let v = (seconds * 10).rounded() / 10
        subtitleDelay = v
        player.subtitleDelay = v
        UserDefaults.standard.set(v, forKey: "huefin.subDelay.\(item.id)")
    }
    private func restoreSubtitleDelay() {
        let v = UserDefaults.standard.double(forKey: "huefin.subDelay.\(item.id)")
        subtitleDelay = v
        player.subtitleDelay = v
        let a = UserDefaults.standard.double(forKey: "huefin.audioDelay.\(item.id)")
        audioDelay = a
        player.audioDelay = a
        nightMode = UserDefaults.standard.bool(forKey: "huefin.nightMode")
        player.nightMode = nightMode
    }

    /// Audio sync (seconds; positive = sound later), remembered per title.
    private(set) var audioDelay: Double = 0
    func setAudioDelay(_ seconds: Double) {
        let v = (seconds * 20).rounded() / 20
        audioDelay = v
        player.audioDelay = v
        UserDefaults.standard.set(v, forKey: "huefin.audioDelay.\(item.id)")
    }
    /// Night mode (remembered for everything until turned off).
    private(set) var nightMode = false
    func setNightMode(_ on: Bool) {
        nightMode = on
        player.nightMode = on
        UserDefaults.standard.set(on, forKey: "huefin.nightMode")
    }
    func setSpeed(_ s: Float) { speed = s; player.speed = Double(s) }
    func setVolume(_ v: Int32) { volume = v; player.volume = Double(v) }

    /// When the credits start: the server's Outro marker, otherwise 30 seconds before the end.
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

    private func updateUpNext() {
        guard nextEpisode != nil, !upNextDismissed, !isLoading, !switching, !sleepTimer.atEnd,
              let start = creditsStart, currentTime >= start else {
            if upNextCountdown != nil, currentTime < (creditsStart ?? .infinity) { upNextCountdown = nil; upNextShownAt = nil }
            return
        }
        if PlaybackPrefs.autoSkipCredits, isPlaying, outroStart != nil { Task { await playNextEpisode(automatic: true) }; return }
        if upNextShownAt == nil { upNextShownAt = Date() }
        guard isPlaying else { return }   // the countdown waits while paused
        let left = outroStart != nil
            ? 10 - Int(Date().timeIntervalSince(upNextShownAt ?? Date()))
            : Int((duration - currentTime).rounded(.up))   // no credits marker: count down to the real end
        upNextCountdown = max(0, left)
        if left <= 0 { Task { await playNextEpisode(automatic: true) } }
    }

    /// "Watch Credits": hide the card and let this episode finish.
    func dismissUpNext() { upNextDismissed = true; upNextCountdown = nil }

    /// Ends this episode (saving progress) and starts the next one in the same player.
    func playNextEpisode(automatic: Bool = false) async {
        guard let next = nextEpisode, !stopped, !switching else { return }
        await advance(to: next)
        if automatic { stillWatching.episodeAutoplayed() } else { stillWatching.userActed() }
    }

    private func finished() async {
        guard !stopped, !switching else { return }
        // Sleep timer set to the end of this episode: stop here instead of going on.
        if sleepTimer.takeEndOfVideo() { diary.note("sleep timer: paused at the end"); player.pause(); isPlaying = false; return }
        guard let client, item.type == "Episode" else { return }
        var upcoming = nextEpisode
        if upcoming == nil { upcoming = await client.episodeAfter(item) }
        guard let next = upcoming else {
            await report("Sessions/Playing/Stopped"); return
        }
        await advance(to: next)
        stillWatching.episodeAutoplayed()
    }

    /// Plays another episode (previous, or one picked from the season list) in the same player.
    func playEpisode(_ ep: BaseItem, startTicks: Int64 = 0) async {
        guard !stopped, !switching, ep.id != item.id else { return }
        await advance(to: ep, startTicks: startTicks)
        stillWatching.userActed()
    }

    private func advance(to next: BaseItem, startTicks: Int64 = 0) async {
        switching = true
        defer { switching = false }
        await report("Sessions/Playing/Stopped")
        nextEpisode = nil
        upNextCountdown = nil
        upNextShownAt = nil
        upNextDismissed = false
        nextWarmed = false
        item = next
        request = PlaybackRequest(item: next, startTicks: startTicks)
        startedReport = false
        segments = []
        await load()
    }

    /// What the screen is doing (refresh rate, Match Content), filled in by the screen; for reports.
    @ObservationIgnored var displayInfo: (() -> String)?
    @ObservationIgnored private var lastLate = 0

    /// Every 30 s: frames that reached the screen too late to show are dropped frames, the uneven motion people
    /// notice. Note them, and make sure a report goes to the server if it keeps happening.
    private func checkFrames() {
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        guard let native = player as? NativeCore, isPlaying else { return }
        let s = native.frameStats
        let newLate = s.late - lastLate
        lastLate = s.late
        diary.note(String(format: "at %.0f s · ", currentTime) + native.frameReport
                   + (native.refreshPhase.map { String(format: " · refresh phase %.2f", $0) } ?? ""))
        if newLate >= 12 { diary.flag("frames arriving too late to show (\(newLate) in 30 s)") }
        #endif
    }

    /// "Send a playback report" from the player: everything about this playback, sent to your server now.
    private(set) var reportSent = false
    func sendReport() {
        reportSent = true
        var extra = "report requested at \(Int(currentTime)) s · \(pictureInfo)"
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        if let native = player as? NativeCore { extra += " · \(native.frameReport)" }
        #endif
        if let d = displayInfo?() { extra += " · \(d)" }
        diary.sendNow(client: client, extra: extra)
    }

    func stop() async {
        guard !stopped else { return }
        stillWatching.cancel()
        sleepTimer.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        if let native = player as? NativeCore { diary.note(native.frameReport) }
        #endif
        if let d = displayInfo?() { diary.note(d) }
        diary.note(pictureInfo.isEmpty ? "" : "picture: \(pictureInfo)")
        diary.end(client: client)
        poll?.cancel()
        let ticks = Int64(currentTime * 10_000_000)
        if let local = request.localDownload {
            if ticks > 0 { DownloadManager.shared.recordOfflineProgress(local.itemId, ticks: ticks) }
        } else if startedReport {
            await report("Sessions/Playing/Stopped")
        }
        stopped = true
        player.stop()
        player.destroy()
        // Smart downloads: fetch the next episodes and clear the one you just finished.
        #if os(iOS)
        if item.type == "Episode" { Task { await DownloadManager.shared.runSmartDownloads(force: true) } }
        #endif
    }

    private func report(_ path: String) async {
        guard let client, request.localDownload == nil else { return }
        var body: [String: Any] = [
            "ItemId": item.id, "PositionTicks": Int64(currentTime * 10_000_000),
            "IsPaused": player.isPaused, "PlayMethod": "DirectPlay", "CanSeek": true,
        ]
        if let id = request.mediaSourceId ?? item.mediaSources?.first?.id { body["MediaSourceId"] = id }
        await client.reportPlayback(path, body: body)
    }
}

struct EngineVideoSurface: UIViewRepresentable {
    let video: UIView
    /// Bumps when the engine swaps cores, so the new picture replaces the old.
    let generation: Int
    /// Pins the picture to its own edges with constraints, and sets the frame on every layout as well. Relying on
    /// autoresizing alone left the picture at its portrait size (tucked into a corner) after turning the phone.
    final class Host: UIView {
        /// The picture being shown; anything else in here is an old one waiting to be uncovered and removed.
        weak var current: UIView?
        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            for v in subviews {
                // Picture in Picture can leave a transform on the layer when it hands the video back.
                if !CATransform3DIsIdentity(v.layer.transform) { v.layer.transform = CATransform3DIdentity }
                if v.frame != bounds { v.frame = bounds }
                if v.layer.bounds.size != bounds.size { v.layer.bounds = CGRect(origin: .zero, size: bounds.size); v.layer.position = CGPoint(x: bounds.midX, y: bounds.midY) }
            }
            CATransaction.commit()
        }
    }
    func makeUIView(context: Context) -> Host {
        let outer = Host()
        outer.backgroundColor = .black
        outer.isUserInteractionEnabled = false
        outer.current = video
        attach(video, to: outer)
        return outer
    }
    func updateUIView(_ uiView: Host, context: Context) {
        if video.superview !== uiView {
            // The new picture goes underneath and the old one stays on top for a moment, so the new one has drawn
            // before it's uncovered (no black flash when the picture moves to a new surface after the screen turns).
            uiView.current = video
            attach(video, to: uiView)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak uiView] in
                guard let uiView else { return }
                for v in uiView.subviews where v !== uiView.current { v.removeFromSuperview() }
            }
        }
        uiView.setNeedsLayout()
    }
    private func attach(_ v: UIView, to outer: UIView) {
        v.removeFromSuperview()
        v.translatesAutoresizingMaskIntoConstraints = false
        outer.insertSubview(v, at: 0)
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: outer.leadingAnchor), v.trailingAnchor.constraint(equalTo: outer.trailingAnchor),
            v.topAnchor.constraint(equalTo: outer.topAnchor), v.bottomAnchor.constraint(equalTo: outer.bottomAnchor),
        ])
        outer.setNeedsLayout()
    }
}

/// Subtitles drawn by the app above the picture (the native core hands them over instead of drawing them).
struct EngineSubtitleView: View {
    let subtitle: EngineSubtitle?
    var aspect: Double = 16.0 / 9.0
    var body: some View {
        GeometryReader { g in
            switch subtitle {
            case .text(let line)?:
                VStack {
                    Spacer()
                    let box = SubtitleStyle.background == "box", outline = SubtitleStyle.background == "shadow"
                    Text(line)
                        .font(.system(size: max(15, g.size.height * 0.045 * SubtitleStyle.scale), weight: .semibold))
                        .foregroundStyle(Self.textColor)
                        .shadow(color: outline ? .black : .clear, radius: 2)
                        .shadow(color: outline ? .black.opacity(0.8) : .clear, radius: 6)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, box ? 12 : 0).padding(.vertical, box ? 5 : 0)
                        .background(box ? Color.black.opacity(0.72) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(.horizontal, 40)
                        .padding(.bottom, g.size.height * SubtitleStyle.lift)
                }
                .frame(maxWidth: .infinity)
            case .image(let img, let rect)?:
                // Place the picture inside the video frame (16:9-ish letterboxing is handled by fitting the frame).
                let frame = Self.videoFrame(in: g.size, aspect: aspect)
                Image(decorative: img, scale: 1)
                    .resizable()
                    .frame(width: rect.width * frame.width, height: rect.height * frame.height)
                    .position(x: frame.minX + rect.midX * frame.width, y: frame.minY + rect.midY * frame.height)
            case nil:
                EmptyView()
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
    static var textColor: Color {
        switch SubtitleStyle.color {
        case "yellow": return Color(red: 1, green: 0.92, blue: 0.3)
        case "cyan": return Color(red: 0.6, green: 0.9, blue: 1)
        default: return .white
        }
    }
    static func videoFrame(in size: CGSize, aspect: Double = 16.0 / 9.0) -> CGRect {
        let aspect = CGFloat(aspect > 0.2 ? aspect : 16.0 / 9.0)
        var w = size.width, h = w / aspect
        if h > size.height { h = size.height; w = h * aspect }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }
}

#if os(iOS)
/// Full-screen player for the Huefin Engine.
/// Audio and subtitles for the Huefin Engine. Its own view so it only redraws when the tracks or the choice change:
/// redrawn with the clock (several times a second), the open menu was rebuilt and a long subtitle list jumped back
/// while you scrolled it.
struct EngineTrackMenu: View, Equatable {
    let model: EnginePlayerModel
    let onAudioSync: () -> Void
    let onSubtitleSync: () -> Void

    nonisolated static func == (a: EngineTrackMenu, b: EngineTrackMenu) -> Bool { a.model === b.model }

    var body: some View {
        let m = model
        Menu {
            Section("Audio") {
                ForEach(m.audioTracks, id: \.index) { t in
                    Button { m.setAudio(t.index) } label: { check(t.name, t.index == m.audioTrack) }
                }
            }
            Section {
                Toggle(isOn: Binding(get: { m.nightMode }, set: { m.setNightMode($0) })) {
                    Label("Night mode", systemImage: "moon.stars")
                }
                Button(action: onAudioSync) {
                    Label(m.audioDelay == 0 ? "Audio sync" : "Audio sync (\(SubtitleSyncPanel.label(m.audioDelay)))",
                          systemImage: "waveform.badge.magnifyingglass")
                }
            }
            Section("Subtitles") {
                ForEach(m.subtitleTracks, id: \.index) { t in
                    Button { m.setSubtitle(t.index) } label: { check(t.name, t.index == m.subtitleTrack) }
                }
            }
            Section {
                Button(action: onSubtitleSync) {
                    Label(m.subtitleDelay == 0 ? "Subtitle timing" : "Subtitle timing (\(SubtitleSyncPanel.label(m.subtitleDelay)))",
                          systemImage: "timer")
                }
            }
            if !m.isOffline {
                Section {
                    Menu {
                        ForEach(PlayerQuality.rows(pick: m.qualityPick, settings: m.settingsBitrate)) { row in
                            Button { m.chooseQuality(row.bitrate) } label: { check(row.label, row.on) }
                        }
                    } label: {
                        Label("Quality · \(PlayerQuality.label(pick: m.qualityPick, settings: m.settingsBitrate))",
                              systemImage: "slider.horizontal.3")
                    }
                }
            }
        } label: {
            Image(systemName: "captions.bubble").font(.system(size: 19, weight: .semibold)).playerCircle()
        }
        .accessibilityLabel("Audio and subtitles")
    }

    @ViewBuilder private func check(_ title: String, _ on: Bool) -> some View {
        if on { Label(title, systemImage: "checkmark") } else { Text(title) }
    }
}

struct EnginePlayerScreen: View {
    let request: PlaybackRequest
    /// Hands the video to Apple's player (AirPlay to a TV), continuing at the same moment.
    var handToApple: ((PlaybackRequest) -> Void)? = nil
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    /// A phone held upright: the controls stack so nothing gets squeezed.
    private var upright: Bool { hSize == .compact && vSize == .regular }
    @State private var model: EnginePlayerModel?
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrubbing = false
    @State private var scrubValue: Double = 0
    @State private var scrubThumb: UIImage?
    @State private var showSubSync = false
    @State private var showAudioSync = false
    @State private var showEpisodes = false
    @State private var fill = false
    // Picture in Picture: Apple's player warms up silently behind the engine, then takes over without a gap.
    @State private var standby: PlayerModel?
    @State private var standbyHandle = VideoSurfaceHandle()
    @State private var poppingOut = false
    /// Picture in Picture straight from the native core's own layer (no hand-off needed).
    @State private var nativePiP: AVPictureInPictureController?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let standby {
                VideoSurface(player: standby.player, zoom: 1, handle: standbyHandle)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            if let model {
                EngineVideoSurface(video: model.player.videoView, generation: model.coreGeneration)
                    .scaleEffect(fill ? 1.33 : 1)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                EngineSubtitleView(subtitle: model.subtitle, aspect: model.player.videoAspect)
                // Taps land on this clear layer above the video.
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture(count: 2) { withAnimation(.spring) { fill.toggle() } }
                    .onTapGesture { controlsVisible.toggle(); if controlsVisible { scheduleHide() } else { hideTask?.cancel() } }
                if model.isLoading && model.errorMessage == nil {
                    ProgressView().tint(.white).scaleEffect(1.5)
                }
                if let err = model.errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.sora(.largeTitle)).foregroundStyle(.yellow)
                        Text(err).font(.sora(.headline))
                        Button("Close") { close() }.buttonStyle(SecondaryButtonStyle())
                    }
                    .padding(24).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
                }
                if showSubSync {
                    VStack { Spacer()
                        SubtitleSyncPanel(delay: model.subtitleDelay, set: { model.setSubtitleDelay($0) }, close: { showSubSync = false })
                    }
                    .padding(.bottom, 28)
                }
                if showAudioSync {
                    VStack { Spacer()
                        SubtitleSyncPanel(delay: model.audioDelay, set: { model.setAudioDelay($0) }, close: { showAudioSync = false },
                                          title: "Audio sync", symbol: "waveform",
                                          hint: "Voices before lips move? Press +. After? Press −.", steps: [0.25, 0.05])
                    }
                    .padding(.bottom, 28)
                }
                if let seg = model.activeSkip {
                    VStack { Spacer(); HStack { Spacer()
                        Button { model.seek(to: seg.end) } label: {
                            Label(seg.type == "Recap" ? "Skip Recap" : "Skip Intro", systemImage: "forward.end.fill")
                                .font(.sora(.headline)).padding(.horizontal, 20).padding(.vertical, 13)
                                .foregroundStyle(.black).background(.white, in: Capsule())
                        }
                    }}
                    .padding(.trailing, 24).padding(.bottom, controlsVisible ? 120 : 40)
                }
                if let countdown = model.upNextCountdown, let next = model.nextEpisode {
                    VStack { Spacer(); HStack { Spacer(); upNextCard(model, next: next, countdown: countdown) } }
                        .padding(.trailing, 24).padding(.bottom, controlsVisible ? 120 : 40)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
                if poppingOut {
                    VStack {
                        HStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("Getting Picture in Picture ready…").font(.sora(.footnote).weight(.semibold))
                        }
                        .padding(.horizontal, 16).padding(.vertical, 11)
                        .background(.ultraThinMaterial, in: Capsule())
                        .environment(\.colorScheme, .dark)
                        .padding(.top, 70)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
                if !model.isPlaying, !model.isLoading, model.errorMessage == nil, !(controlsVisible || pinControls),
                   let details = model.extras.details {
                    PausedInfoView(details: details, client: app.client)
                }
                // Paused or not, the controls fade after 5 s without a touch (kept up only by pinControls).
                controls(model)
                    .opacity(controlsVisible || pinControls ? 1 : 0)
                    .allowsHitTesting(controlsVisible || pinControls)
                    .animation(.easeInOut(duration: 0.25), value: controlsVisible)
                if let left = model.stillWatching.secondsLeft {
                    StillWatchingCard(secondsLeft: left,
                                      onContinue: { model.stillWatching.keepWatching(); scheduleHide() },
                                      onStop: { model.stillWatching.cancel(); close() })
                }
            }
        }
        .background {
            InputSpy {
                model?.stillWatching.userActed()
                // Any touch while the controls are up starts their 5 s again.
                if controlsVisible { scheduleHide() }
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model?.stillWatching.isAsking)
        .animation(.easeInOut(duration: 0.3), value: model?.isPlaying)
        .sheet(isPresented: $showEpisodes) {
            if let model {
                PlayerEpisodeList(item: model.item, extras: model.extras, client: app.client) { ep in
                    showEpisodes = false
                    Task { await model.playEpisode(ep, startTicks: EpisodeExtras.resumeTicks(ep)) }
                }
                .presentationDetents([.medium, .large])
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            airPlayRouteChanged()
        }
        .task {
            guard model == nil else { return }
            let m = EnginePlayerModel(request: request, client: app.client, settingsBitrate: app.playbackBitrate)
            model = m
            EnginePlayerModel.active = m
            m.closeScreen = { close() }
            m.handToServer = { pick in handOverForQuality(m, pick: pick) }
            await m.start()
            setUpNativePiP(m)
            scheduleHide()
        }
        // Scrubbing, the question, an error or the first load just ended: the 5 s start now.
        .onChange(of: pinControls) { _, pinned in if !pinned && !showSubSync && !showAudioSync && !poppingOut { scheduleHide() } }
        .onChange(of: model?.coreGeneration) { _, _ in if let model { setUpNativePiP(model) } }
        .onDisappear {
            // Let go of the engine's Picture in Picture controller safely (iOS may still be talking to it).
            PiPGraveyard.retire(nativePiP, keeping: [model?.player as AnyObject?])
            nativePiP = nil
            Task { await model?.stop() }
            // A warm-up that never made it into Picture in Picture shouldn't keep playing.
            if let standby, !PiPSession.shared.owns(standby) {
                PiPSession.shared.unregister(standby)
                Task { await standby.stop() }
            }
        }
    }

    private func controls(_ m: EnginePlayerModel) -> some View {
        ZStack {
            Color.black.opacity(0.28).ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 0) {
                PlayerTopBar(upright: upright, onClose: { close() }) {
                    VStack(spacing: 3) {
                        Text(m.item.displayTitle).font(.sora(.headline).weight(.bold)).lineLimit(2).multilineTextAlignment(.center)
                        // Says which player is running (Apple's player and the engine share the same controls).
                        Text([m.item.episodeLabel ?? m.item.productionYear.map(String.init), "Huefin Engine"]
                                .compactMap { $0 }.joined(separator: " · "))
                            .font(.sora(.subheadline).weight(.semibold)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                } buttons: {
                    if m.item.type == "Episode" {
                        PlayerCircleButton(symbol: "list.bullet", label: "Episodes") { showEpisodes = true }
                    }
                    PlayerCircleButton(symbol: fill ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                                       label: fill ? "Fit" : "Fill screen") {
                        withAnimation(.spring) { fill.toggle() }; scheduleHide()
                    }
                    if AVPictureInPictureController.isPictureInPictureSupported() {
                        PlayerCircleButton(symbol: "pip.enter", label: "Picture in Picture") { popOut(m) }
                    }
                    // AirPlay: choosing a TV hands the video to Apple's player (which can send video over AirPlay).
                    RoutePicker().frame(width: 26, height: 26).playerCircle()
                        .accessibilityLabel("AirPlay")
                    Menu {
                        if !m.pictureInfo.isEmpty { Section("Picture") { Text(m.pictureInfo) } }
                        Section {
                            Button { m.sendReport() } label: {
                                Label(m.reportSent ? "Report sent" : "Send a playback report", systemImage: m.reportSent ? "checkmark" : "paperplane")
                            }
                        } footer: { Text("Something looks wrong? Sends what happened to your server for fixing.") }
                        Section("Volume boost") {
                            ForEach([Int32(100), 125, 150, 200], id: \.self) { v in
                                Button { m.setVolume(v) } label: { check(v == 100 ? "Normal" : "\(v)%", v == m.volume) }
                            }
                        }
                    } label: {
                        Image(systemName: m.volume > 100 ? "speaker.plus.fill" : "speaker.wave.2.fill")
                            .font(.system(size: 18, weight: .semibold)).playerCircle()
                    }
                    .accessibilityLabel("Volume boost")
                }
                .padding(.horizontal, 16).padding(.top, 8)

                Spacer()

                let episode = m.item.type == "Episode"
                PlayerTransport(isPlaying: m.isPlaying,
                                onBack: { m.skip(by: -Double(PlaybackPrefs.skipBack)); scheduleHide() },
                                onToggle: { m.togglePlay(); scheduleHide() },
                                onForward: { m.skip(by: Double(PlaybackPrefs.skipForward)); scheduleHide() },
                                onPreviousEpisode: episode ? {
                                    if let prev = m.extras.previous { Task { await m.playEpisode(prev) } } else { m.seek(to: 0) }
                                    scheduleHide()
                                } : nil,
                                onNextEpisode: episode ? { Task { await m.playNextEpisode() }; scheduleHide() } : nil,
                                hasNextEpisode: m.nextEpisode != nil, compact: upright)

                Spacer()

                PlayerBottomBar(upright: upright) {
                    PlayerScrubPill(current: m.currentTime, duration: m.duration,
                                    scrubbing: $scrubbing, scrubValue: $scrubValue,
                                    onCommit: { m.seek(to: $0); scheduleHide() },
                                    track: { ChapterTicks(chapters: m.extras.chapters, duration: m.duration) },
                                    bubble: {
                                        TrickplayBubble(duration: m.duration, time: scrubValue, hasPictures: m.thumbs != nil,
                                                        image: scrubThumb, timeText: time(scrubValue),
                                                        chapterName: m.extras.chapter(at: scrubValue)?.name)
                                            .offset(y: -22)
                                    })
                        .task(id: scrubbing ? (m.thumbs?.frameIndex(at: scrubValue) ?? -2) : -1) {
                            guard scrubbing, let t = m.thumbs else { scrubThumb = nil; return }
                            if let img = await t.thumbnail(at: scrubValue) { scrubThumb = img }
                        }
                } buttons: {
                    PlayerSpeedMenu(speed: m.speed) { m.setSpeed($0); scheduleHide() }
                    // Chapters, like Apple's player: the bottom row has room for it even with the phone upright.
                    if m.extras.chapters.count > 1 {
                        ChapterMenu(chapters: m.extras.chapters, current: m.extras.chapter(at: m.currentTime),
                                    seek: { m.seek(to: $0) }, timeString: time) { scheduleHide() }
                            .equatable()
                    }
                    SleepTimerMenu(timer: m.sleepTimer, episode: m.item.type == "Episode", allowsEnd: true) { scheduleHide() }
                    EngineTrackMenu(model: m,
                                    onAudioSync: { showAudioSync = true; controlsVisible = false },
                                    onSubtitleSync: { showSubSync = true; controlsVisible = false })
                        .equatable()
                }
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
        }
    }

    @ViewBuilder private func check(_ title: String, _ on: Bool) -> some View {
        if on { Label(title, systemImage: "checkmark") } else { Text(title) }
    }

    private func time(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    /// Up Next card: the next episode's picture, a countdown, Play Now and Watch Credits.
    private func upNextCard(_ model: EnginePlayerModel, next: BaseItem, countdown: Int) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { if let client = app.client { RemoteImage(url: client.imageURL(next.id, type: "Primary", maxWidth: 480)) } }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Circle().fill(.black.opacity(0.45)).frame(width: 44, height: 44)
                Image(systemName: "play.fill").font(.sora(.title3)).foregroundStyle(.white)
            }
            .frame(width: 150)
            .onTapGesture { Task { await model.playNextEpisode() } }
            VStack(alignment: .leading, spacing: 4) {
                Text("Up Next in \(countdown)").font(.sora(.caption).weight(.bold)).foregroundStyle(Theme.blue)
                    .contentTransition(.numericText(countsDown: true))
                Text(next.episodeLabel ?? next.displayTitle).font(.sora(.subheadline).weight(.semibold)).lineLimit(2)
                HStack(spacing: 8) {
                    Button { Task { await model.playNextEpisode() } } label: {
                        Text("Play Now").font(.sora(.caption).weight(.bold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .foregroundStyle(.black).background(.white, in: Capsule())
                    }
                    Button { model.dismissUpNext() } label: {
                        Text("Watch Credits").font(.sora(.caption).weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }
                .padding(.top, 2)
            }
            .frame(maxWidth: 230, alignment: .leading)
        }
        .padding(12)
        .foregroundStyle(.white)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    /// Keeps the controls up while scrubbing, during the "Are you still watching?" question, while first loading
    /// or after an error. Being paused does NOT keep them up.
    private var pinControls: Bool {
        model == nil || scrubbing || showEpisodes || model?.stillWatching.isAsking == true || model?.errorMessage != nil
            || (model?.isLoading == true && (model?.duration ?? 0) <= 0)
    }

    private func scheduleHide() {
        hideTask?.cancel()
        controlsVisible = true
        hideTask = Task {
            // Wait out an open pop-up menu (speed, sleep timer, audio & subtitles, volume boost) before fading.
            repeat {
                try? await Task.sleep(for: .seconds(PlayerAutoHide.seconds))
                if Task.isCancelled { return }
            } while PlayerAutoHide.menuOpen
            guard !pinControls else { return }
            withAnimation { controlsVisible = false }
        }
    }

    private func close() {
        Task {
            await model?.stop()
            dismiss()
        }
    }

    /// The sound just moved to an AirPlay device (an Apple TV or AirPlay TV was picked): the engine draws video
    /// itself and can't send it over AirPlay, so Apple's player takes over at this exact moment.
    private func airPlayRouteChanged() {
        guard let m = model, let handToApple, !poppingOut,
              AVAudioSession.sharedInstance().currentRoute.outputs.contains(where: { $0.portType == .airPlay }) else { return }
        poppingOut = true
        var req = PlaybackRequest(item: m.item, startTicks: Int64(max(0, m.currentTime) * 10_000_000))
        req.mediaSourceId = request.mediaSourceId
        req.forceApple = true
        Task {
            await m.stop()
            handToApple(req)
        }
    }

    /// A Quality below the original file's was picked: the server's lighter stream plays in Apple's player from this
    /// moment, keeping the pick for the rest of this session (Maximum there comes back to the engine).
    private func handOverForQuality(_ m: EnginePlayerModel, pick: Int?) {
        guard let handToApple, !poppingOut else { return }
        var req = PlaybackRequest(item: m.item, startTicks: Int64(max(0, m.currentTime) * 10_000_000),
                                  mediaSourceId: m.item.id == request.item.id ? request.mediaSourceId : nil, forceApple: true)
        req.qualityPick = pick
        req.qualityHandoff = true
        if let sub = m.serverSubtitleIndex { req.subtitleIndex = sub }
        Task {
            await m.stop()
            handToApple(req)
        }
    }

    /// The Huefin Engine can't float in a little window itself. So Apple's player (which can) quietly loads the same
    /// video behind it, muted. Once it's playing at the same moment, the sound switches over and the picture
    /// shrinks into the corner, with no black screen or reload in between.
    private func setUpNativePiP(_ m: EnginePlayerModel) {
        #if canImport(Libavformat) && canImport(Libavcodec) && canImport(Libswresample)
        let next = (m.player as? NativeCore)?.makePiPController()
        #else
        let next: AVPictureInPictureController? = nil
        #endif
        // Same core, same controller: nothing to swap (retiring it while it floats is what broke leaving the app).
        if next === nativePiP { return }
        PiPGraveyard.retire(nativePiP, keeping: [m.player as AnyObject])
        nativePiP = next
    }

    private func popOut(_ m: EnginePlayerModel) {
        // The engine's own little window shows only the video, so subtitles would vanish there. With subtitles on,
        // hand over to Apple's player instead (same as for files only the engine plays), carrying the subtitle inside
        // the server's stream.
        let sub = m.serverSubtitleIndex
        let wantsSubs = m.subtitleTrack >= 0 && (sub ?? -1) >= 0
        if m.usesNativeCore, !wantsSubs, let nativePiP, nativePiP.isPictureInPicturePossible {
            controlsVisible = false
            nativePiP.startPictureInPicture()
            return
        }
        guard !poppingOut, standby == nil else { return }
        withAnimation { poppingOut = true }
        controlsVisible = false
        var req = PlaybackRequest(item: m.item, startTicks: Int64(max(0, m.currentTime) * 10_000_000),
                                  mediaSourceId: request.mediaSourceId, forceApple: true)
        if let sub { req.subtitleIndex = sub; req.subtitlesInStream = sub >= 0 }
        let s = PlayerModel(request: req, client: app.client, maxBitrate: m.qualityPick ?? app.playbackBitrate, prefs: app.trackPrefs)
        s.player.isMuted = true
        standby = s
        Task {
            await s.start()
            s.player.isMuted = true
            var ready = false
            for _ in 0..<80 {   // up to 20 seconds for the server to get it going
                // Float as soon as Apple's player can show a picture (waiting for it to be fully under way added seconds).
                if !s.isLoading, s.errorMessage == nil, let pip = standbyHandle.pip, pip.isPictureInPicturePossible { ready = true; break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard ready else { await giveUp(s); return }
            // Line the two up to within half a second (exact to the frame meant another trip to the server), then
            // swap the sound and float.
            let half = CMTime(seconds: 0.5, preferredTimescale: 600)
            _ = await s.player.seek(to: CMTime(seconds: m.currentTime, preferredTimescale: 600),
                                    toleranceBefore: half, toleranceAfter: half)
            m.player.pause()
            s.player.isMuted = false
            PiPSession.shared.register(model: s, request: req, handle: standbyHandle, dismiss: { dismiss() })
            PiPSession.shared.startedByButton = true
            standbyHandle.pip?.startPictureInPicture()
            try? await Task.sleep(for: .seconds(2))
            if !PiPSession.shared.isFloating {   // iOS said no: carry on in the engine as if nothing happened
                m.player.play()
                await giveUp(s)
            }
        }
    }

    private func giveUp(_ s: PlayerModel) async {
        PiPSession.shared.unregister(s)
        await s.stop()
        standby = nil
        withAnimation { poppingOut = false }
    }
}
#endif // os(iOS)
#endif // Libmpv

enum EngineAvailability {
    #if canImport(Libmpv)
    static let available = true
    #else
    static let available = false
    #endif
}
