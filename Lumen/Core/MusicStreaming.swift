import Foundation
import Network
import Observation

/// How good music sounds when it isn't already saved on the device. Separate choices for Wi‑Fi and cellular.
enum MusicQuality: String, CaseIterable, Identifiable {
    case auto, lossless, high, normal, saver

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: "Automatic"
        case .lossless: "Lossless"
        case .high: "High"
        case .normal: "Normal"
        case .saver: "Data Saver"
        }
    }

    /// One line for pickers.
    var detail: String {
        switch self {
        case .auto: "Matches your signal"
        case .lossless: "Original files"
        case .high: "256 kbps"
        case .normal: "128 kbps"
        case .saver: "64 kbps"
        }
    }

    /// Kilobits per second the server converts to, or nil for the untouched original.
    var kbps: Int? {
        switch self {
        case .high: 256
        case .normal: 128
        case .saver: 64
        case .lossless, .auto: nil
        }
    }

    /// Higher is better sounding (and bigger).
    var rank: Int {
        switch self {
        case .lossless: 4
        case .high: 3
        case .normal: 2
        case .saver: 1
        case .auto: 0
        }
    }

    /// Fixed levels, best first.
    static let levels: [MusicQuality] = [.lossless, .high, .normal, .saver]

    func lowered(by steps: Int) -> MusicQuality {
        guard steps > 0, let i = Self.levels.firstIndex(of: self) else { return self }
        return Self.levels[min(Self.levels.count - 1, i + steps)]
    }
}

/// Music streaming choices and what the network is doing right now.
@MainActor @Observable
final class MusicStreaming {
    static let shared = MusicStreaming()

    var wifiQuality: MusicQuality {
        didSet { UserDefaults.standard.set(wifiQuality.rawValue, forKey: "huefin.music.wifi") }
    }
    var cellularQuality: MusicQuality {
        didSet { UserDefaults.standard.set(cellularQuality.rawValue, forKey: "huefin.music.cellular") }
    }
    /// The quality songs download at (Downloads, albums and playlists you save). Original keeps the file untouched.
    var downloadQuality: MusicQuality {
        didSet { UserDefaults.standard.set(downloadQuality.rawValue, forKey: "huefin.music.download") }
    }
    /// Most room the music cache may take, in megabytes.
    var cacheLimitMB: Int {
        didSet { UserDefaults.standard.set(cacheLimitMB, forKey: "huefin.music.cacheMB"); MusicCache.shared.trim() }
    }
    /// Save favorites, most played and recently played songs automatically (on Wi‑Fi).
    var smartCache: Bool {
        didSet { UserDefaults.standard.set(smartCache, forKey: "huefin.music.smart") }
    }

    private(set) var onCellular = false
    /// Connected through the away-from-home address: the home internet's upload is the limit, however fast
    /// the Wi‑Fi here is, so music follows the "Away from home" (cellular) choice and saves ahead for longer.
    var awayFromHome = false
    private(set) var lowDataMode = false
    private(set) var isOnline = true
    /// Last measured speed to the server (bits per second), from the app's connection check.
    var measuredBitrate: Int?
    /// How many levels below the chosen quality we've dropped because the signal struggled.
    private(set) var stepDown = 0
    /// Converted streams use HLS (seekable mid-song); if the server's HLS audio doesn't play, use a plain stream.
    @ObservationIgnored var hlsWorks = true

    /// Called when the connection comes back after being lost.
    @ObservationIgnored var onBackOnline: (() -> Void)?
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        let d = UserDefaults.standard
        wifiQuality = d.string(forKey: "huefin.music.wifi").flatMap(MusicQuality.init) ?? .lossless
        cellularQuality = d.string(forKey: "huefin.music.cellular").flatMap(MusicQuality.init) ?? .auto
        let dl = d.string(forKey: "huefin.music.download").flatMap(MusicQuality.init) ?? .lossless
        downloadQuality = dl == .auto ? .lossless : dl
        #if os(tvOS)
        cacheLimitMB = d.object(forKey: "huefin.music.cacheMB") as? Int ?? 500
        smartCache = false
        #else
        cacheLimitMB = d.object(forKey: "huefin.music.cacheMB") as? Int ?? 2048
        smartCache = d.object(forKey: "huefin.music.smart") as? Bool ?? true
        #endif
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let expensive = path.isExpensive
            let constrained = path.isConstrained
            Task { @MainActor [weak self] in self?.update(online: online, expensive: expensive, constrained: constrained) }
        }
        monitor.start(queue: DispatchQueue(label: "huefin.music.network"))
    }

    private func update(online: Bool, expensive: Bool, constrained: Bool) {
        let wasOnline = isOnline
        // A different kind of network: give the chosen quality a fresh try.
        if expensive != onCellular { stepDown = 0 }
        onCellular = expensive
        lowDataMode = constrained
        isOnline = online
        if online && !wasOnline {
            stepDown = 0
            onBackOnline?()
        }
    }

    /// The quality to fetch songs at right now.
    var quality: MusicQuality {
        let chosen = (onCellular || awayFromHome) ? cellularQuality : wifiQuality
        var q = chosen
        if chosen == .auto {
            if lowDataMode {
                q = .saver
            } else if let m = measuredBitrate {
                q = (m >= 20_000_000 && !onCellular) ? .lossless : m >= 3_000_000 ? .high : m >= 800_000 ? .normal : .saver
            } else {
                q = onCellular ? .normal : .high
            }
        }
        return q.lowered(by: stepDown)
    }

    /// The quality the smart cache saves at: what you'd hear on cellular, so saved songs are small.
    var cacheQuality: MusicQuality {
        cellularQuality == .auto ? .high : cellularQuality
    }

    /// The signal is struggling: drop one level. Returns false if already at the lowest.
    func stepDownForWeakSignal() -> Bool {
        guard quality != .saver else { return false }
        stepDown += 1
        return true
    }

    /// Several minutes without trouble: try one level better again.
    func signalSteady() {
        if stepDown > 0 { stepDown -= 1 }
    }

    // MARK: Addresses

    /// For playing while it downloads. Converted streams use HLS so seeking works mid-song.
    func streamURL(client: JellyfinClient, itemId: String, quality: MusicQuality) -> URL {
        guard let kbps = quality.kbps else { return client.audioURL(itemId: itemId) }
        guard hlsWorks else {
            return client.url("Audio/\(itemId)/universal", query: [
                "UserId": client.userId, "DeviceId": JellyfinClient.deviceId,
                "MaxStreamingBitrate": String(kbps * 1000), "AudioBitRate": String(kbps * 1000),
                "Container": "mp3,aac,m4a,m4b",
                "TranscodingContainer": "mp3", "TranscodingProtocol": "http", "AudioCodec": "mp3",
                "ApiKey": client.accessToken,
            ])
        }
        return client.url("Audio/\(itemId)/universal", query: [
            "UserId": client.userId, "DeviceId": JellyfinClient.deviceId,
            "MaxStreamingBitrate": String(kbps * 1000), "AudioBitRate": String(kbps * 1000),
            "Container": "mp3,aac,m4a,m4b",
            "TranscodingContainer": "ts", "TranscodingProtocol": "hls", "AudioCodec": "aac",
            "ApiKey": client.accessToken,
        ])
    }

    /// For saving a whole song to the device (one plain file).
    func fileURL(client: JellyfinClient, itemId: String, quality: MusicQuality) -> URL {
        guard let kbps = quality.kbps else { return client.audioURL(itemId: itemId) }
        return client.url("Audio/\(itemId)/universal", query: [
            "UserId": client.userId, "DeviceId": JellyfinClient.deviceId,
            "MaxStreamingBitrate": String(kbps * 1000), "AudioBitRate": String(kbps * 1000),
            "Container": "mp3,aac,m4a,m4b",
            "TranscodingContainer": MusicCache.shared.useMP3 ? "mp3" : "aac", "TranscodingProtocol": "http",
            "AudioCodec": MusicCache.shared.useMP3 ? "mp3" : "aac",
            "ApiKey": client.accessToken,
        ])
    }
}

/// Songs saved on the device so music keeps playing through dead zones: the next few in the queue, and
/// (on Wi‑Fi) your favorites and most played. Oldest-used songs are removed when it's full.
@MainActor @Observable
final class MusicCache {
    static let shared = MusicCache()

    /// Room used right now, in bytes (shown in Settings).
    private(set) var usedBytes: Int64 = 0
    /// Songs that must not be removed while trimming (what's playing and coming up).
    @ObservationIgnored var keep: Set<String> = []
    /// Converted AAC files didn't play on this device: save converted songs as MP3 instead.
    @ObservationIgnored var useMP3 = UserDefaults.standard.bool(forKey: "huefin.music.mp3")

    @ObservationIgnored private let dir: URL
    @ObservationIgnored private var inFlight: [String: Task<URL?, Never>] = [:]
    @ObservationIgnored private var queueTask: Task<Void, Never>?
    @ObservationIgnored private var smartTask: Task<Void, Never>?

    private init() {
        let fm = FileManager.default
        #if os(tvOS)
        let base = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #else
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        #endif
        var d = base.appendingPathComponent("HuefinMusic", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? d.setResourceValues(values)
        dir = d
        usedBytes = files().reduce(0) { $0 + $1.size }
    }

    private struct Saved {
        let url: URL
        let itemId: String
        let quality: MusicQuality
        let size: Int64
        let used: Date
    }

    /// Files are named "<item id>.<quality>.<ext>".
    private func files() -> [Saved] {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)) ?? []
        return urls.compactMap { url in
            let parts = url.lastPathComponent.split(separator: ".")
            guard parts.count >= 3, let q = MusicQuality(rawValue: String(parts[1])) else { return nil }
            let v = try? url.resourceValues(forKeys: Set(keys))
            return Saved(url: url, itemId: String(parts[0]), quality: q, size: Int64(v?.fileSize ?? 0),
                         used: v?.contentModificationDate ?? .distantPast)
        }
    }

    /// The best saved copy of a song, if there is one.
    func saved(_ itemId: String) -> (url: URL, quality: MusicQuality)? {
        let prefix = itemId + "."
        let urls = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        var best: (URL, MusicQuality)?
        for url in urls where url.lastPathComponent.hasPrefix(prefix) {
            let parts = url.lastPathComponent.split(separator: ".")
            guard parts.count >= 3, let q = MusicQuality(rawValue: String(parts[1])) else { continue }
            if best == nil || q.rank > best!.1.rank { best = (url, q) }
        }
        return best.map { (url: $0.0, quality: $0.1) }
    }

    /// The saved copy to play instead of streaming: good enough for now, or any copy when the signal can't do better.
    func playable(_ itemId: String) -> (url: URL, quality: MusicQuality)? {
        guard let s = saved(itemId) else { return nil }
        let net = MusicStreaming.shared
        let wanted = net.quality
        // A song saved ahead for this queue always plays: that's what it was saved for. Turning it down because the
        // quality you'd want right now is higher meant streaming it from scratch, a long pause between songs.
        guard keep.contains(itemId) || s.quality.rank >= wanted.rank || !net.isOnline || net.onCellular || net.stepDown > 0
        else { return nil }
        touch(s.url)
        return s
    }

    func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    /// A saved copy failed to play: remove it so it's fetched again.
    func discard(_ url: URL) {
        if url.pathExtension == "aac" && !useMP3 {
            useMP3 = true
            UserDefaults.standard.set(true, forKey: "huefin.music.mp3")
        }
        try? FileManager.default.removeItem(at: url)
        refreshSize()
    }

    /// Save a song at this quality (does nothing if a copy that good is already saved).
    @discardableResult
    func fetch(_ item: BaseItem, quality: MusicQuality, client: JellyfinClient) async -> URL? {
        if let s = saved(item.id), s.quality.rank >= quality.rank { return s.url }
        if let running = inFlight[item.id] { return await running.value }
        let source = MusicStreaming.shared.fileURL(client: client, itemId: item.id, quality: quality)
        let auth = client.authorizationHeader
        let container = item.mediaSources?.first?.container
        let itemId = item.id
        let dir = dir
        let task = Task<URL?, Never>.detached(priority: .utility) {
            var req = URLRequest(url: source)
            req.setValue(auth, forHTTPHeaderField: "Authorization")
            req.timeoutInterval = 60
            guard let result = try? await URLSession.shared.download(for: req),
                  let http = result.1 as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let tmp = result.0
            let ext = MusicCache.fileExtension(mime: http.mimeType, container: container)
            let dest = dir.appendingPathComponent("\(itemId).\(quality.rawValue).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            do { try FileManager.default.moveItem(at: tmp, to: dest) } catch { return nil }
            return dest
        }
        inFlight[item.id] = task
        let result = await task.value
        inFlight[item.id] = nil
        if let result {
            // Keep only the best copy of each song.
            for f in files() where f.itemId == item.id && f.url != result && f.quality.rank <= quality.rank {
                try? FileManager.default.removeItem(at: f.url)
            }
            trim()
        }
        return result
    }

    nonisolated private static func fileExtension(mime: String?, container: String?) -> String {
        switch (mime ?? "").lowercased() {
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/aac", "audio/x-aac", "audio/aacp": return "aac"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": return "m4a"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/wav", "audio/x-wav", "audio/wave": return "wav"
        case "audio/aiff", "audio/x-aiff": return "aiff"
        default:
            let c = (container ?? "").lowercased().split(separator: ",").first.map(String.init) ?? ""
            return ["mp3", "aac", "m4a", "m4b", "flac", "wav", "aiff", "alac"].contains(c) ? (c == "alac" ? "m4a" : c) : "mp3"
        }
    }

    /// Load ahead: save these songs one after another (replaces any earlier load-ahead that hasn't finished).
    func loadAhead(_ items: [BaseItem], client: JellyfinClient) {
        queueTask?.cancel()
        // Skipping songs used to leave every earlier download running, all at once on the same connection.
        let wanted = Set(items.map(\.id))
        for (id, task) in inFlight where !wanted.contains(id) {
            task.cancel()
            inFlight[id] = nil
        }
        guard !items.isEmpty else { return }
        let quality = MusicStreaming.shared.quality
        queueTask = Task {
            for item in items where !item.isAudiobook {
                guard !Task.isCancelled, MusicStreaming.shared.isOnline else { return }
                await fetch(item, quality: quality, client: client)
            }
        }
    }

    /// Remove the least recently played songs until the cache fits its size limit.
    func trim() {
        let limit = Int64(MusicStreaming.shared.cacheLimitMB) * 1_048_576
        var all = files().sorted { $0.used < $1.used }
        var total = all.reduce(0) { $0 + $1.size }
        while total > limit, let i = all.firstIndex(where: { !keep.contains($0.itemId) }) {
            try? FileManager.default.removeItem(at: all[i].url)
            total -= all[i].size
            all.remove(at: i)
        }
        usedBytes = total
    }

    func refreshSize() { usedBytes = files().reduce(0) { $0 + $1.size } }

    func clear() {
        queueTask?.cancel()
        smartTask?.cancel()
        for f in files() where !keep.contains(f.itemId) { try? FileManager.default.removeItem(at: f.url) }
        refreshSize()
    }

    /// On Wi‑Fi, save your favorites, most played and recently played songs (at most every 6 hours).
    func smartFill(client: JellyfinClient) {
        let net = MusicStreaming.shared
        // Home Wi‑Fi only: away from home it competed with the song you were listening to.
        guard net.smartCache, net.isOnline, !net.onCellular, !net.awayFromHome, !net.lowDataMode, smartTask == nil else { return }
        let last = UserDefaults.standard.double(forKey: "huefin.music.smartAt")
        guard Date().timeIntervalSince1970 - last > 6 * 3600 else { return }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "huefin.music.smartAt")
        let quality = net.cacheQuality
        smartTask = Task {
            defer { smartTask = nil }
            async let fav = client.songs(parentId: nil, sortBy: "Random", filters: "IsFavorite", limit: 60)
            async let most = client.songs(parentId: nil, sortBy: "PlayCount", limit: 60)
            async let recent = client.songs(parentId: nil, sortBy: "DatePlayed", filters: "IsPlayed", limit: 60)
            var seen = Set<String>()
            let songs = (await fav + most + recent).filter { seen.insert($0.id).inserted && !$0.isAudiobook }
            let room = Int64(net.cacheLimitMB) * 1_048_576 * 8 / 10   // leave space for load-ahead
            for song in songs {
                guard !Task.isCancelled, net.isOnline, !net.onCellular, !net.awayFromHome, usedBytes < room else { return }
                await fetch(song, quality: quality, client: client)
            }
        }
    }
}
