import SwiftUI
import Observation

/// Requests through Seerr (Jellyseerr/Overseerr): ask for movies and shows that aren't on the server yet.
/// Signs in with the same Jellyfin username and password, once; Seerr keeps the session.
@MainActor @Observable
final class Seerr {
    static let shared = Seerr()

    struct Result: Identifiable, Hashable {
        let id: Int
        let mediaType: String
        let title: String
        let year: String?
        let overview: String?
        let posterPath: String?
        /// 5 available, 4 partly available, 3 processing, 2 pending, else not requested.
        let status: Int?
        var posterURL: URL? { posterPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w342\($0)") } }
        var statusText: String? {
            switch status {
            case 5: return "Available"
            case 4: return "Partly available"
            case 3: return "Requested"
            case 2: return "Waiting for approval"
            default: return nil
            }
        }
    }

    struct Request: Identifiable, Hashable {
        let id: Int
        let status: Int   // 1 pending, 2 approved, 3 declined
        let mediaType: String
        let tmdbId: Int
        let requestedBy: String
        let mediaStatus: Int?
        var title: String?
        var posterPath: String?
        var createdAt: Date? = nil
        /// TV: which seasons were asked for (empty = all, or a movie).
        var seasons: [Int] = []
        var posterURL: URL? { posterPath.flatMap { URL(string: "https://image.tmdb.org/t/p/w185\($0)") } }
        /// Where a request stands, in a few words.
        var stateText: String {
            switch status {
            case 1: return "Waiting for approval"
            case 3: return "Declined"
            default:
                switch mediaStatus {
                case 5: return "Ready to watch"
                case 4: return "Partly available"
                default: return "Approved · downloading"
                }
            }
        }
    }

    private(set) var baseURL: URL?
    private(set) var signedIn = false
    private(set) var canManage = false
    private(set) var userName: String?
    /// True when the Huefin DJ plugin on the Jellyfin server handles Seerr: nobody signs in to Seerr at all.
    private(set) var viaServer = false
    /// How sharing the requests sign-in with your other devices went (shown under the sign-in form).
    private(set) var shareStatus: String?

    @ObservationIgnored private var accountKey: String?
    /// Each Huefin profile keeps its own Seerr sign-in (cookies aren't shared between profiles).
    @ObservationIgnored private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        return URLSession(configuration: c)
    }()
    @ObservationIgnored private var cookie: String?

    private init() {}

    var isConfigured: Bool { baseURL != nil && signedIn }
    /// Found Seerr, but this profile hasn't signed in to it yet.
    var needsSignIn: Bool { baseURL != nil && !signedIn && !viaServer }

    /// The Jellyfin account this profile belongs to: where the requests sign-in is shared between your devices.
    @ObservationIgnored private var jellyfin: JellyfinClient?
    @ObservationIgnored private var lastLook = Date.distantPast

    /// Find Seerr for this Huefin profile (saved on this device, shared from another of your devices through your
    /// Jellyfin account, or found next to the Jellyfin server) and check the sign-in.
    func activate(accountKey: String?, jellyfinURL: String? = nil, client: JellyfinClient? = nil) async {
        if let client { jellyfin = client }
        // Same profile: only look again if not connected yet, at most once a minute (another device may have
        // connected in the meantime).
        let now = Date()
        guard accountKey != self.accountKey || (!signedIn && now.timeIntervalSince(lastLook) > 60) else { return }
        lastLook = now
        self.accountKey = accountKey
        signedIn = false
        canManage = false
        viaServer = false
        // First choice: the server's Huefin DJ plugin connects everyone with their Jellyfin sign-in.
        if let jf = jellyfin, await Self.serverHandlesRequests(jf) {
            viaServer = true
            baseURL = jf.baseURL
            await refreshMe()
            if signedIn { return }
            viaServer = false
        }
        cookie = accountKey.flatMap { Keychain.load("seerr.\($0)") }.flatMap { String(data: $0, encoding: .utf8) }
        if let key = accountKey, let raw = UserDefaults.standard.string(forKey: "prism.seerr.\(key)"), let url = URL(string: raw) {
            baseURL = url
        }
        if baseURL != nil, cookie != nil {
            await refreshMe()
            // Connected on this device: make sure your other devices can use it too.
            if signedIn { await saveShared() }
        }
        // Not connected here yet: another of your devices may already be (signed in to requests once, anywhere).
        if !signedIn, let shared = await loadShared() {
            baseURL = shared.address
            if let c = shared.cookie {
                cookie = c
                await refreshMe()
                if signedIn, let key = accountKey {
                    UserDefaults.standard.set(shared.address.absoluteString, forKey: "prism.seerr.\(key)")
                    if let d = c.data(using: .utf8) { Keychain.save(d, key: "seerr.\(key)") }
                }
            }
        }
        if baseURL == nil { baseURL = await Self.discover(near: jellyfinURL) }
    }

    private static func serverHandlesRequests(_ jf: JellyfinClient) async -> Bool {
        guard let data = try? await jf.send("HuefinDJ/Seerr/Status", method: "GET"),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["Enabled"] as? Bool == true
    }

    // MARK: Shared through your Jellyfin account

    private static let prefsId = "huefin-requests"

    /// The requests address and sign-in, kept with your own Jellyfin account (only you and the server's admins can
    /// read it), so connecting once on any device connects all of them.
    private func loadShared() async -> (address: URL, cookie: String?)? {
        guard let jf = jellyfin, let uid = jf.userId else { shareStatus = "Not signed in to Jellyfin here yet."; return nil }
        let data: Data
        do { data = try await jf.send("DisplayPreferences/\(Self.prefsId)", query: ["userId": uid, "client": "huefin"], method: "GET") }
        catch { shareStatus = "Couldn't check your other devices (\(error.localizedDescription))."; return nil }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let prefs = obj["CustomPrefs"] as? [String: Any],
              let raw = prefs["seerrAddress"] as? String, !raw.isEmpty, let url = URL(string: raw) else {
            shareStatus = "None of your other devices has connected to requests yet."
            return nil
        }
        let c = (prefs["seerrSession"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return (url, c)
    }

    private func saveShared() async {
        guard let jf = jellyfin, let uid = jf.userId, let base = baseURL else { return }
        var obj: [String: Any] = [:]
        if let data = try? await jf.send("DisplayPreferences/\(Self.prefsId)", query: ["userId": uid, "client": "huefin"], method: "GET"),
           let got = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { obj = got }
        var prefs = obj["CustomPrefs"] as? [String: Any] ?? [:]
        prefs["seerrAddress"] = base.absoluteString
        prefs["seerrSession"] = cookie ?? ""
        obj["CustomPrefs"] = prefs
        obj["Id"] = Self.prefsId
        obj["Client"] = "huefin"
        for (k, v) in ["SortBy": "SortName", "SortOrder": "Ascending", "ScrollDirection": "Horizontal"] as [String: Any] where obj[k] == nil { obj[k] = v }
        for (k, v) in ["RememberIndexing": false, "RememberSorting": false, "ShowBackdrop": true, "ShowSidebar": false] as [String: Any] where obj[k] == nil { obj[k] = v }
        for k in ["PrimaryImageHeight", "PrimaryImageWidth"] where obj[k] == nil { obj[k] = 0 }
        do {
            _ = try await jf.send("DisplayPreferences/\(Self.prefsId)", query: ["userId": uid, "client": "huefin"], method: "POST", body: obj)
            shareStatus = signedIn ? "Shared with your other devices." : nil
        } catch {
            shareStatus = "Couldn't share with your other devices (\(error.localizedDescription))."
        }
    }

    /// Seerr usually lives at requests.<your Jellyfin domain>. Confirm it's a Seerr that uses Jellyfin.
    static func discover(near jellyfinURL: String?) async -> URL? {
        // Seerr on the same machine as Jellyfin, on its usual port (home network or an IP address).
        if let raw = jellyfinURL, let host = URL(string: raw)?.host, !host.isEmpty,
           let url = URL(string: "http://\(host):5055"), await isSeerr(url) { return url }
        guard let raw = jellyfinURL, let host = URL(string: raw)?.host, !host.isEmpty,
              host.contains("."), Int(host.split(separator: ".").last ?? "") == nil else { return nil }
        let parts = host.split(separator: ".")
        let root = parts.count > 2 && parts.first != "www" && !host.hasSuffix(".duckdns.org") ? parts.dropFirst().joined(separator: ".") : host
        let candidates = ["requests.\(host)", "requests.\(root)", "seerr.\(root)", "jellyseerr.\(root)", "request.\(root)"]
        var seen = Set<String>()
        for h in candidates where seen.insert(h).inserted {
            guard let url = URL(string: "https://\(h)"),
                  let probe = URL(string: "https://\(h)/api/v1/settings/public") else { continue }
            var req = URLRequest(url: probe)
            req.timeoutInterval = 4
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               obj["initialized"] as? Bool == true, (obj["mediaServerType"] as? Int) == 2 {
                return url
            }
        }
        return nil
    }

    private static func isSeerr(_ base: URL) async -> Bool {
        guard let probe = URL(string: base.absoluteString + "/api/v1/settings/public") else { return false }
        var req = URLRequest(url: probe)
        req.timeoutInterval = 3
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["initialized"] as? Bool == true && (obj["mediaServerType"] as? Int) == 2
    }

    /// Sign in to requests with the same username and password used for Huefin (right after Huefin sign-in).
    func autoConnect(accountKey: String, jellyfinURL: String, username: String, password: String, client: JellyfinClient? = nil) async {
        self.accountKey = nil
        await activate(accountKey: accountKey, jellyfinURL: jellyfinURL, client: client)
        guard let base = baseURL, !signedIn, !viaServer else { return }
        try? await signIn(address: base.absoluteString, username: username, password: password)
    }

    func signIn(address: String, username: String, password: String) async throws {
        var raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.contains("://") { raw = "http://" + raw }
        while raw.hasSuffix("/") { raw.removeLast() }
        guard let url = URL(string: raw) else { throw JellyfinError.badURL }
        baseURL = url
        _ = try await call("POST", "auth/jellyfin", body: ["username": username, "password": password])
        if let key = accountKey { UserDefaults.standard.set(raw, forKey: "prism.seerr.\(key)") }
        await refreshMe()
        if !signedIn { throw JellyfinError.http(401) }
        await saveShared()   // your other devices connect from this, no second sign-in
    }

    func signOut() async {
        _ = try? await call("POST", "auth/logout")
        if let key = accountKey {
            UserDefaults.standard.removeObject(forKey: "prism.seerr.\(key)")
            Keychain.delete("seerr.\(key)")
        }
        cookie = nil
        signedIn = false
        await saveShared()
    }

    private func refreshMe() async {
        guard let obj = try? await call("GET", "auth/me") as? [String: Any], obj["id"] != nil else {
            signedIn = false
            return
        }
        signedIn = true
        userName = obj["displayName"] as? String ?? obj["jellyfinUsername"] as? String
        let perms = obj["permissions"] as? Int ?? 0
        canManage = perms & 2 != 0 || perms & 16 != 0   // ADMIN or MANAGE_REQUESTS
    }

    // MARK: Browse & request

    func search(_ q: String) async -> [Result] {
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? q
        guard let obj = try? await call("GET", "search?query=\(encoded)&page=1") as? [String: Any] else { return [] }
        return parse(obj["results"])
    }

    func trending() async -> [Result] {
        guard let obj = try? await call("GET", "discover/trending?page=1") as? [String: Any] else { return [] }
        return parse(obj["results"])
    }

    func request(_ r: Result) async throws {
        var body: [String: Any] = ["mediaType": r.mediaType, "mediaId": r.id]
        if r.mediaType == "tv" { body["seasons"] = "all" }
        _ = try await call("POST", "request", body: body)
    }

    func requests() async -> [Request] { await requests(filter: "all", take: 40) }

    /// Requests by state: "pending" (waiting for approval), "processing", "approved", "available", "all".
    func requests(filter: String, take: Int) async -> [Request] {
        guard let obj = try? await call("GET", "request?take=\(take)&skip=0&sort=added&filter=\(filter)") as? [String: Any],
              let list = obj["results"] as? [[String: Any]] else { return [] }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return list.compactMap { r in
            guard let id = r["id"] as? Int, let media = r["media"] as? [String: Any],
                  let tmdb = media["tmdbId"] as? Int else { return nil }
            let by = (r["requestedBy"] as? [String: Any]).flatMap { ($0["displayName"] ?? $0["jellyfinUsername"] ?? $0["username"]) as? String } ?? ""
            let seasons = (r["seasons"] as? [[String: Any]] ?? []).compactMap { $0["seasonNumber"] as? Int }.sorted()
            return Request(id: id, status: r["status"] as? Int ?? 1, mediaType: media["mediaType"] as? String ?? "movie",
                           tmdbId: tmdb, requestedBy: by, mediaStatus: media["status"] as? Int,
                           createdAt: (r["createdAt"] as? String).flatMap { iso.date(from: $0) }, seasons: seasons)
        }
    }

    /// How many requests are waiting for approval (needs permission to manage requests).
    func pendingCount() async -> Int? {
        guard canManage, let obj = try? await call("GET", "request/count") as? [String: Any] else { return nil }
        return obj["pending"] as? Int
    }

    func details(_ r: Request) async -> (title: String?, poster: String?) {
        guard let obj = try? await call("GET", "\(r.mediaType == "tv" ? "tv" : "movie")/\(r.tmdbId)") as? [String: Any]
        else { return (nil, nil) }
        return ((obj["title"] ?? obj["name"]) as? String, obj["posterPath"] as? String)
    }

    func approve(_ id: Int) async throws { _ = try await call("POST", "request/\(id)/approve") }
    func decline(_ id: Int) async throws { _ = try await call("POST", "request/\(id)/decline") }

    private func parse(_ raw: Any?) -> [Result] {
        (raw as? [[String: Any]] ?? []).compactMap { r in
            guard let id = r["id"] as? Int, let type = r["mediaType"] as? String, type == "movie" || type == "tv" else { return nil }
            let date = (r["releaseDate"] ?? r["firstAirDate"]) as? String
            return Result(id: id, mediaType: type, title: (r["title"] ?? r["name"]) as? String ?? "Untitled",
                          year: date.map { String($0.prefix(4)) }, overview: r["overview"] as? String,
                          posterPath: r["posterPath"] as? String,
                          status: (r["mediaInfo"] as? [String: Any])?["status"] as? Int)
        }
    }

    private func call(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> Any? {
        let viaJellyfin = viaServer ? jellyfin : nil
        let root: String
        if let jf = viaJellyfin {
            var b = jf.baseURL.absoluteString
            while b.hasSuffix("/") { b.removeLast() }
            root = b + "/HuefinDJ/Seerr/api/"
        } else {
            guard let base = baseURL else { throw JellyfinError.badURL }
            root = base.absoluteString + "/api/v1/"
        }
        guard let url = URL(string: root + path) else { throw JellyfinError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let jf = viaJellyfin { req.setValue(jf.authorizationHeader, forHTTPHeaderField: "Authorization") }
        else if let cookie { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await session.data(for: req)
        if let http = response as? HTTPURLResponse {
            // Keep the session cookie Seerr hands out at sign-in, per profile.
            let fields = http.allHeaderFields.reduce(into: [String: String]()) { $0["\($1.key)"] = "\($1.value)" }
            let found = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url).filter { $0.name == "connect.sid" }
            if viaJellyfin == nil, let c = found.first {
                cookie = "\(c.name)=\(c.value)"
                if let key = accountKey, let d = cookie?.data(using: .utf8) { Keychain.save(d, key: "seerr.\(key)") }
            }
            if !(200..<300).contains(http.statusCode) { throw JellyfinError.http(http.statusCode) }
        }
        return data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data)
    }
}
