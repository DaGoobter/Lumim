import SwiftUI
import Observation
import Security
import Network

struct StoredSession: Codable {
    /// The address used to sign in (normally the remote domain).
    var serverURL: String
    var serverName: String?
    var userId: String
    var userName: String
    var token: String
    var serverId: String?
    /// The server's home-network address, used automatically when it's reachable.
    var localURL: String?
    var localURLIsManual: Bool?

    /// Identifies one user on one server.
    var key: String { (serverId ?? serverURL) + "|" + userId }
}

@MainActor @Observable
final class AppState {
    enum Route: Equatable { case local, remote }

    private(set) var session: StoredSession? = nil
    /// Every account signed in on this device (any number of users and servers).
    private(set) var accounts: [StoredSession] = []
    private(set) var client: JellyfinClient? = nil
    private(set) var route: Route = .remote
    /// Why the home address is or isn't being used (shown in Settings).
    private(set) var localStatus: String = "Checking…"

    /// Player overlays.
    var showBrightnessSlider: Bool = true
    var showVolumeSlider: Bool = true

    /// Bits per second. High by default so the server prefers untouched (direct) playback.
    var maxBitrate: Int = 200_000_000
    /// Pick the streaming quality from a quick speed test to the server (on by default).
    var autoQuality: Bool = true
    /// The last measured speed to the server, in bits per second.
    private(set) var measuredBitrate: Int? = nil
    /// What the speed test found, for Settings.
    private(set) var speedStatus: String = "Not tested yet"
    @ObservationIgnored private var lastSpeedTest: Date?
    /// The connection was too poor to even finish the speed test.
    private(set) var speedTestFailed = false
    @ObservationIgnored private var speedRetry: Task<Void, Never>?
    @ObservationIgnored private var speedTask: Task<Void, Never>?

    /// On cellular or another metered connection (Instant Play doesn't pre-load there).
    var onCellular: Bool { monitor.currentPath.isExpensive }

    /// The quality limit playback actually uses. With Automatic on, it's what the connection can carry with
    /// headroom (so big files play untouched when it can, and the server sends a lighter stream when it can't).
    var playbackBitrate: Int {
        guard autoQuality else { return maxBitrate }
        // The test couldn't finish: that's a bad connection, so start small. (It used to ask for full quality here.)
        if speedTestFailed, route == .remote { return min(maxBitrate, 3_000_000) }
        guard let m = measuredBitrate else { return maxBitrate }
        // Plenty of speed (home network): no limit, so everything plays untouched.
        if m >= 150_000_000 { return maxBitrate }
        // Never below 0.7 Mbps: with a higher minimum, video never started on a connection carrying about 1 Mbps.
        return min(maxBitrate, max(700_000, Int(Double(m) * 0.7)))
    }

    /// Speed test against the server. Runs at app open, after network changes, and at most every 10 minutes
    /// otherwise. Uses a small sample first and only downloads more on fast connections.
    func checkSpeed(force: Bool = false) {
        guard let client else { return }
        if !force, let last = lastSpeedTest, Date().timeIntervalSince(last) < 600 { return }
        speedTask?.cancel()
        speedRetry?.cancel()
        if measuredBitrate == nil { speedStatus = "Testing…" }
        let expensive = monitor.currentPath.isExpensive
        speedTask = Task { [weak self] in
            var speed: Double = 0
            do {
                speed = try await client.measureSpeed(bytes: 1_000_000)
                if speed > 8_000_000 { speed = try await client.measureSpeed(bytes: 8_000_000) }
                if speed > 80_000_000 && !expensive { speed = try await client.measureSpeed(bytes: 30_000_000) }
            } catch {
                if speed == 0 {
                    guard !Task.isCancelled else { return }
                    await MainActor.run {
                        guard let self else { return }
                        self.speedTestFailed = true
                        self.speedStatus = "Couldn't test the connection · videos start in low quality until it improves"
                        // Try again shortly, so quality comes back by itself when the connection does.
                        self.speedRetry = Task { [weak self] in
                            try? await Task.sleep(for: .seconds(30))
                            guard !Task.isCancelled else { return }
                            self?.checkSpeed(force: true)
                        }
                    }
                    return
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.speedTestFailed = false
                self.measuredBitrate = Int(speed)
                MusicStreaming.shared.measuredBitrate = Int(speed)
                self.lastSpeedTest = Date()
                self.speedStatus = Self.describe(bitrate: Int(speed))
            }
        }
    }

    static func describe(bitrate: Int) -> String {
        let mbps = Double(bitrate) / 1_000_000
        let speed = mbps >= 100 ? String(format: "%.0f Mbps", mbps) : String(format: "%.1f Mbps", mbps)
        switch mbps {
        case 150...: return "\(speed) · everything plays untouched, including 4K remuxes"
        case 60..<150: return "\(speed) · 4K plays untouched; the very largest files are lightened"
        case 25..<60: return "\(speed) · 4K web files and 1080p play untouched"
        case 10..<25: return "\(speed) · 1080p plays untouched; 4K is lightened"
        default: return "\(speed) · the server sends a lighter stream so it doesn't stutter"
        }
    }

    /// Switch to the server's local address when on the same network (faster, no internet round-trip).
    var preferLocal: Bool = true
    /// Default audio/subtitle choices. Saved here and on your Jellyfin account, so every device starts the same way.
    var trackPrefs = TrackPreferences.load() {
        didSet {
            guard trackPrefs != oldValue else { return }
            trackPrefs.save()
            if !adoptingServerPrefs, let c = client { let p = trackPrefs; Task { await TrackPrefsSync.push(p, client: c) } }
        }
    }
    @ObservationIgnored private var adoptingServerPrefs = false

    /// Takes the language choices saved on your Jellyfin account (made on any of your devices).
    func syncTrackPrefs() async {
        guard let c = client, let p = await TrackPrefsSync.pull(client: c) else { return }
        adoptingServerPrefs = true
        trackPrefs = p
        adoptingServerPrefs = false
    }

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var routeTask: Task<Void, Never>?
    @ObservationIgnored private var retriedAfterPrompt = false

    func persistSettings() {
        UserDefaults.standard.set(maxBitrate, forKey: "lumen.maxBitrate")
        UserDefaults.standard.set(autoQuality, forKey: "lumen.autoQuality")
        UserDefaults.standard.set(preferLocal, forKey: "lumen.preferLocal")
        UserDefaults.standard.set(showBrightnessSlider, forKey: "lumen.showBrightness")
        UserDefaults.standard.set(showVolumeSlider, forKey: "lumen.showVolume")
        trackPrefs.save()
    }

    init() {
        // Huefin Sharp's GPU programs, compiled in the background so the first video doesn't wait for them.
        DispatchQueue.global(qos: .utility).async { VideoUpscaler.warmUp() }
        let saved = UserDefaults.standard.integer(forKey: "lumen.maxBitrate")
        if saved > 0 { maxBitrate = saved }
        if UserDefaults.standard.object(forKey: "lumen.autoQuality") != nil {
            autoQuality = UserDefaults.standard.bool(forKey: "lumen.autoQuality")
        }
        if UserDefaults.standard.object(forKey: "lumen.showBrightness") != nil {
            showBrightnessSlider = UserDefaults.standard.bool(forKey: "lumen.showBrightness")
        }
        if UserDefaults.standard.object(forKey: "lumen.showVolume") != nil {
            showVolumeSlider = UserDefaults.standard.bool(forKey: "lumen.showVolume")
        }
        if UserDefaults.standard.object(forKey: "lumen.preferLocal") != nil {
            preferLocal = UserDefaults.standard.bool(forKey: "lumen.preferLocal")
        }
        if let data = Keychain.load("accounts"),
           let list = try? JSONDecoder().decode([StoredSession].self, from: data) {
            accounts = list
        }
        if let data = Keychain.load("session"),
           let s = try? JSONDecoder().decode(StoredSession.self, from: data),
           let url = URL(string: s.serverURL) {
            session = s
            client = JellyfinClient(baseURL: url, deviceName: UIDevice.current.name, token: s.token, userId: s.userId)
            if !accounts.contains(where: { $0.key == s.key }) {
                accounts.append(s)
                persistAccounts()
            }
        }
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor [weak self] in self?.scheduleRouteCheck() }
        }
        monitor.start(queue: DispatchQueue(label: "lumen.network-monitor"))
    }

    // MARK: Local / remote routing

    /// Re-check which address to use (after a network change or when the app comes to the foreground).
    func scheduleRouteCheck() {
        routeTask?.cancel()
        routeTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await refreshRoute()
        }
    }

    func refreshRoute() async {
        guard var s = session, let remote = URL(string: s.serverURL) else { return }

        // Learn the server's LAN address once (unless the user typed their own).
        if s.localURL == nil, s.localURLIsManual != true, let c = client,
           let addr = await c.localAddress(), !addr.isEmpty {
            s.localURL = addr
            save(s)
        }

        var target = remote
        var newRoute = Route.remote
        if !preferLocal {
            localStatus = "Off"
        } else if let l = s.localURL, let localURL = URL(string: l) {
            // If no port was typed, also try Jellyfin's default 8096.
            var candidates = [localURL]
            if localURL.port == nil, var comps = URLComponents(url: localURL, resolvingAgainstBaseURL: false) {
                comps.port = 8096
                if let withPort = comps.url { candidates.append(withPort) }
            }
            var lastProblem = "Not reachable"
            for candidate in candidates where candidate != remote {
                if let problem = await Self.probe(candidate, serverId: s.serverId) {
                    lastProblem = problem
                } else {
                    target = candidate
                    newRoute = .local
                    if candidate.absoluteString != l {
                        s.localURL = candidate.absoluteString
                        save(s)
                    }
                    break
                }
            }
            localStatus = newRoute == .local ? "Connected" : lastProblem
        } else {
            localStatus = "No home address yet"
        }

        let routeChanged = route != newRoute || client?.baseURL != target
        route = newRoute
        MusicStreaming.shared.awayFromHome = newRoute == .remote
        if client?.baseURL != target {
            client = JellyfinClient(baseURL: target, deviceName: UIDevice.current.name, token: s.token, userId: s.userId)
        }
        // How fast is it to the server from here? Decides the streaming quality when it's on Automatic.
        checkSpeed(force: routeChanged || measuredBitrate == nil)
        if let c = client { let key = s.key; Task { await ProfileLock.refreshLimit(client: c, account: key) } }
        // Back online: resume queued downloads and push any offline watch progress.
        if let client { DownloadManager.shared.attach(client: client) }
        // Music: keep the player on the working address, let it ask for a re-check when the signal struggles,
        // and (on Wi‑Fi) save favorites and most-played songs for later.
        if let client {
            AudioPlayer.shared.updateClient(client)
            if homeAddressOnly { Task { await learnRemoteAddress(from: client) } }
            AudioPlayer.shared.onNeedRoute = { [weak self] in Task { await self?.refreshRoute() } }
            MusicCache.shared.smartFill(client: client)
        }

        // The first local connection triggers iOS's "Local Network" permission prompt and may time out
        // while it's on screen, so check once more shortly after.
        if newRoute == .remote, preferLocal, s.localURL != nil, !retriedAfterPrompt {
            retriedAfterPrompt = true
            Task {
                try? await Task.sleep(for: .seconds(5))
                await refreshRoute()
            }
        }
    }

    /// Signed in at home with the home address and nothing else, so nothing works once this device leaves the house.
    var homeAddressOnly: Bool {
        guard let host = session.flatMap({ URL(string: $0.serverURL)?.host }) else { return false }
        return Self.isHomeOnly(host)
    }

    /// Addresses that only work inside the house: 192.168.x.x, 10.x.x.x, 172.16–31.x.x, "name.local", "name".
    static func isHomeOnly(_ host: String) -> Bool {
        let h = host.lowercased()
        if h == "localhost" || h.hasSuffix(".local") { return true }
        let parts = h.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        if parts.count == 4, let a = parts[0], let b = parts[1], parts[2] != nil, parts[3] != nil {
            return a == 10 || a == 127 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
        }
        return !h.contains(".") && !h.contains(":")
    }

    /// Asks the Huefin server plugin for the server's outside address and saves it as the main one, keeping the home
    /// address for when this device is at home. Does nothing on servers without the plugin or without that address set.
    private func learnRemoteAddress(from client: JellyfinClient) async {
        guard let data = try? await client.send("HuefinDJ/Addresses", method: "GET"),
              let found = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = (found["Remote"] ?? found["remote"]) as? String,
              let url = URL(string: text), url.scheme == "https" || url.scheme == "http",
              let host = url.host, !Self.isHomeOnly(host),
              var s = session, homeAddressOnly, s.token == client.accessToken else { return }
        if s.localURL == nil { s.localURL = s.serverURL }
        s.serverURL = url.absoluteString
        save(s)
        await refreshRoute()
    }

    /// Quick reachability check that also confirms it's the same server (not some other device on this Wi-Fi).
    /// Returns nil when reachable, otherwise a short, human explanation.
    static func probe(_ url: URL, serverId: String?) async -> String? {
        var req = URLRequest(url: url.appendingPathComponent("System/Info/Public"))
        req.timeoutInterval = 3
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.waitsForConnectivity = false
        do {
            let (data, response) = try await URLSession(configuration: config).data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let info = try? JSONDecoder.jellyfin.decode(PublicSystemInfo.self, from: data) else {
                return "Something answered at \(url.host ?? "that address"), but it isn't Jellyfin"
            }
            if let serverId, let id = info.id, id != serverId {
                return "A different Jellyfin server answered at that address"
            }
            return nil
        } catch let error as URLError {
            switch error.code {
            case .timedOut:
                return "Timed out. Check the address and port, and that Local Network access is on for Huefin (iPhone Settings → Privacy & Security → Local Network)"
            case .cannotConnectToHost:
                return "Connection refused at \(url.host ?? "")\(url.port.map { ":\($0)" } ?? ""). Wrong port? Jellyfin's default is 8096"
            case .notConnectedToInternet, .networkConnectionLost:
                return "Can't reach the home network. Are you on your home Wi‑Fi, and is Local Network access on for Huefin (iPhone Settings → Privacy & Security → Local Network)?"
            case .cannotFindHost, .dnsLookupFailed:
                return "Couldn't find \(url.host ?? "that host"). Try the server's IP address instead"
            case .appTransportSecurityRequiresSecureConnection:
                return "Blocked by iOS security for plain http"
            default:
                return error.localizedDescription
            }
        } catch {
            return error.localizedDescription
        }
    }

    /// Edit addresses from Settings. Empty local = auto-detect again.
    func updateAddresses(remote: String, local: String) async {
        guard var s = session else { return }
        if let r = Self.candidateURLs(remote).first { s.serverURL = r.absoluteString }
        let trimmed = local.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            s.localURL = nil
            s.localURLIsManual = nil
        } else if let l = Self.candidateURLs(trimmed).last {   // last = http:// when no scheme typed
            s.localURL = l.absoluteString
            s.localURLIsManual = true
        }
        save(s)
        retriedAfterPrompt = false
        localStatus = "Checking…"
        await refreshRoute()
    }

    func recheckConnection() async {
        retriedAfterPrompt = false
        localStatus = "Checking…"
        await refreshRoute()
    }

    private func save(_ s: StoredSession) {
        session = s
        if let data = try? JSONEncoder().encode(s) { Keychain.save(data, key: "session") }
        if let i = accounts.firstIndex(where: { $0.key == s.key }) { accounts[i] = s } else { accounts.append(s) }
        persistAccounts()
    }

    private func persistAccounts() {
        if let data = try? JSONEncoder().encode(accounts) { Keychain.save(data, key: "accounts") }
    }

    // MARK: Accounts

    /// Switch to another saved user or server.
    func switchTo(_ account: StoredSession) {
        guard account.key != session?.key, let url = URL(string: account.serverURL) else { return }
        AudioPlayer.shared.stop()
        save(account)
        client = JellyfinClient(baseURL: url, deviceName: UIDevice.current.name, token: account.token, userId: account.userId)
        route = .remote
        retriedAfterPrompt = false
        localStatus = "Checking…"
        Task { await refreshRoute() }
    }

    /// Forget a saved account (signs it out on the server too).
    func remove(_ account: StoredSession) async {
        if account.key == session?.key { await logout(); return }
        if let url = URL(string: account.serverURL) {
            let c = JellyfinClient(baseURL: url, deviceName: UIDevice.current.name, token: account.token, userId: account.userId)
            _ = try? await c.send("Sessions/Logout")
        }
        accounts.removeAll { $0.key == account.key }
        persistAccounts()
    }

    // MARK: Sign in / out

    func login(server: String, username: String, password: String) async throws {
        let (client, info) = try await connect(server: server)
        let auth = try await client.authenticate(username: username, password: password)
        adopt(client: client, info: info, auth: auth)
        // Connect requests (Seerr) with the same sign-in, so search can offer "Request it".
        if let s = session {
            Task { await Seerr.shared.autoConnect(accountKey: s.key, jellyfinURL: s.serverURL, username: username, password: password, client: self.client) }
        }
    }

    /// Quick Connect: ask the server for a code that a signed-in device approves.
    func quickConnectStart(server: String) async throws -> (client: JellyfinClient, info: PublicSystemInfo, secret: String, code: String) {
        let (client, info) = try await connect(server: server)
        guard await client.quickConnectEnabled() else { throw QuickConnectError.disabled }
        let r = try await client.quickConnectInitiate()
        return (client, info, r.secret, r.code ?? "")
    }

    /// Waits (up to 5 minutes) for the code to be approved, then signs in.
    func quickConnectFinish(client: JellyfinClient, info: PublicSystemInfo, secret: String) async throws {
        let deadline = Date().addingTimeInterval(300)
        while Date() < deadline {
            try Task.checkCancellation()
            if let state = try? await client.quickConnectState(secret: secret), state.authenticated == true {
                let auth = try await client.quickConnectAuthenticate(secret: secret)
                adopt(client: client, info: info, auth: auth)
                return
            }
            try await Task.sleep(for: .seconds(3))
        }
        throw QuickConnectError.expired
    }

    private func adopt(client: JellyfinClient, info: PublicSystemInfo, auth: AuthResult) {
        AudioPlayer.shared.stop()
        client.accessToken = auth.accessToken
        client.userId = auth.user.id
        let s = StoredSession(serverURL: client.baseURL.absoluteString, serverName: info.serverName,
                              userId: auth.user.id, userName: auth.user.name, token: auth.accessToken,
                              serverId: info.id, localURL: nil, localURLIsManual: nil)
        // Signing in again as someone already saved keeps their learned home address.
        var merged = s
        if let old = accounts.first(where: { $0.key == s.key }) {
            merged.localURL = old.localURL
            merged.localURLIsManual = old.localURLIsManual
        }
        save(merged)
        self.client = client
        route = .remote
        retriedAfterPrompt = false
        Task { await refreshRoute() }
    }

    private func connect(server: String) async throws -> (JellyfinClient, PublicSystemInfo) {
        // Find a reachable address (try https first if no scheme was typed).
        var reachable: (JellyfinClient, PublicSystemInfo)?
        var lastError: Error = JellyfinError.badURL
        for url in Self.candidateURLs(server) {
            let c = JellyfinClient(baseURL: url, deviceName: UIDevice.current.name)
            do {
                let info = try await c.publicInfo()
                reachable = (c, info)
                break
            } catch {
                lastError = error
            }
        }
        guard let found = reachable else { throw lastError }
        return found
    }

    /// Signs out the current account; switches to another saved one if there is one.
    func logout() async {
        if let client { _ = try? await client.send("Sessions/Logout") }
        AudioPlayer.shared.stop()
        let current = session?.key
        accounts.removeAll { $0.key == current }
        persistAccounts()
        Keychain.delete("session")
        session = nil
        client = nil
        if let next = accounts.first { switchTo(next) }
    }

    static func candidateURLs(_ raw: String) -> [URL] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hash = s.firstIndex(of: "#") { s = String(s[..<hash]) }
        for suffix in ["/web/index.html", "/web/", "/web", "/"] where s.lowercased().hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
        }
        guard !s.isEmpty else { return [] }
        let candidates = s.contains("://") ? [s] : ["https://" + s, "http://" + s]
        return candidates.compactMap(URL.init(string:))
    }
}

enum QuickConnectError: LocalizedError {
    case disabled, expired
    var errorDescription: String? {
        switch self {
        case .disabled: return "Quick Connect is turned off on this server. An admin can turn it on in Dashboard → General."
        case .expired: return "The code expired. Get a new one and try again."
        }
    }
}

enum Keychain {
    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "Lumen",
         kSecAttrAccount as String: key]
    }

    static func save(_ data: Data, key: String) {
        SecItemDelete(base(key) as CFDictionary)
        var add = base(key)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(_ key: String) -> Data? {
        var q = base(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(_ key: String) {
        SecItemDelete(base(key) as CFDictionary)
    }
}
