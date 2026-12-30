import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// One slot in the queue (the same song can appear twice).
struct QueueEntry: Identifiable, Equatable {
    let id = UUID()
    let item: BaseItem
    /// Spoken by the DJ before this track starts.
    var intro: String? = nil
    /// You added it (Play Next / Add to Queue): it plays before the rest of the album or playlist.
    var added = false

    static func == (a: QueueEntry, b: QueueEntry) -> Bool { a.id == b.id }
}

/// An endless source of music (DJ, genre radio, artist radio…). Refills the queue as it runs low.
struct Station {
    let name: String
    /// Returns more entries to append; gets the ids already queued/played so it can avoid repeats.
    let refill: @MainActor (JellyfinClient, Set<String>) async -> [QueueEntry]
}

/// Background music & audiobook playback with a queue, stations, DJ voice, lock-screen controls and
/// server progress reporting.
@MainActor @Observable
final class AudioPlayer {
    static let shared = AudioPlayer()

    private(set) var queue: [QueueEntry] = []
    private(set) var index = 0
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var rate: Float = 1
    private(set) var station: Station?
    /// What the DJ said for the current set (shown on Now Playing).
    private(set) var djLine: String?
    /// How the current song is being heard when it isn't the untouched original (nil = original quality).
    private(set) var playingQuality: MusicQuality?
    /// The current song plays from a copy saved on this device.
    private(set) var playingSaved = false
    /// A short note when the connection is struggling ("Reconnecting…", "Offline · playing saved songs").
    private(set) var connectionNote: String?
    var showNowPlaying = false

    enum RepeatMode { case off, all, one }
    private(set) var repeatMode: RepeatMode = .off
    /// Upcoming songs are in a shuffled order (the original order is kept so it can be put back).
    private(set) var isShuffled = false
    @ObservationIgnored private var unshuffledOrder: [UUID] = []
    /// Hearts changed this session, so the button updates right away.
    private var favoriteOverrides: [String: Bool] = [:]
    var djVoiceEnabled: Bool = UserDefaults.standard.object(forKey: "lumen.djVoice") as? Bool ?? true

    var current: BaseItem? { queue.indices.contains(index) ? queue[index].item : nil }
    var upcoming: [QueueEntry] { queue.indices.contains(index + 1) ? Array(queue[(index + 1)...]) : [] }
    var isAudiobook: Bool { current?.isAudiobook == true }
    var hasNext: Bool { index + 1 < queue.count || station != nil || (repeatMode == .all && !queue.isEmpty) }

    /// A queue player, so the next song can be loaded before this one ends and follow it without a pause.
    @ObservationIgnored private let player = AVQueuePlayer()
    /// The player item of the song in `current` (the queue player moves on to the next one by itself).
    @ObservationIgnored private var activeItem: AVPlayerItem?
    /// The next song, already loaded behind the current one.
    @ObservationIgnored private var preloaded: Preloaded?
    /// Watches the queue player move on to the preloaded song.
    @ObservationIgnored private var currentItemWatch: NSKeyValueObservation?
    /// Where the song was when Next was pressed, for the "stopped" report of a song left early.
    @ObservationIgnored private var skippedAt: Double?

    private struct Built {
        let playerItem: AVPlayerItem
        let streaming: Bool
        let saved: Bool
        let quality: MusicQuality?
        let file: URL?
    }

    private struct Preloaded {
        let built: Built
        let entryId: UUID
    }
    @ObservationIgnored private var client: JellyfinClient?
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var lastReport = Date.distantPast
    @ObservationIgnored private var artwork: MPMediaItemArtwork?
    @ObservationIgnored private var commandsInstalled = false
    @ObservationIgnored private var playedIds = Set<String>()
    @ObservationIgnored private var refilling = false
    @ObservationIgnored private var djSpeaking = false
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    /// The current song is coming over the network (not a file on this device).
    @ObservationIgnored private var streaming = false
    @ObservationIgnored private var stallStart: Date?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var retryDelay: Double = 2
    @ObservationIgnored private var steadySince = Date()
    @ObservationIgnored private var currentFile: URL?
    @ObservationIgnored private var aheadTask: Task<Void, Never>?
    @ObservationIgnored private var lastRouteCheck = Date.distantPast
    /// Asks the app to re-check which server address works (home or away).
    @ObservationIgnored var onNeedRoute: (() -> Void)?

    private init() {
        player.automaticallyWaitsToMinimizeStalling = true
        // Stop at the end of a song, like a plain player, unless the next one is loaded behind it (then it moves on
        // by itself, with no pause in between).
        player.actionAtItemEnd = .pause
        currentItemWatch = player.observe(\.currentItem, options: [.new]) { [weak self] player, _ in
            let now = player.currentItem
            Task { @MainActor [weak self] in
                guard let self, let now, let p = self.preloaded, now === p.built.playerItem else { return }
                self.handOver(to: p)
            }
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600),
                                                      queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.tick() }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                             object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                guard let self, let item, item === self.activeItem else { return }
                await self.songEnded(item)
            }
        }
        NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                guard let self, let item, item === self.activeItem else { return }
                self.recover()
            }
        }
        // Signal back: carry on right away instead of waiting for the next retry.
        MusicStreaming.shared.onBackOnline = { [weak self] in
            Task { @MainActor [weak self] in self?.retryNow() }
        }
    }

    /// The app found a better server address (or signed in again): use it for what comes next.
    func updateClient(_ client: JellyfinClient) {
        self.client = client
    }

    func setDJVoice(_ on: Bool) {
        djVoiceEnabled = on
        dropPreloaded()
        UserDefaults.standard.set(on, forKey: "lumen.djVoice")
    }

    // MARK: Starting playback

    func play(_ items: [BaseItem], startAt start: Int = 0, shuffle: Bool = false, client: JellyfinClient?) {
        play(entries: items.filter(\.isAudio).map { QueueEntry(item: $0) }, startAt: start, shuffle: shuffle,
             station: nil, client: client)
    }

    func play(station: Station, client: JellyfinClient) async {
        self.client = client
        stopSpeech()
        await DJVoice.shared.connect(client)
        let first = await station.refill(client, [])
        guard !first.isEmpty else { return }
        // Start making the first line now; the music starts right away under it (no waiting on the voice).
        if djVoiceEnabled, let intro = first.first?.intro, DJVoice.shared.active != .iPhone {
            DJVoice.shared.prefetch(intro)
        }
        play(entries: first, startAt: 0, shuffle: false, station: station, client: client)
    }

    private func play(entries: [QueueEntry], startAt start: Int, shuffle: Bool, station: Station?, client: JellyfinClient?) {
        guard !entries.isEmpty else { return }
        if let client { self.client = client }
        var list = entries
        var startIndex = min(max(0, start), list.count - 1)
        if shuffle { list.shuffle(); startIndex = 0 }
        if current != nil { Task { await report(stopped: true) } }
        stopSpeech()
        self.station = station
        playedIds = []
        queue = list
        isShuffled = false
        index = startIndex
        installCommands()
        try? AVAudioSession.sharedInstance().setActive(true)
        let first = list[startIndex].item
        loadCurrent(startAt: first.isAudiobook ? Double(first.resumeTicks) / 10_000_000 : 0)
    }

    // MARK: Building the queue

    /// Where your added songs end: right after the current song and the songs you added before.
    private var endOfAdded: Int {
        var i = index + 1
        while queue.indices.contains(i), queue[i].added { i += 1 }
        return i
    }

    /// Insert right after the current song (ahead of songs added earlier).
    func playNext(_ items: [BaseItem], client: JellyfinClient?) {
        let entries = items.filter(\.isAudio).map { QueueEntry(item: $0, added: true) }
        guard !entries.isEmpty else { return }
        if current == nil { play(entries: entries, startAt: 0, shuffle: false, station: nil, client: client); return }
        queue.insert(contentsOf: entries, at: min(index + 1, queue.count))
        syncPreloaded()
    }

    /// Add to your queue: after the current song and anything you added before it, but before the rest of the
    /// album or playlist that's playing (that carries on once your songs are done), like Apple Music and Spotify.
    func addToQueue(_ items: [BaseItem], client: JellyfinClient?) {
        let entries = items.filter(\.isAudio).map { QueueEntry(item: $0, added: true) }
        guard !entries.isEmpty else { return }
        if current == nil { play(entries: entries, startAt: 0, shuffle: false, station: nil, client: client); return }
        queue.insert(contentsOf: entries, at: min(endOfAdded, queue.count))
        syncPreloaded()
    }

    /// Remove upcoming entries (offsets are within `upcoming`).
    func removeUpcoming(at offsets: IndexSet) {
        queue.remove(atOffsets: IndexSet(offsets.map { $0 + index + 1 }))
        syncPreloaded()
    }

    /// Reorder upcoming entries (offsets are within `upcoming`).
    func moveUpcoming(from source: IndexSet, to destination: Int) {
        var up = upcoming
        up.move(fromOffsets: source, toOffset: destination)
        queue = Array(queue[...index]) + up
        syncPreloaded()
    }

    func clearUpcoming() {
        guard queue.indices.contains(index) else { return }
        queue = Array(queue[...index])
        station = nil
        syncPreloaded()
    }

    func endStation() { station = nil }

    // MARK: Shuffle, repeat and hearts

    func toggleShuffle() {
        guard queue.indices.contains(index) else { return }
        let head = Array(queue[...index])
        if isShuffled {
            // Back to the original order for whatever is still to come.
            let up = upcoming
            let rank = Dictionary(uniqueKeysWithValues: unshuffledOrder.enumerated().map { ($1, $0) })
            queue = head + up.sorted { (rank[$0.id] ?? Int.max) < (rank[$1.id] ?? Int.max) }
            isShuffled = false
        } else {
            unshuffledOrder = queue.map(\.id)
            // Songs you added stay first, in your order; the rest shuffles.
            let up = upcoming
            queue = head + up.filter(\.added) + up.filter { !$0.added }.shuffled()
            isShuffled = true
        }
        syncPreloaded()
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        dropPreloaded()
    }

    func isFavorite(_ item: BaseItem) -> Bool { favoriteOverrides[item.id] ?? item.userData?.isFavorite ?? false }

    func toggleFavorite(_ item: BaseItem) {
        let on = !isFavorite(item)
        favoriteOverrides[item.id] = on
        guard let client else { return }
        Task {
            if await client.setFavorite(item.id, on) == false { self.favoriteOverrides[item.id] = !on }
        }
    }

    // MARK: Transport

    func togglePlay() {
        if djSpeaking { stopSpeech() }
        if player.timeControlStatus == .paused { player.playImmediately(atRate: rate) } else { player.pause() }
        tick()
        Task { await report() }
    }

    func pause() {
        player.pause()
        tick()
    }

    func next() {
        // Tell the server in the background: waiting for it made skipping slow away from home.
        if let item = current {
            let spot = currentTime
            Task { await report(stopped: true, item: item, position: spot) }
        }
        stopSpeech()
        Task { await advance(userSkipped: true) }
    }

    func previous() {
        if currentTime > 4 || index == 0 { seek(to: 0); return }
        Task { await report(stopped: true) }
        stopSpeech()
        index -= 1
        loadCurrent(startAt: 0, allowIntro: false)
    }

    func jump(to entry: QueueEntry) {
        guard let i = queue.firstIndex(of: entry) else { return }
        Task { await report(stopped: true) }
        stopSpeech()
        index = i
        loadCurrent(startAt: 0, allowIntro: false)
    }

    func skip(by seconds: Double) { seek(to: max(0, min(duration, currentTime + seconds))) }

    func seek(to seconds: Double) {
        currentTime = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        updateNowPlaying()
    }

    func setRate(_ r: Float) {
        rate = r
        if isPlaying { player.rate = r }
        updateNowPlaying()
    }

    func stop() {
        guard current != nil else { return }
        Task { await report(stopped: true) }
        stopSpeech()
        retryTask?.cancel()
        retryTask = nil
        connectionNote = nil
        player.pause()
        preloaded = nil
        activeItem = nil
        player.removeAllItems()
        queue = []
        index = 0
        station = nil
        djLine = nil
        isPlaying = false
        showNowPlaying = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        removeCommands()
    }

    // MARK: Internals

    private func advance(userSkipped: Bool = false) async {
        if repeatMode == .one, !userSkipped, queue.indices.contains(index) {
            loadCurrent(startAt: 0, allowIntro: false)
            return
        }
        // Only wait for a station to top up when there's nothing left to play; otherwise start the next song now
        // (loadCurrent tops the station up in the background).
        if index + 1 >= queue.count { await refillIfNeeded() }
        if index + 1 >= queue.count, repeatMode == .all, station == nil, !queue.isEmpty {
            index = 0
            loadCurrent(startAt: 0, allowIntro: false)
            return
        }
        // The queue player already moved on to the preloaded song (a hand-over still on its way): catch up first,
        // so a quick second Next skips from the right song.
        if let p = preloaded, player.currentItem === p.built.playerItem, player.currentItem !== activeItem {
            handOver(to: p)
        }
        if index + 1 < queue.count, let p = preloaded, queue[index + 1].id == p.entryId,
           player.items().contains(where: { $0 === p.built.playerItem }), player.currentItem === activeItem {
            // The next song is already loaded behind this one: move on to it (the watcher catches up).
            skippedAt = currentTime
            player.advanceToNextItem()
            return
        }
        if index + 1 < queue.count {
            // No signal: skip ahead to the next song that's saved on this device.
            if !MusicStreaming.shared.isOnline, let saved = nextSavedIndex(after: index), saved != index + 1 {
                index = saved
                connectionNote = "Offline · playing saved songs"
            } else {
                index += 1
            }
            loadCurrent(startAt: 0)
        } else {
            player.pause()
            tick()
        }
    }

    /// Keep stations endless: top up when only a few songs are left.
    private func refillIfNeeded() async {
        guard let station, let client, !refilling, queue.count - index <= 3 else { return }
        refilling = true
        defer { refilling = false }
        let exclude = playedIds.union(queue.map(\.item.id))
        let more = await station.refill(client, exclude)
        if djVoiceEnabled { more.compactMap(\.intro).forEach { DJVoice.shared.prefetch($0) } }
        queue.append(contentsOf: more)
    }

    /// The player item for a song: a downloaded file, a copy saved ahead, or a stream at the quality for right now.
    private func makeItem(for item: BaseItem) -> Built? {
        let net = MusicStreaming.shared
        let asset: AVURLAsset
        let built: (streaming: Bool, saved: Bool, quality: MusicQuality?, file: URL?)
        if let local = DownloadManager.shared.localFile(for: item.id) {
            asset = AVURLAsset(url: local)                       // downloaded: plays offline
            built = (false, true, nil, nil)
        } else if !item.isAudiobook, let saved = MusicCache.shared.playable(item.id) {
            asset = AVURLAsset(url: saved.url)                   // saved ahead of time: no signal needed
            built = (false, true, saved.quality == .lossless ? nil : saved.quality, saved.url)
        } else if let client {
            // Audiobooks stay untouched (long files, exact resume points); music follows the quality settings.
            let quality: MusicQuality = item.isAudiobook ? .lossless : net.quality
            asset = AVURLAsset(url: net.streamURL(client: client, itemId: item.id, quality: quality), options: [
                "AVURLAssetHTTPHeaderFieldsKey": ["Authorization": client.authorizationHeader],
            ])
            built = (true, false, quality == .lossless ? nil : quality, nil)
        } else {
            return nil
        }
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.audioTimePitchAlgorithm = .timeDomain   // natural voice at 1.5×/2×
        // Hold more music in memory on the go, so short dead zones pass unnoticed.
        playerItem.preferredForwardBufferDuration = (net.onCellular || net.awayFromHome) ? 60 : 0
        return Built(playerItem: playerItem, streaming: built.streaming, saved: built.saved,
                     quality: built.quality, file: built.file)
    }

    private func use(_ built: Built) {
        activeItem = built.playerItem
        streaming = built.streaming
        playingSaved = built.saved
        playingQuality = built.quality
        currentFile = built.file
    }

    /// Starts the current queue entry. `resume` picks the song back up after a connection problem (same spot,
    /// no DJ, no new "started playing" report).
    private func loadCurrent(startAt seconds: Double, allowIntro: Bool = true, resume: Bool = false) {
        guard queue.indices.contains(index) else { return }
        let entry = queue[index]
        playedIds.insert(entry.item.id)
        retryTask?.cancel()
        retryTask = nil
        stallStart = nil
        guard let built = makeItem(for: entry.item) else { return }
        preloaded = nil
        skippedAt = nil
        player.actionAtItemEnd = .pause
        player.removeAllItems()
        player.insert(built.playerItem, after: nil)
        use(built)
        if seconds > 1 { player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600)) }
        started(entry, at: seconds, allowIntro: allowIntro, resume: resume)
    }

    /// The song in `queue[index]` is now in the player: show it, report it, save ahead, DJ intro.
    private func started(_ entry: QueueEntry, at seconds: Double, allowIntro: Bool, resume: Bool) {
        let item = entry.item
        let net = MusicStreaming.shared
        currentTime = seconds
        prepareAhead()
        if resume {
            player.playImmediately(atRate: rate)
            tick()
            return
        }
        connectionNote = net.isOnline ? nil : connectionNote
        duration = item.runTimeTicks.map { Double($0) / 10_000_000 } ?? 0
        artwork = nil
        if commandsInstalled { refreshCommandAvailability() }
        loadArtwork(for: item)
        Task { await report(started: true) }

        // The DJ's line shows while it's being said, then goes away; songs without an intro show none.
        djLine = entry.intro.map(DJVoice.display)
        if allowIntro, djVoiceEnabled, let intro = entry.intro {
            // Radio style: the song starts quietly under the DJ, then comes up.
            player.volume = 0.18
            player.playImmediately(atRate: rate)
            djSpeaking = true
            Task {
                await DJVoice.shared.say(intro)
                guard self.current?.id == item.id else { return }
                self.djSpeaking = false
                self.fadeVolume(to: 1)
                try? await Task.sleep(for: .seconds(1.5))
                if self.current?.id == item.id { self.djLine = nil }
            }
        } else {
            player.volume = 1
            player.playImmediately(atRate: rate)
            if djLine != nil {
                // Voice off: leave the line up long enough to read, then clear it.
                Task {
                    try? await Task.sleep(for: .seconds(12))
                    if self.current?.id == item.id { self.djLine = nil }
                }
            }
        }
        tick()
        Task { await refillIfNeeded() }
    }

    // MARK: One song into the next

    /// A song played to its end. If the next one is loaded behind it, the queue player moves on by itself and the
    /// watcher on `currentItem` catches up (handOver); this only steps in when it didn't.
    private func songEnded(_ ended: AVPlayerItem) async {
        if let p = preloaded, queue.indices.contains(index + 1), queue[index + 1].id == p.entryId, repeatMode != .one {
            if player.currentItem === p.built.playerItem { handOver(to: p); return }
            if player.items().contains(where: { $0 === p.built.playerItem }) {
                // Give the queue player a moment to move on by itself; nudge it if it hasn't.
                try? await Task.sleep(for: .milliseconds(300))
                guard activeItem === ended else { return }          // handed over meanwhile
                if player.currentItem === ended { player.advanceToNextItem() }
                if player.currentItem === p.built.playerItem, preloaded != nil { handOver(to: p) }
                if activeItem !== ended { return }
            }
        }
        dropPreloaded()
        let endedItem = current
        let endedAt = Self.length(of: ended) ?? endedItem?.runTimeTicks.map { Double($0) / 10_000_000 } ?? duration
        if let endedItem { Task { await report(stopped: true, item: endedItem, position: endedAt) } }
        await advance()
    }

    /// The queue player is now playing the preloaded song: make it the current one.
    private func handOver(to p: Preloaded) {
        guard preloaded != nil else { return }
        let ended = activeItem
        // The song before it failed or stopped short (not a skip): that's a connection problem, not the end.
        if skippedAt == nil, let e = ended, Self.endedEarly(e) {
            dropPreloaded(handOverIfPlaying: false)
            recover()
            return
        }
        let endedItem = current
        preloaded = nil
        player.actionAtItemEnd = .pause
        guard queue.indices.contains(index + 1), queue[index + 1].id == p.entryId else {
            // The queue changed at the last moment: play what's really next.
            Task { await advance() }
            return
        }
        let spot = ended.flatMap(Self.length(of:)) ?? endedItem?.runTimeTicks.map { Double($0) / 10_000_000 } ?? duration
        // A skip was already reported by Next.
        if skippedAt == nil, let endedItem { Task { await report(stopped: true, item: endedItem, position: spot) } }
        skippedAt = nil
        index += 1
        let entry = queue[index]
        playedIds.insert(entry.item.id)
        retryTask?.cancel()
        retryTask = nil
        stallStart = nil
        use(p.built)
        stopSpeech()
        started(entry, at: 0, allowIntro: false, resume: false)
    }

    private static func endedEarly(_ item: AVPlayerItem) -> Bool {
        if item.status == .failed { return true }
        guard let length = length(of: item) else { return false }
        let t = item.currentTime().seconds
        return t.isFinite && t < length - 2
    }

    private static func length(of item: AVPlayerItem) -> Double? {
        let d = item.duration.seconds
        return d.isFinite && d > 0 ? d : nil
    }

    /// The queue changed: if what's loaded behind this song isn't next anymore, take it out.
    private func syncPreloaded() {
        if let p = preloaded, !(queue.indices.contains(index + 1) && queue[index + 1].id == p.entryId) {
            dropPreloaded()
        }
    }

    /// Near the end of a song, load the next one behind it so it follows without a pause. (Not earlier: on a slow
    /// connection that would take bandwidth from the song playing now.) Songs with a DJ intro start the usual way.
    private func preloadNextIfNeeded() {
        syncPreloaded()
        guard preloaded == nil, let active = activeItem, player.currentItem === active, retryTask == nil,
              repeatMode != .one, !isAudiobook, player.timeControlStatus == .playing,
              duration > 0, duration - currentTime <= 20,
              queue.indices.contains(index + 1) else { return }
        let entry = queue[index + 1]
        guard !entry.item.isAudiobook, !(djVoiceEnabled && entry.intro != nil),
              let built = makeItem(for: entry.item) else { return }
        player.insert(built.playerItem, after: active)
        preloaded = Preloaded(built: built, entryId: entry.id)
        player.actionAtItemEnd = .advance
    }

    /// Take the preloaded song out. If the queue player has already moved on to it, it's the current song now:
    /// catch up instead (unless something went wrong with the song before it).
    private func dropPreloaded(handOverIfPlaying: Bool = true) {
        guard let p = preloaded else { return }
        if handOverIfPlaying, player.currentItem === p.built.playerItem, player.currentItem !== activeItem {
            handOver(to: p)
            return
        }
        preloaded = nil
        player.actionAtItemEnd = .pause
        player.remove(p.built.playerItem)
    }

    // MARK: Bad signal

    /// Save the next few songs (and this one, if it's streaming) so they play even without signal.
    /// A streaming song gets the connection to itself until it's playing (or for 8 seconds): on a slow connection,
    /// saving other songs at the same moment made the song you picked take 10–15 seconds to start.
    private func prepareAhead() {
        guard let client, !isAudiobook else { return }
        let ahead = upcoming.prefix(3).map(\.item)
        MusicCache.shared.keep = Set(([current].compactMap { $0 } + ahead).map(\.id))
        // Coming-up songs first: they matter most when you skip. This one (already streaming) last.
        let list = ahead + (streaming ? [current].compactMap { $0 } : [])
        aheadTask?.cancel()
        MusicCache.shared.loadAhead([], client: client)   // stop saving songs that are no longer coming up
        guard !list.isEmpty else { return }
        guard streaming else { MusicCache.shared.loadAhead(list, client: client); return }
        let songId = current?.id
        aheadTask = Task { [weak self] in
            for _ in 0..<16 {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, self.current?.id == songId else { return }
                if self.player.timeControlStatus == .playing, self.player.currentTime().seconds > 0.3 { break }
            }
            guard let self, !Task.isCancelled, self.current?.id == songId else { return }
            MusicCache.shared.loadAhead(list, client: client)
        }
    }

    /// The next queue entry after `i` that's saved on this device, if any.
    private func nextSavedIndex(after i: Int) -> Int? {
        guard i + 1 < queue.count else { return nil }
        return queue.indices[(i + 1)...].first { j in
            let id = queue[j].item.id
            return DownloadManager.shared.localFile(for: id) != nil || MusicCache.shared.saved(id) != nil
        }
    }

    /// The song stopped or stalled because of the connection: switch to a saved copy, a lighter stream, a working
    /// address or the next saved song, and pick up from the same spot.
    private func recover() {
        // Trouble with this song: don't let the queue player run on into the next one, or share the connection.
        dropPreloaded(handOverIfPlaying: false)
        guard let item = current, retryTask == nil else { return }
        let net = MusicStreaming.shared
        let spot = currentTime
        // A saved copy that won't play (a format this device can't handle): drop it and stream instead.
        if let file = currentFile, activeItem?.status == .failed {
            MusicCache.shared.discard(file)
            loadCurrent(startAt: spot, allowIntro: false, resume: true)
            return
        }
        // A converted stream the server couldn't send as HLS: use a plain stream from now on.
        if streaming, playingQuality != nil, activeItem?.status == .failed, net.isOnline, net.hlsWorks {
            net.hlsWorks = false
            loadCurrent(startAt: spot, allowIntro: false, resume: true)
            return
        }
        // A copy finished saving in the meantime: carry on from it.
        if streaming, !item.isAudiobook, MusicCache.shared.saved(item.id) != nil {
            loadCurrent(startAt: spot, allowIntro: false, resume: true)
            return
        }
        if !net.isOnline {
            if let next = nextSavedIndex(after: index) {
                connectionNote = "Offline · playing saved songs"
                Task { await report(stopped: true) }
                index = next
                loadCurrent(startAt: 0, allowIntro: false)
            } else {
                connectionNote = "No connection · will carry on when it's back"
                player.pause()
                scheduleRetry(at: spot)
            }
            return
        }
        if !item.isAudiobook, net.stepDownForWeakSignal() {
            connectionNote = "Weak signal · lighter stream"
            retryDelay = 0.5
        } else {
            connectionNote = "Reconnecting…"
        }
        // Maybe the other server address works better from here (at most every 30 seconds).
        if Date().timeIntervalSince(lastRouteCheck) > 30 {
            lastRouteCheck = Date()
            onNeedRoute?()
        }
        scheduleRetry(at: spot)
    }

    private func scheduleRetry(at spot: Double) {
        let delay = retryDelay
        retryDelay = min(max(retryDelay * 2, 2), 30)
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.retryTask = nil
            self.loadCurrent(startAt: spot, allowIntro: false, resume: true)
        }
    }

    /// The connection is back: retry now rather than at the next scheduled attempt.
    private func retryNow() {
        guard retryTask != nil, current != nil else { return }
        retryTask?.cancel()
        retryTask = nil
        retryDelay = 2
        loadCurrent(startAt: currentTime, allowIntro: false, resume: true)
    }

    /// Called twice a second: notices a song that failed or has been stuck buffering.
    private func watchConnection() {
        guard current != nil else { return }
        if activeItem?.status == .failed { recover(); return }
        switch player.timeControlStatus {
        case .waitingToPlayAtSpecifiedRate where streaming:
            if let since = stallStart {
                if Date().timeIntervalSince(since) > 8 { stallStart = nil; recover() }
            } else {
                stallStart = Date()
                dropPreloaded()   // stalling: give this song the whole connection
            }
        case .playing:
            stallStart = nil
            if retryTask == nil, connectionNote != nil, MusicStreaming.shared.isOnline { connectionNote = nil }
            retryDelay = 2
            // Five quiet minutes: try a step better again.
            if Date().timeIntervalSince(steadySince) > 300 {
                steadySince = Date()
                MusicStreaming.shared.signalSteady()
            }
        default:
            stallStart = nil
        }
        if player.timeControlStatus != .playing && stallStart == nil { steadySince = Date() }
    }

    // MARK: DJ voice

    private func stopSpeech() {
        guard djSpeaking else { return }
        djSpeaking = false
        DJVoice.shared.stop()
        fadeVolume(to: 1)
    }

    private func fadeVolume(to target: Float) {
        fadeTask?.cancel()
        fadeTask = Task {
            let start = player.volume
            for step in 1...12 {
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled else { return }
                player.volume = start + (target - start) * Float(step) / 12
            }
        }
    }

    private func tick() {
        let t = player.currentTime().seconds
        if t.isFinite { currentTime = t }
        if let d = player.currentItem?.duration.seconds, d.isFinite, d > 0 { duration = d }
        isPlaying = player.timeControlStatus != .paused
        watchConnection()
        preloadNextIfNeeded()
        updateNowPlaying()
        if Date().timeIntervalSince(lastReport) > 10, isPlaying { Task { await report() } }
    }

    private func report(started: Bool = false, stopped: Bool = false, item someItem: BaseItem? = nil,
                        position: Double? = nil) async {
        guard let client, let item = someItem ?? current else { return }
        lastReport = Date()
        let body: [String: Any] = [
            "ItemId": item.id,
            "PositionTicks": Int64(max(0, position ?? currentTime) * 10_000_000),
            "IsPaused": !isPlaying,
            "PlayMethod": "DirectStream",
            "CanSeek": true,
        ]
        let path = started ? "Sessions/Playing" : (stopped ? "Sessions/Playing/Stopped" : "Sessions/Playing/Progress")
        await client.reportPlayback(path, body: body)
    }

    private func loadArtwork(for item: BaseItem) {
        let offlineArt = DownloadManager.shared.records[item.id]?.posterURL
        let url = offlineArt ?? client?.albumArtURL(for: item, width: 800)
        guard let url else { return }
        Task {
            guard let result = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: result.0), current?.id == item.id else { return }
            artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            updateNowPlaying()
        }
    }

    private func updateNowPlaying() {
        guard let item = current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.name ?? "Unknown",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(rate),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artist = item.artistLine { info[MPMediaItemPropertyArtist] = artist }
        if let album = item.album ?? station?.name { info[MPMediaItemPropertyAlbumTitle] = album }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func installCommands() {
        let c = MPRemoteCommandCenter.shared()
        removeCommands()
        c.playCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.togglePlay() }; return .success }
        c.pauseCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.togglePlay() }; return .success }
        c.nextTrackCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.next() }; return .success }
        c.previousTrackCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.previous() }; return .success }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.skip(by: 30) }; return .success }
        c.skipBackwardCommand.addTarget { _ in Task { @MainActor in AudioPlayer.shared.skip(by: -15) }; return .success }
        c.changePlaybackPositionCommand.addTarget { event in
            if let e = event as? MPChangePlaybackPositionCommandEvent {
                let pos = e.positionTime
                Task { @MainActor in AudioPlayer.shared.seek(to: pos) }
            }
            return .success
        }
        commandsInstalled = true
        refreshCommandAvailability()
    }

    private func refreshCommandAvailability() {
        let c = MPRemoteCommandCenter.shared()
        c.skipForwardCommand.isEnabled = isAudiobook
        c.skipBackwardCommand.isEnabled = isAudiobook
        c.nextTrackCommand.isEnabled = !isAudiobook
        c.previousTrackCommand.isEnabled = !isAudiobook
    }

    private func removeCommands() {
        let c = MPRemoteCommandCenter.shared()
        for cmd in [c.playCommand, c.pauseCommand, c.togglePlayPauseCommand, c.nextTrackCommand, c.previousTrackCommand,
                    c.skipForwardCommand, c.skipBackwardCommand, c.changePlaybackPositionCommand] as [MPRemoteCommand] {
            cmd.removeTarget(nil)
        }
        commandsInstalled = false
    }
}
